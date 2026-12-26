import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fretlight/core/music/music.dart';
import 'package:fretlight/features/chords/domain/chord_library.dart';
import 'package:fretlight/features/guitar3d/domain/chord_transition.dart';
import 'package:fretlight/features/guitar3d/domain/voicing_finder.dart';

void main() {
  final library = ChordLibrary.fromJson(
    (jsonDecode(File('assets/chords/guitar.json').readAsStringSync()) as Map)
        .cast<String, Object?>(),
  );
  Voicing v(String s) => library.bySymbol(s)!.voicings.first;
  ChordTransition change(String a, String b) =>
      ChordTransition(from: v(a), to: v(b), fromName: a, toName: b);

  test('Am to C: two fingers stay, only the ring finger moves', () {
    final t = change('Am', 'C');
    expect(t.role(FingerRole.planted).map((m) => m.finger), [1, 2]);
    final ring = t.role(FingerRole.move).single;
    expect((ring.finger, ring.from, ring.to), (3, const FingerSpot(3, 2), const FingerSpot(1, 3)));
    expect(t.steps.map((s) => s.kind), StepKind.values);
    expect(t.steps[1].title, 'Keep index and middle fingers down');
    expect(t.steps[3].detail, 'Ring finger to the A string, fret 3.');
    expect(t.steps.last.detail, 'Start from the A string. Leave out low E.');
  });

  test('slides, lifts, places and barres are told apart', () {
    // Em to F: a barre arrives.
    final f = change('Em', 'F');
    expect(f.moves[0].to, const FingerSpot(0, 1, highString: 5));
    expect(f.moves[0].role, FingerRole.place);
    expect(change('G', 'Em').role(FingerRole.lift).map((m) => m.finger), contains(1));
    const a = Voicing(frets: [null, null, null, null, 1, null], fingers: [0, 0, 0, 0, 1, 0]);
    const b = Voicing(frets: [null, null, null, null, 3, null], fingers: [0, 0, 0, 0, 1, 0]);
    expect(ChordTransition(from: a, to: b).moves.first.role, FingerRole.slide);
    expect(change('Am', 'Am').steps.map((s) => s.kind), [
      StepKind.hold,
      StepKind.keep,
      StepKind.strum,
    ]);
  });

  test('every fretted note of every shape has a finger the animation can show', () {
    for (final s in ['C', 'D', 'E', 'F', 'G', 'A', 'Am', 'Dm', 'Em', 'Bm', 'G7', 'C7', 'B7']) {
      final shape = v(s);
      final covered = <int>{};
      for (var f = 1; f <= 4; f++) {
        final spot = ChordTransition.spotOf(shape, f);
        if (spot == null) continue;
        for (var x = spot.string; x <= spot.highString; x++) {
          if (shape.frets[x] == spot.fret) covered.add(x);
        }
      }
      final fretted = {
        for (final (i, f) in shape.frets.indexed)
          if ((f ?? 0) > 0) i,
      };
      expect(covered, fretted, reason: s);
    }
  });

  group('other tunings', () {
    test('standard and evenly shifted tunings keep the library shape', () {
      expect(
        VoicingFinder.find(Chord.parse('C'), Tuning.halfStepDown, library: [v('C')])!.frets,
        v('C').frets,
      );
      expect(VoicingFinder.isShiftedStandard(Tuning.dropD), isFalse);
    });

    test('shapes play the right notes, root lowest, with four fingers at most', () {
      for (final tuning in [Tuning.dropD, Tuning.dadgad, Tuning.openG]) {
        for (final s in ['C', 'D', 'E', 'G', 'A', 'Am', 'Dm', 'Em']) {
          final chord = Chord.parse(s);
          final shape = VoicingFinder.find(chord, tuning, library: library.bySymbol(s)!.voicings);
          if (shape == null) {
            // Said plainly in the UI rather than showing a wrong shape.
            // ignore: avoid_print
            print('no open shape: $s in ${tuning.name}');
            continue;
          }
          expect(shape.check(chord).isValid, isTrue, reason: '$s ${tuning.name} ${shape.frets}');
          expect(shape.bass!.pitchClass, chord.root);
          expect(shape.fingers.whereType<int>().every((f) => f <= 4), isTrue);
        }
      }
    });
  });
}
