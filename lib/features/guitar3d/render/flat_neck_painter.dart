import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:fretlight/core/design/theme.dart';
import 'package:fretlight/core/design/tokens.dart';
import 'package:fretlight/features/guitar3d/domain/chord_transition.dart';
import 'package:fretlight/features/guitar3d/domain/guitar_model.dart';
import 'package:fretlight/features/guitar3d/domain/hand_pose.dart';
import 'package:fretlight/features/guitar3d/render/guitar_painter.dart';

/// The same change drawn flat: same poses, colours and orientation as the 3D
/// view (nut on the left, low E at the bottom), with arrows for the moves.
final class FlatNeckPainter extends CustomPainter {
  const FlatNeckPainter({
    required this.model,
    required this.frame,
    required this.colors,
    required this.openNotes,
    this.mirrored = false,
  });

  final GuitarModel model;
  final GuitarFrame frame;
  final StageColors colors;
  final List<String> openNotes;
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) {
    final g = model;
    final (low, high) = fretSpan(frame.change);
    final x0 = low == 1 ? 0.0 : g.fretX(low - 1);
    final x1 = g.fretX(high) + 6;
    const left = 58.0;
    final right = size.width - 14;
    final gap = math.min(30, (size.height - 84) / 5).toDouble();
    final top = (size.height - gap * 5) / 2 - 6;
    double flip(double x) => mirrored ? size.width - x : x;
    double px(double x) => flip(left + (x - x0) / (x1 - x0) * (right - left));
    double py(double string) => top + (5 - string) * gap;
    // Across the neck back to a string number, so poses in flight are placed
    // too.
    double stringAt(double x, double z) => 2.5 * (1 - z / (g.halfWidth(x) - 3.5));

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(px(x0), top - gap / 2, px(x1), py(0) + gap / 2).normalized,
        const Radius.circular(6),
      ),
      Paint()..color = colors.fretboardWood,
    );
    for (var n = low; n <= high; n++) {
      final x = px(g.fretX(n));
      canvas.drawLine(
        Offset(x, top - gap / 2),
        Offset(x, py(0) + gap / 2),
        Paint()
          ..color = Palette.nickel.withValues(alpha: 0.7)
          ..strokeWidth = 2,
      );
      final mid = px((g.fretX(n) + g.fretX(n - 1)) / 2);
      if (const {3, 5, 7, 9, 15, 17}.contains(n)) {
        canvas.drawCircle(
          Offset(mid, py(2.5)),
          4,
          Paint()..color = Palette.nickel.withValues(alpha: 0.35),
        );
      }
      _text(canvas, Offset(mid, py(0) + gap / 2 + 16), '$n', 14, colors.textSecondary);
    }
    if (low == 1) {
      canvas.drawLine(
        Offset(px(0), top - gap / 2),
        Offset(px(0), py(0) + gap / 2),
        Paint()
          ..color = Palette.ivory
          ..strokeWidth = 6,
      );
    }
    final frets = frame.frets;
    for (var s = 0; s < 6; s++) {
      final y = py(s.toDouble());
      canvas.drawLine(
        Offset(px(x0), y),
        Offset(px(x1), y),
        Paint()
          ..color = frets[s] == null
              ? const Color(0xFF59606C)
              : Color.lerp(Palette.steelString, Palette.lamp, 0.75 * frame.shake[s])!
          ..strokeWidth = 2.6 - s * 0.32,
      );
      _text(canvas, Offset(flip(18), y), openNotes[s], 15, colors.textPrimary, weight: 650);
      final mark = Offset(flip(40), y);
      if (frets[s] == null) {
        final p = Paint()
          ..color = colors.danger
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round;
        canvas
          ..drawLine(mark + const Offset(-4.5, -4.5), mark + const Offset(4.5, 4.5), p)
          ..drawLine(mark + const Offset(-4.5, 4.5), mark + const Offset(4.5, -4.5), p);
      } else if (frets[s] == 0) {
        canvas.drawCircle(
          mark,
          5,
          Paint()
            ..color = colors.inTune
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }

    final r = math.min(13, gap * 0.46).toDouble();
    Offset spot(FingerSpot s, int finger, {bool far = false}) =>
        Offset(px(g.pressX(s.fret, finger)), py((far ? s.highString : s.string).toDouble()));
    // Where fingers are going, and the way there.
    if (frame.t < 1) {
      for (final m in frame.change.moves) {
        final to = m.to;
        if (to == null || m.role == FingerRole.planted) continue;
        final b = spot(to, m.finger);
        final ring = Paint()
          ..color = Palette.lamp
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromPoints(b, spot(to, m.finger, far: true)).inflate(r),
            Radius.circular(r),
          ),
          ring,
        );
        _text(canvas, b, '${m.finger}', r * 1.2, Palette.lamp, weight: 700);
        if (m.from case final from?) {
          final a = spot(from, m.finger);
          final d = b - a;
          if (d.distance > 2.6 * r) {
            final u = d / d.distance;
            final tip = b - u * (r + 4);
            final n = Offset(-u.dy, u.dx);
            canvas
              ..drawLine(a + u * (r + 3), tip, ring)
              ..drawPath(
                Path()
                  ..moveTo((tip - u * 7 + n * 5).dx, (tip - u * 7 + n * 5).dy)
                  ..lineTo(tip.dx, tip.dy)
                  ..lineTo((tip - u * 7 - n * 5).dx, (tip - u * 7 - n * 5).dy),
                ring,
              );
          }
        }
      }
    }
    for (final f in HandPose.at(frame.change, frame.t, g).fingers) {
      if (!f.inUse) continue;
      // Not on the neck at either end: nothing to show while it hovers.
      if (!f.pressing && (f.role == FingerRole.place || f.role == FingerRole.lift) && f.lift > 14) {
        continue;
      }
      final a = Offset(px(f.x), py(stringAt(f.x, f.z)));
      final b = Offset(a.dx, py(stringAt(f.x, f.zFar)));
      final color = roleColor(f.role, colors);
      final dim =
          frame.focus.isNotEmpty && f.role != FingerRole.planted && !frame.focus.contains(f.finger);
      final shape = RRect.fromRectAndRadius(
        Rect.fromPoints(a, b).inflate(f.pressing ? r : r * 1.15),
        Radius.circular(r * 1.15),
      );
      canvas.drawRRect(
        shape,
        Paint()..color = color.withValues(alpha: f.pressing ? (dim ? 0.6 : 1) : 0.35),
      );
      if (!f.pressing) {
        canvas.drawRRect(
          shape,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      _text(
        canvas,
        a,
        '${f.finger}',
        r * 1.25,
        f.pressing ? Palette.ink : Palette.white,
        weight: 750,
      );
    }
  }

  void _text(Canvas canvas, Offset at, String text, double size, Color color, {int weight = 600}) {
    final p = TextPainter(
      text: TextSpan(
        text: text,
        style: StageText.style(size, weight: weight, color: color, height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p
      ..paint(canvas, at - Offset(p.width / 2, p.height / 2))
      ..dispose();
  }

  @override
  bool shouldRepaint(FlatNeckPainter old) => true;
}

extension on Rect {
  Rect get normalized => Rect.fromLTRB(
    math.min(left, right),
    math.min(top, bottom),
    math.max(left, right),
    math.max(top, bottom),
  );
}
