import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fretlight/core/audio/dsp/strum_listener.dart';
import 'package:fretlight/core/audio/input/audio_input_source.dart';
import 'package:fretlight/core/audio/input/mic_lifecycle.dart';
import 'package:fretlight/core/audio/input/sample_clock.dart';
import 'package:fretlight/core/audio/input/shared_mic.dart';
import 'package:fretlight/core/audio/timing/strum_timing.dart';
import 'package:fretlight/core/storage/local_store.dart';
import 'package:fretlight/core/widgets/mic_level.dart';
import 'package:fretlight/features/learn/application/lesson_controller.dart';
import 'package:fretlight/features/settings/application/sensitivity.dart';
import 'package:fretlight/features/songs/application/song_transport.dart';
import 'package:fretlight/features/songs/domain/lesson_content.dart';

/// What to strum along to: a section, or one chord change over and over.
@immutable
final class PracticeTarget {
  const PracticeTarget({
    required this.label,
    required this.from,
    required this.to,
    required this.passes,
    this.changeAt,
  });

  final String label;
  final double from;
  final double to;
  final int passes;

  /// The beat a practised chord change lands on.
  final double? changeAt;
}

/// How a run went. Timing only.
@immutable
final class PracticeResult {
  const PracticeResult({
    required this.match,
    required this.strokes,
    required this.heard,
    this.changeHits,
    this.changes,
    this.drift,
  });

  final TimingMatch match;
  final int strokes;

  /// Strums heard at all, on the beat or not.
  final int heard;

  /// Of the strums that open the new chord, how many were in time.
  final int? changeHits;
  final int? changes;

  /// Seconds the player slipped, second half against first: negative is
  /// speeding up. Null with too few strums to say.
  final double? drift;

  double get score => strokes == 0 ? 0 : match.hits / strokes;
}

@immutable
final class StrumPracticeState {
  const StrumPracticeState({
    this.target,
    this.status = MicStatus.idle,
    this.run,
    this.starting = false,
    this.strokes = const [],
    this.times = const [],
    this.match,
    this.heard = 0,
    this.latencyMeasured = false,
    this.clickHeard = false,
    this.headphones = false,
    this.assumedPattern = false,
    this.result,
  });

  /// Null while not practising: the mic is closed.
  final PracticeTarget? target;
  final MicStatus status;
  final PracticeRun? run;
  final bool starting;

  /// The strokes asked for over the whole run, and when each falls
  /// (seconds from the first beat).
  final List<SongStroke> strokes;
  final List<double> times;
  final TimingMatch? match;
  final int heard;

  /// The count-in was heard, so the audio delay is known, not guessed.
  final bool latencyMeasured;

  /// Headphone clicks reached the microphone and were turned off.
  final bool clickHeard;
  final bool headphones;

  /// The sheet has no pattern here; one strum a beat stands in.
  final bool assumedPattern;
  final PracticeResult? result;

  StrumPracticeState copyWith({
    PracticeTarget? Function()? target,
    MicStatus? status,
    PracticeRun? Function()? run,
    bool? starting,
    List<SongStroke>? strokes,
    List<double>? times,
    TimingMatch? Function()? match,
    int? heard,
    bool? latencyMeasured,
    bool? clickHeard,
    bool? headphones,
    bool? assumedPattern,
    PracticeResult? Function()? result,
  }) => StrumPracticeState(
    target: target != null ? target() : this.target,
    status: status ?? this.status,
    run: run != null ? run() : this.run,
    starting: starting ?? this.starting,
    strokes: strokes ?? this.strokes,
    times: times ?? this.times,
    match: match != null ? match() : this.match,
    heard: heard ?? this.heard,
    latencyMeasured: latencyMeasured ?? this.latencyMeasured,
    clickHeard: clickHeard ?? this.clickHeard,
    headphones: headphones ?? this.headphones,
    assumedPattern: assumedPattern ?? this.assumedPattern,
    result: result != null ? result() : this.result,
  );
}

final NotifierProvider<StrumPracticeController, StrumPracticeState> strumPracticeProvider =
    NotifierProvider.autoDispose<StrumPracticeController, StrumPracticeState>(
      StrumPracticeController.new,
    );

/// Listens while the song's transport counts in and runs, and scores when
/// each strum landed.
final class StrumPracticeController extends Notifier<StrumPracticeState> {
  static const _headphonesKey = 'songs.practiceHeadphones';

  late MicLifecycle _mic;
  StreamSubscription<Uint8List>? _pcm;
  StrumListener? _strums;
  SampleClock? _clock;
  SongTransport? _transport;
  final _onsets = <double>[];
  final _early = <double>[];
  double? _latency;

  @override
  StrumPracticeState build() {
    _mic = MicLifecycle(
      input: ref.watch(sharedMicProvider).client(),
      onStatus: _onStatus,
      onStart: _onStart,
      onStop: _onStop,
      isAlive: () => ref.mounted,
    );
    ref.onDispose(() => unawaited(_mic.dispose()));
    return StrumPracticeState(
      headphones: ref.watch(localStoreProvider).setting(_headphonesKey) == 'true',
    );
  }

  Future<void> setActive({required bool active}) {
    if (!active) stop();
    return _mic.setActive(active: active);
  }

  Future<void> requestPermission() => _mic.requestPermission();
  Future<void> openSettings() => _mic.openSettings();
  Future<void> resumeMic() => _mic.resume();
  Future<void> retry() => _mic.restart();

  void setHeadphones({required bool on}) {
    ref.read(localStoreProvider).setSetting(_headphonesKey, '$on');
    state = state.copyWith(headphones: on);
  }

  void choose(PracticeTarget target) {
    stop();
    state = state.copyWith(target: () => target, result: () => null, match: () => null);
  }

  /// Ends practising and lets go of the microphone. This controller outlives
  /// the practice panel (an exercise survives a change of view), so closing
  /// the panel alone wouldn't.
  void close() {
    unawaited(setActive(active: false));
    state = state.copyWith(target: () => null, result: () => null, match: () => null);
  }

  Future<void> start(SongTransport transport) async {
    final target = state.target;
    if (target == null || state.starting || state.run != null) return;
    if (state.status != MicStatus.listening) return;
    final own = transport.content.strokes(target.from, target.to);
    final onePass = [
      for (final s in transport.content.strokes(
        target.from,
        target.to,
        fallback: StrumBar.everyBeat(transport.timeline.beatsPerBar),
      ))
        if (s.move != StrumMove.rest) s,
    ];
    final span = target.to - target.from;
    final beatSeconds = 60 / transport.bpm;
    _onsets.clear();
    _early.clear();
    _latency = null;
    _transport = transport;
    state = state.copyWith(
      starting: true,
      result: () => null,
      match: () => null,
      heard: 0,
      latencyMeasured: false,
      clickHeard: false,
      assumedPattern: own.isEmpty,
      strokes: [for (var p = 0; p < target.passes; p++) ...onePass],
      times: [
        for (var p = 0; p < target.passes; p++)
          for (final s in onePass) (p * span + s.beat - target.from) * beatSeconds,
      ],
    );
    final run = await transport.startRun(
      from: target.from,
      to: target.to,
      passes: target.passes,
      clickThrough: state.headphones,
      onEnd: _finish,
    );
    if (!ref.mounted) return;
    state = state.copyWith(starting: false, run: () => run);
  }

  void stop() {
    if (state.run == null && !state.starting) return;
    _transport?.stopRun();
    state = state.copyWith(run: () => null, starting: false, match: () => null);
  }

  /// Counts as on the beat within this: generous at slow tempos, never so
  /// wide that two strokes' windows meet.
  double get _window {
    var gap = double.infinity;
    for (var i = 1; i < state.times.length; i++) {
      final d = state.times[i] - state.times[i - 1];
      if (d < gap) gap = d;
    }
    return gap.isFinite ? (gap * 0.3).clamp(0.05, 0.1) : 0.1;
  }

  TimingMatch _match() => StrumTiming.match(
    expected: state.times,
    onsets: _onsets,
    window: _window,
    measuredLatency: _latency,
  );

  void _finish() {
    if (!ref.mounted) return;
    final target = state.target!;
    final m = _match();
    int? hits;
    int? changes;
    if (target.changeAt case final at?) {
      hits = 0;
      changes = 0;
      for (final (i, s) in state.strokes.indexed) {
        if ((s.beat - at).abs() > 1e-6) continue;
        changes = changes! + 1;
        if (m.offsets[i] != null) hits = hits! + 1;
      }
    }
    state = state.copyWith(
      run: () => null,
      match: () => m,
      result: () => PracticeResult(
        match: m,
        strokes: state.strokes.length,
        heard: _onsets.length,
        changeHits: hits,
        changes: changes,
        drift: _drift(m),
      ),
    );
  }

  static double? _drift(TimingMatch m) {
    final half = m.offsets.length ~/ 2;
    final a = m.offsets.take(half).whereType<double>().toList();
    final b = m.offsets.skip(half).whereType<double>().toList();
    if (a.length < 4 || b.length < 4) return null;
    double mean(List<double> x) => x.reduce((p, q) => p + q) / x.length;
    return mean(b) - mean(a);
  }

  void _onStatus(MicStatus s) {
    if (s != MicStatus.listening) stop();
    state = state.copyWith(status: s);
  }

  Future<void> _onStart(InputDescription description, Stream<Uint8List> pcm) async {
    final rate = description.sampleRate;
    _strums = StrumListener(sampleRate: rate, marginDb: ref.read(sensitivityProvider).marginDb);
    _clock = SampleClock(sampleRate: rate);
    _pcm = pcm.listen(_chunk);
  }

  Future<void> _onStop() async {
    if (ref.mounted) ref.read(micLevelProvider.notifier).clear();
    await _pcm?.cancel();
    _pcm = null;
    _strums = null;
    _clock = null;
  }

  void _chunk(Uint8List bytes) {
    final strums = _strums;
    if (strums == null) return;
    final data = ByteData.sublistView(bytes);
    final floats = Float32List(bytes.length ~/ 2);
    for (var i = 0; i < floats.length; i++) {
      floats[i] = data.getInt16(i * 2, Endian.little) / 32768;
    }
    final found = strums.push(floats);
    final clock = _clock!..arrived(strums.samples, ref.read(lessonClockProvider)());
    ref
        .read(micLevelProvider.notifier)
        .report(strums.levelDb, strums.gateDb, health: strums.health);
    final run = state.run;
    if (run == null || found.isEmpty) return;
    for (final o in found) {
      final t = (clock.timeOf(o.sample) - run.beat0).inMicroseconds / 1e6;
      // The count-in, including the echo of its last click, isn't playing.
      if (t < -run.beatSeconds / 2) {
        _early.add(t);
      } else {
        _onsets.add(t);
      }
    }
    if (_latency == null) {
      _latency = StrumTiming.latencyFromClicks(
        clicks: [for (var b = -run.beatsPerBar; b < 0; b++) b * run.beatSeconds],
        onsets: _early,
      );
      if (_latency case final l?) {
        // At quick tempos the last click's echo lands close to beat 1.
        _onsets.removeWhere((t) => (t + run.beatSeconds - l).abs() < 0.04);
      }
      if (_latency != null && state.headphones) {
        // So much for headphones: the mic hears the click. Silence it
        // rather than score it.
        _transport?.silenceClicks();
        state = state.copyWith(clickHeard: true);
      }
    }
    state = state.copyWith(match: _match, heard: _onsets.length, latencyMeasured: _latency != null);
  }
}
