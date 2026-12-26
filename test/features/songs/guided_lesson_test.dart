import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fretlight/app/app.dart';
import 'package:fretlight/core/storage/local_store.dart';
import 'package:fretlight/features/chords/domain/chord_library.dart';
import 'package:fretlight/features/learn/application/lesson_controller.dart';
import 'package:fretlight/features/songs/presentation/song_controls.dart';
import 'package:fretlight/features/songs/application/strum_practice.dart';

import '../../core/audio/strum_listener_test.dart' show perform;
import '../../support/test_app.dart';

final library = ChordLibrary.fromJson(
  (jsonDecode(File('assets/chords/guitar.json').readAsStringSync()) as Map).cast<String, Object?>(),
);

/// The app with a wall clock the test moves.
final class Stage {
  Stage(this.tester, {LocalStore? store}) : devices = TestDevices(library: library, store: store);

  final WidgetTester tester;
  final TestDevices devices;
  Duration now = const Duration(seconds: 100);

  Future<void> open(Pattern button) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [...devices.overrides, lessonClockProvider.overrideWithValue(() => now)],
        child: const FretlightApp(),
      ),
    );
    await tester.pump();
    await tap('Songs');
    await tap(button);
  }

  Future<void> tap(Pattern label) async {
    final f = find.bySemanticsLabel(label).hitTestable();
    await tester.tap(f.first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  /// The guitar view, by the way a player gets there.
  Future<void> open3d() async {
    await open('Learn this song');
    await tap('3D guitar');
  }

  int get bpm => tester.widget<SongDock>(find.byType(SongDock)).view.transport.bpm;

  StrumPracticeState get practice =>
      ProviderScope.containerOf(tester.element(find.byType(FretlightApp)))
          .read(strumPracticeProvider);

  /// Plays [pcm] into the microphone while the clock runs.
  Future<void> play(Float32List pcm) async {
    const chunk = 1920; // 40 ms
    for (var i = 0; i < pcm.length; i += chunk) {
      now += const Duration(milliseconds: 40);
      devices.speaker.now += const Duration(milliseconds: 40);
      devices.mic.feed(Float32List.sublistView(pcm, i, math.min(i + chunk, pcm.length)));
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  /// Counts in and strums every asked-for stroke, [late] seconds after it.
  Future<PracticeResult> perfectRun({double late = 0.12}) async {
    await tap(RegExp('Count me in|Again'));
    final s = practice;
    expect(s.run, isNotNull);
    final lead = (s.run!.beat0 - now).inMicroseconds / 1e6;
    await play(perform([for (final t in s.times) (lead + t + late, true)]));
    for (var i = 0; i < 40 && practice.run != null; i++) {
      await play(Float32List(1920));
    }
    return practice.result!;
  }
}

void main() {
  testWidgets('the first lesson, start to finish: slow it down, see the change in 3D, '
      'practise it with timing, and go back to Simple Mode without losing the place', (
    tester,
  ) async {
    final s = Stage(tester);
    await s.open('Learn this song');

    // The lesson shows the song's own strum pattern.
    expect(s.bpm, 76);
    expect(
      find.bySemanticsLabel(RegExp('Part A. Chord Am. Strum down, down, down, down')),
      findsOne,
    );
    // Tab and notation wait until asked for.
    expect(find.bySemanticsLabel(RegExp('string 3 fret 2')), findsNothing);
    await tester.ensureVisible(find.text('Show the notes'));
    await tester.pump();
    await s.tap('Show the notes and tab for the tune');
    expect(find.bySemanticsLabel(RegExp('string 3 fret 2')), findsOne);

    // Slower, and on to Part B.
    await s.tap(RegExp('^Options: '));
    await tester.pump(const Duration(milliseconds: 400));
    await s.tap(RegExp('^Slow: 46'));
    await tester.tapAt(const Offset(200, 60));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(s.bpm, 46);
    await s.tap(RegExp('^Part B. Tap to repeat'));
    expect(find.text('Bar 5 of 12'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Strum down, rest, down, up')), findsOne);

    // 3D Guitar: same place, same tempo, the change taken step by step.
    await s.tap('3D guitar');
    expect(find.text('Bar 5 of 12'), findsOneWidget);
    expect(s.bpm, 46);
    expect(find.text('Hold Am'), findsOneWidget);
    await s.tap('Next step');
    expect(find.text('Keep index and middle fingers down'), findsOneWidget);
    await s.tap('Next step');
    expect(find.text('Lift ring finger'), findsOneWidget);
    await s.tap('Next step');
    expect(find.text('Ring finger to the A string, fret 3.'), findsOneWidget);

    // Practise that change with the microphone.
    await tester.ensureVisible(find.text('Try it yourself'));
    await tester.pump();
    await s.tap('Try it yourself');
    expect(find.text('Am to C, four times'), findsOneWidget);
    final r = await s.perfectRun();
    expect(r.strokes, 4 * 12, reason: 'two bars of six strums, four times');
    expect(r.match.hits, r.strokes);
    expect((r.changeHits, r.changes), (4, 4));
    await tester.pump();
    expect(find.text('48 of 48 strums in time'), findsOneWidget);
    expect(find.textContaining('not the chord or stroke direction'), findsOneWidget);
    // During the run the app itself made no sound after the count-in.
    final clicks = s.devices.speaker.loops.last;
    expect(clicks.audio.samples.length / 48000, closeTo(4 * 60 / 46 + 0.1, 0.01));

    // Back to Simple Mode: still Part B, still slow, still looping.
    await s.tap('Play along');
    expect(find.text('Now'), findsOneWidget);
    expect(find.text('Bar 5 of 12'), findsOneWidget);
    expect(s.bpm, 46);
    expect(find.text('Repeating Part B'), findsOneWidget);
    // Closing the recorder finishes on the real event loop.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(s.devices.mic.isCapturing, isFalse, reason: 'the mic closes with the practice');
  });

  testWidgets('silence scores nothing and says why; steady offset beats still count', (
    tester,
  ) async {
    final s = Stage(tester);
    await s.open('Learn this song');
    await s.tap('Strum Part A');
    await s.tap('Count me in');
    final run = s.practice.run!;
    await s.play(Float32List(((run.seconds + 4.2) * 48000).round()));
    expect(s.practice.run, isNull);
    expect(s.practice.result!.match.hits, 0);
    expect(find.textContaining('No strums came through'), findsOneWidget);
  });

  testWidgets('headphones on, but the mic hears the click: it is silenced, not scored', (
    tester,
  ) async {
    final s = Stage(tester);
    s.devices.store.setSetting('songs.practiceHeadphones', 'true');
    await s.open('Learn this song');
    await s.tap('Strum Part A');
    await s.tap('Count me in');
    final run = s.practice.run!;
    final [countIn, through] = s.devices.speaker.loops.sublist(s.devices.speaker.loops.length - 2);
    expect(through.stop, isNull);
    // What the phone plays reaches the mic 90 ms later, from its speaker.
    final lead = (run.beat0 - s.now).inMicroseconds / 1e6 - 4 * run.beatSeconds;
    final pcm = Float32List(((lead + 0.09 + 8 * run.beatSeconds) * 48000).round());
    pcm.setAll(((lead + 0.09) * 48000).round(), [for (final x in countIn.audio.samples) x * 0.2]);
    await s.play(pcm);
    expect(s.practice.clickHeard, isTrue);
    expect(through.stop, isNotNull);
    expect(s.practice.latencyMeasured, isTrue);
    expect(s.practice.heard, 0, reason: 'no click counted as a strum');
    expect(find.textContaining('can hear the click'), findsOneWidget);
    await s.tap('Stop');
  });

  testWidgets('switching view while the song plays does not stop or move it', (tester) async {
    final s = Stage(tester);
    s.devices.store.setSetting('songs.sound', 'false');
    await s.open('Learn this song');
    await s.tap('Play');
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await s.tap('3D guitar');
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);
    // 76 BPM: about 4.2 s in is bar 2; carry on into bar 3.
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Bar 3 of 12'), findsOneWidget);
    await s.tap('Play along');
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);
    await s.tap('Pause');
  });

  testWidgets('a song without pattern, tab or notation says so', (tester) async {
    final store = LocalStore.memory()
      ..putUserSong('user_1', '{title: My Tune}\n{sov: Verse}\n[C]la [G]la\n{eov}');
    final s = Stage(tester, store: store);
    await s.open(RegExp('^My Tune'));
    await s.tap('Learn it');
    expect(find.textContaining('no strum pattern, tab or notation'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('No strum pattern in this song')), findsOneWidget);
    await s.tap(RegExp('^Strum Verse'));
    expect(find.textContaining('one strum per beat instead'), findsOneWidget);
  });

  testWidgets('a traditional song shows its strum as a suggestion', (tester) async {
    final s = Stage(tester);
    await s.open(RegExp('^Auld Lang Syne, '));
    await s.tap('Learn it');
    expect(
      find.bySemanticsLabel(RegExp('Suggested strum down, rest, down, up, rest, up, down, up')),
      findsOneWidget,
    );
    expect(find.textContaining('Play it another way'), findsOneWidget);
    expect(find.textContaining('no tab or notation'), findsOneWidget);
    await s.tap(RegExp('^Strum Verse'));
    expect(find.textContaining('suggested strum, not an official one'), findsOneWidget);
  });

  testWidgets('reduced motion gets the flat view, and can still choose 3D', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final s = Stage(tester);
    await s.open3d();
    expect(find.bySemanticsLabel(RegExp('Am to C, flat view. Hold Am')), findsOneWidget);
    await s.tap(RegExp('^View: '));
    await tester.pump(const Duration(milliseconds: 400));
    await s.tap('3D');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.bySemanticsLabel(RegExp('Am to C, 3D view')), findsOneWidget);
    expect(s.devices.store.setting('guitar3d.flat'), 'false');
  });

  testWidgets('the slow walk-through plays to the end by itself and can be replayed', (
    tester,
  ) async {
    final s = Stage(tester);
    await s.open3d();
    await s.tap('Show me how');
    for (var i = 0; i < 160; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Strum C'), findsOneWidget);
    expect(s.devices.speaker.played, contains('strum:standard:null,3,2,0,1,0'));
    expect(find.text('Show me again'), findsOneWidget);
    await s.tap('Show me again');
    expect(find.text('Hold Am'), findsOneWidget);
    await s.tap('Stop');
  });
}
