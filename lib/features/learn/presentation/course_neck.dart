import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fretlight/core/design/motion.dart';
import 'package:fretlight/core/design/theme.dart';
import 'package:fretlight/core/design/tokens.dart';
import 'package:fretlight/core/widgets/glass.dart';
import 'package:fretlight/core/widgets/stage_buttons.dart';
import 'package:fretlight/features/learn/application/progress_controller.dart';
import 'package:fretlight/features/learn/domain/curriculum.dart';
import 'package:fretlight/features/learn/domain/progress.dart';
import 'package:fretlight/features/learn/presentation/learn_screen.dart';
import 'package:fretlight/features/learn/presentation/learn_widgets.dart';

// The course, drawn as the neck of a guitar: a lesson to a fret, first
// lesson at the nut. A finger goes down on every lesson you finish.

/// A stage's name and stars. Tap to show or hide its lessons.
class StageHeader extends ConsumerWidget {
  const StageHeader({
    required this.index,
    required this.progress,
    required this.expanded,
    required this.onToggle,
    super.key,
  });

  final int index;
  final Progress progress;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.stageText;
    final c = context.stage;
    final stage = curriculum[index];
    final open = index <= progress.openStage;
    final done = stage.lessons.where(progress.completed).length;
    final count = '$done of ${stage.lessons.length} lessons done';
    return Padding(
      padding: const EdgeInsets.only(top: Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            button: true,
            expanded: expanded,
            label: '${stage.title}. ${stage.about} $count',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                onToggle();
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: Space.touchTarget),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(stage.title, style: t.section),
                          const SizedBox(height: 2),
                          Text(open ? count : stage.about, style: t.caption),
                        ],
                      ),
                    ),
                    AnimatedRotation(
                      turns: expanded ? 0.5 : 0,
                      duration: Motion.of(context).standard,
                      child: Icon(Icons.expand_more_rounded, color: c.textTertiary),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!open)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: Space.sm),
                child: StageButton.glass(
                  label: 'Skip to ${stage.title}',
                  onPressed: () => _confirmJump(context, ref, stage),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _confirmJump(BuildContext context, WidgetRef ref, Stage stage) {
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
                Text('Skip to ${stage.title}?', style: t.title),
                const SizedBox(height: Space.sm),
                Text(
                  'Opens ${stage.title} without finishing the stages before it. They stay open too, '
                  'so you can go back for their stars any time.',
                  style: t.body,
                ),
                const SizedBox(height: Space.lg),
                StageButton(
                  label: 'Start at ${stage.title}',
                  expand: true,
                  onPressed: () {
                    ref.read(progressProvider.notifier).jumpTo(index);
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

/// One lesson, one fret.
class LessonFret extends ConsumerWidget {
  const LessonFret({
    required this.lesson,
    required this.fret,
    required this.progress,
    this.unit,
    this.last = false,
    super.key,
  });

  final Lesson lesson;

  /// Counted from 1 within the stage, for the inlays.
  final int fret;
  final Progress progress;

  /// Set on the first lesson of a unit: names the ones that follow.
  final String? unit;
  final bool last;

  static const neckWidth = 72.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.stageText;
    final c = context.stage;
    final unlocked = progress.unlocked(lesson);
    final stars = progress.starsOf(lesson.id);
    final done = progress.completed(lesson);
    final current = lesson == progress.next;
    return Semantics(
      button: unlocked,
      label:
          '${lesson.title}. ${lesson.skill.label}. '
          '${unlocked ? '$stars of 3 stars' : 'Locked'}${current ? '. Up next' : ''}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: unlocked
            ? () => openLesson(context, ref, lesson)
            : () => unawaited(HapticFeedback.selectionClick()),
        child: CustomPaint(
          painter: _FretPainter(
            colors: c,
            fret: fret,
            first: fret == 1,
            last: last,
            finger: done
                ? c.nut
                : current
                ? c.accent
                : null,
          ),
          child: Container(
            constraints: BoxConstraints(minHeight: unit == null ? 60 : 78),
            padding: const EdgeInsets.fromLTRB(neckWidth + Space.lg, Space.md, 0, Space.md),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (unit case final name?) ...[
                        Text(name, style: t.caption),
                        const SizedBox(height: 2),
                      ],
                      Text(
                        lesson.title,
                        style: t.heading.copyWith(color: unlocked ? null : c.textTertiary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.sm),
                if (unlocked)
                  StarRow(stars, size: 15)
                else
                  Icon(Icons.lock_outline_rounded, size: 16, color: c.textTertiary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A slice of the neck between two frets: board, strings, the wire you
/// press behind, and either an inlay or a finger.
final class _FretPainter extends CustomPainter {
  const _FretPainter({
    required this.colors,
    required this.fret,
    required this.first,
    required this.last,
    required this.finger,
  });

  final StageColors colors;
  final int fret;
  final bool first;
  final bool last;
  final Color? finger;

  @override
  void paint(Canvas canvas, Size size) {
    const w = LessonFret.neckWidth;
    final h = size.height;
    final paint = Paint();
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(0, 0, w, h),
        topLeft: Radius.circular(first ? 4 : 0),
        topRight: Radius.circular(first ? 4 : 0),
        bottomLeft: Radius.circular(last ? 4 : 0),
        bottomRight: Radius.circular(last ? 4 : 0),
      ),
      paint..color = colors.fretboardWood,
    );

    // A lit edge down each side: the board is as dark as the page at night.
    paint.color = colors.fretWire.withValues(alpha: 0.35);
    canvas
      ..drawRect(Rect.fromLTWH(0, 0, 1, h), paint)
      ..drawRect(Rect.fromLTWH(w - 1, 0, 1, h), paint);

    final mid = Offset(w / 2, h / 2);
    if (finger == null) {
      final n = (fret - 1) % 12 + 1;
      paint.color = colors.inlay;
      if (n == 12) {
        canvas
          ..drawCircle(mid.translate(-13, 0), 4.5, paint)
          ..drawCircle(mid.translate(13, 0), 4.5, paint);
      } else if (const {3, 5, 7, 9}.contains(n)) {
        canvas.drawCircle(mid, 4.5, paint);
      }
    }

    // The nut at the top, a wire under every lesson.
    if (first) {
      canvas.drawRect(const Rect.fromLTWH(0, 0, w, 5), paint..color = colors.nut);
    }
    canvas.drawRect(Rect.fromLTWH(0, h - 2, w, 2), paint..color = colors.fretWire);

    // Low E on the left, thickest; the top two are plain steel.
    for (var s = 0; s < 6; s++) {
      final x = 8 + s * (w - 16) / 5;
      paint
        ..color = (s < 4 ? colors.woundString : colors.plainString).withValues(alpha: 0.6)
        ..strokeWidth = math.max(0.9, 2.2 - s * 0.26);
      canvas.drawLine(Offset(x, 0), Offset(x, h), paint);
    }

    if (finger case final color?) {
      canvas
        ..drawCircle(mid, 14, paint..color = colors.fretboardWood)
        ..drawCircle(mid, 12, paint..color = color);
    }
  }

  @override
  bool shouldRepaint(_FretPainter old) =>
      old.finger != finger ||
      old.colors != colors ||
      old.fret != fret ||
      old.last != last ||
      old.first != first;
}
