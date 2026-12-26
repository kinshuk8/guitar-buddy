import 'dart:math' as math;

import 'package:meta/meta.dart';

/// How a set of strums compares with the strokes a pattern asked for.
@immutable
final class TimingMatch {
  const TimingMatch({required this.offsets, required this.extras, required this.latency});

  /// Per expected stroke: seconds early (−) or late (+) against the
  /// player's own average, or null if nothing was played there.
  final List<double?> offsets;

  /// Strums that belong to no stroke.
  final int extras;

  /// The constant delay that was taken out.
  final double latency;

  int get hits => offsets.whereType<double>().length;

  /// How far strums scatter around the beat, in seconds; null below three.
  double? get spread {
    final h = offsets.whereType<double>().toList();
    if (h.length < 3) return null;
    final mean = h.reduce((a, b) => a + b) / h.length;
    return math.sqrt(h.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) / h.length);
  }
}

/// Matches strums to the strokes of a pattern. Timing only: it knows
/// nothing of chords or stroke direction.
///
/// Speaker, microphone and reaction to the first beat shift every strum by
/// the same amount, which says nothing about your playing, so a constant
/// delay is taken out first. Finding it needs care: with eighth notes 300 ms
/// apart, a strum 160 ms late is *nearer the next stroke*. Judging each strum
/// against its nearest stroke therefore scored a steady player zero. Instead
/// whole delays are tried, and the one that explains the most strums wins.
abstract final class StrumTiming {
  /// Delays a phone can plausibly have, with nothing measured.
  static const double minLatency = -0.1;
  static const double maxLatency = 0.35;

  /// Typical, and the tie-breaker when two delays explain a pattern equally.
  static const double typicalLatency = 0.09;

  /// Once a delay was measured, how far a player's own lean may move it.
  static const double _leeway = 0.12;

  static TimingMatch match({
    required List<double> expected,
    required List<double> onsets,
    required double window,
    double? measuredLatency,
  }) {
    if (expected.isEmpty) return TimingMatch(offsets: const [], extras: onsets.length, latency: 0);
    final latency = _latency(expected, onsets, window, measuredLatency);
    final (offsets, used) = _pair(expected, onsets, window, latency);
    // An unmatched strum only counts when it's off the beat: a second hit
    // beside a stroke that already scored (a slow strum, a pick catching
    // twice) isn't a timing mistake.
    var extras = 0;
    for (final (i, o) in onsets.indexed) {
      if (used.contains(i)) continue;
      final t = o - latency;
      if (expected.every((e) => (e - t).abs() > 2 * window)) extras++;
    }
    return TimingMatch(offsets: offsets, extras: extras, latency: latency);
  }

  static double _latency(List<double> expected, List<double> onsets, double window, double? known) {
    final prior = known ?? typicalLatency;
    if (onsets.isEmpty) return known ?? 0;
    final lo = known == null ? minLatency : known - _leeway;
    final hi = known == null ? maxLatency : known + _leeway;
    var best = prior;
    var bestScore = double.negativeInfinity;
    for (var l = lo; l <= hi + 1e-9; l += 0.01) {
      final hits = _pair(expected, onsets, window, l).$1.whereType<double>();
      final off = hits.fold<double>(0, (a, h) => a + h.abs());
      // Hits decide; closeness, then plausibility, settle the rest.
      final score = hits.length - 0.5 * off / window / expected.length - (l - prior).abs();
      if (score > bestScore) {
        bestScore = score;
        best = l;
      }
    }
    final h = _pair(expected, onsets, window, best).$1.whereType<double>().toList()..sort();
    return h.isEmpty ? best : (best + h[h.length ~/ 2]).clamp(lo, hi);
  }

  static (List<double?>, Set<int>) _pair(
    List<double> expected,
    List<double> onsets,
    double window,
    double latency,
  ) {
    final used = <int>{};
    final offsets = <double?>[];
    for (final e in expected) {
      int? best;
      for (var i = 0; i < onsets.length; i++) {
        if (used.contains(i)) continue;
        final d = (onsets[i] - latency - e).abs();
        if (d <= window + 1e-9 && (best == null || d < (onsets[best] - latency - e).abs())) {
          best = i;
        }
      }
      if (best == null) {
        offsets.add(null);
      } else {
        used.add(best);
        offsets.add(onsets[best] - latency - e);
      }
    }
    return (offsets, used);
  }

  /// The round trip through speaker and microphone, measured by hearing the
  /// app's own count-in. Null when it wasn't clearly heard: headphones, a
  /// loud room, or strumming over it.
  static double? latencyFromClicks({required List<double> clicks, required List<double> onsets}) {
    final gaps = <double>[];
    for (final c in clicks) {
      final after = onsets.where((o) => o >= c - 0.02 && o <= c + 0.4);
      if (after.isNotEmpty) gaps.add(after.first - c);
    }
    if (gaps.length < 2 || gaps.length < clicks.length - 1) return null;
    gaps.sort();
    if (gaps.last - gaps.first > 0.03) return null;
    return gaps[gaps.length ~/ 2];
  }
}
