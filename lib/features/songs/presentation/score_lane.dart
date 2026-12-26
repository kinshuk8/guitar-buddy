import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:fretlight/core/design/theme.dart';
import 'package:fretlight/core/design/tokens.dart';
import 'package:fretlight/features/songs/domain/lesson_content.dart';
import 'package:fretlight/features/songs/presentation/score_ink.dart';
import 'package:fretlight/features/songs/presentation/song_controls.dart';

/// Chords, strum, notation and tab on one time axis under one playhead.
///
/// All four rows are placed by beat from the transport's position, in one
/// painter, so they can't fall out of step with each other or the sound.
class ScoreLane extends StatelessWidget {
  const ScoreLane({
    required this.view,
    this.melody = true,
    this.fallback,
    this.marks = const {},
    this.locked = false,
    super.key,
  });

  final SongView view;

  /// Show the staff and tab rows (when the song has them).
  final bool melody;

  /// Pattern to show where the sheet has none, during practice.
  final StrumBar? fallback;

  /// How strokes on this pass went, by beat: true in time, false missed.
  final Map<double, bool> marks;

  /// No dragging, while a practice run is timed.
  final bool locked;

  static const beatWidth = 46.0;

  bool get _showsMelody => melody && view.asWritten && view.transport.content.hasMelody;

  @override
  Widget build(BuildContext context) {
    final transport = view.transport;
    final painter = _LanePainter(
      view: view,
      beat: transport.beat,
      colors: context.stage,
      showsMelody: _showsMelody,
      fallback: fallback,
      marks: marks,
      span: transport.activeSpan,
      live: transport.playing || (transport.run != null && transport.countIn.value == null),
    );
    return Semantics(
      label: _spoken(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: locked ? null : (_) => transport.pause(),
        onHorizontalDragUpdate: locked
            ? null
            : (d) => transport.seek(transport.beat.value - d.delta.dx / beatWidth),
        // Settle on a beat, so play starts on one.
        onHorizontalDragEnd: locked
            ? null
            : (_) => transport.seek(transport.beat.value.roundToDouble()),
        child: ClipRect(
          child: CustomPaint(
            painter: painter,
            size: Size(double.infinity, _showsMelody ? 252 : 92),
          ),
        ),
      ),
    );
  }

  String _spoken() {
    final content = view.transport.content;
    final now = view.transport.current;
    final section = now == null ? null : content.sectionAt(now.startBeat);
    final notes = now == null || !_showsMelody
        ? const <MelodyNote>[]
        : content.notes(now.startBeat, now.endBeat);
    return [
      if (section != null) section.label,
      'Chord ${view.nameOf(now)}',
      if (section?.strum case final s?)
        '${section!.suggested ? 'Suggested strum' : 'Strum'} ${s.spoken}'
      else
        'No strum pattern in this song',
      if (notes.isNotEmpty)
        'Notes: ${notes.map((n) => n.isRest ? 'rest' : '${n.note!.pitchClass.name()}, string ${6 - n.string!} fret ${n.fret}').join('; ')}',
    ].join('. ');
  }
}

final class _LanePainter extends CustomPainter {
  _LanePainter({
    required this.view,
    required this.beat,
    required this.colors,
    required this.showsMelody,
    required this.fallback,
    required this.marks,
    required this.span,
    required this.live,
  }) : super(repaint: beat);

  final SongView view;
  final ValueListenable<double> beat;
  final StageColors colors;
  final bool showsMelody;
  final StrumBar? fallback;
  final Map<double, bool> marks;
  final (double, double)? span;
  final bool live;

  static const _gutter = 34.0;
  static const _playhead = 96.0;
  static const double _w = ScoreLane.beatWidth;

  static const _chordY = 16.0;
  static const double _strumY = ScoreInk.strumY;
  static const double _countY = ScoreInk.countY;

  final _texts = <(String, double, int, Color), TextPainter>{};

  @override
  void paint(Canvas canvas, Size size) {
    final ink = ScoreInk(canvas, colors, view.spelling, _texts);
    final now = beat.value;
    double x(double b) => _playhead + (b - now) * _w;
    final content = view.transport.content;
    final timeline = content.timeline;
    final from = now - (_playhead - _gutter) / _w - 1;
    final to = now + (size.width - _playhead) / _w + 1;
    final bottom = showsMelody ? ScoreInk.tabTop + 5 * ScoreInk.tabGap : _countY + 6;

    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(_gutter, 0, size.width, size.height));
    if (span case (final a, final b)) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x(a) - 6, 0, x(b) - 6, size.height),
          const Radius.circular(10),
        ),
        Paint()..color = colors.glassFill,
      );
    }
    final thin = Paint()
      ..color = colors.textTertiary.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    final end = x(timeline.totalBeats) - 6;
    if (showsMelody) {
      ink.lines(_gutter, end.clamp(_gutter, size.width));
    }

    final current = view.transport.current;
    for (final e in timeline.events) {
      if (e.endBeat < from || e.startBeat > to) continue;
      final bx = x(e.startBeat) - 6;
      final opens = content.sections.any((s) => s.start == e.startBeat);
      canvas.drawLine(
        Offset(bx, 30),
        Offset(bx, bottom),
        Paint()
          ..color = colors.textTertiary.withValues(alpha: opens ? 0.9 : 0.4)
          ..strokeWidth = opens ? 2 : 1,
      );
      ink.text(
        Offset(bx + 6, _chordY),
        view.nameOf(e),
        18,
        e == current ? colors.textPrimary : colors.textTertiary,
        weight: 650,
        left: true,
      );
    }
    if (end < size.width) {
      canvas.drawLine(Offset(end, 30), Offset(end, bottom), thin..strokeWidth = 3);
    }

    _strums(ink, content, now, from, to, x);
    if (showsMelody) {
      ink.notes(
        content.notes(from, to),
        x,
        lit: (n) => live && now >= n.beat - 1e-6 && now < n.beat + n.beats,
      );
    }

    // The one playhead for every row.
    canvas
      ..drawLine(
        const Offset(_playhead, 30),
        Offset(_playhead, bottom + 4),
        Paint()
          ..color = colors.accent.withValues(alpha: live ? 0.9 : 0.5)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      )
      ..restore();
    if (showsMelody) ink.clefs();
  }

  void _strums(
    ScoreInk ink,
    LessonContent content,
    double now,
    double from,
    double to,
    double Function(double) x,
  ) {
    for (final s in content.sections) {
      if (s.end < from || s.start > to) continue;
      final written = s.strum;
      final p = written ?? fallback;
      if (p == null) {
        // Stays readable while the section scrolls under it.
        final left = x(s.start).clamp(_gutter + 8, double.infinity);
        if (x(s.end) - left > 150) {
          ink.text(
            Offset(left, _strumY),
            'No strum pattern in this song',
            13,
            colors.textTertiary,
            left: true,
          );
        }
        continue;
      }
      for (var bar = s.start; bar < s.end - 1e-9; bar += p.beatsPerBar) {
        for (final slot in p.slots) {
          final b = bar + slot.beat;
          if (b < from || b > to) continue;
          final at = Offset(x(b), _strumY);
          final active = live && now >= b - 1e-6 && now < b + p.slotBeats * 0.7;
          final mark = marks[b];
          final color = switch (mark) {
            true => colors.inTune,
            false => colors.danger,
            null when active => colors.accent,
            null when written == null => colors.textTertiary,
            null => colors.textSecondary,
          };
          ink.stroke(at, slot.move, color, big: slot.beat == 0);
          final whole = slot.beat % 1 == 0;
          ink.text(
            Offset(at.dx, _countY),
            whole
                ? '${slot.beat.toInt() + 1}'
                : slot.beat % 1 == 0.5
                ? '&'
                : '·',
            12,
            active ? colors.accent : colors.textTertiary,
            weight: whole ? 600 : 400,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_LanePainter old) => true;
}
