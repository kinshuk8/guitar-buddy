import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:fretlight/features/guitar3d/render/hand_meshes.dart';
import 'package:fretlight/features/guitar3d/render/scene3d.dart';

/// A bone's place and axes: along it, out of its back, and its hinge.
final class _Frame {
  const _Frame(this.o, this.x, this.y, this.z);

  factory _Frame.bone(V3 from, V3 to, V3 hinge) {
    final x = (to - from).unit;
    final y = hinge.cross(x).unit;
    return _Frame(from, x, y, x.cross(y));
  }

  final V3 o;
  final V3 x;
  final V3 y;
  final V3 z;

  V3 local(V3 p) => V3(p.dot(x), p.dot(y), p.dot(z));
  V3 world(V3 p) => o + x * p.x + y * p.y + z * p.z;
}

/// One continuous skin over the whole hand.
///
/// It is sculpted once, with the fingers spread, as a smooth union of rounded
/// bones and pads, so fingers grow out of the palm with webbing between them
/// instead of being stuck on. After that each frame only moves its points
/// with the bones, which is cheap.
final class HandSkin {
  HandSkin._(this._rest, this._normals, this._colors, this._triangles, this._bones, this._weights);

  factory HandSkin.sculpt() => _Sculptor().build();

  static HandSkin? _shared;
  static HandSkin get shared => _shared ??= HandSkin.sculpt();
  static bool get isReady => _shared != null;

  /// Sculpts it on another isolate: it takes long enough to be felt.
  static Future<void> prepare() async {
    if (_shared != null) return;
    final skin = await Isolate.run(HandSkin.sculpt);
    _shared ??= skin;
  }

  static const _influences = 4;

  /// Per vertex and influence: the point and normal in that bone's axes.
  final Float32List _rest;
  final Float32List _normals;
  final Int32List _colors;
  final Uint16List _triangles;
  final Uint8List _bones;
  final Float32List _weights;

  int get vertexCount => _colors.length;
  int get triangleCount => _triangles.length ~/ 3;

  /// Bone 0 is the palm; finger f (0 to 3) has 1 + 3f, 2 + 3f and 3 + 3f.
  static List<_Frame> _frames(V3 origin, List<FingerBones> fingers) => [
    _Frame(origin, const V3(1, 0, 0), const V3(0, 1, 0), const V3(0, 0, 1)),
    for (final b in fingers) ...[
      _Frame.bone(b.knuckle, b.middle, b.hinge),
      _Frame.bone(b.middle, b.last, b.hinge),
      _Frame.bone(b.last, b.tip, b.hinge),
    ],
  ];

  ({Mesh skin, Mesh nails}) pose(V3 origin, List<FingerBones> fingers) {
    final frames = _frames(origin, fingers);
    // Unpacked, as this runs for every point, every frame.
    final m = Float64List(frames.length * 12);
    for (final (i, f) in frames.indexed) {
      m.setAll(i * 12, [
        f.o.x, f.o.y, f.o.z, //
        f.x.x, f.x.y, f.x.z, f.y.x, f.y.y, f.y.z, f.z.x, f.z.y, f.z.z,
      ]);
    }
    final n = _colors.length;
    final positions = Float32List(n * 3);
    final normals = Float32List(n * 3);
    for (var v = 0; v < n; v++) {
      var (px, py, pz) = (0.0, 0.0, 0.0);
      var (nx, ny, nz) = (0.0, 0.0, 0.0);
      for (var k = v * _influences; k < (v + 1) * _influences; k++) {
        final w = _weights[k];
        if (w == 0) break;
        final b = _bones[k] * 12;
        final (x, y, z) = (_rest[3 * k], _rest[3 * k + 1], _rest[3 * k + 2]);
        px += w * (m[b] + x * m[b + 3] + y * m[b + 6] + z * m[b + 9]);
        py += w * (m[b + 1] + x * m[b + 4] + y * m[b + 7] + z * m[b + 10]);
        pz += w * (m[b + 2] + x * m[b + 5] + y * m[b + 8] + z * m[b + 11]);
        final (a, c, d) = (_normals[3 * k], _normals[3 * k + 1], _normals[3 * k + 2]);
        nx += w * (a * m[b + 3] + c * m[b + 6] + d * m[b + 9]);
        ny += w * (a * m[b + 4] + c * m[b + 7] + d * m[b + 10]);
        nz += w * (a * m[b + 5] + c * m[b + 8] + d * m[b + 11]);
      }
      final l = math.max(1e-6, math.sqrt(nx * nx + ny * ny + nz * nz));
      positions
        ..[3 * v] = px
        ..[3 * v + 1] = py
        ..[3 * v + 2] = pz;
      normals
        ..[3 * v] = nx / l
        ..[3 * v + 1] = ny / l
        ..[3 * v + 2] = nz / l;
    }
    return (
      skin: Mesh(positions, normals, _colors, _triangles, shine: 0.1, warmth: 1),
      nails: _nails(frames),
    );
  }

  static Mesh _nails(List<_Frame> frames) {
    const across = 8;
    const along = 12;
    const pink = Color(0xFFF0BFAA);
    const white = Color(0xFFFBF1EA);
    final b = MeshBuilder();
    for (var f = 0; f < 4; f++) {
      final frame = frames[3 + 3 * f];
      final length = HandMeshes.lengths[f].$3;
      final r = _Sculptor.tipRadius(f);
      final grid = <List<int>>[];
      for (var j = 0; j <= along; j++) {
        final v = j / along;
        // Rounded at the root and the tip.
        final wide = 0.74 * math.sqrt(1 - math.pow((2 * v - 1).abs(), v < 0.5 ? 2.6 : 3.4));
        grid.add([
          for (var i = 0; i <= across; i++)
            () {
              final a = wide * (2 * i / across - 1);
              final out = V3(0, math.cos(a), math.sin(a));
              final reach = r + 0.3 + 0.35 * (1 - v);
              return b.vertex(
                frame.world(V3(length * (0.4 + 0.66 * v), 0, 0) + out * reach),
                (frame.y * out.y + frame.z * out.z).unit,
                Color.lerp(pink, white, ((v - 0.86) / 0.06).clamp(0, 1))!,
              );
            }(),
        ]);
      }
      for (var j = 0; j < along; j++) {
        for (var i = 0; i < across; i++) {
          final (p, q) = (grid[j][i], grid[j][i + 1]);
          final (s, t) = (grid[j + 1][i + 1], grid[j + 1][i]);
          b
            ..triangle(p, q, s)
            ..triangle(p, s, t);
        }
      }
    }
    // Kept in front of the skin it lies on.
    return b.build(shine: 0.35, warmth: 1, bias: 3);
  }
}

/// Shapes the resting hand and wraps it in triangles.
final class _Sculptor {
  static const _cell = 2.9;

  static double _size(int finger) => const [0.95, 0.98, 0.94, 0.82][finger];
  static double tipRadius(int finger) => 5.6 * _size(finger);

  /// Fingers half bent and spread, so neighbours don't fuse.
  static final List<FingerBones> _rest = [
    for (var f = 0; f < 4; f++)
      HandMeshes.reach(f + 1, HandMeshes.knuckles[f], V3(HandMeshes.knuckles[f].x * 1.75, 10, 40)),
  ];

  // The back of the hand falls away behind the neck's edge to the wrist.
  static const _wrist = [V3(-17, -66, -40), V3(-6, -68, -42), V3(6, -68, -41), V3(16, -66, -37)];

  final _palm = <_Cone>[
    for (var f = 0; f < 4; f++) _Cone(HandMeshes.knuckles[f], _wrist[f], f == 3 ? 8.6 : 9.4, 12),
    // Heel of the thumb, then the thumb itself, behind the neck.
    const _Cone(V3(-20, -58, -30), V3(-30, -40, -4), 13, 11),
    const _Cone(V3(-30, -40, -4), V3(-24, -35, 24), 9.5, 8),
    // Forearm, down and back towards the player.
    const _Cone(V3(0, -68, -38), V3(-8, -150, 0), 20, 25),
  ];

  late final List<List<_Cone>> _fingers = [
    for (final (f, b) in _rest.indexed)
      () {
        final s = _size(f);
        final frames = [
          _Frame.bone(b.knuckle, b.middle, b.hinge),
          _Frame.bone(b.middle, b.last, b.hinge),
          _Frame.bone(b.last, b.tip, b.hinge),
        ];
        final (l1, l2, l3) = HandMeshes.lengths[f];
        V3 at(int bone, double x, double y) => frames[bone].world(V3(x, y, 0));
        return [
          _Cone(b.knuckle, b.middle, 8.8 * s, 7.3 * s),
          _Cone(b.middle, b.last, 7.3 * s, 6.2 * s),
          _Cone(b.last, b.tip, 6.2 * s, tipRadius(f)),
          // The soft pads underneath.
          _Cone(at(0, l1 * 0.3, -2.4), at(0, l1 * 0.62, -2), 7.4 * s, 6.8 * s),
          _Cone(at(1, l2 * 0.35, -1.7), at(1, l2 * 0.65, -1.5), 6.5 * s, 6 * s),
          _Cone(at(2, l3 * 0.45, -1.4), at(2, l3 * 0.85, -0.9), 5.9 * s, 5.4 * s),
        ];
      }(),
  ];

  double _finger(int f, V3 p) {
    var d = double.infinity;
    for (final c in _fingers[f]) {
      d = _blend(d, c.distance(p), 2.5);
    }
    return d;
  }

  double _distance(V3 p) {
    var palm = double.infinity;
    for (final c in _palm) {
      palm = _blend(palm, c.distance(p), 9);
    }
    var d = palm;
    for (var f = 0; f < 4; f++) {
      d = _blend(d, _blend(palm, _finger(f, p), 7), 1.2);
    }
    return d;
  }

  static double _blend(double a, double b, double k) {
    if (a.isInfinite) return b;
    final h = math.max(0, k - (a - b).abs()) / k;
    return math.min(a, b) - h * h * k / 4;
  }

  V3 _normal(V3 p) {
    const e = 0.4;
    return V3(
      _distance(p + const V3(e, 0, 0)) - _distance(p - const V3(e, 0, 0)),
      _distance(p + const V3(0, e, 0)) - _distance(p - const V3(0, e, 0)),
      _distance(p + const V3(0, 0, e)) - _distance(p - const V3(0, 0, e)),
    ).unit;
  }

  HandSkin build() {
    // Surface nets: one point per cell the surface crosses, joined up.
    const lo = V3(-66, -100, -66);
    const hi = V3(62, 56, 58);
    final nx = ((hi.x - lo.x) / _cell).ceil() + 1;
    final ny = ((hi.y - lo.y) / _cell).ceil() + 1;
    final nz = ((hi.z - lo.z) / _cell).ceil() + 1;
    int id(int i, int j, int k) => i + nx * (j + ny * k);
    V3 at(int i, int j, int k) => lo + V3(i * _cell, j * _cell, k * _cell);
    final field = Float32List(nx * ny * nz)..fillRange(0, nx * ny * nz, double.nan);
    // Look closely only near the surface: far from it the distance itself
    // says how far the next cells are clear.
    const block = 4;
    for (var k = 0; k < nz; k += block) {
      for (var j = 0; j < ny; j += block) {
        for (var i = 0; i < nx; i += block) {
          final d = _distance(at(i, j, k) + const V3(1, 1, 1) * (_cell * (block - 1) / 2));
          final clear = d.abs() > _cell * block * 1.1 + 3;
          for (var c = k; c < math.min(nz, k + block); c++) {
            for (var b = j; b < math.min(ny, j + block); b++) {
              for (var a = i; a < math.min(nx, i + block); a++) {
                field[id(a, b, c)] = clear ? d : _distance(at(a, b, c));
              }
            }
          }
        }
      }
    }
    final points = <V3>[];
    final cells = Int32List(nx * ny * nz)..fillRange(0, nx * ny * nz, -1);
    for (var k = 0; k + 1 < nz; k++) {
      for (var j = 0; j + 1 < ny; j++) {
        for (var i = 0; i + 1 < nx; i++) {
          var inside = 0;
          for (var c = 0; c < 8; c++) {
            if (field[id(i + (c & 1), j + (c >> 1 & 1), k + (c >> 2))] < 0) inside++;
          }
          if (inside == 0 || inside == 8) continue;
          var p = at(i, j, k) + const V3(_cell / 2, _cell / 2, _cell / 2);
          for (var n = 0; n < 3; n++) {
            p = p - _normal(p) * _distance(p);
          }
          cells[id(i, j, k)] = points.length;
          points.add(p);
        }
      }
    }
    final triangles = <int>[];
    void quad(int a, int b, int c, int d, {required bool flip}) {
      if (a < 0 || b < 0 || c < 0 || d < 0) return;
      triangles.addAll(flip ? [a, c, b, a, d, c] : [a, b, c, a, c, d]);
    }

    for (var k = 1; k + 1 < nz; k++) {
      for (var j = 1; j + 1 < ny; j++) {
        for (var i = 1; i + 1 < nx; i++) {
          final here = field[id(i, j, k)] < 0;
          int cell(int a, int b, int c) => cells[id(i - a, j - b, k - c)];
          if (here != field[id(i + 1, j, k)] < 0) {
            quad(cell(0, 1, 1), cell(0, 0, 1), cell(0, 0, 0), cell(0, 1, 0), flip: !here);
          }
          if (here != field[id(i, j + 1, k)] < 0) {
            quad(cell(1, 0, 1), cell(1, 0, 0), cell(0, 0, 0), cell(0, 0, 1), flip: !here);
          }
          if (here != field[id(i, j, k + 1)] < 0) {
            quad(cell(1, 1, 0), cell(0, 1, 0), cell(0, 0, 0), cell(1, 0, 0), flip: !here);
          }
        }
      }
    }
    return _bind(points, triangles);
  }

  HandSkin _bind(List<V3> points, List<int> triangles) {
    const n = HandSkin._influences;
    final frames = HandSkin._frames(V3.zero, _rest);
    final rest = Float32List(points.length * n * 3);
    final normals = Float32List(points.length * n * 3);
    final colors = Int32List(points.length);
    final bones = Uint8List(points.length * n);
    final weights = Float32List(points.length * n);
    for (final (v, p) in points.indexed) {
      final normal = _normal(p);
      final near = [for (var f = 0; f < 4; f++) (f, _along(f, p))]
        ..sort((a, b) => a.$2.away.compareTo(b.$2.away));
      // Between two fingers the webbing follows both.
      final share = 0.5 + 0.5 * _smooth((near[1].$2.away - near[0].$2.away) / 5);
      final w = <int, double>{0: 0};
      for (final (i, (f, spot)) in near.take(2).indexed) {
        final own = i == 0 ? share : 1 - share;
        final (l1, l2, _) = HandMeshes.lengths[f];
        final free = _smooth((spot.along + 5) / 20);
        final second = _smooth((spot.along - l1 + 6) / 12);
        final third = _smooth((spot.along - l1 - l2 + 5) / 10);
        void add(int bone, double x) => w[bone] = (w[bone] ?? 0) + own * x;
        add(0, 1 - free);
        add(1 + 3 * f, free * (1 - second));
        add(2 + 3 * f, free * second * (1 - third));
        add(3 + 3 * f, free * second * third);
      }
      final top = (w.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(n).toList();
      final sum = top.fold(0.0, (s, e) => s + e.value);
      for (final (i, e) in top.indexed) {
        final k = v * n + i;
        final frame = frames[e.key];
        final q = frame.local(p - frame.o);
        final m = frame.local(normal);
        bones[k] = e.key;
        weights[k] = e.value < 1e-4 ? 0 : e.value / sum;
        rest.setAll(3 * k, [q.x, q.y, q.z]);
        normals.setAll(3 * k, [m.x, m.y, m.z]);
      }
      colors[v] = _colour(p, normal, near[0].$1, near[0].$2.along).toARGB32();
    }
    return HandSkin._(rest, normals, colors, Uint16List.fromList(triangles), bones, weights);
  }

  /// Skin is redder at the fingertips and joints, and darker where it folds.
  Color _colour(V3 p, V3 normal, int f, double along) {
    final (l1, l2, l3) = HandMeshes.lengths[f];
    double bump(double at, double width) => math.exp(-math.pow((along - at) / width, 2).toDouble());
    final back = normal.dot(const V3(0, 1, 0)) > 0 ? 1.0 : 0.4;
    final red =
        (0.55 * _smooth((along - l1 - l2 - l3 * 0.25) / 14) +
                back * (0.34 * bump(l1, 6) + 0.24 * bump(l1 + l2, 4.5) + 0.3 * bump(0, 8)))
            .clamp(0.0, 0.7);
    // How open the space in front of this point is.
    final open =
        ((_distance(p + normal * 7) / 7).clamp(0.0, 1.0) * 0.7 +
        (_distance(p + normal * 15) / 15).clamp(0.0, 1.0) * 0.3);
    final skin = Color.lerp(HandMeshes.skinTone, const Color(0xFFDB9078), red)!;
    return Color.lerp(const Color(0xFF7A4234), skin, 0.3 + 0.7 * open)!;
  }

  /// How far along finger [f] (from its knuckle; negative before it) the
  /// nearest point is, and how far away.
  ({double along, double away}) _along(int f, V3 p) {
    final b = _rest[f];
    final joints = [b.knuckle, b.middle, b.last, b.tip];
    var best = (along: 0.0, away: double.infinity);
    var start = 0.0;
    for (var i = 0; i < 3; i++) {
      final d = joints[i + 1] - joints[i];
      final l = d.length;
      final t = (p - joints[i]).dot(d) / l;
      final c = t.clamp(0.0, l);
      final away = (p - (joints[i] + d * (c / l))).length;
      if (away < best.away) best = (along: start + (i == 0 ? math.min(t, l) : c), away: away);
      start += l;
    }
    return best;
  }

  static double _smooth(double t) {
    final c = t.clamp(0.0, 1.0);
    return c * c * (3 - 2 * c);
  }
}

/// A bone with a radius at each end.
final class _Cone {
  const _Cone(this.a, this.b, this.ra, this.rb);

  final V3 a;
  final V3 b;
  final double ra;
  final double rb;

  double distance(V3 p) {
    final (bx, by, bz) = (b.x - a.x, b.y - a.y, b.z - a.z);
    final (px, py, pz) = (p.x - a.x, p.y - a.y, p.z - a.z);
    final t = ((px * bx + py * by + pz * bz) / (bx * bx + by * by + bz * bz)).clamp(0.0, 1.0);
    final (dx, dy, dz) = (px - bx * t, py - by * t, pz - bz * t);
    return math.sqrt(dx * dx + dy * dy + dz * dz) - (ra + (rb - ra) * t);
  }
}
