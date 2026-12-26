import 'dart:math' as math;

import 'package:meta/meta.dart';

/// Measurements of one kind of guitar, in millimetres.
///
/// The 3D view is built from these, so a new guitar is a new entry in
/// [GuitarModel.all] (and a body outline), not new drawing code. Frets and
/// strings are placed by calculation: the fretting hand lands on the same
/// (string, fret) as every chord diagram, whatever the guitar.
@immutable
final class GuitarModel {
  const GuitarModel({
    required this.id,
    required this.name,
    required this.scale,
    required this.nutWidth,
    required this.bodyWidth,
    required this.frets,
    required this.bodyFret,
    required this.stringRadii,
    required this.woundStrings,
    required this.outline,
    required this.soundholeRadius,
    this.ready = true,
  });

  final String id;
  final String name;

  /// Nut to bridge.
  final double scale;

  /// Neck width at the nut and at the 12th fret.
  final double nutWidth;
  final double bodyWidth;
  final int frets;

  /// The fret where neck meets body.
  final int bodyFret;

  /// Lowest string first.
  final List<double> stringRadii;
  final int woundStrings;

  /// Half-widths of the body from neck end to tail, as (along, half-width).
  final List<(double, double)> outline;

  /// 0 for a guitar without one.
  final double soundholeRadius;

  /// Modelled and checked. Others are listed as on their way.
  final bool ready;

  /// Distance of fret [n]'s wire from the nut.
  double fretX(num n) => scale * (1 - math.pow(2, -n / 12));

  /// Where [finger] presses for fret [n]: just behind the wire. Fingers that
  /// share a fret sit side by side, as real ones have to; each finger always
  /// takes the same place, so one that stays put is drawn staying put.
  double pressX(int n, int finger) {
    final space = fretX(n) - fretX(n - 1);
    return fretX(n) - space * (0.36 - 0.12 * (finger - 2.5));
  }

  double halfWidth(double x) =>
      nutWidth / 2 + (bodyWidth - nutWidth) / 2 * (x / fretX(12)).clamp(-0.1, 1.6);

  /// Across the neck: low E (0) towards the player is positive, high E
  /// away is negative. The outer strings sit 3.5 mm in from the edge.
  double stringZ(num string, double x) => (halfWidth(x) - 3.5) * (1 - 2 * string / 5);

  static const steelAcoustic = GuitarModel(
    id: 'steel_acoustic',
    name: 'Acoustic',
    scale: 645,
    nutWidth: 44,
    bodyWidth: 55,
    frets: 20,
    bodyFret: 14,
    stringRadii: [0.68, 0.55, 0.43, 0.34, 0.24, 0.19],
    woundStrings: 4,
    outline: [
      (0, 0),
      (4, 62),
      (22, 104),
      (60, 136),
      (100, 145),
      (150, 132),
      (195, 120),
      (240, 132),
      (300, 172),
      (360, 197),
      (410, 196),
      (455, 164),
      (482, 108),
      (494, 48),
      (497, 0),
    ],
    soundholeRadius: 50,
  );

  /// Kept in the picker so it's clear what is coming, but not selectable
  /// until modelled to the standard of the first.
  static const classical = GuitarModel(
    id: 'classical',
    name: 'Classical',
    scale: 650,
    nutWidth: 52,
    bodyWidth: 62,
    frets: 19,
    bodyFret: 12,
    stringRadii: [0.55, 0.45, 0.38, 0.51, 0.41, 0.36],
    woundStrings: 3,
    outline: [],
    soundholeRadius: 43,
    ready: false,
  );
  static const electric = GuitarModel(
    id: 'electric',
    name: 'Electric',
    scale: 648,
    nutWidth: 42,
    bodyWidth: 52,
    frets: 22,
    bodyFret: 17,
    stringRadii: [0.58, 0.46, 0.33, 0.22, 0.17, 0.13],
    woundStrings: 3,
    outline: [],
    soundholeRadius: 0,
    ready: false,
  );

  static const List<GuitarModel> all = [steelAcoustic, classical, electric];

  static GuitarModel byId(String? id) =>
      all.firstWhere((g) => g.id == id && g.ready, orElse: () => steelAcoustic);
}
