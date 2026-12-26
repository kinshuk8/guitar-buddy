import 'dart:math' as math;

/// Puts microphone samples on the app's clock.
///
/// The recorder hands over audio in chunks, and a chunk is only seen when
/// the app gets round to it: a busy frame can delay one by tens of
/// milliseconds, which used to be counted as the player's mistake. Lateness
/// only ever *adds* to the gap between sample time and arrival time, so the
/// smallest gap over the last few seconds is the true one (plus a constant
/// delay, which latency calibration removes).
final class SampleClock {
  SampleClock({required this.sampleRate, this.memory = const Duration(seconds: 4)});

  final int sampleRate;

  /// How long a gap is remembered. Long enough to ride out a stall, short
  /// enough to follow drift, or audio the recorder dropped.
  final Duration memory;

  final _gaps = <(int arrivedUs, int gapUs)>[];

  /// Call as a chunk arrives: [samples] counts every sample so far,
  /// including this chunk's.
  void arrived(int samples, Duration at) {
    final now = at.inMicroseconds;
    _gaps
      ..add((now, now - _us(samples)))
      ..removeWhere((g) => now - g.$1 > memory.inMicroseconds);
  }

  /// When [sample] was captured.
  Duration timeOf(int sample) {
    if (_gaps.isEmpty) return Duration.zero;
    return Duration(microseconds: _us(sample) + _gaps.map((g) => g.$2).reduce(math.min));
  }

  int _us(int samples) => (samples * 1e6 / sampleRate).round();
}
