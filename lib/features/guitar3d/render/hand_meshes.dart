import 'dart:math' as math;
import 'dart:ui';

import 'package:fretlight/features/guitar3d/domain/guitar_model.dart';
import 'package:fretlight/features/guitar3d/domain/hand_pose.dart';
import 'package:fretlight/features/guitar3d/render/guitar_meshes.dart';
import 'package:fretlight/features/guitar3d/render/hand_skin.dart';
import 'package:fretlight/features/guitar3d/render/scene3d.dart';

/// A finger's joints, knuckle to tip, and which way its back faces.
typedef FingerBones = ({V3 knuckle, V3 middle, V3 last, V3 tip, V3 hinge});

/// The fretting hand as you see your own when you look down: it comes up
/// from under the neck, over the far edge, and the nails face you.
abstract final class HandMeshes {
  /// Bone lengths per finger, knuckle to tip, in millimetres.
  static const List<(double, double, double)> lengths = [
    (42, 26, 19),
    (45, 28, 19.5),
    (43, 27, 19),
    (38, 22, 17),
  ];

  /// Knuckles from the hand's origin: the middle one stands proudest, the
  /// little finger's sits lower and closer in.
  static const List<V3> knuckles = [
    V3(-24.5, -4, 0),
    V3(-8, -1.5, -2),
    V3(8, -2.5, -1),
    V3(23, -6.5, 3),
  ];

  static const _tipHeight = 3.4;

  static V3 origin(HandPose hand, GuitarModel g) =>
      V3(hand.handX, 0, -g.halfWidth(hand.handX) - 17);

  static FingerBones bones(FingerPose f, HandPose hand, GuitarModel g) => reach(
    f.finger,
    origin(hand, g) + knuckles[f.finger - 1],
    V3(f.x, GuitarMeshes.stringY + _tipHeight + f.lift, f.z),
    barre: f.barre,
  );

  /// Bends [finger] from its [knuckle] so that its tip is at [tip].
  static FingerBones reach(int finger, V3 knuckle, V3 tip, {double barre = 0}) {
    final (upper, mid, end) = lengths[finger - 1];
    final flat = V3(knuckle.x - tip.x, 0, knuckle.z - tip.z).unit;
    // A fingertip comes down steeply; a barre lies along the strings.
    final angle = 1.05 + (0.1 - 1.05) * barre;
    final last = tip + (flat * math.cos(angle) + V3(0, math.sin(angle), 0)) * end;
    final to = last - knuckle;
    final d = to.length.clamp(8.0, (upper + mid) * 0.995);
    // Two bones between knuckle and last joint, bending upwards.
    final cos = ((upper * upper + d * d - mid * mid) / (2 * upper * d)).clamp(-1.0, 1.0);
    final along = to.unit;
    final lift = (const V3(0, 1, 0) - along * along.y).unit;
    final sin = math.sqrt(1 - cos * cos) * (1 - 0.55 * barre);
    return (
      knuckle: knuckle,
      middle: knuckle + (along * cos + lift * sin) * upper,
      last: last,
      tip: tip,
      hinge: (flat * -1).cross(const V3(0, 1, 0)).unit,
    );
  }

  /// The posed hand and its nails.
  static ({Mesh skin, Mesh nails}) build(HandPose hand, GuitarModel g, List<FingerBones> bones) =>
      HandSkin.shared.pose(origin(hand, g), bones);

  static const skinTone = Color(0xFFE6B898);
}
