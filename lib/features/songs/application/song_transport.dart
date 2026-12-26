import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:fretlight/core/audio/output/audio_output.dart';
import 'package:fretlight/core/audio/synth/click.dart';
import 'package:fretlight/core/audio/wav.dart';
import 'package:fretlight/features/songs/domain/backing.dart';
import 'package:fretlight/features/songs/domain/lesson_content.dart';
import 'package:fretlight/features/songs/domain/song_timeline.dart';

/// What the guitar part should sound like, read each time it's rendered.
@immutable
final class SoundPlan {
  const SoundPlan({
    required this.events,
    this.on = true,
    this.pattern = StrumPattern.bar,
    this.click = false,
  });

  final bool on;
  final List<BackingEvent> events;
  final StrumPattern pattern;
  final bool click;
}

/// A timed pass over part of the song, counted in, for the mic to follow.
@immutable
final class PracticeRun {
  const PracticeRun({
    required this.from,
    required this.to,
    required this.passes,
    required this.bpm,
    required this.beatsPerBar,
    required this.beat0,
  });

  final double from;
  final double to;
  final int passes;
  final int bpm;
  final int beatsPerBar;

  /// When the first scored beat falls, on the lesson clock.
  final Duration beat0;

  double get span => to - from;
  double get beatSeconds => 60 / bpm;
  double get seconds => span * passes * beatSeconds;
}

/// Where the song is, and everything that moves it.
///
/// One of these per open song. The Simple, Lesson and 3D views all draw from
/// [beat], so chords, strum cues, tab, notation and the 3D hand can't drift
/// apart, and switching view changes nothing about the position, tempo or
/// loop: it isn't the view's to lose.
final class SongTransport extends ChangeNotifier {
  SongTransport({
    required TickerProvider vsync,
    required this.content,
    required this._out,
    required this._now,
    required this._plan,
    required this._bpm,
  }) : timeline = content.timeline {
    _ticker = vsync.createTicker(_onTick);
  }

  final LessonContent content;
  final SongTimeline timeline;
  final AudioOutput _out;

  /// The lesson clock, shared with the microphone's timing.
  final Duration Function() _now;
  final Future<SoundPlan> Function() _plan;
  late final Ticker _ticker;

  static const _sampleRate = 48000;

  /// Position in beats. Its own notifier: it changes every frame, while
  /// listeners of the transport only hear of chord and state changes.
  final beat = ValueNotifier<double>(0);

  int _index = 0;
  int _bpm;
  bool _playing = false;
  bool _preparing = false;
  int? _loopSection;
  (double, double)? _loop;
  double _startBeat = 0;

  int get index => _index;
  int get bpm => _bpm;
  bool get playing => _playing;

  /// The guitar part is being rendered: the song waits for it rather than
  /// running ahead and jumping back when the sound starts.
  bool get preparing => _preparing;
  int? get loopSection => _loopSection;
  (double, double)? get loop => _loop;

  SongEvent? get current => timeline.events.isEmpty ? null : timeline.events[_index];
  SongEvent? get next =>
      timeline.events.isEmpty ? null : timeline.nextChord(_index, loop: activeSpan);

  /// The stretch being repeated, whether looped or practised.
  (double, double)? get activeSpan => _run == null ? _loop : (_run!.from, _run!.to);

  /// The next real change of chord from where the song is (a chord held for
  /// two bars isn't one), and the beat it lands on, counted without wrapping
  /// when a loop comes round. Null when nothing more changes.
  ({SongEvent from, SongEvent to, double at})? get change {
    final from = current;
    if (from == null || from.chord == null) return null;
    bool differs(SongEvent e) => e.chord != null && e.chord != from.chord;
    final span = activeSpan;
    final end = span?.$2 ?? timeline.totalBeats;
    for (final e in timeline.events.skip(_index + 1)) {
      if (e.startBeat >= end) break;
      if (differs(e)) return (from: from, to: e, at: e.startBeat);
    }
    if (span == null) return null;
    for (final e in timeline.events) {
      if (e.startBeat < span.$1) continue;
      if (e.startBeat >= from.startBeat) break;
      if (differs(e)) return (from: from, to: e, at: end + e.startBeat - span.$1);
    }
    return null;
  }

  // ---- Playing ----

  /// Voices playing now: the first pass, and (when looping) the loop.
  final List<LoopVoice> _voices = [];

  /// Engine time and beat where the audio started; the position reads the
  /// engine clock from here, so what you see stays on what you hear.
  Duration? _audioAt;
  double _audioBeat = 0;

  /// Bumps on every (re)start so a slow render can't start stale audio.
  int _gen = 0;

  @override
  void dispose() {
    _gen++;
    _stopAudio();
    _ticker.dispose();
    beat.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    if (_run != null) return _runTick();
    final at = _audioAt;
    var b = at == null
        ? _startBeat + elapsed.inMicroseconds / 1e6 * _bpm / 60
        : _audioBeat + (_out.clock - at).inMicroseconds / 1e6 * _bpm / 60;
    if (at != null && b < _audioBeat) b = _audioBeat; // not started yet
    final l = _loop;
    if (l != null && b >= l.$2) {
      b = l.$1 + (b - l.$2) % (l.$2 - l.$1);
      if (at == null) _restartFrom(b);
    } else if (l == null && b >= timeline.totalBeats) {
      pause(atBeat: 0);
      return;
    }
    beat.value = b;
    _sync();
  }

  void _restartFrom(double b) {
    _startBeat = b;
    _ticker
      ..stop()
      ..start();
  }

  void _sync() {
    final i = timeline.indexAt(beat.value);
    if (i == _index) return;
    _index = i;
    notifyListeners();
  }

  void play() {
    if (timeline.events.isEmpty || _run != null) return;
    _playing = true;
    _startBeat = beat.value;
    unawaited(_startAudio());
    notifyListeners();
  }

  void pause({double? atBeat}) {
    _ticker.stop();
    _gen++;
    _stopAudio();
    _preparing = false;
    _playing = false;
    if (atBeat != null) beat.value = atBeat;
    _index = timeline.indexAt(beat.value);
    notifyListeners();
  }

  void toggle() => _playing ? pause() : play();

  Future<void> _startAudio() async {
    _stopAudio();
    final gen = ++_gen;
    if (_ticker.isActive) _ticker.stop();
    _preparing = true;
    try {
      final plan = await _plan();
      if (gen != _gen) return;
      if (plan.on) await _renderAndSchedule(gen, plan);
    } on Object catch (e, st) {
      // No sound is better than no song: carry on silently.
      debugPrint('Backing track failed: $e\n$st');
      if (gen == _gen) _audioAt = null;
    } finally {
      if (gen == _gen) {
        _preparing = false;
        if (_playing && !_ticker.isActive) {
          _startBeat = beat.value;
          _ticker.start();
        }
        notifyListeners();
      }
    }
  }

  Future<void> _renderAndSchedule(int gen, SoundPlan plan) async {
    final from = beat.value;
    final l = _loop;
    final tempo = _bpm.toDouble();
    final bar = timeline.beatsPerBar;
    final end = l?.$2 ?? timeline.totalBeats;
    final first = await _render(plan, bar, tempo, from, end, l == null ? 1.5 : 0);
    final looped = l == null ? null : await _render(plan, bar, tempo, l.$1, l.$2, 0);
    if (gen != _gen || !_playing) return;
    await _out.warmUp();
    // Start a beat-fraction from now; the clock catches the visuals up.
    final at = _out.clock + const Duration(milliseconds: 80);
    final voices = [await _out.scheduleOnce(first, at: at)];
    if (looped != null) {
      final firstLen = Duration(microseconds: ((end - from) * 60 / tempo * 1e6).round());
      voices.add(await _out.scheduleLoop(looped, at: at + firstLen));
    }
    if (gen != _gen) {
      for (final v in voices) {
        _out.stopLoopAt(v, _out.clock);
      }
      return;
    }
    _voices.addAll(voices);
    _audioAt = at;
    _audioBeat = from;
  }

  // Static, so the isolate's closure can't capture the transport.
  static Future<Uint8List> _render(
    SoundPlan plan,
    int beatsPerBar,
    double bpm,
    double from,
    double to,
    double tail,
  ) => Isolate.run(
    () => encodeWav16(
      renderBacking(
        events: plan.events,
        beatsPerBar: beatsPerBar,
        bpm: bpm,
        sampleRate: _sampleRate,
        fromBeat: from,
        toBeat: to,
        pattern: plan.pattern,
        click: plan.click,
        tailSeconds: tail,
      ),
      _sampleRate,
    ),
  );

  void _stopAudio() {
    final now = _out.clock;
    for (final v in _voices) {
      _out.stopLoopAt(v, now);
    }
    _voices.clear();
    _audioAt = null;
  }

  /// After a change to the sound (key, pattern, mute): carry on from here
  /// with the new audio.
  void resound() {
    if (!_playing) return;
    _gen++;
    _stopAudio();
    _startBeat = beat.value;
    _ticker.stop();
    unawaited(_startAudio());
    notifyListeners();
  }

  void seek(double b) {
    if (_run != null) return;
    final end = timeline.totalBeats;
    beat.value = b.clamp(0, end == 0 ? 0 : end - 1e-6);
    _index = timeline.indexAt(beat.value);
    notifyListeners();
    resound();
  }

  void setBpm(int v) {
    final to = v.clamp(30, 240);
    if (to == _bpm) return;
    _bpm = to;
    notifyListeners();
    resound();
  }

  /// Repeats one section, or stops repeating with null.
  void loopOver(int? section) {
    final span = section == null ? null : timeline.sectionSpan(section);
    _loopSection = span == null ? null : section;
    _loop = span;
    notifyListeners();
    if (span != null && (beat.value < span.$1 || beat.value >= span.$2)) {
      seek(span.$1);
    } else {
      resound();
    }
  }

  // ---- Practising with the microphone ----

  PracticeRun? _run;
  VoidCallback? _onRunEnd;
  LoopVoice? _clicks;

  /// Where the song was before practising, to go back to.
  double _placeBefore = 0;

  PracticeRun? get run => _run;

  /// Seconds since the first scored beat (negative in the count-in).
  double? get runSeconds => _run == null ? null : (_now() - _run!.beat0).inMicroseconds / 1e6;

  /// Beats left in the count-in, or null.
  final countIn = ValueNotifier<int?>(null);

  /// Counts in, then moves through [from]..[to] [passes] times.
  ///
  /// The count-in is the only sound the app makes on its own: during the
  /// scored part it is silent, so nothing it plays can be heard as a strum.
  /// [clickThrough] keeps clicking, for headphones; see [silenceClicks].
  Future<PracticeRun?> startRun({
    required double from,
    required double to,
    required int passes,
    required bool clickThrough,
    required VoidCallback onEnd,
  }) async {
    if (_playing) pause();
    final gen = ++_gen;
    final tempo = _bpm;
    final bar = timeline.beatsPerBar;
    final beatSeconds = 60 / tempo;
    var lead = const Duration(milliseconds: 200);
    try {
      await _out.warmUp();
      final at = _out.clock + lead;
      final voices = [await _out.scheduleOnce(_clickTrack(bar, bar, beatSeconds), at: at)];
      LoopVoice? through;
      if (clickThrough) {
        through = await _out.scheduleOnce(
          _clickTrack(((to - from) * passes).round(), bar, beatSeconds),
          at: at + Duration(microseconds: (bar * beatSeconds * 1e6).round()),
        );
        voices.add(through);
      }
      if (gen != _gen) {
        for (final v in voices) {
          _out.stopLoopAt(v, _out.clock);
        }
        return null;
      }
      _voices.addAll(voices);
      _clicks = through;
      // Loading takes a varying while and the clicks don't wait for it.
      lead = at - _out.clock;
    } on Object catch (e) {
      debugPrint('Count-in failed: $e');
      if (gen != _gen) return null;
    }
    final run = _run = PracticeRun(
      from: from,
      to: to,
      passes: passes,
      bpm: tempo,
      beatsPerBar: bar,
      beat0: _now() + lead + Duration(microseconds: (bar * beatSeconds * 1e6).round()),
    );
    _onRunEnd = onEnd;
    _placeBefore = beat.value;
    beat.value = from;
    countIn.value = bar;
    _index = timeline.indexAt(from);
    _ticker.start();
    notifyListeners();
    return run;
  }

  static Uint8List _clickTrack(int beats, int beatsPerBar, double beatSeconds) {
    final pcm = Float32List(((beats * beatSeconds + 0.1) * _sampleRate).round());
    for (var b = 0; b < beats; b++) {
      final click = renderClick(
        b % beatsPerBar == 0 ? ClickVoice.strong : ClickVoice.normal,
        _sampleRate,
      );
      pcm.setAll((b * beatSeconds * _sampleRate).round(), click);
    }
    return encodeWav16(pcm, _sampleRate);
  }

  /// The mic can hear the clicks after all: stop them.
  void silenceClicks() {
    final v = _clicks;
    if (v == null) return;
    _out.stopLoopAt(v, _out.clock);
    _voices.remove(v);
    _clicks = null;
  }

  void _runTick() {
    final r = _run!;
    final t = (_now() - r.beat0).inMicroseconds / 1e6;
    final b = t / r.beatSeconds;
    countIn.value = b < 0 ? (-b).ceil() : null;
    // The last strum is still on its way through the mic.
    if (t >= r.seconds + 0.45) {
      final done = _onRunEnd;
      stopRun();
      done?.call();
      return;
    }
    beat.value = b < 0
        ? r.from
        : t >= r.seconds
        ? r.to - 1e-6
        : r.from + b % r.span;
    _sync();
  }

  /// Ends a run where it is. The song is back where the player left it, even
  /// if what they practised was somewhere else.
  void stopRun() {
    if (_run == null) return;
    _gen++;
    _ticker.stop();
    _stopAudio();
    _clicks = null;
    _run = null;
    _onRunEnd = null;
    countIn.value = null;
    beat.value = _placeBefore;
    _index = timeline.indexAt(_placeBefore);
    notifyListeners();
  }
}
