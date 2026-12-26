import 'dart:typed_data';

import 'package:fretlight/core/audio/synth/strum.dart';
import 'package:fretlight/core/audio/wav.dart';
import 'package:fretlight/core/music/music.dart';
import 'package:fretlight/features/songs/domain/lesson_content.dart';
import 'package:meta/meta.dart';

/// A bar or two to look at, tap and listen to in the reading guide. The
/// same data draws the score and makes the sound.
@immutable
final class ReadingPhrase {
  const ReadingPhrase({
    required this.beats,
    this.notes = const [],
    this.strum,
    this.chords = const [],
  });

  /// Notes written as in a song sheet: `3/2:q 2/1:q 1/0:h`, bars split by |.
  factory ReadingPhrase.tab(String text) {
    final notes = <MelodyNote>[];
    var at = 0.0;
    for (final token in text.replaceAll('|', ' ').trim().split(RegExp(r'\s+'))) {
      final [where, length] = token.split(':');
      final beats =
          const {'w': 4.0, 'h': 2.0, 'q': 1.0, 'e': 0.5}[length[0]]! *
          (length.endsWith('.') ? 1.5 : 1);
      final spot = where == 'r' ? null : where.split('/').map(int.parse).toList();
      notes.add(
        MelodyNote(
          beat: at,
          beats: beats,
          string: spot == null ? null : 6 - spot[0],
          fret: spot?[1],
        ),
      );
      at += beats;
    }
    return ReadingPhrase(beats: at, notes: notes);
  }

  final double beats;
  final List<MelodyNote> notes;

  /// Repeated in every bar.
  final StrumBar? strum;

  /// One per bar.
  final List<({String name, Voicing shape})> chords;

  static const beatsPerBar = 4;

  /// Everything at its written time. [bpm] is slow enough to follow.
  Uint8List render({required double bpm, required int sampleRate}) {
    const pitch = PitchMath();
    final beat = 60 / bpm;
    final out = Float32List(((beats * beat + 1.2) * sampleRate).round());
    void add(double at, double seconds, List<double?> hz, {bool down = true}) {
      final sound = renderStrum(
        stringHz: hz,
        sampleRate: sampleRate,
        seconds: seconds,
        down: down,
        peak: 0.6,
      );
      final start = (at * beat * sampleRate).round();
      for (var i = 0; i < sound.length && start + i < out.length; i++) {
        out[start + i] = (out[start + i] + sound[i]).clamp(-0.95, 0.95);
      }
    }

    for (final n in notes) {
      if (n.isRest) continue;
      add(n.beat, n.beats * beat + 0.12, [
        for (var s = 0; s < 6; s++) s == n.string ? pitch.hz(n.note!) : null,
      ]);
    }
    if (strum case final bar?) {
      for (final (i, chord) in chords.indexed) {
        final strokes = bar.strokes.toList();
        for (final (k, s) in strokes.indexed) {
          final next = k + 1 < strokes.length ? strokes[k + 1].beat : beatsPerBar.toDouble();
          add(i * beatsPerBar + s.beat, (next - s.beat) * beat + 0.1, [
            for (final (string, fret) in chord.shape.frets.indexed)
              fret == null ? null : pitch.hz(Tuning.standard.noteAt(string, fret)),
          ], down: s.move == StrumMove.down);
        }
      }
    }
    return encodeWav16(out, sampleRate);
  }
}
