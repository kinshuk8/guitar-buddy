/// Listening gates. Pure Dart: no Flutter, safe in isolates and tools.
library;

import 'dart:math' as math;

import 'package:meta/meta.dart';

/// How eagerly the app treats sound as playing.
///
/// Fixed thresholds don't survive real rooms and phones: in raw-mic mode
/// (iOS measurement mode, Android UNPROCESSED) a guitar a metre away can
/// read 20 dB quieter than the same guitar close up, and a fan or fridge
/// sets a floor that varies by room. So gates are relative to the room's
/// own noise floor (see [NoiseFloor]); this only sets how far above it.
enum Sensitivity {
  /// Noisy room: needs clearly louder playing, ignores more background.
  low(marginDb: 15, tunerClarity: 0.9, noteClarity: 0.9),
  normal(marginDb: 10, tunerClarity: 0.85, noteClarity: 0.86),

  /// Quiet room, soft playing or the phone further away.
  high(marginDb: 6, tunerClarity: 0.8, noteClarity: 0.82);

  Sensitivity({required this.marginDb, required this.tunerClarity, required this.noteClarity});

  /// How far above the room's noise floor sound must be to count.
  final double marginDb;

  /// Pitch clarity (0..1) a frame needs. Real strings with buzz and room
  /// echo rarely reach the 0.9+ a synthesised string does.
  final double tunerClarity;
  final double noteClarity;

  String get label => switch (this) {
    low => 'Low',
    normal => 'Normal',
    high => 'High',
  };

  String get help => switch (this) {
    low => 'For noisy rooms. Play a little louder.',
    normal => 'For most rooms.',
    high => 'For quiet rooms, soft playing or the phone further away.',
  };
}

@immutable
final class NoiseFloorReading {
  const NoiseFloorReading(this.floorDb, this.gateDb);

  final double floorDb;

  /// Level a frame must reach to count as playing.
  final double gateDb;
}

/// Tracks the room's background level from the frames themselves: drops
/// instantly to any quieter frame, and creeps up only while the level holds
/// *steady*.
///
/// Steady is the point. A fan or traffic sits at one level; a guitar rises
/// and dies away with every strum. The floor used to creep up whatever the
/// sound was, so a steel-string that never stops ringing was learned as the
/// room within a few bars, and the gate climbed over the player: strumming
/// along, about six strums counted and then nothing did.
final class NoiseFloor {
  NoiseFloor({
    required this.marginDb,
    required this.frameSeconds,
    this.riseDbPerSecond = 3,
    this.ceilingDb = -38,
    this.absoluteMinDb = -72,
    this.startDb = -60,
    this.steadyDb = 5,
    double steadySeconds = 2,
  }) : _floor = startDb,
       _blockFrames = math.max(1, (steadySeconds / _blocks / frameSeconds).round());

  final double marginDb;
  final double frameSeconds;

  /// How fast the floor may rise when the room gets louder.
  final double riseDbPerSecond;

  /// The floor never rises above this: anything louder is playing, not
  /// background, however long it lasts.
  final double ceilingDb;

  /// Gate never below this: digital silence isn't a reason to trigger on
  /// a mouse click.
  final double absoluteMinDb;
  final double startDb;

  /// The level must stay within this range, for the whole steady window, to
  /// be taken for the room.
  final double steadyDb;

  double _floor;

  // The recent range, as the extremes of a few blocks of frames.
  static const _blocks = 10;
  final int _blockFrames;
  final _low = <double>[];
  final _high = <double>[];
  int _inBlock = 0;

  bool get _steady {
    if (_low.length < _blocks) return false;
    return _high.reduce(math.max) - _low.reduce(math.min) <= steadyDb;
  }

  void _remember(double db) {
    if (_low.isEmpty || _inBlock >= _blockFrames) {
      _low.add(db);
      _high.add(db);
      _inBlock = 0;
      if (_low.length > _blocks) {
        _low.removeAt(0);
        _high.removeAt(0);
      }
    } else {
      _low.last = math.min(_low.last, db);
      _high.last = math.max(_high.last, db);
    }
    _inBlock++;
  }

  double get floorDb => _floor;
  double get gateDb => math.max(_floor + marginDb, absoluteMinDb);

  /// Below this is digital silence (a mic still opening, a muted input),
  /// not a room: learning it as the floor would make the next seconds
  /// wildly over-sensitive.
  static const _digitalSilenceDb = -90.0;
  bool _seeded = false;

  /// Feeds one frame's level; returns whether it counts as playing.
  bool update(double levelDb) {
    if (levelDb < _digitalSilenceDb) return false;
    if (!_seeded) {
      // The first real frame is the best guess at the room (people rarely
      // play the instant a screen opens); cap it in case they do.
      _floor = math.min(levelDb, ceilingDb);
      _seeded = true;
    }
    final playing = levelDb >= gateDb;
    _remember(levelDb);
    if (levelDb < _floor) {
      _floor = math.max(levelDb, -100);
    } else if (_steady) {
      _floor = math.min(_floor + riseDbPerSecond * frameSeconds, math.min(levelDb, ceilingDb));
    }
    return playing;
  }

  void reset() {
    _floor = startDb;
    _seeded = false;
    _low.clear();
    _high.clear();
    _inBlock = 0;
  }

  NoiseFloorReading get reading => NoiseFloorReading(_floor, gateDb);
}
