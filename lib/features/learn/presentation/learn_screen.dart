import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fretlight/core/design/theme.dart';
import 'package:fretlight/core/design/tokens.dart';
import 'package:fretlight/core/music/music.dart';
import 'package:fretlight/core/painting/chord_diagram.dart';
import 'package:fretlight/core/widgets/glass.dart';
import 'package:fretlight/core/widgets/glass_controls.dart';
import 'package:fretlight/core/widgets/music_text.dart';
import 'package:fretlight/core/widgets/screen_header.dart';
import 'package:fretlight/core/widgets/stage_buttons.dart';
import 'package:fretlight/features/chords/application/chord_library_provider.dart';
import 'package:fretlight/features/learn/application/progress_controller.dart';
import 'package:fretlight/features/learn/domain/curriculum.dart';
import 'package:fretlight/features/learn/domain/progress.dart';
import 'package:fretlight/features/learn/presentation/course_neck.dart';
import 'package:fretlight/features/learn/presentation/learn_widgets.dart';
import 'package:fretlight/features/learn/presentation/lesson_screen.dart';
import 'package:fretlight/features/onboarding/application/onboarding.dart';
import 'package:fretlight/features/settings/application/appearance.dart';
import 'package:fretlight/features/tuner/presentation/tuner_button.dart';
import 'package:go_router/go_router.dart';

/// Where the app opens. One thing to do now, then the whole course as the
/// neck of a guitar.
class LearnScreen extends ConsumerStatefulWidget {
  const LearnScreen({super.key});

  @override
  ConsumerState<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends ConsumerState<LearnScreen> {
  /// Stages the player opened or closed by hand; the one they're on is open
  /// by itself.
  final _toggled = <int, bool>{};

  @override
  Widget build(BuildContext context) {
    final p = ref.watch(progressProvider);
    final now = ref.watch(nowProvider)();
    if (ref.watch(firstSessionPendingProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !ref.read(firstSessionPendingProvider)) return;
        ref.read(firstSessionPendingProvider.notifier).set(value: false);
        openLesson(this.context, ref, firstSession);
      });
    }
    final here = curriculum.indexOf(stageOf(p.next));
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 132),
        children: [
          ScreenHeader(
            title: 'Learn',
            large: true,
            actions: [
              GlassIconButton(
                icon: Icons.settings_outlined,
                semantics: 'Settings',
                onTap: () => context.push('/settings'),
              ),
              const TunerButton(),
            ],
          ),
          const SizedBox(height: Space.lg),
          NextLessonCard(lesson: p.next, progress: p),
          TodayRow(progress: p, now: now),
          // One list item per lesson: only what's near the screen is built,
          // so the 55-lesson neck opens without a hitch.
          for (final (i, stage) in curriculum.indexed) ...[
            StageHeader(
              index: i,
              progress: p,
              expanded: _toggled[i] ?? i == here,
              onToggle: () => setState(() => _toggled[i] = !(_toggled[i] ?? i == here)),
            ),
            if (_toggled[i] ?? i == here) ...[
              const SizedBox(height: Space.md),
              ..._frets(stage, p),
            ],
          ],
        ],
      ),
    );
  }

  static Iterable<Widget> _frets(Stage stage, Progress p) sync* {
    var fret = 0;
    for (final unit in stage.units) {
      for (final (i, lesson) in unit.lessons.indexed) {
        fret++;
        yield LessonFret(
          lesson: lesson,
          fret: fret,
          unit: i == 0 ? unit.title : null,
          last: fret == stage.lessons.length,
          progress: p,
        );
      }
    }
  }
}

/// How far you've come: level, skills, and the chords you know.
class ProgressScreen extends ConsumerWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(progressProvider);
    final now = ref.watch(nowProvider)();
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 132),
        children: [
          ScreenHeader(
            title: 'Your progress',
            onBack: () => context.pop(),
            actions: const [TunerButton()],
          ),
          const SizedBox(height: Space.lg),
          TodayCard(progress: p, now: now),
          const SizedBox(height: Space.lg),
          LevelCard(progress: p),
          const SectionLabel('Skills'),
          SkillsPanel(progress: p),
          ChordMasteryPanel(progress: p),
          if (p.totalStars == 0)
            EmptyState(
              message: 'Chords you learn show up here, with how well you know each one.',
              action: 'Start the first lesson',
              onAction: () => openLesson(context, ref, p.next),
            ),
        ],
      ),
    );
  }
}

class LevelCard extends StatelessWidget {
  const LevelCard({required this.progress, super.key});

  final Progress progress;

  @override
  Widget build(BuildContext context) {
    final t = context.stageText;
    final c = context.stage;
    final p = progress;
    final toNext = Progress.xpForLevel(p.level + 1) - p.xp;
    return GlassPanel(
      child: Row(
        children: [
          ProgressRing(
            value: p.levelProgress,
            size: 60,
            color: Palette.lamp,
            child: Text('${p.level}', style: t.title),
          ),
          const SizedBox(width: Space.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${p.rank}, level ${p.level}', style: t.heading),
                const SizedBox(height: 2),
                Text('${p.xp} XP, $toNext more for level ${p.level + 1}', style: t.caption),
                const SizedBox(height: Space.sm),
                Row(
                  children: [
                    const Icon(Icons.star_rounded, size: 16, color: Palette.lamp),
                    const SizedBox(width: Space.xs),
                    Text(
                      '${p.totalStars} of ${allLessons.length * 3} stars',
                      style: t.caption.copyWith(color: c.textTertiary),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Today's practice in one line, on Learn. Tap for the rest.
class TodayRow extends StatelessWidget {
  const TodayRow({required this.progress, required this.now, super.key});

  final Progress progress;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.stage;
    final minutes = progress.minutesOn(now);
    final goal = progress.dailyGoalMinutes;
    final met = minutes >= goal;
    return NavRow(
      leading: ProgressRing(
        value: progress.goalProgress(now),
        size: 32,
        stroke: 4,
        child: met ? Icon(Icons.check_rounded, size: 16, color: c.inTune) : const SizedBox(),
      ),
      title: met ? 'Today’s practice is done' : '$minutes of $goal minutes today',
      detail: streakLine(progress.streak(now)),
      semantics:
          'Your progress. $minutes of $goal minutes practised today. '
          '${streakLine(progress.streak(now))}',
      last: true,
      onTap: () => context.push('/learn/progress'),
    );
  }
}

String streakLine(int days) => switch (days) {
  0 => 'Play today to start a streak',
  1 => 'One day in a row',
  _ => '$days days in a row',
};

/// Today's practice against the goal, and where to change the goal.
class TodayCard extends ConsumerWidget {
  const TodayCard({required this.progress, required this.now, super.key});

  final Progress progress;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.stageText;
    final c = context.stage;
    final minutes = progress.minutesOn(now);
    final goal = progress.dailyGoalMinutes;
    final met = minutes >= goal;
    return Row(
      children: [
        Semantics(
          label: '$minutes of $goal minutes practised today',
          excludeSemantics: true,
          child: ProgressRing(
            value: progress.goalProgress(now),
            size: 60,
            child: met
                ? Icon(Icons.check_rounded, color: c.inTune)
                : Text('$minutes', style: t.heading),
          ),
        ),
        const SizedBox(width: Space.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                met ? 'Today’s practice is done' : '$minutes of $goal minutes today',
                style: t.heading,
              ),
              Text(streakLine(progress.streak(now)), style: t.caption),
            ],
          ),
        ),
        const SizedBox(width: Space.sm),
        GlassPill(
          label: 'Goal',
          semantics: 'Change your daily goal',
          onTap: () => _pickGoal(context, ref),
        ),
      ],
    );
  }

  void _pickGoal(BuildContext context, WidgetRef ref) {
    unawaited(
      showGlassSheet<void>(
        context,
        builder: (sheet) {
          final t = sheet.stageText;
          return Padding(
            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.lg, Space.gutter, Space.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Daily goal', style: t.title),
                const SizedBox(height: Space.xs),
                Text(
                  'Minutes of practice a day. Little and often is what builds skill.',
                  style: t.caption,
                ),
                const SizedBox(height: Space.lg),
                StageSegmented<int>(
                  options: ProgressController.goals,
                  selected: progress.dailyGoalMinutes,
                  labelOf: (m) => '$m min',
                  onChanged: (m) {
                    ref.read(progressProvider.notifier).setDailyGoal(m);
                    Navigator.of(sheet).pop();
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The one thing to do now.
class NextLessonCard extends ConsumerWidget {
  const NextLessonCard({required this.lesson, required this.progress, super.key});

  final Lesson lesson;
  final Progress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.stageText;
    final stage = stageOf(lesson);
    final replay = progress.completed(lesson);
    final chord = lesson.chords.firstOrNull;
    final voicing = chord == null
        ? null
        : ref.watch(chordLibraryProvider).value?.byChord(Chord.parse(chord))?.voicings.first;
    final leftHanded = ref.watch(appearanceProvider.select((a) => a.leftHanded));
    void open() => openLesson(context, ref, lesson);
    return Semantics(
      button: true,
      label: '${replay ? 'Improve' : 'Up next'}: ${lesson.title}, ${stage.title}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: open,
        child: GlassPanel(
          padding: const EdgeInsets.all(Space.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(lesson.title, style: t.title.copyWith(fontSize: 26)),
                        const SizedBox(height: Space.xs),
                        Text(
                          replay ? 'Play it again for more stars.' : lesson.about,
                          style: t.bodySecondary,
                        ),
                      ],
                    ),
                  ),
                  if (voicing != null && !context.tight) ...[
                    const SizedBox(width: Space.lg),
                    SizedBox(
                      width: 72,
                      child: ChordDiagram(voicing: voicing, compact: true, leftHanded: leftHanded),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: Space.lg),
              StageButton(
                label: replay
                    ? 'Play again'
                    : progress.totalStars == 0
                    ? 'Start your first lesson'
                    : 'Start next lesson',
                expand: true,
                onPressed: open,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SkillsPanel extends StatelessWidget {
  const SkillsPanel({required this.progress, super.key});

  final Progress progress;

  @override
  Widget build(BuildContext context) {
    final t = context.stageText;
    final c = context.stage;
    return GlassPanel(
      child: Column(
        children: [
          for (final s in Skill.values)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xs + 2),
              child: Semantics(
                label: '${s.label}: ${(progress.skillLevel(s) * 100).round()} percent',
                excludeSemantics: true,
                child: Row(
                  children: [
                    Icon(skillIcon(s), size: 18, color: c.textSecondary),
                    const SizedBox(width: Space.sm),
                    SizedBox(width: 78, child: Text(s.label, style: t.label)),
                    Expanded(child: MeterBar(value: progress.skillLevel(s))),
                    SizedBox(
                      width: 44,
                      child: Text(
                        '${(progress.skillLevel(s) * 100).round()}%',
                        style: t.caption.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        textAlign: TextAlign.right,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Chords you've met, by how well you know them, and change-race bests.
class ChordMasteryPanel extends StatelessWidget {
  const ChordMasteryPanel({required this.progress, super.key});

  final Progress progress;

  @override
  Widget build(BuildContext context) {
    final t = context.stageText;
    final c = context.stage;
    final known = <String>{
      for (final l in allLessons.where(progress.completed)) ...l.chords,
    }.toList()..sort((a, b) => progress.mastery(b).compareTo(progress.mastery(a)));
    final races = [
      for (final MapEntry(:key, :value) in progress.skills.entries)
        if (key.startsWith('race:')) (key.substring(5).replaceAll('|', ' and '), value),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    if (known.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Your chords'),
        GlassPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: Space.md,
                runSpacing: Space.md,
                children: [
                  for (final symbol in known)
                    Semantics(
                      label:
                          '${spokenChord(Chord.parse(symbol))}: ${progress.mastery(symbol).round()} percent mastered',
                      excludeSemantics: true,
                      child: ProgressRing(
                        value: progress.mastery(symbol) / 100,
                        size: 52,
                        stroke: 4,
                        child: ChordSymbol(Chord.parse(symbol), size: 18),
                      ),
                    ),
                ],
              ),
              if (races.isNotEmpty) ...[
                const SizedBox(height: Space.lg),
                Text('Your best changes a minute', style: t.part),
                const SizedBox(height: Space.xs),
                for (final (pair, best) in races.take(5))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(child: Text(pair, style: t.label)),
                        Text(
                          '${best.round()}',
                          style: t.label.copyWith(
                            color: c.textSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Opens [lesson] in the lesson screen.
void openLesson(BuildContext context, WidgetRef ref, Lesson lesson) {
  unawaited(HapticFeedback.selectionClick());
  Navigator.of(context, rootNavigator: true).push(LessonScreen.route(lesson));
}
