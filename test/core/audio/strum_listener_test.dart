import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fretlight/core/audio/dsp/strum_listener.dart';
import 'package:fretlight/core/audio/input/sample_clock.dart';
import 'package:fretlight/core/audio/synth/click.dart';
import 'package:fretlight/core/audio/synth/strum.dart';
import 'package:fretlight/core/audio/timing/strum_timing.dart';
import 'package:fretlight/core/music/music.dart';

/// Regression tests for "the app doesn't pick up my strumming".
///
/// The old tests used loud strums, each damped before the next. A real
/// steel-string at phone level keeps ringing, and there the old detector
/// heard 9 of 24 beats: these signals ring.
const sr = 48000;

final _cache = <String, Float32List>{};

Float32List _strum(GuitarVoice v, {required bool down}) => _cache['${v.name}$down'] ??= () {
  const pm = PitchMath();
  const em = [0, 2, 2, 0, 0, 0];
  return renderStrum(
    stringHz: [
      for (final (s, f) in em.indexed) down || s >= 2 ? pm.hz(Tuning.standard.noteAt(s, f)) : null,
    ],
    sampleRate: sr,
    seconds: 2,
    down: down,
    peak: 1,
    gap: const Duration(milliseconds: 18),
    voice: v,
  );
}();

double _gain(num db) => math.pow(10, db / 20).toDouble();

/// Strums ringing into each other over room noise.
Float32List perform(
  List<(double t, bool down)> strokes, {
  GuitarVoice voice = GuitarVoice.steel,
  double peakDb = -18,
  double noiseDb = -65,
  double tail = 1,
}) {
  final out = Float32List(((strokes.last.$1 + tail) * sr).round());
  for (final (t, down) in strokes) {
    final s = _strum(voice, down: down);
    final at = (t * sr).round();
    for (var j = at; j < out.length; j++) {
      out[j] *= math.exp(-(j - at) / (0.04 * sr)); // the pick stops the old vibration
    }
    final g = _gain(peakDb) * (down ? 1 : 0.6);
    for (var j = 0; j < s.length && at + j < out.length; j++) {
      out[at + j] += s[j] * g;
    }
  }
  return _noise(out, noiseDb);
}

Float32List _noise(Float32List x, double rmsDb) {
  final r = math.Random(3);
  final a = _gain(rmsDb) * math.sqrt(3);
  for (var i = 0; i < x.length; i++) {
    x[i] += (r.nextDouble() * 2 - 1) * a;
  }
  return x;
}

List<double> hear(Float32List pcm, [StrumListener? listener]) {
  final l = listener ?? StrumListener(sampleRate: sr);
  return [
    for (var i = 0; i < pcm.length; i += 960)
      for (final o in l.push(Float32List.sublistView(pcm, i, math.min(i + 960, pcm.length))))
        o.sample / sr,
  ];
}

/// (found, heard twice, not a strum).
(int, int, int) tally(List<double> heard, List<double> times) {
  var found = 0;
  var twice = 0;
  final used = <double>{};
  for (final t in times) {
    final near = heard.where((h) => h > t - 0.03 && h < t + 0.12).toList();
    if (near.isNotEmpty) found++;
    twice += math.max(0, near.length - 1);
    used.addAll(near);
  }
  return (found, twice, heard.length - used.length);
}

void main() {
  final patterns = <(String, double, List<(double, bool)>)>[
    ('a down-strum a beat at 60', 60, [for (var b = 0; b < 24; b++) (b.toDouble(), true)]),
    ('down-ups at 80', 80, [for (var b = 0; b < 48; b++) (b / 2, b.isEven)]),
  ];

  for (final (name, bpm, beats) in patterns) {
    test('hears $name on every kind of guitar, loud or quiet', () {
      final strokes = [for (final (b, d) in beats) (1.0 + b * 60 / bpm, d)];
      final times = [for (final (t, _) in strokes) t];
      for (final voice in GuitarVoice.all) {
        for (final (peak, noise) in [(-6.0, -65.0), (-18.0, -65.0), (-32.0, -68.0)]) {
          final (found, twice, stray) = tally(
            hear(perform(strokes, voice: voice, peakDb: peak, noiseDb: noise)),
            times,
          );
          final where =
              '$name, ${voice.name}, $peak dB: $found/${times.length}, +$twice, stray $stray';
          expect(found, greaterThanOrEqualTo((times.length * 0.95).floor()), reason: where);
          expect(twice, lessThanOrEqualTo(1), reason: where);
          expect(stray, lessThanOrEqualTo(1), reason: where);
        }
      }
    });
  }

  test('in a noisy room most strums still count, and noise is not one', () {
    final strokes = [for (var b = 0; b < 48; b++) (1.0 + b * 0.375, b.isEven)];
    for (final voice in GuitarVoice.all) {
      final (found, twice, stray) = tally(
        hear(perform(strokes, voice: voice, peakDb: -26, noiseDb: -56)),
        [for (final (t, _) in strokes) t],
      );
      // Known limit: soft up-strums on bright strings, over a loud room.
      final least = voice == GuitarVoice.bright ? 30 : 40;
      expect(found, greaterThanOrEqualTo(least), reason: '${voice.name}: $found/48');
      expect(twice + stray, lessThanOrEqualTo(2), reason: voice.name);
    }
  });

  test('background noise alone is never a strum', () {
    for (final db in [-70.0, -50.0, -40.0]) {
      expect(
        hear(_noise(Float32List(sr * 10), db)),
        hasLength(lessThanOrEqualTo(1)),
        reason: '$db',
      );
    }
  });

  group('input health', () {
    final strokes = [for (var b = 0; b < 8; b++) (1.0 + b * 0.75, true)];
    InputHealth after(Float32List x) {
      final l = StrumListener(sampleRate: sr);
      hear(x, l);
      return l.health;
    }

    test('says what is wrong, in turn', () {
      expect(StrumListener(sampleRate: sr).health, InputHealth.waiting);
      expect(after(Float32List(sr * 2)), InputHealth.noSignal);
      expect(after(_noise(Float32List(sr * 2), -60)), InputHealth.listening);
      expect(after(perform(strokes)), InputHealth.hearing);
      expect(after(perform(strokes, peakDb: -46, noiseDb: -72)), InputHealth.tooQuiet);
      final hot = perform(strokes, peakDb: 8);
      for (var i = 0; i < hot.length; i++) {
        hot[i] = hot[i].clamp(-1, 1);
      }
      expect(after(hot), InputHealth.clipping);
    });
  });

  group('timing', () {
    List<double> grid(double bpm, double step, int n) => [
      for (var i = 0; i < n; i++) i * step * 60 / bpm,
    ];

    test('a steady player scores in full whatever the audio delay', () {
      for (final (bpm, step) in [(60.0, 1.0), (80.0, 1.0), (100.0, 0.5), (90.0, 0.5)]) {
        final expected = grid(bpm, step, 24);
        for (final delay in [-0.05, 0.0, 0.1, 0.15, 0.2, 0.25]) {
          final m = StrumTiming.match(
            expected: expected,
            onsets: [for (final e in expected) e + delay],
            window: 0.07,
          );
          expect(m.hits, 24, reason: '$bpm BPM, step $step, ${delay * 1000} ms late');
          expect(m.extras, 0);
        }
      }
    });

    test('random strumming is not talked up into a good score', () {
      final r = math.Random(5);
      final expected = grid(80, 1, 24);
      final m = StrumTiming.match(
        expected: expected,
        onsets: [for (final e in expected) e + (r.nextDouble() - 0.5) * 0.7]..sort(),
        window: 0.07,
      );
      expect(m.hits, lessThan(14));
    });

    test('with the delay measured, strumming half a beat late is late', () {
      final expected = grid(120, 1, 16);
      final m = StrumTiming.match(
        expected: expected,
        onsets: [for (final e in expected) e + 0.05 + 0.25],
        window: 0.07,
        measuredLatency: 0.05,
      );
      expect(m.hits, 0);
    });

    test('the count-in measures the round trip, through real detection', () {
      const delay = 0.137;
      final clicks = [for (var b = 0; b < 4; b++) 1.0 + b * 0.75];
      final pcm = Float32List(sr * 5);
      for (final (i, c) in clicks.indexed) {
        final click = renderClick(i == 0 ? ClickVoice.strong : ClickVoice.normal, sr);
        final at = ((c + delay) * sr).round();
        for (var j = 0; j < click.length; j++) {
          pcm[at + j] += click[j] * 0.05;
        }
      }
      final heard = hear(_noise(pcm, -62));
      expect(StrumTiming.latencyFromClicks(clicks: clicks, onsets: heard), closeTo(delay, 0.012));
      // Headphones: nothing heard, nothing assumed.
      expect(StrumTiming.latencyFromClicks(clicks: clicks, onsets: const []), isNull);
      // Noodling over the count-in is not a measurement.
      expect(
        StrumTiming.latencyFromClicks(clicks: clicks, onsets: const [1.1, 1.8, 2.75, 3.3]),
        isNull,
      );
    });
  });

  test('a busy app delays chunks, not strums', () {
    final clock = SampleClock(sampleRate: sr);
    final r = math.Random(2);
    var samples = 0;
    for (var i = 0; i < 400; i++) {
      samples += 960;
      final due = Duration(milliseconds: 500 + 20 * (i + 1) + 30);
      clock.arrived(samples, due + Duration(milliseconds: r.nextInt(5) == 0 ? r.nextInt(80) : 0));
      if (i < 20) continue;
      final sample = samples - 400;
      final truth = 500 + 30 + sample / sr * 1000;
      expect(clock.timeOf(sample).inMicroseconds / 1000, closeTo(truth, 3));
    }
  });
}
