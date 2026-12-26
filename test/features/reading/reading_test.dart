import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fretlight/app/app.dart';
import 'package:fretlight/core/audio/wav.dart';
import 'package:fretlight/core/painting/fretboard.dart';
import 'package:fretlight/core/painting/fretboard_geometry.dart';
import 'package:fretlight/features/chords/domain/chord_library.dart';
import 'package:fretlight/features/reading/reading_phrase.dart';
import 'package:fretlight/features/reading/reading_score.dart';
import 'package:fretlight/features/reading/reading_screen.dart';

import '../../support/test_app.dart';

final library = ChordLibrary.fromJson(
  (jsonDecode(File('assets/chords/guitar.json').readAsStringSync()) as Map).cast<String, Object?>(),
);

void main() {
  Future<TestDevices> open(WidgetTester tester, {double text = 1, bool small = false}) async {
    tester.view.physicalSize = small ? const Size(960, 1704) : const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final devices = TestDevices(library: library);
    await tester.pumpWidget(devices.app());
    await tester.pump();
    return devices;
  }

  Future<void> tap(WidgetTester tester, Pattern label) async {
    await tester.tap(find.bySemanticsLabel(label).hitTestable().first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> touch(WidgetTester tester, int string, int fret) async {
    final f = find.byType(Fretboard);
    await tester.ensureVisible(f);
    await tester.pump();
    final box = tester.getRect(f);
    final g = FretboardGeometry(size: box.size, stringCount: 6, lastFret: 4);
    await tester.tapAt(box.topLeft + Offset(g.fretCenterX(fret), g.stringY(string)));
    await tester.pump(const Duration(milliseconds: 100));
  }

  test('a phrase sounds each note when the score says so', () {
    final p = ReadingPhrase.tab('3/2:q r:q | 1/0:h');
    expect(p.beats, 4);
    expect(p.notes[2].note!.pitchClass.name(), 'E');
    final wav = decodeWav(p.render(bpm: 60, sampleRate: 48000)).samples;
    double level(double from, double to) => wav
        .sublist((from * 48000).round(), (to * 48000).round())
        .map((v) => v.abs().toDouble())
        .reduce(math.max);
    expect(level(0, 0.5), greaterThan(0.2));
    expect(level(1.3, 1.95), 0); // the rest
    expect(level(2, 2.5), greaterThan(0.2));
  });

  testWidgets('every topic opens from Songs, and the guitar shows the tapped note', (tester) async {
    final devices = await open(tester);
    await tap(tester, 'Songs');
    await tap(tester, RegExp('How to read a song'));
    expect(find.text('Follow the chords'), findsOneWidget);
    await tap(tester, 'Next: Tab');
    expect(find.text('A: G string, fret 2'), findsOneWidget);
    // The last number is the open thin string.
    final score = tester.getRect(find.byType(ReadingScore));
    await tester.tapAt(Offset(score.left + score.width * 0.62, score.center.dy));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('E: e (thinnest) string, open'), findsOneWidget);
    expect(devices.speaker.played.last, contains(':5:0'));
    await touch(tester, 4, 1);
    expect(find.text('C: B string, fret 1'), findsOneWidget);
    // Somewhere that isn't in the phrase is named too.
    await touch(tester, 0, 3);
    expect(find.text('G: E (thickest) string, fret 3'), findsOneWidget);
    await tap(tester, 'Next: Notes');
    await tap(tester, 'Next: Rhythm');
    expect(find.text('Quarter note'), findsOneWidget);
    await tap(tester, 'Back');
    expect(find.text('Slow Tide'), findsOneWidget);
  });

  testWidgets('Listen runs the playhead and stops', (tester) async {
    await open(tester);
    goTo(tester, '/reading?topic=notes');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Listen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    await tester.pump();
    await tester.pump();
    expect(find.text('Stop'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1300)); // beat 1.56: the second note
    expect(find.text('D: D string, open'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    await tester.pump();
    expect(find.text('Listen'), findsOneWidget);
  });

  testWidgets('the quiz teaches after a wrong tap and leads to a real song', (tester) async {
    await open(tester);
    goTo(tester, '/reading?topic=quiz');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 6; i++) {
      final n = tester.widget<ReadingScore>(find.byType(ReadingScore)).phrase.notes.single;
      expect(find.text('Next one'), findsNothing);
      if (i == 0) {
        await touch(tester, n.string! == 0 ? 1 : 0, 4);
        expect(find.textContaining('Count the lines from the top'), findsOneWidget);
      }
      await touch(tester, n.string!, n.fret!);
      expect(find.textContaining('Yes.'), findsOneWidget);
      await tester.ensureVisible(find.text(i == 5 ? 'Finish' : 'Next one'));
      await tester.pump();
      await tester.tap(find.text(i == 5 ? 'Finish' : 'Next one'));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('5 of 6 right first time.'), findsOneWidget);
    await tap(tester, 'Read a real song');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Strum Part A'), findsOneWidget);
    // And from the song, back to the guide.
    await tap(tester, 'Help: how to read this');
    expect(find.text('Follow the chords'), findsOneWidget);
    expect(find.byType(FretlightApp), findsOneWidget);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await open(tester, text: 1.6, small: true);
    for (final t in ReadingTopic.values) {
      goTo(tester, '/reading?topic=${t.name}');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull, reason: t.name);
    }
  });
}
