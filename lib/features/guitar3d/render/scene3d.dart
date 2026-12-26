import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// A point or direction.
final class V3 {
  const V3(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  static const zero = V3(0, 0, 0);

  V3 operator +(V3 o) => V3(x + o.x, y + o.y, z + o.z);
  V3 operator -(V3 o) => V3(x - o.x, y - o.y, z - o.z);
  V3 operator *(double s) => V3(x * s, y * s, z * s);
  double dot(V3 o) => x * o.x + y * o.y + z * o.z;
  V3 cross(V3 o) => V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double get length => math.sqrt(dot(this));
  V3 get unit {
    final l = length;
    return l < 1e-9 ? const V3(0, 1, 0) : this * (1 / l);
  }

  static V3 lerp(V3 a, V3 b, double t) => a + (b - a) * t;
}

/// Triangles with a normal and a colour per corner. Build with [MeshBuilder].
final class Mesh {
  const Mesh(
    this.positions,
    this.normals,
    this.colors,
    this.indices, {
    this.shine = 0.25,
    this.warmth = 0,
    this.bias = 0,
  });

  final Float32List positions;
  final Float32List normals;
  final Int32List colors;
  final Uint16List indices;

  /// Strength of the highlight.
  final double shine;

  /// 1 for skin: light passes into it, so its shadows are red, not grey.
  final double warmth;

  /// Drawn as if this many millimetres nearer, for something lying on a
  /// surface.
  final double bias;

  int get vertexCount => positions.length ~/ 3;
}

final class MeshBuilder {
  final _p = <double>[];
  final _n = <double>[];
  final _c = <int>[];
  final _i = <int>[];

  int vertex(V3 p, V3 n, Color c) {
    _p.addAll([p.x, p.y, p.z]);
    _n.addAll([n.x, n.y, n.z]);
    _c.add(c.toARGB32());
    return _c.length - 1;
  }

  void triangle(int a, int b, int c) => _i.addAll([a, b, c]);

  /// A flat four-corner patch, corners in order around it, split so that
  /// light can vary across it.
  void quad(V3 a, V3 b, V3 c, V3 d, V3 normal, Color color, {int u = 1, int v = 1}) {
    final base = _c.length;
    for (var j = 0; j <= v; j++) {
      for (var i = 0; i <= u; i++) {
        final s = i / u;
        vertex(V3.lerp(V3.lerp(a, b, s), V3.lerp(d, c, s), j / v), normal, color);
      }
    }
    for (var j = 0; j < v; j++) {
      for (var i = 0; i < u; i++) {
        final k = base + j * (u + 1) + i;
        triangle(k, k + 1, k + u + 2);
        triangle(k, k + u + 2, k + u + 1);
      }
    }
  }

  void box(V3 min, V3 max, Color c, {int u = 1}) {
    final (a, b) = (min, max);
    quad(V3(a.x, b.y, b.z), b, V3(b.x, b.y, a.z), V3(a.x, b.y, a.z), const V3(0, 1, 0), c, u: u);
    quad(V3(a.x, a.y, b.z), V3(b.x, a.y, b.z), b, V3(a.x, b.y, b.z), const V3(0, 0, 1), c, u: u);
    quad(
      V3(b.x, a.y, a.z),
      V3(a.x, a.y, a.z),
      V3(a.x, b.y, a.z),
      V3(b.x, b.y, a.z),
      const V3(0, 0, -1),
      c,
      u: u,
    );
    quad(V3(b.x, a.y, b.z), V3(b.x, a.y, a.z), V3(b.x, b.y, a.z), b, const V3(1, 0, 0), c);
    quad(a, V3(a.x, a.y, b.z), V3(a.x, b.y, b.z), V3(a.x, b.y, a.z), const V3(-1, 0, 0), c);
  }

  /// A round tube along [path], each point with its own radius. Zero-radius
  /// ends close it.
  void tube(
    List<V3> path,
    List<double> radii,
    Color Function(double along) color, {
    int sides = 10,
  }) {
    final base = _c.length;
    var side = V3.zero;
    for (var i = 0; i < path.length; i++) {
      final forward = (path[math.min(i + 1, path.length - 1)] - path[math.max(i - 1, 0)]).unit;
      // Carry the frame along so the tube doesn't twist.
      side = i == 0
          ? forward.cross(forward.y.abs() > 0.9 ? const V3(1, 0, 0) : const V3(0, 1, 0)).unit
          : (side - forward * side.dot(forward)).unit;
      final up = side.cross(forward);
      final slope = i == 0 || i == path.length - 1
          ? 0.0
          : (radii[i - 1] - radii[i + 1]) / math.max(1e-6, (path[i + 1] - path[i - 1]).length);
      final c = color(i / (path.length - 1));
      for (var s = 0; s < sides; s++) {
        final a = 2 * math.pi * s / sides;
        final out = side * math.cos(a) + up * math.sin(a);
        final normal = radii[i] == 0
            ? (i == 0 ? forward * -1 : forward)
            : (out + forward * slope).unit;
        vertex(path[i] + out * radii[i], normal, c);
      }
    }
    for (var i = 0; i < path.length - 1; i++) {
      for (var s = 0; s < sides; s++) {
        final a = base + i * sides + s;
        final b = base + i * sides + (s + 1) % sides;
        triangle(a, b + sides, b);
        triangle(a, a + sides, b + sides);
      }
    }
  }

  /// A flat disc facing up; [inner] > 0 makes a ring.
  void disc(V3 centre, double radius, Color c, {double inner = 0, int sides = 28, Color? rim}) {
    final base = _c.length;
    for (var s = 0; s < sides; s++) {
      final a = 2 * math.pi * s / sides;
      final d = V3(math.cos(a), 0, math.sin(a));
      vertex(centre + d * inner, const V3(0, 1, 0), c);
      vertex(centre + d * radius, const V3(0, 1, 0), rim ?? c);
    }
    for (var s = 0; s < sides; s++) {
      final a = base + 2 * s;
      final b = base + 2 * ((s + 1) % sides);
      triangle(a, b + 1, a + 1);
      triangle(a, b, b + 1);
    }
  }

  Mesh build({double shine = 0.25, double warmth = 0, double bias = 0}) => Mesh(
    Float32List.fromList(_p),
    Float32List.fromList(_n),
    Int32List.fromList(_c),
    Uint16List.fromList(_i),
    shine: shine,
    warmth: warmth,
    bias: bias,
  );
}

/// Looks at [target] from [distance] away. [yaw] turns along the neck,
/// [pitch] is height: 90° is straight down.
final class OrbitCamera {
  const OrbitCamera({
    required this.target,
    required this.distance,
    this.yaw = 0,
    this.pitch = 0.95,
    this.mirrored = false,
  });

  final V3 target;
  final double distance;
  final double yaw;
  final double pitch;

  /// For left-handed players: the neck runs the other way.
  final bool mirrored;

  static const _fov = 0.62;

  Projector projector(Size size) {
    final cp = math.cos(pitch);
    final back = V3(math.sin(yaw) * cp, math.sin(pitch), math.cos(yaw) * cp);
    final right = V3(math.cos(yaw), 0, -math.sin(yaw));
    final up = back.cross(right);
    return Projector._(
      eye: target + back * distance,
      right: right,
      up: up,
      back: back,
      // Sized by width: what matters is how many frets fit across.
      focal: size.width / 2 / math.tan(_fov / 2),
      centre: size.center(Offset.zero),
      mirror: mirrored ? -1 : 1,
    );
  }

  static OrbitCamera lerp(OrbitCamera a, OrbitCamera b, double t) => OrbitCamera(
    target: V3.lerp(a.target, b.target, t),
    distance: lerpDouble(a.distance, b.distance, t)!,
    yaw: lerpDouble(a.yaw, b.yaw, t)!,
    pitch: lerpDouble(a.pitch, b.pitch, t)!,
    mirrored: b.mirrored,
  );
}

final class Projector {
  const Projector._({
    required this.eye,
    required this.right,
    required this.up,
    required this.back,
    required this.focal,
    required this.centre,
    required this.mirror,
  });

  final V3 eye;
  final V3 right;
  final V3 up;
  final V3 back;
  final double focal;
  final Offset centre;
  final double mirror;

  /// Screen position, or null behind the camera.
  Offset? project(V3 p) {
    final v = p - eye;
    final depth = -v.dot(back);
    if (depth < 1) return null;
    return Offset(
      centre.dx + mirror * v.dot(right) * focal / depth,
      centre.dy - v.dot(up) * focal / depth,
    );
  }

  /// Pixels per millimetre at [p].
  double scaleAt(V3 p) => focal / math.max(1, -(p - eye).dot(back));
}

/// Draws meshes with the ordinary Flutter canvas.
///
/// Everything is lit per corner and handed over as coloured triangles, far
/// ones first. That needs no GPU package, shaders or native flags, looks the
/// same on every phone the app runs on, and can be tested headless. A scene
/// this small (a few thousand triangles) doesn't need more.
abstract final class SceneRenderer {
  static final V3 _key = const V3(-0.45, 1, 0.35).unit;
  static final V3 _fill = const V3(0.7, 0.35, -0.6).unit;

  /// [cull] skips triangles facing away: right for closed shapes.
  /// [above] leaves out triangles lying wholly below that height.
  static void draw(
    Canvas canvas,
    Projector cam,
    List<Mesh> meshes, {
    bool cull = true,
    double above = double.negativeInfinity,
  }) {
    var vertices = 0;
    var corners = 0;
    for (final m in meshes) {
      vertices += m.vertexCount;
      corners += m.indices.length;
    }
    if (vertices == 0 || vertices > 65535) return;
    final screen = Float32List(vertices * 2);
    final depth = Float32List(vertices);
    final colors = Int32List(vertices);
    final order = <int>[];
    final far = Float32List(corners ~/ 3);
    final index = Int32List(corners);

    // Unpacked: this runs for every corner, every frame.
    final e = cam.eye;
    final r = cam.right;
    final u = cam.up;
    final b = cam.back;
    var v = 0;
    var tri = 0;
    for (final m in meshes) {
      final p = m.positions;
      final n = m.normals;
      final first = v;
      for (var i = 0; i < p.length; i += 3, v++) {
        final dx = p[i] - e.x;
        final dy = p[i + 1] - e.y;
        final dz = p[i + 2] - e.z;
        final d = -(dx * b.x + dy * b.y + dz * b.z);
        depth[v] = d;
        final k = cam.focal / math.max(1, d);
        screen[2 * v] = cam.centre.dx + cam.mirror * (dx * r.x + dy * r.y + dz * r.z) * k;
        screen[2 * v + 1] = cam.centre.dy - (dx * u.x + dy * u.y + dz * u.z) * k;
        colors[v] = _light(
          m.colors[i ~/ 3],
          n[i],
          n[i + 1],
          n[i + 2],
          dx,
          dy,
          dz,
          m.shine,
          m.warmth,
        );
      }
      for (var i = 0; i < m.indices.length; i += 3) {
        final a = first + m.indices[i];
        final c = first + m.indices[i + 1];
        final f = first + m.indices[i + 2];
        if (p[3 * m.indices[i] + 1] < above &&
            p[3 * m.indices[i + 1] + 1] < above &&
            p[3 * m.indices[i + 2] + 1] < above) {
          continue;
        }
        if (depth[a] < 5 || depth[c] < 5 || depth[f] < 5) continue;
        if (cull) {
          final area =
              (screen[2 * c] - screen[2 * a]) * (screen[2 * f + 1] - screen[2 * a + 1]) -
              (screen[2 * f] - screen[2 * a]) * (screen[2 * c + 1] - screen[2 * a + 1]);
          if (area * cam.mirror >= 0) continue;
        }
        index[3 * tri] = a;
        index[3 * tri + 1] = c;
        index[3 * tri + 2] = f;
        far[tri] = depth[a] + depth[c] + depth[f] - 3 * m.bias;
        order.add(tri++);
      }
    }
    if (order.isEmpty) return;
    order.sort((x, y) => far[y].compareTo(far[x]));
    final sorted = Uint16List(order.length * 3);
    for (var i = 0; i < order.length; i++) {
      sorted[3 * i] = index[3 * order[i]];
      sorted[3 * i + 1] = index[3 * order[i] + 1];
      sorted[3 * i + 2] = index[3 * order[i] + 2];
    }
    final packed = Vertices.raw(VertexMode.triangles, screen, colors: colors, indices: sorted);
    canvas.drawVertices(packed, BlendMode.dst, Paint());
    packed.dispose();
  }

  static int _light(
    int argb,
    double nx,
    double ny,
    double nz,
    double dx,
    double dy,
    double dz,
    double shine,
    double warmth,
  ) {
    final key = math.max(0, nx * _key.x + ny * _key.y + nz * _key.z);
    final fill = math.max(0, nx * _fill.x + ny * _fill.y + nz * _fill.z);
    final lit = 0.4 + 0.12 * ny + 0.55 * key + 0.16 * fill;
    var spec = 0.0;
    if (shine > 0) {
      final l = math.sqrt(dx * dx + dy * dy + dz * dz);
      final hx = _key.x - dx / l;
      final hy = _key.y - dy / l;
      final hz = _key.z - dz / l;
      final h = math.sqrt(hx * hx + hy * hy + hz * hz);
      final s = math.max(0, (nx * hx + ny * hy + nz * hz) / h);
      final s4 = s * s * s * s;
      spec = shine * s4 * s4 * s4 * s4 * s4 * 255;
    }
    final shade = warmth * math.max(0, 1 - lit);
    int ch(int shift, double tint) =>
        (((argb >> shift) & 0xFF) * (lit + tint * shade) + spec).round().clamp(0, 255) << shift;
    return (argb & 0xFF000000) | ch(16, 0.3) | ch(8, 0.02) | ch(0, -0.02);
  }
}
