import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fretlight/core/audio/output/audio_output.dart';
import 'package:fretlight/core/design/theme.dart';
import 'package:fretlight/core/design/tokens.dart';
import 'package:fretlight/core/music/music.dart';
import 'package:fretlight/core/painting/fretboard.dart';
import 'package:fretlight/core/painting/fretboard_painter.dart';
import 'package:fretlight/core/widgets/glass.dart';
import 'package:fretlight/core/widgets/glass_controls.dart';
import 'package:fretlight/core/widgets/screen_header.dart';
import 'package:fretlight/core/widgets/stage_buttons.dart';
import 'package:fretlight/features/chords/application/chord_player.dart';
import 'package:fretlight/features/reading/reading_phrase.dart';
import 'package:fretlight/features/reading/reading_score.dart';
import 'package:fretlight/features/settings/application/appearance.dart';
import 'package:fretlight/features/songs/application/songs_controller.dart';
import 'package:fretlight/features/songs/domain/lesson_content.dart';
import 'package:fretlight/features/songs/presentation/songs_screen.dart';
import 'package:go_router/go_router.dart';

/// Opens the guide on [topic], or at the start.
void openReading(BuildContext context, {ReadingTopic? topic}) =>
    unawaited(context.push('/reading${topic == null ? '' : '?topic=${topic.name}'}'));

enum ReadingTopic {
  chart('Chords', 'Follow the chords'),
  tab('Tab', 'Tab shows where to press'),
  notes('Notes', 'Notes show how high'),
  rhythm('Rhythm', 'The shape shows how long'),
  quiz('Try it', 'Find it on the guitar');

  const ReadingTopic(this.label, this.title);

  final String label;
  final String title;
}

/// How to read everything a song sheet shows: each kind of mark on its own,
/// next to the guitar, with its sound.
class ReadingScreen extends ConsumerStatefulWidget {
  const ReadingScreen({this.topic, this.random, super.key});

  final ReadingTopic? topic;

  /// Fixed in tests.
  final math.Random? random;

  @override
  ConsumerState<ReadingScreen> createState() => _ReadingScreenState();
}

class _ReadingScreenState extends ConsumerState<ReadingScreen> with SingleTickerProviderStateMixin {
  static const _bpm = 72.0;
  static const _rate = ChordPlayer.sampleRate;

  static final _phrases = {
    ReadingTopic.chart: ReadingPhrase(
      beats: 8,
      strum: StrumBar.tryParse('D - D U D - D U', 4),
      chords: const [
        (name: 'Am', shape: Voicing(frets: [null, 0, 2, 2, 1, 0])),
        (name: 'C', shape: Voicing(frets: [null, 3, 2, 0, 1, 0])),
      ],
    ),
    ReadingTopic.tab: ReadingPhrase.tab('3/2:q 2/1:q 1/0:h'),
    ReadingTopic.notes: ReadingPhrase.tab('5/3:q 4/0:q 4/2:q 4/3:q 3/0:q 3/2:q 2/0:q 2/1:q'),
    ReadingTopic.rhythm: ReadingPhrase.tab('3/2:h 2/1:q r:q | 1/0:e 1/0:e 2/1:e 2/1:e 3/2:h'),
  };

  late ReadingTopic _topic = widget.topic ?? ReadingTopic.values.first;
  late final AudioOutput _out;
  // Follows the sound, so it runs at full length whatever the motion setting.
  late final AnimationController _clock =
      AnimationController(vsync: this, animationBehavior: AnimationBehavior.preserve)
        ..addListener(() => _beat.value = _clock.isAnimating ? _clock.value * _phrase!.beats : null)
        ..addStatusListener((s) {
          if (s != AnimationStatus.completed) return;
          _beat.value = null;
          setState(() {});
        });
  final _beat = ValueNotifier<double?>(null);
  final _strings = FretboardController();
  final _scroll = ScrollController();

  int? _selected = 0;

  /// A place tapped on the guitar that isn't one of the phrase's notes.
  (int, int)? _tapped;
  bool _loading = false;
  int _request = 0;

  late final _random = widget.random ?? math.Random();
  late var _questions = _ask();
  int _question = 0;
  int _right = 0;
  bool _missed = false;
  (int, int)? _answer;

  ReadingPhrase? get _phrase => _phrases[_topic];

  @override
  void initState() {
    super.initState();
    // Read once: dispose must stop the sound without touching providers.
    _out = ref.read(audioOutputProvider);
  }

  @override
  void dispose() {
    unawaited(_out.stopAll());
    _clock.dispose();
    _beat.dispose();
    _strings.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _stop() {
    _request++;
    if (_clock.isAnimating) unawaited(_out.stopAll());
    _clock.stop();
    _beat.value = null;
    _loading = false;
  }

  void _show(ReadingTopic topic) {
    _stop();
    setState(() {
      _topic = topic;
      _selected = 0;
      _tapped = null;
      if (topic == ReadingTopic.quiz) _restart();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _listen() async {
    if (_loading || _clock.isAnimating) {
      setState(_stop);
      return;
    }
    final phrase = _phrase!;
    final request = ++_request;
    setState(() {
      _loading = true;
      _tapped = null;
    });
    try {
      await _out.play('reading:${_topic.name}', () => _render(phrase), channel: 'strum');
    } on Object catch (e) {
      // Without sound the playhead still shows how it goes.
      debugPrint('Reading guide: $e');
    }
    if (!mounted || request != _request) return;
    setState(() => _loading = false);
    _clock.duration = Duration(milliseconds: (phrase.beats * 60000 / _bpm).round());
    unawaited(_clock.forward(from: 0));
  }

  // Not a closure in the state, which could not be sent to another isolate.
  static Future<Uint8List> _render(ReadingPhrase phrase) =>
      Isolate.run(() => phrase.render(bpm: _bpm, sampleRate: _rate));

  void _pluck(int string, int fret, {bool animate = true}) {
    if (animate) _strings.pluck(string);
    unawaited(
      ref
          .read(chordPlayerProvider)
          .pluck(Voicing(frets: [for (var s = 0; s < 6; s++) s == string ? fret : null]), string),
    );
  }

  void _pick(int index) {
    final n = _phrase!.notes[index];
    setState(() {
      _stop();
      _selected = index;
      _tapped = null;
    });
    _pluck(n.string!, n.fret!);
  }

  void _touch(int string, int fret) {
    final i = _phrase!.notes.indexWhere((n) => n.string == string && n.fret == fret);
    setState(() {
      _stop();
      _selected = i < 0 ? null : i;
      _tapped = i < 0 ? (string, fret) : null;
    });
    _pluck(string, fret, animate: false);
  }

  // ---- The quiz ----

  /// Natural notes in the first three frets: what beginner sheets use.
  static const _pool = [
    (5, 0), (5, 1), (5, 3), (4, 0), (4, 1), (4, 3), (3, 0), (3, 2), //
    (2, 0), (2, 2), (2, 3), (1, 0), (1, 2), (1, 3),
  ];

  List<(int, int)> _ask() => ([..._pool]..shuffle(_random)).take(6).toList();

  /// Tab first, as it is easier; then notation.
  bool get _asksTab => _question < 3;

  void _restart() {
    _questions = _ask();
    _question = 0;
    _right = 0;
    _missed = false;
    _answer = null;
  }

  static Note _note((int, int) spot) => Tuning.standard.noteAt(spot.$1, spot.$2);

  bool get _solved {
    final a = _answer;
    if (a == null) return false;
    final q = _questions[_question];
    // Tab names one place. A written note can be played wherever it sounds.
    return _asksTab ? a == q : _note(a) == _note(q);
  }

  void _try(int string, int fret) {
    _pluck(string, fret, animate: false);
    if (_solved) return;
    setState(() {
      _answer = (string, fret);
      if (_solved) {
        if (!_missed) _right++;
      } else {
        _missed = true;
      }
    });
  }

  // ---- What it looks like ----

  @override
  Widget build(BuildContext context) {
    final t = context.stageText;
    final last = _topic == ReadingTopic.quiz;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, Space.md),
                child: ScreenHeader(
                  title: 'How to read a song',
                  onBack: () => context.canPop() ? context.pop() : context.go('/songs'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                child: StageSegmented(
                  options: ReadingTopic.values,
                  selected: _topic,
                  onChanged: _show,
                  labelOf: (t) => t.label,
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(
                    Space.gutter,
                    Space.xl,
                    Space.gutter,
                    Space.lg,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(header: true, child: Text(_topic.title, style: t.title)),
                      const SizedBox(height: Space.xs),
                      ...last ? _quiz(context) : _explain(context),
                    ],
                  ),
                ),
              ),
              if (!last)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.gutter,
                    Space.sm,
                    Space.gutter,
                    Space.sm,
                  ),
                  child: StageButton(
                    label: 'Next: ${ReadingTopic.values[_topic.index + 1].label}',
                    expand: true,
                    onPressed: () => _show(ReadingTopic.values[_topic.index + 1]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _explain(BuildContext context) {
    final t = context.stageText;
    final phrase = _phrase!;
    final melodic = _topic == ReadingTopic.tab || _topic == ReadingTopic.notes;
    final playing = _loading || _clock.isAnimating;
    return [
      Text(switch (_topic) {
        ReadingTopic.chart =>
          'Read from left to right. Hold the chord above the bar, and strum where the arrows are.',
        ReadingTopic.tab => 'The six lines are your six strings, with the thinnest on top. Tap a number to see it on the guitar.',
        ReadingTopic.notes => 'The higher a note is written, the higher it sounds. Tap a note, or anywhere on the guitar.',
        _ => 'Count “1 & 2 &” out loud, evenly, and play each note as its number comes up.',
      }, style: t.bodySecondary),
      const SizedBox(height: Space.lg),
      GlassPanel(
        padding: const EdgeInsets.all(Space.md),
        child: ReadingScore(
          phrase: phrase,
          rows: switch (_topic) {
            ReadingTopic.chart => const {ScoreRow.strum},
            ReadingTopic.tab => const {ScoreRow.tab},
            ReadingTopic.notes => const {ScoreRow.staff},
            _ => const {ScoreRow.staff},
          },
          beat: _beat,
          selected: melodic ? _selected : null,
          names: _topic == ReadingTopic.notes,
          counts: _topic == ReadingTopic.rhythm,
          onTap: melodic ? _pick : null,
        ),
      ),
      const SizedBox(height: Space.md),
      Center(
        child: GlassPill(
          label: playing ? 'Stop' : 'Listen',
          icon: playing ? Icons.stop_rounded : Icons.volume_up_rounded,
          semantics: playing ? 'Stop' : 'Listen',
          onTap: _listen,
        ),
      ),
      const SizedBox(height: Space.lg),
      if (melodic) ...[_guitar(context), const SizedBox(height: Space.lg)],
      ...switch (_topic) {
        ReadingTopic.chart => const [
          _Mark(ScoreSymbol.strum(StrumMove.down), 'Strum down', 'Towards the floor.'),
          _Mark(ScoreSymbol.strum(StrumMove.up), 'Strum up', 'Back towards you, lighter.'),
          _Mark(
            ScoreSymbol.strum(StrumMove.rest),
            'Miss the strings',
            'Keep your hand moving, but don’t touch them.',
          ),
          _Mark(
            _Letters('1 &'),
            'The count',
            'Numbers are the beats. “&” is halfway to the next one.',
          ),
        ],
        ReadingTopic.tab => const [
          _Mark(_Letters('0'), 'Open string', 'Play it without pressing anything.'),
          _Mark(_Letters('2'), 'Fret 2', 'Press just behind the second metal strip.'),
          _Mark(
            _Letters('E e'),
            'Two E strings',
            'E at the bottom is the thickest string, e at the top the thinnest.',
          ),
        ],
        ReadingTopic.notes => const [
          _Mark(
            _Letters('A–G'),
            'Seven letters',
            'Each line and each space is the next letter. After G comes A again.',
          ),
          _Mark(_Letters('♯  ♭'), 'Sharp and flat', '♯ is one fret higher, ♭ is one fret lower.'),
          _Mark(
            _Letters('—'),
            'Extra lines',
            'Notes too low or too high for the five lines get short ones of their own.',
          ),
        ],
        _ => const [
          _Mark(ScoreSymbol.note(4), 'Whole note', '4 beats'),
          _Mark(ScoreSymbol.note(2), 'Half note', '2 beats'),
          _Mark(ScoreSymbol.note(1), 'Quarter note', '1 beat'),
          _Mark(ScoreSymbol.note(0.5), 'Eighth note', 'Half a beat. Two are joined by a bar.'),
          _Mark(ScoreSymbol.note(3), 'A dot', 'Half as long again: 2 beats become 3.'),
          _Mark(ScoreSymbol.rest(1), 'Rest', '1 beat of silence'),
        ],
      },
    ];
  }

  Widget _guitar(BuildContext context) {
    final t = context.stageText;
    final leftHanded = ref.watch(appearanceProvider.select((a) => a.leftHanded));
    return ValueListenableBuilder<double?>(
      valueListenable: _beat,
      builder: (context, beat, _) {
        final notes = _phrase!.notes;
        final n = beat == null
            ? (_selected == null ? null : notes[_selected!])
            : notes.lastWhere((n) => n.beat <= beat + 1e-6);
        final spot = n == null ? _tapped : (n.string!, n.fret!);
        final where = spot == null ? '' : describe(spot);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _board(
              leftHanded: leftHanded,
              onTap: _touch,
              label: 'Guitar neck, showing $where',
              markers: [
                if (spot != null)
                  FretMarker(
                    string: spot.$1,
                    fret: spot.$2,
                    label: _note(spot).pitchClass.name(),
                    emphasis: 1,
                  ),
              ],
            ),
            const SizedBox(height: Space.sm),
            Text(where, style: t.heading, textAlign: TextAlign.center),
          ],
        );
      },
    );
  }

  Widget _board({
    required bool leftHanded,
    required void Function(int, int) onTap,
    required String label,
    List<FretMarker> markers = const [],
  }) => SizedBox(
    height: 168,
    child: Fretboard(
      lastFret: 4,
      leftHanded: leftHanded,
      controller: _strings,
      onTap: onTap,
      markers: markers,
      semanticLabel: label,
    ),
  );

  static String describe((int, int) spot) {
    const names = ['E (thickest)', 'A', 'D', 'G', 'B', 'e (thinnest)'];
    final (string, fret) = spot;
    final note = _note(spot).pitchClass.name();
    return '$note: ${names[string]} string, ${fret == 0 ? 'open' : 'fret $fret'}';
  }

  List<Widget> _quiz(BuildContext context) {
    final t = context.stageText;
    final c = context.stage;
    final leftHanded = ref.watch(appearanceProvider.select((a) => a.leftHanded));
    if (_question >= _questions.length) {
      return [
        Text('$_right of ${_questions.length} right first time.', style: t.bodySecondary),
        const SizedBox(height: Space.xl),
        StageButton(
          label: 'Read a real song',
          expand: true,
          onPressed: () {
            context.go('/songs');
            openSong(context, guidedLessonId, view: 'lesson');
          },
        ),
        const SizedBox(height: Space.sm),
        StageButton.glass(label: 'Try again', expand: true, onPressed: () => setState(_restart)),
      ];
    }
    final q = _questions[_question];
    final solved = _solved;
    final a = _answer;
    return [
      Text(
        '${_asksTab ? 'Tap where this tab says to play.' : 'Tap where this note is.'} '
        '${_question + 1} of ${_questions.length}',
        style: t.bodySecondary,
      ),
      const SizedBox(height: Space.lg),
      GlassPanel(
        padding: const EdgeInsets.all(Space.md),
        child: ReadingScore(
          phrase: ReadingPhrase(
            beats: 4,
            notes: [MelodyNote(beat: 1.5, beats: 1, string: q.$1, fret: q.$2)],
          ),
          rows: {if (_asksTab) ScoreRow.tab else ScoreRow.staff},
          beat: _beat,
          selected: solved ? 0 : null,
          names: !_asksTab && (_missed || solved),
        ),
      ),
      const SizedBox(height: Space.lg),
      _board(
        leftHanded: leftHanded,
        onTap: _try,
        label: 'Guitar neck. Tap a string and fret',
        markers: [
          if (a != null)
            FretMarker(
              string: a.$1,
              fret: a.$2,
              label: _note(a).pitchClass.name(),
              emphasis: solved ? 1 : 0,
            ),
        ],
      ),
      const SizedBox(height: Space.md),
      Semantics(
        liveRegion: true,
        // Holds its place, so the button below doesn't jump.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Text(
            a == null
                ? ''
                : solved
                ? 'Yes. ${describe(a)}.'
                : _asksTab
                ? 'That’s the ${describe(a).split(': ').last}. '
                      'Count the lines from the top: the thinnest string is first.'
                : 'That’s ${_note(a).pitchClass.name()}. The note is '
                      '${_note(q).pitchClass.name()}${_note(a).pitchClass == _note(q).pitchClass ? ', but ${_note(a).midi < _note(q).midi ? 'higher' : 'lower'}' : ''}.',
            style: t.body.copyWith(color: solved ? c.inTune : null),
            textAlign: TextAlign.center,
          ),
        ),
      ),
      if (solved)
        StageButton(
          label: _question + 1 == _questions.length ? 'Finish' : 'Next one',
          expand: true,
          onPressed: () => setState(() {
            _question++;
            _answer = null;
            _missed = false;
          }),
        ),
    ];
  }
}

/// A mark from the sheet beside what it means.
class _Mark extends StatelessWidget {
  const _Mark(this.symbol, this.title, this.detail);

  final Widget symbol;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final t = context.stageText;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.sm),
        child: Row(
          children: [
            SizedBox(
              width: 52,
              child: Center(child: ExcludeSemantics(child: symbol)),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: t.label),
                  Text(detail, style: t.caption),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Letters extends StatelessWidget {
  const _Letters(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, maxLines: 1, softWrap: false, style: context.stageText.heading);
}
