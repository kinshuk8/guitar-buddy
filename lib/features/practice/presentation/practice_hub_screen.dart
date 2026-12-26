import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fretlight/core/design/theme.dart';
import 'package:fretlight/core/design/tokens.dart';
import 'package:fretlight/core/music/music.dart';
import 'package:fretlight/core/painting/chord_diagram.dart';
import 'package:fretlight/core/widgets/glass.dart';
import 'package:fretlight/core/widgets/music_text.dart';
import 'package:fretlight/core/widgets/screen_header.dart';
import 'package:fretlight/core/widgets/stage_buttons.dart';
import 'package:fretlight/features/chords/application/chord_library_provider.dart';
import 'package:fretlight/features/learn/application/progress_controller.dart';
import 'package:fretlight/features/learn/domain/progress.dart';
import 'package:fretlight/features/learn/presentation/learn_screen.dart';
import 'package:fretlight/features/settings/application/appearance.dart';
import 'package:fretlight/features/tuner/presentation/tuner_button.dart';
import 'package:go_router/go_router.dart';

/// The Practice tab: today's workout, drills you choose yourself, and the
/// tools to go with them. Everything here is one tap away and lives nowhere
/// else.
class PracticeHubScreen extends StatelessWidget {
  const PracticeHubScreen({super.key});

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 132),
      children: [
        const ScreenHeader(title: 'Practice', large: true, actions: [TunerButton()]),
        const SizedBox(height: Space.lg),
        const _Workout(),
        const SectionLabel('Practise chords'),
        NavRow(
          icon: Icons.back_hand_outlined,
          title: 'One chord',
          detail: 'Play it until it sounds clean',
          onTap: () => context.push('/practice/chords'),
        ),
        NavRow(
          icon: Icons.swap_horiz_rounded,
          title: 'Two chords',
          detail: 'Get quicker at moving between them',
          onTap: () => context.push('/practice/changes'),
        ),
        NavRow(
          icon: Icons.repeat_rounded,
          title: 'Chord patterns',
          detail: 'The ones most songs use',
          last: true,
          onTap: () => context.push('/practice/progressions'),
        ),
        const SectionLabel('Tools'),
        _Pair(
          _Tool(
            icon: Icons.graphic_eq_rounded,
            name: 'Tuner',
            what: 'Tune your guitar',
            onTap: () => openTuner(context),
          ),
          _Tool(
            icon: Icons.av_timer_rounded,
            name: 'Metronome',
            what: 'A steady beat',
            onTap: () => context.push('/practice/metronome'),
          ),
        ),
        const SizedBox(height: Space.sm),
        _Pair(
          _Tool(
            icon: Icons.hearing_rounded,
            name: 'What am I playing?',
            what: 'See the note or chord',
            onTap: () => context.push('/practice/identify'),
          ),
          _Tool(
            icon: Icons.grid_view_rounded,
            name: 'All chords',
            what: 'See how to hold them',
            onTap: () => context.push('/practice/library'),
          ),
        ),
      ],
    ),
  );
}

/// The three chords that need it most, and one button.
class _Workout extends ConsumerWidget {
  const _Workout();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(progressProvider);
    final library = ref.watch(chordLibraryProvider).value;
    final leftHanded = ref.watch(appearanceProvider.select((a) => a.leftHanded));
    final t = context.stageText;
    final chords = p.chordsToWork().take(3).toList();
    void open() => openLesson(context, ref, dailyWorkout(p));
    return Semantics(
      button: true,
      label: 'Daily chord workout: ${chords.map((s) => spokenChord(Chord.parse(s))).join(', ')}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: open,
        child: GlassPanel(
          padding: const EdgeInsets.all(Space.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Daily chord workout', style: t.title),
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      p.totalStars == 0
                          ? 'A few minutes on your first chords.'
                          : 'A few minutes on the chords that need it most.',
                      style: t.bodySecondary,
                    ),
                  ),
                  if (!context.tight)
                    for (final s in chords)
                      Padding(
                        padding: const EdgeInsets.only(left: Space.md),
                        child: Column(
                          children: [
                            ChordSymbol(Chord.parse(s), size: 17),
                            const SizedBox(height: 2),
                            SizedBox(
                              width: 46,
                              child: switch (library?.byChord(Chord.parse(s))?.voicings.first) {
                                null => const SizedBox(height: 54),
                                final v => ChordDiagram(
                                  voicing: v,
                                  compact: true,
                                  leftHanded: leftHanded,
                                ),
                              },
                            ),
                          ],
                        ),
                      ),
                ],
              ),
              const SizedBox(height: Space.lg),
              StageButton(label: 'Start workout', expand: true, onPressed: open),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two tools side by side, the same height however their text wraps.
class _Pair extends StatelessWidget {
  const _Pair(this.a, this.b);

  final Widget a;
  final Widget b;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: a),
        const SizedBox(width: Space.sm),
        Expanded(child: b),
      ],
    ),
  );
}

class _Tool extends StatelessWidget {
  const _Tool({required this.icon, required this.name, required this.what, required this.onTap});

  final IconData icon;
  final String name;
  final String what;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.stageText;
    return Semantics(
      container: true,
      button: true,
      label: '$name. $what',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: GlassPanel(
          radius: Radii.md,
          padding: const EdgeInsets.all(Space.md + 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 24, color: context.stage.textPrimary),
              const SizedBox(height: Space.md),
              Text(name, style: t.heading),
              Text(what, style: t.caption),
            ],
          ),
        ),
      ),
    );
  }
}
