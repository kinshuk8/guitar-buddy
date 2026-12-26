import 'package:flutter/painting.dart';
import 'package:fretlight/core/design/theme.dart';
import 'package:fretlight/core/design/tokens.dart';
import 'package:fretlight/core/music/music.dart';
import 'package:fretlight/features/songs/domain/lesson_content.dart';

/// Draws strum arrows, notation and tab. The song's score and the guide to
/// reading it share this, so what you learn is what you'll see.
final class ScoreInk {
  ScoreInk(this.canvas, this.colors, this.spelling, this._texts);

  final Canvas canvas;
  final StageColors colors;
  final Spelling spelling;

  /// Laid-out labels, kept by the painter between frames.
  final Map<(String, double, int, Color), TextPainter> _texts;

  // Rows, top to bottom.
  static const strumY = 50.0;
  static const countY = 78.0;
  static const staffTop = 116.0;
  static const line = 7.0;
  static const tabTop = 184.0;
  static const tabGap = 11.0;

  /// The five lines of the staff and the six of the tab.
  void lines(double from, double to, {bool staff = true, bool tab = true}) {
    final thin = Paint()
      ..color = colors.textTertiary.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    for (final y in [
      if (staff)
        for (var i = 0; i < 5; i++) staffTop + i * line,
      if (tab)
        for (var s = 0; s < 6; s++) tabTop + s * tabGap,
    ]) {
      canvas.drawLine(Offset(from, y), Offset(to, y), thin);
    }
  }

  /// A strum arrow, or a dot where the hand passes the strings by.
  void stroke(Offset at, StrumMove move, Color color, {required bool big}) {
    if (move == StrumMove.rest) {
      canvas.drawCircle(at, 1.8, Paint()..color = colors.textTertiary.withValues(alpha: 0.6));
      return;
    }
    final p = Paint()
      ..color = color
      ..strokeWidth = big ? 3 : 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final h = big ? 13.0 : 11.0;
    final d = move == StrumMove.down ? 1.0 : -1.0;
    final tip = at + Offset(0, h * d);
    canvas
      ..drawLine(at - Offset(0, h * d), tip, p)
      ..drawPath(
        Path()
          ..moveTo(tip.dx - 5, tip.dy - 6 * d)
          ..lineTo(tip.dx, tip.dy)
          ..lineTo(tip.dx + 5, tip.dy - 6 * d),
        p,
      );
  }

  static const Map<String, int> _letters = {'C': 0, 'D': 1, 'E': 2, 'F': 3, 'G': 4, 'A': 5, 'B': 6};

  /// Notes on the staff and, below them, the same notes as tab.
  void notes(
    List<MelodyNote> notes,
    double Function(double beat) x, {
    required bool Function(MelodyNote) lit,
    bool staff = true,
    bool tab = true,
  }) {
    // Beam pairs of eighths that share a beat.
    final beamed = <int>{};
    for (final (i, n) in notes.indexed) {
      final sounding = lit(n);
      final color = sounding ? colors.accent : colors.textPrimary;
      final cx = x(n.beat) + 2;
      if (n.isRest) {
        _rest(cx, n.beats, colors.textSecondary);
        continue;
      }
      // Tab: the fret number, on the string's line.
      final ty = tabTop + (5 - n.string!) * tabGap;
      final digits = '${n.fret}';
      if (tab) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx, ty), width: 9.0 + digits.length * 6, height: 13),
            const Radius.circular(4),
          ),
          Paint()..color = sounding ? colors.accent : colors.background,
        );
        text(Offset(cx, ty), digits, 13, sounding ? colors.onAccent : color, weight: 650);
      }
      if (!staff) continue;

      // Staff: guitar is written an octave above where it sounds.
      final (step, accidental) = _step(n);
      final y = yOf(step);
      final up = _stemUp(step);
      final open = n.beats >= 2;
      for (var s = 28; s >= step; s -= 2) {
        _ledger(cx, yOf(s));
      }
      for (var s = 40; s <= step; s += 2) {
        _ledger(cx, yOf(s));
      }
      if (accidental != null) text(Offset(cx - 11, y), accidental, 13, color, weight: 600);
      canvas
        ..save()
        ..translate(cx, y)
        ..rotate(-0.35)
        ..drawOval(
          Rect.fromCenter(center: Offset.zero, width: open ? 8.6 : 9.4, height: open ? 5.6 : 6.6),
          Paint()
            ..color = color
            ..style = open ? PaintingStyle.stroke : PaintingStyle.fill
            ..strokeWidth = 1.7,
        )
        ..restore();
      if (n.beats % 1 == 0 && n.beats == 3 || n.beats == 1.5 || n.beats == 0.75) {
        canvas.drawCircle(Offset(cx + 9, y - (step.isEven ? 3 : 0)), 1.5, Paint()..color = color);
      }
      if (n.beats >= 4) continue;
      final stem = Paint()
        ..color = color
        ..strokeWidth = 1.4;
      final next = i + 1 < notes.length ? notes[i + 1] : null;
      final pairs =
          n.beats == 0.5 && n.beat % 1 == 0 && next != null && !next.isRest && next.beats == 0.5;
      if (beamed.contains(i)) continue;
      if (pairs) {
        beamed.add(i + 1);
        final (step2, _) = _step(next);
        final up2 = _stemUp((step + step2) ~/ 2);
        final sx = up2 ? 4.2 : -4.2;
        final tipY = up2
            ? (y < yOf(step2) ? y : yOf(step2)) - 21
            : (y > yOf(step2) ? y : yOf(step2)) + 21;
        final cx2 = x(next.beat) + 2;
        canvas
          ..drawLine(Offset(cx + sx, y), Offset(cx + sx, tipY), stem)
          ..drawLine(Offset(cx2 + sx, yOf(step2)), Offset(cx2 + sx, tipY), stem)
          ..drawLine(
            Offset(cx + sx - 0.7, tipY),
            Offset(cx2 + sx + 0.7, tipY),
            Paint()
              ..color = color
              ..strokeWidth = 3.4,
          );
        continue;
      }
      final sx = up ? 4.2 : -4.2;
      final tip = Offset(cx + sx, y + (up ? -22 : 22));
      canvas.drawLine(Offset(cx + sx, y), tip, stem);
      if (n.beats < 1) {
        final d = up ? 1.0 : -1.0;
        canvas.drawPath(
          Path()
            ..moveTo(tip.dx, tip.dy)
            ..quadraticBezierTo(tip.dx + 1, tip.dy + 6 * d, tip.dx + 6, tip.dy + 9 * d)
            ..quadraticBezierTo(tip.dx + 8, tip.dy + 12 * d, tip.dx + 5, tip.dy + 16 * d),
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
      }
    }
  }

  /// Staff step (C0 = 0, one per letter) as written, and any accidental.
  (int, String?) _step(MelodyNote n) {
    final written = n.note!.transpose(12);
    final name = written.pitchClass.name(spelling);
    return (
      written.octave * 7 + _letters[name[0]]!,
      name.length > 1 ? name.substring(1).replaceAll('#', '♯').replaceAll('b', '♭') : null,
    );
  }

  /// E4 (step 30) sits on the bottom line.
  static double yOf(int step) => staffTop + 4 * line - (step - 30) * line / 2;
  static bool _stemUp(int step) => step < 34;

  void _ledger(double x, double y) => canvas.drawLine(
    Offset(x - 8, y),
    Offset(x + 8, y),
    Paint()
      ..color = colors.textSecondary
      ..strokeWidth = 1.1,
  );

  void _rest(double x, double beats, Color color) {
    const mid = staffTop + 2 * line;
    final p = Paint()..color = color;
    if (beats >= 2) {
      final top = beats >= 4 ? mid - line : mid - 3.6;
      canvas.drawRect(Rect.fromLTWH(x - 5, top, 10, 3.6), p);
      return;
    }
    p
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.2;
    if (beats >= 1) {
      canvas.drawPath(
        Path()
          ..moveTo(x - 2.5, mid - 10)
          ..lineTo(x + 3, mid - 4)
          ..quadraticBezierTo(x - 2.5, mid, x + 3, mid + 5)
          ..quadraticBezierTo(x - 4.5, mid + 3, x - 0.5, mid + 10),
        p,
      );
    } else {
      canvas
        ..drawCircle(Offset(x - 2, mid - 3), 1.6, p)
        ..drawPath(
          Path()
            ..moveTo(x - 2, mid - 2)
            ..quadraticBezierTo(x + 2, mid - 1, x + 4, mid - 5)
            ..lineTo(x + 1, mid + 7),
          p..strokeWidth = 1.5,
        );
    }
  }

  /// The treble clef and the names of the strings.
  void clefs({bool staff = true, bool tab = true}) {
    if (staff) _treble();
    if (!tab) return;
    for (final (i, n) in const ['e', 'B', 'G', 'D', 'A', 'E'].indexed) {
      text(Offset(18, tabTop + i * tabGap), n, 11, colors.textTertiary, weight: 600);
    }
  }

  void _treble() {
    // A treble clef, curling round the G line; y is up, in staff spaces.
    const points = [
      Offset(0.15, -0.45),
      Offset(-0.42, -0.1),
      Offset(-0.2, 0.58),
      Offset(0.5, 0.65),
      Offset(0.95, 0),
      Offset(0.55, -0.85),
      Offset(-0.35, -0.95),
      Offset(-1.15, -0.2),
      Offset(-0.95, 0.95),
      Offset(-0.15, 1.95),
      Offset(0.55, 2.9),
      Offset(0.6, 3.9),
      Offset(0.2, 4.4),
      Offset(-0.2, 3.6),
      Offset(-0.02, 2.2),
      Offset(0.25, 0.3),
      Offset(0.5, -1.7),
      Offset(0.15, -2.55),
      Offset(-0.4, -2.4),
      Offset(-0.35, -2),
    ];
    Offset at(Offset p) => Offset(15 + p.dx * line, staffTop + 3 * line - p.dy * line);
    final path = Path()..moveTo(at(points.first).dx, at(points.first).dy);
    for (var i = 0; i < points.length - 1; i++) {
      final p0 = points[i == 0 ? 0 : i - 1];
      final (p1, p2) = (points[i], points[i + 1]);
      final p3 = points[i + 2 < points.length ? i + 2 : i + 1];
      final a = at(p1 + (p2 - p0) / 6);
      final b = at(p2 - (p3 - p1) / 6);
      final c = at(p2);
      path.cubicTo(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy);
    }
    canvas
      ..drawPath(
        path,
        Paint()
          ..color = colors.textSecondary
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.7,
      )
      ..drawCircle(at(const Offset(-0.3, -2.1)), 1.9, Paint()..color = colors.textSecondary);
  }

  void text(
    Offset at,
    String text,
    double size,
    Color color, {
    int weight = 500,
    bool left = false,
  }) {
    final p = _texts.putIfAbsent(
      (text, size, weight, color),
      () => TextPainter(
        text: TextSpan(
          text: text,
          style: StageText.style(size, weight: weight, color: color, height: 1),
        ),
        textDirection: TextDirection.ltr,
      )..layout(),
    );
    p.paint(canvas, at - Offset(left ? 0 : p.width / 2, p.height / 2));
  }
}
