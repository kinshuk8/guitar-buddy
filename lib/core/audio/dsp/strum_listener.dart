import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fretlight/core/audio/dsp/onset_detector.dart';
import 'package:fretlight/core/audio/listening.dart';
import 'package:meta/meta.dart';

/// What the microphone signal itself is like, in the player's terms.
enum InputHealth {
  /// No audio has arrived yet.
  waiting,

  /// The mic is open but sends pure silence: muted, covered by another app,
  /// or a broken route.
  noSignal,

  /// Audio is fine; nothing loud enough to be a strum lately.
  listening,

  /// Strums are heard clearly.
  hearing,

  /// Strums are heard, but only just above the room: some will be missed.
  tooQuiet,

  /// The input is overloading.
  clipping,
}

/// A strum found in the signal.
@immutable
final class StrumOnset {
  const StrumOnset(this.sample);

  /// Sample position, counted from the first sample pushed.
  final int sample;
}

/// Everything the app needs to follow strumming from raw samples: finds
/// each attack, learns the room, and says whether the signal is usable.
///
/// It reports *when* strings were struck and nothing else. It can't tell a
/// down-stroke from an up-stroke, or which chord it was, and doesn't try.
///
/// Pure and clock-free (time is counted in samples) so a test, or a
/// recording, runs through exactly what the live app does.
final class StrumListener {
  StrumListener({required this.sampleRate, double marginDb = 10})
    : _onsets = OnsetDetector(sampleRate: sampleRate),
      _block = sampleRate ~/ 50,
      _margin = marginDb,
      _floor = NoiseFloor(marginDb: marginDb, frameSeconds: 0.02);

  final int sampleRate;
  final OnsetDetector _onsets;
  final NoiseFloor _floor;
  final double _margin;

  /// Levels are measured over 20 ms blocks.
  final int _block;

  int _samples = 0;
  double _energy = 0;
  int _inBlock = 0;
  int _hot = 0;

  double _levelDb = -100;
  int _silentBlocks = 0;
  int _clippedAt = -1 << 40;
  int _strumAt = -1 << 40;

  /// Peak block level of recent strums, newest last.
  final _strumDb = <double>[];
  int _measuring = 0;

  int get samples => _samples;
  double get levelDb => _levelDb;
  double get floorDb => _floor.floorDb;
  double get gateDb => _floor.gateDb;

  static const double _clipLevel = 0.985;

  /// A strum quieter than this, or this close to the room, is at risk.
  static const double _faintDb = -52;
  static const double _faintMarginDb = 12;

  InputHealth get health {
    if (_samples < _block) return InputHealth.waiting;
    if (_silentBlocks >= 50) return InputHealth.noSignal;
    if (_samples - _clippedAt < 2 * sampleRate) return InputHealth.clipping;
    if (_samples - _strumAt > 4 * sampleRate || _strumDb.isEmpty) return InputHealth.listening;
    final sorted = [..._strumDb]..sort();
    final typical = sorted[sorted.length ~/ 2];
    return typical < math.max(_faintDb, _floor.floorDb + _faintMarginDb)
        ? InputHealth.tooQuiet
        : InputHealth.hearing;
  }

  List<StrumOnset> push(Float32List x) {
    for (final v in x) {
      _energy += v * v;
      if (v.abs() >= _clipLevel) _hot++;
      _inBlock++;
      _samples++;
      if (_inBlock == _block) _endBlock();
    }
    _onsets
      // A strum starts before its level has risen: listen a little below
      // the gate that sustained sound has to pass.
      ..minDb = _floor.gateDb - math.min(6, _margin - 2)
      ..floorDb = _floor.floorDb;
    final found = [for (final at in _onsets.push(x)) StrumOnset(at)];
    if (found.isNotEmpty) {
      _strumAt = found.last.sample;
      _strumDb.add(_levelDb);
      if (_strumDb.length > 5) _strumDb.removeAt(0);
      _measuring = 5;
    }
    return found;
  }

  void _endBlock() {
    _levelDb = 10 * math.log(_energy / _block + 1e-12) / math.ln10;
    _silentBlocks = _levelDb < -95 ? _silentBlocks + 1 : 0;
    // One full-scale sample is a peak; several in 20 ms is a flat top.
    if (_hot >= 4) _clippedAt = _samples;
    _floor.update(_levelDb);
    if (_measuring > 0 && _strumDb.isNotEmpty) {
      _measuring--;
      _strumDb.last = math.max(_strumDb.last, _levelDb);
    }
    _energy = 0;
    _inBlock = 0;
    _hot = 0;
  }
}
