import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fretlight/core/audio/input/mic_lifecycle.dart';
import 'package:fretlight/features/learn/application/lesson_controller.dart';
import 'package:fretlight/features/learn/domain/curriculum.dart';
import 'package:fretlight/features/learn/domain/games.dart';

import '../../core/audio/strum_listener_test.dart' show perform, sr;
import '../../support/test_app.dart';

/// The whole rhythm path as the app runs it (mic stream, detection, clocks,
/// scoring), on a clock the test moves.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(LessonController, RhythmGame, TestDevices, void Function(Duration))> begin(
    ProviderContainer Function(TestDevices, Duration Function()) make, {
    Duration loadTime = Duration.zero,
  }) async {
    final devices = TestDevices()..speaker.loadTime = loadTime;
    var now = const Duration(seconds: 10);
    // The wall clock moves while the engine loads, as in life.
    final start = devices.speaker.now;
    Duration clock() => now + (devices.speaker.now - start);
    final c = make(devices, clock);
    addTearDown(c.dispose);
    c.listen(lessonProvider, (_, _) {});
    final controller = c.read(lessonProvider.notifier)..open(lessonById('b.downs')!);
    await controller.start();
    await controller.setActive(active: true);
    expect(c.read(lessonProvider).status, MicStatus.listening);
    await controller.startRhythm();
    return (
      controller,
      c.read(lessonProvider).game! as RhythmGame,
      devices,
      (Duration d) => now += d,
    );
  }

  ProviderContainer make(TestDevices d, Duration Function() clock) =>
      ProviderContainer(overrides: [...d.overrides, lessonClockProvider.overrideWithValue(clock)]);

  test('beat 1 follows the count-in you hear, however long the sound took to load', () async {
    for (final load in [Duration.zero, const Duration(milliseconds: 120)]) {
      late ProviderContainer c;
      final (_, game, devices, _) = await begin((d, clock) => c = make(d, clock), loadTime: load);
      final clicks = devices.speaker.loops.single;
      final beat0 = c.read(lessonProvider).beat0!;
      // Engine and wall clock run 9 s apart in this test.
      final heard = clicks.start + Duration(milliseconds: (4 * game.beatSeconds * 1000).round());
      expect(beat0, heard + const Duration(seconds: 9), reason: 'load $load');
    }
  });

  test('a ringing steel-string at phone level, in time, scores every beat', () async {
    late ProviderContainer c;
    final (_, game, devices, advance) = await begin((d, clock) => c = make(d, clock));
    const delay = 0.12;
    final lead =
        (c.read(lessonProvider).beat0! - c.read(lessonClockProvider)()).inMicroseconds / 1e6;
    final pcm = perform([for (final e in game.expected) (lead + e + delay, true)]);
    for (var i = 0; i < pcm.length; i += 960) {
      advance(const Duration(milliseconds: 20));
      devices.mic.feed(Float32List.sublistView(pcm, i, math.min(i + 960, pcm.length)));
      await Future<void>.delayed(Duration.zero);
    }
    expect(pcm.length / sr, greaterThan(16));
    final m = game.match();
    expect(m.hits, game.expected.length);
    expect(m.extras, 0);
    expect(game.outcome().stars, 3);
  });
}
