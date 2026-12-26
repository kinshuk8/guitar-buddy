import 'dart:math' as math;

import 'package:fretlight/features/guitar3d/domain/chord_transition.dart';
import 'package:fretlight/features/guitar3d/domain/guitar_model.dart';
import 'package:meta/meta.dart';

/// One finger at one moment, in the guitar's millimetres. The 3D hand and
/// the flat view are both drawn from this.
@immutable
final class FingerPose {
  const FingerPose({
    required this.finger,
    required this.role,
    required this.x,
    required this.z,
    required this.zFar,
    required this.lift,
    required this.barre,
    required this.pressing,
    required this.inUse,
  });

  final int finger;
  final FingerRole role;

  /// Fingertip along the neck and across it.
  final double x;
  final double z;

  /// The other end of a barre (equal to [z] otherwise).
  final double zFar;

  /// Height above the strings: 0 is pressed.
  final double lift;

  /// 0 = on its tip, 1 = laid flat.
  final double barre;
  final bool pressing;

  /// Whether it belongs to either chord.
  final bool inUse;
}

/// The whole hand at one moment of a change.
@immutable
final class HandPose {
  const HandPose(this.fingers, this.handX);

  /// At [t]: 0 is the first chord held, 1 the next one held.
  ///
  /// Planted fingers never move. The others leave together, cross together
  /// and land together, which is the habit worth learning.
  factory HandPose.at(ChordTransition change, double t, GuitarModel g) {
    final x0 = _handX(change, g, from: true);
    final x1 = _handX(change, g, from: false);
    final travel = _ease(_stage(t, stageLift, stageTravel));
    final handX = x0 + (x1 - x0) * travel;
    return HandPose([for (final m in change.moves) _finger(m, t, travel, handX, g)], handX);
  }

  /// Fingers 1 to 4, in order.
  final List<FingerPose> fingers;

  /// Centre of the knuckles along the neck.
  final double handX;

  // Stage ends within t.
  static const stageHold = 0.12;
  static const stageLift = 0.36;
  static const stageTravel = 0.74;

  /// Where the change stands at the end of each step of the walk-through.
  static double after(StepKind k) => switch (k) {
    StepKind.hold || StepKind.keep => 0,
    StepKind.lift => stageLift,
    StepKind.travel => stageTravel,
    StepKind.land || StepKind.strum => 1,
  };

  static const fingerSpacing = 17.0;
  static const _clear = 13.0;
  static const _hover = 15.0;

  static double _stage(double t, double a, double b) => ((t - a) / (b - a)).clamp(0, 1);
  static double _ease(double v) => v * v * (3 - 2 * v);

  /// Offset of a finger from the hand's centre: index nearest the nut.
  static double offset(int finger) => (finger - 2.5) * fingerSpacing;

  static double _handX(ChordTransition c, GuitarModel g, {required bool from}) {
    final xs = [
      for (final m in c.moves)
        if ((from ? m.from : m.to) case final s?) ...[
          g.pressX(s.fret, m.finger) - offset(m.finger),
          // The hand lines up behind a barre.
          if (s.isBarre) ...List.filled(4, g.pressX(s.fret, m.finger) - offset(m.finger)),
        ],
    ];
    // An open chord uses no fingers: wait over the first frets.
    if (xs.isEmpty) return g.pressX(2, 2);
    final mean = xs.reduce((a, b) => a + b) / xs.length;
    return math.max(mean, g.pressX(1, 2) - 4);
  }

  static FingerPose _finger(FingerMove m, double t, double travel, double handX, GuitarModel g) {
    // Resting places: over the treble strings, under its own knuckle.
    final restX = handX + offset(m.finger);
    final rest = (x: restX, z: g.stringZ(4.1, restX), far: g.stringZ(4.1, restX));
    ({double x, double z, double far}) at(FingerSpot? s) {
      if (s == null) return rest;
      final x = g.pressX(s.fret, m.finger);
      return (x: x, z: g.stringZ(s.string, x), far: g.stringZ(s.highString, x));
    }

    final a = at(m.from);
    final b = at(m.to);
    double mix(double p, double q) => p + (q - p) * travel;
    final up = _ease(_stage(t, stageHold, stageLift));
    final down = _ease(_stage(t, stageTravel, 1));
    final lift = switch (m.role) {
      FingerRole.planted => 0.0,
      // Sliding lightens the finger but it stays on the string.
      FingerRole.slide => 1.2 * math.sin(math.pi * _stage(t, stageHold, 1)),
      FingerRole.idle => _hover,
      FingerRole.lift => up * _hover,
      FingerRole.place => _hover * (1 - down),
      FingerRole.move => up * (1 - down) * _clear + 4 * math.sin(math.pi * travel),
    };
    final flatA = (m.from?.isBarre ?? false) ? 1.0 : 0.0;
    final flatB = (m.to?.isBarre ?? false) ? 1.0 : 0.0;
    return FingerPose(
      finger: m.finger,
      role: m.role,
      x: mix(a.x, b.x),
      z: mix(a.z, b.z),
      zFar: mix(a.far, b.far),
      lift: lift,
      barre: mix(flatA, flatB),
      pressing: m.role != FingerRole.idle && lift < 1.5,
      inUse: m.role != FingerRole.idle,
    );
  }
}
