import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:fretlight/core/music/music.dart';
import 'package:fretlight/features/guitar3d/domain/chord_transition.dart';
import 'package:fretlight/features/guitar3d/domain/guitar_model.dart';
import 'package:fretlight/features/guitar3d/domain/hand_pose.dart';
import 'package:fretlight/features/guitar3d/presentation/frame_watch.dart';
import 'package:fretlight/features/guitar3d/render/guitar_painter.dart';
import 'package:fretlight/features/guitar3d/render/hand_meshes.dart';
import 'package:fretlight/features/guitar3d/render/scene3d.dart';

const am = Voicing(frets: [null, 0, 2, 2, 1, 0], fingers: [0, 0, 2, 3, 1, 0]);
const c = Voicing(frets: [null, 3, 2, 0, 1, 0], fingers: [0, 3, 2, 0, 1, 0]);

void main() {
  final change = ChordTransition(from: am, to: c, fromName: 'Am', toName: 'C');
  const g = GuitarModel.steelAcoustic;

  test('fret spacing is a real guitar’s', () {
    expect(g.fretX(12), closeTo(g.scale / 2, 1e-9));
    expect(g.fretX(1), closeTo(36.2, 0.1));
    for (var f = 1; f <= 4; f++) {
      for (var n = 1; n <= 12; n++) {
        expect(g.pressX(n, f), inExclusiveRange(g.fretX(n - 1), g.fretX(n)));
      }
    }
  });

  test('planted fingers never leave the string or shift, at any moment', () {
    final start = HandPose.at(change, 0, g);
    for (var t = 0.0; t <= 1; t += 0.02) {
      final pose = HandPose.at(change, t, g);
      for (final i in [0, 1]) {
        expect(pose.fingers[i].lift, 0);
        expect(pose.fingers[i].x, start.fingers[i].x);
        expect(pose.fingers[i].z, start.fingers[i].z);
      }
    }
  });

  test('the moving finger clears the strings, then lands on the new string and fret', () {
    final ring = [for (var t = 0.0; t <= 1.0001; t += 0.05) HandPose.at(change, t, g).fingers[2]];
    expect(ring.first.pressing, isTrue);
    expect(ring.map((f) => f.lift).reduce((a, b) => a > b ? a : b), greaterThan(10));
    expect(ring.last.lift, closeTo(0, 1e-6));
    expect(ring.last.x, closeTo(g.pressX(3, 3), 1e-6));
    expect(ring.last.z, closeTo(g.stringZ(1, ring.last.x), 1e-6));
    // It doesn't travel until it's off the string.
    expect(HandPose.at(change, HandPose.stageLift, g).fingers[2].x, ring.first.x);
  });

  test('every finger reaches its tip: the drawn hand is not torn', () {
    for (var t = 0.0; t <= 1; t += 0.1) {
      final pose = HandPose.at(change, t, g);
      for (final f in pose.fingers) {
        final b = HandMeshes.bones(f, pose, g);
        final (upper, mid, end) = HandMeshes.lengths[f.finger - 1];
        expect((b.tip - b.last).length, closeTo(end, 0.01));
        expect((b.last - b.middle).length, lessThan(mid * 1.25));
        expect((b.middle - b.knuckle).length, closeTo(upper, 0.5));
      }
    }
  });

  test('the skin follows the bones: every fingertip is where the lesson puts it', () {
    for (final t in [0.0, 0.5, 1.0]) {
      final pose = HandPose.at(change, t, g);
      final bones = [for (final f in pose.fingers) HandMeshes.bones(f, pose, g)];
      final p = HandMeshes.build(pose, g, bones).skin.positions;
      expect(p.every((v) => v.isFinite), isTrue);
      for (final b in bones) {
        // Skin all round the fingertip, and none poking through the board.
        final near = <V3>[
          for (var i = 0; i < p.length; i += 3)
            if ((V3(p[i], p[i + 1], p[i + 2]) - b.tip).length < 7.5) V3(p[i], p[i + 1], p[i + 2]),
        ];
        expect(near.length, greaterThan(20));
        final centre = near.reduce((a, b) => a + b) * (1 / near.length);
        expect((centre - b.tip).length, lessThan(3.5));
      }
    }
  });

  test('seen as you look down: nut on the left, low E nearest; mirrored for left hands', () {
    const size = Size(390, 264);
    for (final mirrored in [false, true]) {
      final cam = cameraFor(change, g, mirrored: mirrored).projector(size);
      final nut = cam.project(V3.zero)!;
      final fret3 = cam.project(V3(g.fretX(3), 0, 0))!;
      expect(fret3.dx > nut.dx, !mirrored);
      final lowE = cam.project(V3(50, 0, g.stringZ(0, 50)))!;
      final highE = cam.project(V3(50, 0, g.stringZ(5, 50)))!;
      expect(lowE.dy, greaterThan(highE.dy));
      // Everything that matters is in the picture.
      for (final p in [nut, fret3, lowE, highE]) {
        expect((Offset.zero & size).contains(p), isTrue, reason: '$p');
      }
    }
  });

  test('only a sustained run of slow frames gives up on 3D', () {
    final w = FrameWatch();
    var gaveUp = false;
    for (var i = 0; i < 300; i++) {
      gaveUp |= w.add(Duration(milliseconds: i % 5 == 0 ? 80 : 9));
    }
    expect(gaveUp, isFalse);
    for (var i = 0; i < 60; i++) {
      gaveUp |= w.add(const Duration(milliseconds: 55));
    }
    expect(gaveUp, isTrue);
  });
}
