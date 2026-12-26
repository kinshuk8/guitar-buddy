import 'package:flutter_test/flutter_test.dart';
import 'package:fretlight/features/songs/application/song_transport.dart';
import 'package:fretlight/features/songs/domain/chordpro.dart';
import 'package:fretlight/features/songs/domain/lesson_content.dart';

import '../../support/fake_audio_output.dart';

void main() {
  SongTransport make(WidgetTester tester, FakeAudioOutput out) {
    final t = SongTransport(
      vsync: tester,
      content: LessonContent.of(
        ChordProParser.parse('{sov: A}\n[Am]a [Am]b [C]c [N.C.]d\n{eov}\n{soc}\n[G]e [Am]f\n{eoc}'),
      ),
      out: out,
      now: () => Duration.zero,
      plan: () async => const SoundPlan(events: [], on: false),
      bpm: 60,
    );
    addTearDown(t.dispose);
    return t;
  }

  testWidgets('the next change skips held chords and N.C., and wraps in a loop', (tester) async {
    final t = make(tester, FakeAudioOutput());
    (String, String, double)? change() {
      final c = t.change;
      return c == null ? null : (c.from.chordText, c.to.chordText, c.at);
    }

    expect(change(), ('Am', 'C', 8));
    t.seek(8);
    expect(change(), ('C', 'G', 16));
    t.seek(20);
    expect(change(), isNull, reason: 'last chord of the song');
    t.loopOver(1);
    t.seek(20);
    // Counted on past the loop's end, so "one beat to go" stays simple.
    expect(change(), ('Am', 'G', 24));
  });

  testWidgets('a loop repeats; tempo and position survive a change of either', (tester) async {
    final t = make(tester, FakeAudioOutput())
      ..seek(4)
      ..setBpm(120);
    expect((t.beat.value, t.bpm), (4, 120));
    t
      ..loopOver(1)
      ..play();
    expect(t.beat.value, 16);
    await tester.pump();
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // 5 s at 120 BPM is 10 beats: once round the 8-beat loop, and 2 more.
    expect(t.beat.value, closeTo(18, 0.3));
    t.pause();
    expect(t.beat.value, closeTo(18, 0.3));
  });

  testWidgets('beat 1 of a run follows the clicks you hear, however long they took to load', (
    tester,
  ) async {
    final out = FakeAudioOutput()..loadTime = const Duration(milliseconds: 120);
    final engine0 = out.now;
    final t = SongTransport(
      vsync: tester,
      content: LessonContent.of(ChordProParser.parse('[Am]a [C]b')),
      out: out,
      now: () => out.now - engine0,
      plan: () async => const SoundPlan(events: [], on: false),
      bpm: 60,
    );
    addTearDown(t.dispose);
    final run = await t.startRun(from: 0, to: 8, passes: 1, clickThrough: false, onEnd: () {});
    expect(run!.beat0, out.loops.single.start - engine0 + const Duration(seconds: 4));
    t.stopRun();
    expect(t.beat.value, 0);
    // Practising somewhere else brings you back to your place.
    t.seek(5);
    await t.startRun(from: 0, to: 8, passes: 1, clickThrough: false, onEnd: () {});
    expect(t.beat.value, 0);
    t.stopRun();
    expect((t.beat.value, t.index), (5, 1));
  });
}
