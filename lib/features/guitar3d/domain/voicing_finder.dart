import 'package:fretlight/core/music/music.dart';

/// Shapes for guitars that aren't in standard tuning.
///
/// The chord library is fingered for standard. In another tuning the same
/// frets play different notes, so showing them would teach a wrong chord:
/// this keeps a library shape only if its notes still spell the chord, and
/// otherwise works out a playable open-position shape.
abstract final class VoicingFinder {
  /// The library's shapes also fit a guitar tuned evenly up or down (half a
  /// step down, say): the same shapes, sounding lower.
  static bool isShiftedStandard(Tuning t) {
    if (t.stringCount != 6) return false;
    final shift = t.strings[0].midi - Tuning.standard.strings[0].midi;
    return [for (var s = 0; s < 6; s++) t.strings[s].midi - Tuning.standard.strings[s].midi]
        .every((d) => d == shift);
  }

  /// The best shape for [chord], or null if none is playable.
  static Voicing? find(Chord chord, Tuning tuning, {List<Voicing> library = const []}) {
    if (isShiftedStandard(tuning)) return library.firstOrNull;
    if (tuning.stringCount != 6) return null;
    for (final v in library) {
      final here = Voicing(frets: v.frets, fingers: v.fingers, barres: v.barres, tuning: tuning);
      if (here.baseFret == 1 && here.check(chord).isValid && _rootInBass(here, chord)) return here;
    }
    return _search(chord, tuning);
  }

  static bool _rootInBass(Voicing v, Chord c) => v.bass?.pitchClass == (c.bass ?? c.root);

  static Voicing? _search(Chord chord, Tuning tuning) {
    // Frets 0 to 4 that belong to the chord, per string.
    final options = [
      for (var s = 0; s < 6; s++)
        [
          for (var f = 0; f <= 4; f++)
            if (chord.quality.allowed.contains(
              chord.root.intervalTo(tuning.noteAt(s, f).pitchClass),
            ))
              f,
        ],
    ];
    Voicing? best;
    var bestCost = 1 << 30;
    final frets = List<int?>.filled(6, null);
    void place(int s) {
      if (s == 6) {
        final v = _finger(List.of(frets), tuning);
        if (v == null || !v.check(chord).isValid || !_rootInBass(v, chord)) return;
        final cost = _cost(v);
        if (cost < bestCost) {
          best = v;
          bestCost = cost;
        }
        return;
      }
      // Only the lowest strings may be left out: skipping one in the middle
      // is hard for a beginner to strum.
      if (frets.take(s).every((f) => f == null) && s <= 2) {
        frets[s] = null;
        place(s + 1);
      }
      for (final f in options[s]) {
        frets[s] = f;
        place(s + 1);
      }
      frets[s] = null;
    }

    place(0);
    return best;
  }

  /// One finger per note, lowest fret first; null if it takes five fingers
  /// or a stretch over three frets.
  static Voicing? _finger(List<int?> frets, Tuning tuning) {
    final notes = [
      for (final (s, f) in frets.indexed)
        if ((f ?? 0) > 0) (f!, s),
    ]..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    if (notes.length > 4) return null;
    if (notes.isNotEmpty && notes.last.$1 - notes.first.$1 > 2) return null;
    final fingers = List<int?>.filled(6, 0);
    var next = 1;
    for (final (i, (fret, s)) in notes.indexed) {
      // Leave a finger free per empty fret in between, while there are enough.
      if (i > 0) {
        final gap = fret - notes[i - 1].$1 - 1;
        final spare = 4 - next + 1 - (notes.length - i);
        next += gap.clamp(0, spare.clamp(0, 3));
      }
      fingers[s] = next++;
    }
    return Voicing(frets: frets, fingers: fingers, tuning: tuning);
  }

  static int _cost(Voicing v) {
    final fretted = [
      for (final f in v.frets)
        if ((f ?? 0) > 0) f!,
    ];
    final muted = v.frets.where((f) => f == null).length;
    return fretted.length * 10 + muted * 7 + fretted.fold(0, (a, f) => a + f * 2);
  }
}
