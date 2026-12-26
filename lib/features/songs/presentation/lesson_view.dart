import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fretlight/core/design/theme.dart';
import 'package:fretlight/core/design/tokens.dart';
import 'package:fretlight/core/music/music.dart';
import 'package:fretlight/core/painting/chord_diagram.dart';
import 'package:fretlight/core/storage/local_store.dart';
import 'package:fretlight/core/widgets/glass.dart';
import 'package:fretlight/core/widgets/glass_controls.dart';
import 'package:fretlight/core/widgets/stage_buttons.dart';
import 'package:fretlight/features/chords/application/chord_library_provider.dart';
import 'package:fretlight/features/reading/reading_screen.dart';
import 'package:fretlight/features/settings/application/appearance.dart';
import 'package:fretlight/features/songs/application/strum_practice.dart';
import 'package:fretlight/features/songs/domain/lesson_content.dart';
import 'package:fretlight/features/songs/presentation/practice_panel.dart';
import 'package:fretlight/features/songs/presentation/score_lane.dart';
import 'package:fretlight/features/songs/presentation/song_controls.dart';
import 'package:fretlight/features/tuner/application/tuner_controller.dart';

/// Room for the floating dock.
const lessonBottomPadding = 150.0;

/// The song taken apart: sections, strum, tab, notation and fingerings.
///
/// Opens on chords and strum arrows, which need no explaining. Notation and tab
/// are one tap away, and stay on once asked for.
class LessonView extends ConsumerStatefulWidget {
  const LessonView({required this.view, super.key});

  final SongView view;

  @override
  ConsumerState<LessonView> createState() => _LessonViewState();
}

class _LessonViewState extends ConsumerState<LessonView> {
  static const _notesKey = 'song.notes';

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final store = ref.read(localStoreProvider);
    final notes = store.setting(_notesKey) == 'true';
    final practice = ref.watch(strumPracticeProvider);
    final running = practice.run != null || practice.starting;
    final transport = view.transport;
    final content = transport.content;
    final bar = transport.timeline.beatsPerBar;
    return Stack(
      children: [
        Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: SectionPicker(view: view, enabled: !running),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: Space.gutter, left: Space.sm),
                  child: GlassPill(
                    label: 'Help',
                    semantics: 'Help: how to read this',
                    onTap: () {
                      view.transport.pause();
                      openReading(context);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.sm),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.md),
              // Marks change with the clock, not only with what's heard.
              child: ValueListenableBuilder<double>(
                valueListenable: practice.run == null ? const _Still() : transport.beat,
                builder: (context, _, _) => ScoreLane(
                  view: view,
                  melody: notes,
                  locked: running,
                  marks: practiceMarks(practice, view),
                  fallback: practice.target == null ? null : StrumBar.everyBeat(bar),
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.md,
                  Space.gutter,
                  lessonBottomPadding,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (practice.target != null)
                      PracticePanel(view: view)
                    else ...[
                      _Missing(view: view, notes: notes),
                      _PracticeChoices(view: view),
                      if (content.hasMelody) ...[
                        const SizedBox(height: Space.md),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: GlassPill(
                            label: notes ? 'Hide the notes' : 'Show the notes',
                            semantics: notes
                                ? 'Hide the notes and tab'
                                : 'Show the notes and tab for the tune',
                            onTap: () => setState(() => store.setSetting(_notesKey, '${!notes}')),
                          ),
                        ),
                      ],
                      const SectionLabel('Chords in this song'),
                      _Fingerings(view: view),
                      if (content.untimedTab case final tab?) ...[
                        const SectionLabel('Tab from the sheet'),
                        Text(
                          'Written without timing, so it can’t follow along.',
                          style: context.stageText.caption,
                        ),
                        const SizedBox(height: Space.sm),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Text(
                            tab,
                            style: TextStyle(
                              fontFamily: 'Menlo',
                              fontFamilyFallback: const ['monospace'],
                              fontSize: 13,
                              height: 1.3,
                              color: context.stage.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
        if (practice.target == null) SongDock(view: view),
      ],
    );
  }
}

/// Never changes: for listening to nothing.
class _Still implements Animation<double> {
  const _Still();

  @override
  double get value => 0;
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Tap a section to go there and repeat it; tap again for the whole song.
class SectionPicker extends StatelessWidget {
  const SectionPicker({required this.view, this.enabled = true, super.key});

  final SongView view;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final transport = view.transport;
    final here = transport.current?.section;
    return IgnorePointer(
      ignoring: !enabled,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: Align(
          alignment: Alignment.centerLeft,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Row(
              children: [
                for (final s in transport.content.sections) ...[
                  GlassPill(
                    label: s.label,
                    icon: transport.loopSection == s.index ? Icons.repeat_rounded : null,
                    selected: transport.loopSection == s.index,
                    semantics: transport.loopSection == s.index
                        ? '${s.label}. Repeating. Tap to stop'
                        : '${s.label}${here == s.index ? ', you are here' : ''}. Tap to repeat',
                    onTap: () => view.onLoop(s.index),
                  ),
                  const SizedBox(width: Space.sm),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Says plainly what this song's sheet doesn't have.
class _Missing extends ConsumerWidget {
  const _Missing({required this.view, required this.notes});

  final SongView view;

  /// Whether tab and notation are on show; what's said about them waits for it.
  final bool notes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.stageText;
    final c = context.stage;
    final content = view.transport.content;
    final standard = ref.watch(tunerProvider.select((s) => s.tuning.id == Tuning.standard.id));
    final missing = [
      if (!content.hasStrumming) 'strum pattern',
      if (!content.hasMelody) 'tab',
      if (!content.hasMelody) 'notation',
    ];
    final problems = {for (final s in content.sections) ?s.melodyProblem};
    final lines = [
      if (content.suggestsStrumming) 'Suggested strum. Play it another way if you like.',
      if (missing.isNotEmpty)
        'This sheet has no ${missing.length == 1 ? missing.single : '${missing.take(missing.length - 1).join(', ')} or ${missing.last}'}, so none is shown.',
      ...problems,
      if (notes && content.hasMelody && view.asWritten && !standard)
        'The tab is for standard tuning. Your guitar is set to another one.',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, size: 16, color: c.textTertiary),
                const SizedBox(width: Space.sm),
                Expanded(child: Text(l, style: t.caption)),
              ],
            ),
          ),
        if (notes && content.hasMelody && !view.asWritten)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Tab and notation are written for the original key.',
                    style: t.caption,
                  ),
                ),
                GlassPill(
                  label: 'Original key',
                  semantics: 'Go back to the original key',
                  onTap: view.onOriginalKey,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The change coming up from here: the one worth practising next.
PracticeTarget? changeTarget(SongView view) {
  final change = view.transport.change;
  if (change == null) return null;
  final timeline = view.transport.timeline;
  // Across a loop's seam the two bars aren't neighbours: find them in place.
  // From here on, so it's strummed as this section is.
  final events = timeline.events;
  for (var k = 0; k < events.length; k++) {
    final i = (view.transport.index + k) % events.length;
    if (i + 1 >= events.length) continue;
    final e = events[i];
    final n = events[i + 1];
    if (e.chord != change.from.chord || n.chord != change.to.chord) continue;
    return PracticeTarget(
      label: '${view.nameOf(e)} to ${view.nameOf(n)}, four times',
      from: e.startBeat,
      to: n.endBeat,
      passes: 4,
      changeAt: n.startBeat,
    );
  }
  return null;
}

class _PracticeChoices extends ConsumerWidget {
  const _PracticeChoices({required this.view});

  final SongView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctl = ref.read(strumPracticeProvider.notifier);
    final transport = view.transport;
    final section = transport.content.sectionAt(transport.current?.startBeat ?? 0);
    final change = changeTarget(view);
    void choose(PracticeTarget t) {
      transport.pause();
      ctl.choose(t);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (section != null)
          StageButton(
            label: 'Strum ${section.label}',
            icon: Icons.mic_rounded,
            expand: true,
            onPressed: () => choose(
              PracticeTarget(
                label: 'Strum ${section.label}',
                from: section.start,
                to: section.end,
                passes: section.end - section.start <= 16 ? 2 : 1,
              ),
            ),
          ),
        if (change != null) ...[
          const SizedBox(height: Space.sm),
          StageButton.glass(
            label: 'Practise ${change.label.split(',').first}',
            icon: Icons.mic_rounded,
            expand: true,
            onPressed: () => choose(change),
          ),
        ],
      ],
    );
  }
}

class _Fingerings extends ConsumerWidget {
  const _Fingerings({required this.view});

  final SongView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(chordLibraryProvider).value;
    final leftHanded = ref.watch(appearanceProvider.select((a) => a.leftHanded));
    final now = view.shape(view.transport.current);
    final shapes = {for (final c in view.song.chords) view.arrangement.shape(c)};
    final t = context.stageText;
    return Wrap(
      spacing: Space.lg,
      runSpacing: Space.lg,
      children: [
        for (final chord in shapes)
          Column(
            children: [
              Text(
                chord.symbol(view.spelling),
                style: t.heading.copyWith(color: chord == now ? context.stage.accent : null),
              ),
              const SizedBox(height: Space.xs),
              SizedBox(
                width: 96,
                child: switch (library?.byChord(chord)?.voicings.first) {
                  null => Text('No shape', style: t.caption, textAlign: TextAlign.center),
                  final v => ChordDiagram(voicing: v, leftHanded: leftHanded),
                },
              ),
            ],
          ),
      ],
    );
  }
}
