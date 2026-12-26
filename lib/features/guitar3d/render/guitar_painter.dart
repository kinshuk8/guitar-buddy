import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:fretlight/core/design/theme.dart';
import 'package:fretlight/core/design/tokens.dart';
import 'package:fretlight/features/guitar3d/domain/chord_transition.dart';
import 'package:fretlight/features/guitar3d/domain/guitar_model.dart';
import 'package:fretlight/features/guitar3d/domain/hand_pose.dart';
import 'package:fretlight/features/guitar3d/render/guitar_meshes.dart';
import 'package:fretlight/features/guitar3d/render/hand_meshes.dart';
import 'package:fretlight/features/guitar3d/render/scene3d.dart';

/// Everything about the instrument at one moment.
@immutable
final class GuitarFrame {
  const GuitarFrame({
    required this.change,
    required this.t,
    this.focus = const {},
    this.shake = const [0, 0, 0, 0, 0, 0],
    this.time = 0,
  });

  final ChordTransition change;

  /// 0 = first chord held, 1 = next chord held.
  final double t;

  /// Fingers the current step is about; the others step back.
  final Set<int> focus;

  /// How hard each string is ringing.
  final List<double> shake;
  final double time;

  /// The shape whose open and muted strings are marked: they change as the
  /// fingers land.
  List<int?> get frets => t < HandPose.stageTravel ? change.from.frets : change.to.frets;
}

Color roleColor(FingerRole role, StageColors c) => switch (role) {
  FingerRole.planted => Palette.mint,
  FingerRole.idle || FingerRole.lift => Palette.nickel,
  _ => Palette.lamp,
};

final class GuitarPainter extends CustomPainter {
  GuitarPainter({
    required this.meshes,
    required this.camera,
    required this.frame,
    required this.colors,
    required this.openNotes,
    this.showHand = true,
    this.onPainted,
  });

  final GuitarMeshes meshes;
  final OrbitCamera camera;
  final GuitarFrame frame;
  final StageColors colors;

  /// Open-string names in the selected tuning, lowest first.
  final List<String> openNotes;

  /// Off while the hand is still being sculpted.
  final bool showHand;

  /// Told how long a frame took, to notice a phone that can't keep up.
  final ValueChanged<Duration>? onPainted;

  @override
  void paint(Canvas canvas, Size size) {
    final watch = Stopwatch()..start();
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    final g = meshes.model;
    final cam = camera.projector(size);
    final hand = HandPose.at(frame.change, frame.t, g);
    final bones = [for (final f in hand.fingers) HandMeshes.bones(f, hand, g)];
    final posed = showHand ? HandMeshes.build(hand, g, bones) : null;

    // Back to front by layer. The camera never goes below the fingerboard,
    // so board, strings and fingers always overlap in this order; within a
    // layer the renderer sorts.
    SceneRenderer.draw(canvas, cam, [meshes.body]);
    SceneRenderer.draw(canvas, cam, [meshes.top]);
    if (posed != null) SceneRenderer.draw(canvas, cam, [posed.skin, posed.nails]);
    SceneRenderer.draw(canvas, cam, [meshes.neck], cull: false);
    SceneRenderer.draw(canvas, cam, [meshes.frets]);
    _targets(canvas, cam);
    _shadows(canvas, cam, hand);
    SceneRenderer.draw(canvas, cam, [
      meshes.strings(
        frets: frame.frets,
        shake: frame.shake,
        ringing: Palette.lamp,
        time: frame.time,
      ),
    ]);
    _boardLabels(canvas, cam);
    // Whatever of the hand is above the board covers it.
    if (posed != null) SceneRenderer.draw(canvas, cam, [posed.skin, posed.nails], above: 0);
    _fingerNumbers(canvas, cam, hand, bones);
    canvas.restore();
    onPainted?.call(watch.elapsed);
  }

  /// Rings on the board where the next chord's fingers will land.
  void _targets(Canvas canvas, Projector cam) {
    if (frame.t >= 1) return;
    final g = meshes.model;
    final b = MeshBuilder();
    for (final m in frame.change.moves) {
      final to = m.to;
      if (to == null || m.role == FingerRole.planted) continue;
      for (var s = to.string; s <= to.highString; s++) {
        final x = g.pressX(to.fret, m.finger);
        b
          ..disc(V3(x, 0.4, g.stringZ(s, x)), 5.2, Palette.lamp, inner: 3.9, sides: 24)
          ..disc(
            V3(x, 0.35, g.stringZ(s, x)),
            3.9,
            Palette.lamp.withValues(alpha: 0.22),
            sides: 24,
          );
      }
    }
    SceneRenderer.draw(canvas, cam, [b.build(shine: 0)], cull: false);
    // Which finger goes there.
    for (final m in frame.change.moves) {
      final to = m.to;
      if (to == null || m.role == FingerRole.planted) continue;
      final x = g.pressX(to.fret, m.finger);
      final p = V3(x, 0.4, g.stringZ(to.string, x));
      final at = cam.project(p);
      if (at == null) continue;
      _text(canvas, at, '${m.finger}', cam.scaleAt(p) * 6, Palette.lamp, weight: 700, halo: true);
    }
  }

  void _shadows(Canvas canvas, Projector cam, HandPose hand) {
    final b = MeshBuilder();
    for (final f in hand.fingers) {
      if (!f.inUse) continue;
      final spread = 5 + f.lift * 0.45;
      final dark = Color.fromRGBO(0, 0, 0, (0.5 - f.lift * 0.022).clamp(0.08, 0.5));
      b.disc(
        // Falls away from the light as the finger rises.
        V3(f.x + f.lift * 0.4, 0.2, f.z - 1.5 - f.lift * 0.3),
        spread,
        dark,
        rim: dark.withValues(alpha: 0),
        sides: 20,
      );
    }
    SceneRenderer.draw(canvas, cam, [b.build(shine: 0)], cull: false);
  }

  void _boardLabels(Canvas canvas, Projector cam) {
    final g = meshes.model;
    final frets = frame.frets;
    // Close-up labels only: from across the room they would be clutter.
    if (cam.scaleAt(V3.zero) < 1.1) return;
    for (var s = 0; s < 6; s++) {
      final z = g.stringZ(s, 0);
      final name = cam.project(V3(-25, 0, z * 1.12));
      final mark = cam.project(V3(-11, 2, z * 1.04));
      if (name == null || mark == null) continue;
      // On the dark headstock in either theme.
      _text(canvas, name, openNotes[s], 13, Palette.white, weight: 700, halo: true);
      if (frets[s] == null) {
        final p = Paint()
          ..color = Palette.coral
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round;
        canvas
          ..drawLine(mark + const Offset(-4, -4), mark + const Offset(4, 4), p)
          ..drawLine(mark + const Offset(-4, 4), mark + const Offset(4, -4), p);
      } else if (frets[s] == 0) {
        canvas.drawCircle(
          mark,
          4.4,
          Paint()
            ..color = Palette.mint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }
    for (var n = 1; n <= 12; n++) {
      final x = (g.fretX(n - 1) + g.fretX(n)) / 2;
      final at = cam.project(V3(x, -4, g.halfWidth(x) + 9));
      if (at != null) _text(canvas, at, '$n', 13, colors.textSecondary, weight: 600);
    }
  }

  void _fingerNumbers(Canvas canvas, Projector cam, HandPose hand, List<FingerBones> bones) {
    for (final (i, f) in hand.fingers.indexed) {
      if (!f.inUse) continue;
      final b = bones[i];
      final at = cam.project(V3.lerp(b.middle, b.last, 0.72) + const V3(0, 5, 0));
      if (at == null) continue;
      final r = (cam.scaleAt(b.tip) * 4.1).clamp(7.0, 13.0);
      final dim =
          frame.focus.isNotEmpty && f.role != FingerRole.planted && !frame.focus.contains(f.finger);
      canvas
        ..drawCircle(at, r + 1.5, Paint()..color = Palette.ink.withValues(alpha: 0.55))
        ..drawCircle(
          at,
          r,
          Paint()..color = roleColor(f.role, colors).withValues(alpha: dim ? 0.6 : 1),
        );
      _text(canvas, at, '${f.finger}', r * 1.35, Palette.ink, weight: 750);
    }
  }

  void _text(
    Canvas canvas,
    Offset centre,
    String text,
    double size,
    Color color, {
    int weight = 500,
    bool halo = false,
  }) {
    final style = StageText.style(size, weight: weight, color: color, height: 1);
    final p = TextPainter(
      text: TextSpan(
        text: text,
        style: halo
            ? style.copyWith(shadows: const [Shadow(color: Palette.ink, blurRadius: 6)])
            : style,
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p
      ..paint(canvas, centre - Offset(p.width / 2, p.height / 2))
      ..dispose();
  }

  @override
  bool shouldRepaint(GuitarPainter old) => true;
}

/// The frets worth showing for a change: both shapes, and the first position
/// whenever it's close enough to keep the nut in sight.
(int, int) fretSpan(ChordTransition change) {
  final frets = [...change.from.frets, ...change.to.frets].whereType<int>().where((f) => f > 0);
  if (frets.isEmpty) return (1, 4);
  final low = frets.reduce(math.min);
  final high = frets.reduce(math.max);
  return low <= 3 ? (1, math.max(4, high)) : (low - 1, math.max(low + 3, high));
}

/// The camera for a change: both shapes in view, seen as you look down.
OrbitCamera cameraFor(ChordTransition change, GuitarModel g, {bool mirrored = false}) {
  final (low, high) = fretSpan(change);
  // The nut and its string names stay in view for shapes near it.
  final x0 = low == 1 ? -36.0 : g.fretX(low - 1) - 8;
  final x1 = g.fretX(high) + 12;
  return OrbitCamera(
    target: V3((x0 + x1) / 2, 0, -12),
    distance: (x1 - x0) / 2 / math.tan(0.31) * 1.04,
    mirrored: mirrored,
  );
}
