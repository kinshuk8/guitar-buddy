import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fretlight/features/songs/application/songs_controller.dart';
import 'package:fretlight/features/songs/domain/chordpro.dart';
import 'package:fretlight/features/songs/domain/lesson_content.dart';

void main() {
  LessonContent of(String s) => LessonContent.of(ChordProParser.parse(s));

  test('the first lesson is complete: every section has strums, tab and notation', () {
    final song = ChordProParser.parse(File('assets/songs/$guidedLessonId.cho').readAsStringSync());
    expect(song.warnings, isEmpty);
    final l = LessonContent.of(song);
    expect(l.sections.map((s) => s.label), ['Part A', 'Part B', 'Ending']);
    for (final s in l.sections) {
      expect(s.strum, isNotNull, reason: s.label);
      expect(s.melodyProblem, isNull);
      expect(s.melody.first.beat, s.start);
      expect(s.melody.last.beat + s.melody.last.beats, s.end);
    }
    expect(l.timeline.totalBeats, 48);
    // Part B, beat 1 of bar 5: down, (rest), down, up …
    expect(l.strokes(16, 18).map((s) => (s.beat, s.move)), [
      (16.0, StrumMove.down),
      (16.5, StrumMove.rest),
      (17.0, StrumMove.down),
      (17.5, StrumMove.up),
    ]);
    expect(l.notes(0, 4).map((n) => n.note!.name()), ['A3', 'C4', 'E4']);
  });

  test('traditional songs have a suggested strum, marked as one, and no made-up tab', () {
    for (final id in bundledSongIds.where((id) => id != guidedLessonId)) {
      final l = LessonContent.of(
        ChordProParser.parse(File('assets/songs/$id.cho').readAsStringSync()),
      );
      for (final s in l.sections) {
        expect(s.strum, isNotNull, reason: '$id ${s.label}');
        expect(s.suggested, isTrue, reason: '$id ${s.label}');
        expect(s.strum!.strokes.map((x) => x.move), contains(StrumMove.up), reason: id);
      }
      expect(l.hasMelody, isFalse, reason: id);
    }
  });

  test('a sheet without a strum pattern stays without one', () {
    final l = of('{sov}\n[C]la [G]la\n{eov}');
    expect(l.hasStrumming, isFalse);
    expect(l.suggestsStrumming, isFalse);
    expect(l.strokes(0, 100), isEmpty);
    expect(l.strokes(0, 4, fallback: StrumBar.everyBeat(4)), hasLength(4));
  });

  test('a written strum wins over a suggested one', () {
    final l = of(
      '{x_fretlight_suggested_strum: D U D U}\n'
      '{sov}\n{x_fretlight_strum: D D D D}\n[C]a\n{eov}\n{soc}\n[C]b\n{eoc}',
    );
    expect(l.sections.map((s) => s.suggested), [false, true]);
    expect(l.sections.first.strum!.spoken, 'down, down, down, down');
  });

  test('a tab that does not add up is refused with the reason', () {
    String sheet(String tab) => '{sov: V}\n{x_fretlight_tab: $tab}\n[Am]la [C]la\n{eov}';
    expect(of(sheet('1/0:w | 1/0:w')).sections.single.melody, hasLength(2));
    expect(of(sheet('1/0:w')).sections.single.melodyProblem, contains('1 bars'));
    expect(of(sheet('1/0:w | 1/0:h')).sections.single.melodyProblem, contains('Bar 2'));
    expect(of(sheet('1/0:w | 9/0:w')).sections.single.melodyProblem, contains('9/0:w'));
  });

  test('strum patterns: song-wide, per section, repeated with the chorus, or invalid', () {
    final l = of('''
{x_fretlight_strum: D D D D}
{sov}
[Am]a
{eov}
{soc}
{x_fretlight_strum: D - D U D - D U}
[C]b
{eoc}
{chorus}
''');
    expect(l.sections.map((s) => s.strum!.slots.length), [4, 8, 8]);
    for (final bad in ['D D D', 'D X D D', '- - - -', '']) {
      expect(StrumBar.tryParse(bad, 4), isNull, reason: bad);
    }
  });

  test('character-drawn tab is kept as written, without timing', () {
    final l = of('{sot}\ne|--0--|\nB|--[1]--|\n{eot}\n[Am]x');
    expect(l.untimedTab, 'e|--0--|\nB|--[1]--|');
    expect(l.timeline.totalBeats, 4);
  });
}
