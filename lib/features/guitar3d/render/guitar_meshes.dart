import 'dart:math' as math;
import 'dart:ui';

import 'package:fretlight/features/guitar3d/domain/guitar_model.dart';
import 'package:fretlight/features/guitar3d/render/scene3d.dart';

/// The parts of a guitar that don't move, built once per model.
///
/// Heights: the fingerboard's surface is 0, strings run at [stringY].
final class GuitarMeshes {
  GuitarMeshes(this.model)
    : body = _body(model),
      top = _top(model),
      neck = _neck(model),
      frets = _frets(model);

  final GuitarModel model;
  final Mesh body;

  /// Soundhole and bridge: drawn after the body they lie on.
  final Mesh top;
  final Mesh neck;
  final Mesh frets;

  static const stringY = 2.2;
  static const _fretY = 1.1;

  /// Height of the soundboard.
  static const _topY = -6.0;

  // Cool lacquer rather than wood tones: the app has no browns.
  static const _lacquer = Color(0xFF2B4A66);
  static const _lacquerEdge = Color(0xFF1C3146);
  static const _binding = Color(0xFFD9DEE6);
  static const _ebony = Color(0xFF23262F);
  static const _ebonyEdge = Color(0xFF171920);
  static const _nickel = Color(0xFFB9BDC4);
  static const _bone = Color(0xFFE9E7E2);
  static const _pearl = Color(0xFF7F8CA3);

  static Mesh _neck(GuitarModel g) {
    final b = MeshBuilder();
    // One patch per fret space, so the widening neck has straight edges.
    for (var n = 0; n < g.frets; n++) {
      final (x0, x1) = (g.fretX(n), g.fretX(n + 1));
      final (w0, w1) = (g.halfWidth(x0), g.halfWidth(x1));
      b
        ..quad(
          V3(x0, 0, w0),
          V3(x1, 0, w1),
          V3(x1, 0, -w1),
          V3(x0, 0, -w0),
          const V3(0, 1, 0),
          _ebony,
          u: 2,
          v: 5,
        )
        ..quad(
          V3(x0, -6, w0),
          V3(x1, -6, w1),
          V3(x1, 0, w1),
          V3(x0, 0, w0),
          const V3(0, 0.2, 1),
          _ebonyEdge,
        )
        ..quad(
          V3(x0, -1.4, w0 + 0.2),
          V3(x1, -1.4, w1 + 0.2),
          V3(x1, 0, w1),
          V3(x0, 0, w0),
          const V3(0, 0.6, 0.8),
          _binding,
        );
      // The back of the neck, seen from low angles.
      if (n < g.bodyFret) {
        b.quad(
          V3(x0, -20, w0 * 0.55),
          V3(x1, -20, w1 * 0.55),
          V3(x1, -6, w1),
          V3(x0, -6, w0),
          const V3(0, -0.4, 0.9),
          _lacquer,
        );
      }
    }
    // Nut, headstock and tuners.
    final w = g.nutWidth / 2;
    b
      ..box(V3(-5, -5, -w), V3(0, 2, w), _bone)
      ..quad(
        V3(-150, -22, w + 9),
        V3(-5, -3, w),
        V3(-5, -3, -w),
        V3(-150, -22, -w - 9),
        const V3(-0.13, 0.99, 0),
        _lacquer,
        u: 6,
        v: 3,
      )
      ..quad(
        V3(-150, -36, w + 9),
        V3(-5, -17, w),
        V3(-5, -3, w),
        V3(-150, -22, w + 9),
        const V3(0, 0, 1),
        _lacquerEdge,
      );
    for (final (x, z, s) in posts(g)) {
      final y = _headY(x);
      b
        ..tube([V3(x, y, z), V3(x, y + 9, z), V3(x, y + 9, z)], const [3, 2.6, 0], (_) => _nickel)
        ..tube(
          [
            V3(x, y - 7, s * (w + 6)),
            V3(x, y - 7, s * (w + 17)),
            V3(x, y - 7, s * (w + 19)),
            V3(x, y - 7, s * (w + 27)),
            V3(x, y - 7, s * (w + 28)),
          ],
          const [1.8, 1.8, 6.5, 6.5, 0],
          (_) => _nickel,
        );
    }
    return b.build(shine: 0.35);
  }

  static double _headY(double x) => -3 + (x + 5) * 19 / 145;

  /// Tuning posts (x, z, side), low E first: three each side.
  static List<(double, double, double)> posts(GuitarModel g) => [
    for (var s = 0; s < 6; s++)
      if (s < 3)
        (-48.0 - 36 * s, 13.0 + 2 * s, 1)
      else
        (-48.0 - 36 * (5 - s), -13.0 - 2 * (5 - s), -1),
  ];

  static Mesh _frets(GuitarModel g) {
    final b = MeshBuilder();
    // Inlays belong to this layer so the board can't be sorted over them.
    for (var n = 0; n < g.frets; n++) {
      final mid = (g.fretX(n) + g.fretX(n + 1)) / 2;
      final fret = n + 1;
      if (fret % 12 == 0) {
        for (final z in [g.stringZ(1.5, mid), g.stringZ(3.5, mid)]) {
          b.disc(V3(mid, 0.05, z), 2.9, _pearl, sides: 18);
        }
      } else if (const {3, 5, 7, 9, 15, 17, 19}.contains(fret)) {
        b.disc(V3(mid, 0.05, 0), 2.9, _pearl, sides: 18);
      }
    }
    for (var n = 1; n <= g.frets; n++) {
      final x = g.fretX(n);
      final w = g.halfWidth(x);
      // A low half-round bar; lengthways pieces keep the depth order right.
      b.tube(
        [for (var i = 0; i <= 8; i++) V3(x, 0, w - 2 * w * i / 8)],
        List.filled(9, _fretY),
        (_) => _nickel,
        sides: 8,
      );
    }
    return b.build(shine: 0.7);
  }

  static Mesh _body(GuitarModel g) {
    final b = MeshBuilder();
    if (g.outline.isEmpty) return b.build();
    final x0 = g.fretX(g.bodyFret);
    const depth = 96.0;
    // The outline as a smooth curve, in lengthways strips.
    final edge = <(double, double)>[];
    for (var i = 0; i < g.outline.length - 1; i++) {
      final p0 = g.outline[math.max(0, i - 1)];
      final p1 = g.outline[i];
      final p2 = g.outline[i + 1];
      final p3 = g.outline[math.min(g.outline.length - 1, i + 2)];
      for (var k = 0; k < 4; k++) {
        final t = k / 4;
        double c(double a, double b, double c, double d) =>
            0.5 *
            (2 * b +
                (c - a) * t +
                (2 * a - 5 * b + 4 * c - d) * t * t +
                (3 * b - a - 3 * c + d) * t * t * t);
        edge.add((c(p0.$1, p1.$1, p2.$1, p3.$1), math.max(0, c(p0.$2, p1.$2, p2.$2, p3.$2))));
      }
    }
    edge.add(g.outline.last);
    for (var i = 0; i < edge.length - 1; i++) {
      final (a, wa) = edge[i];
      final (c, wc) = edge[i + 1];
      final (xa, xc) = (x0 + a, x0 + c);
      final n = V3(wa - wc, 0, c - a).unit;
      b
        ..quad(
          V3(xa, _topY, wa),
          V3(xc, _topY, wc),
          V3(xc, _topY, -wc),
          V3(xa, _topY, -wa),
          const V3(0, 1, 0),
          _lacquer,
          v: 10,
        )
        ..quad(
          V3(xa, _topY - depth, wa),
          V3(xc, _topY - depth, wc),
          V3(xc, _topY, wc),
          V3(xa, _topY, wa),
          n,
          _lacquerEdge,
          v: 2,
        )
        ..quad(
          V3(xa, _topY - 3, wa + 0.6),
          V3(xc, _topY - 3, wc + 0.6),
          V3(xc, _topY + 0.2, wc),
          V3(xa, _topY + 0.2, wa),
          V3(n.x, 0.6, n.z).unit,
          _binding,
        );
    }
    return b.build(shine: 0.3);
  }

  static Mesh _top(GuitarModel g) {
    final b = MeshBuilder();
    if (g.outline.isEmpty) return b.build();
    if (g.soundholeRadius > 0) {
      final hole = V3(g.fretX(g.frets) + g.soundholeRadius + 4, _topY + 0.3, 0);
      final r = g.soundholeRadius;
      b
        ..disc(hole, r, const Color(0xFF0A0C12), sides: 48)
        ..disc(hole + const V3(0, 0.2, 0), r + 7, _pearl, inner: r + 4, sides: 48)
        ..disc(hole + const V3(0, 0.2, 0), r + 1.6, _binding, inner: r, sides: 48);
    }
    b
      ..box(V3(g.scale - 9, _topY, -76), V3(g.scale + 20, _topY + 6, 76), _ebony, u: 2)
      ..box(V3(g.scale - 2, _topY + 6, -38), V3(g.scale + 1, _topY + 8.6, 38), _bone);
    return b.build(shine: 0.3);
  }

  /// The strings for a shape: open and fretted ones bright, muted ones dim,
  /// a struck one shaking by [shake] (0 to 1, per string).
  Mesh strings({
    required List<int?> frets,
    required List<double> shake,
    required Color ringing,
    double time = 0,
  }) {
    final g = model;
    final b = MeshBuilder();
    final post = posts(g);
    for (var s = 0; s < 6; s++) {
      final fret = s < frets.length ? frets[s] : 0;
      final r = math.max(g.stringRadii[s], 0.34);
      final wound = s < g.woundStrings;
      final base = wound ? const Color(0xFFA9B0BA) : const Color(0xFFE9ECF0);
      final color = fret == null
          ? const Color(0xFF59606C)
          : Color.lerp(base, ringing, 0.75 * shake[s])!;
      final from = fret == null || fret == 0 ? 0.0 : g.fretX(fret);
      final path = <V3>[V3(post[s].$1, _headY(post[s].$1) + 6, post[s].$2)];
      const pieces = 36;
      for (var i = 0; i <= pieces; i++) {
        // Finer near the nut, where the camera is.
        final x = g.scale * math.pow(i / pieces, 1.5);
        final along = from >= x ? 0.0 : (x - from) / (g.scale - from);
        final swing = shake[s] * 1.3 * math.sin(math.pi * along) * math.sin(time * 70 + s);
        path.add(V3(x, stringY, g.stringZ(s, x) + swing));
      }
      b.tube(path, List.filled(path.length, r), (_) => color, sides: 5);
    }
    return b.build(shine: 0.5);
  }
}
