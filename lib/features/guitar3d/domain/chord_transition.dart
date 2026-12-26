import 'package:fretlight/core/music/music.dart';
import 'package:meta/meta.dart';

/// What one finger does in a chord change.
enum FingerRole {
  /// Same string, same fret: don't lift it.
  planted,

  /// Same string, new fret: slide without letting go.
  slide,

  /// Lifts, travels, lands somewhere else.
  move,

  /// Wasn't used; comes down.
  place,

  /// Isn't needed any more; comes off.
  lift,

  /// Not used by either chord.
  idle,
}

/// Where a finger presses. A barre covers [string] up to [highString].
@immutable
final class FingerSpot {
  const FingerSpot(this.string, this.fret, {int? highString}) : highString = highString ?? string;

  final int string;
  final int fret;
  final int highString;

  bool get isBarre => highString != string;

  @override
  bool operator ==(Object other) =>
      other is FingerSpot &&
      other.string == string &&
      other.fret == fret &&
      other.highString == highString;

  @override
  int get hashCode => Object.hash(string, fret, highString);

  @override
  String toString() => 'FingerSpot($string-$highString, $fret)';
}

@immutable
final class FingerMove {
  const FingerMove(this.finger, this.from, this.to);

  /// 1 = index … 4 = little finger.
  final int finger;
  final FingerSpot? from;
  final FingerSpot? to;

  FingerRole get role => switch ((from, to)) {
    (null, null) => FingerRole.idle,
    (null, _) => FingerRole.place,
    (_, null) => FingerRole.lift,
    (final a?, final b?) when a == b => FingerRole.planted,
    (final a?, final b?) when a.string == b.string && !a.isBarre && !b.isBarre => FingerRole.slide,
    _ => FingerRole.move,
  };

  bool get moves => role != FingerRole.planted && role != FingerRole.idle;
}

enum StepKind { hold, keep, lift, travel, land, strum }

/// One stage of a change, with the words for it.
@immutable
final class TransitionStep {
  const TransitionStep(this.kind, this.title, this.detail, this.fingers);

  final StepKind kind;
  final String title;
  final String detail;

  /// The fingers this stage is about.
  final Set<int> fingers;
}

const fingerNames = {1: 'index', 2: 'middle', 3: 'ring', 4: 'little'};

/// String names lowest first; the outer two are told apart.
const stringNames = ['low E', 'A', 'D', 'G', 'B', 'high E'];

/// How to get from one chord shape to the next, finger by finger.
///
/// Worked out from the two shapes' own fingerings, so what is shown can't
/// differ from the chord diagrams.
final class ChordTransition {
  ChordTransition({required this.from, required this.to, String? fromName, String? toName})
    : fromName = fromName ?? 'this chord',
      toName = toName ?? 'the next chord',
      moves = [for (var f = 1; f <= 4; f++) FingerMove(f, spotOf(from, f), spotOf(to, f))];

  final Voicing from;
  final Voicing to;
  final String fromName;
  final String toName;

  /// Fingers 1 to 4, in order.
  final List<FingerMove> moves;

  Iterable<FingerMove> role(FingerRole r) => moves.where((m) => m.role == r);

  /// Where [finger] presses in [v], or null.
  static FingerSpot? spotOf(Voicing v, int finger) {
    final strings = [
      for (var s = 0; s < v.frets.length; s++)
        if (s < v.fingers.length && v.fingers[s] == finger && (v.frets[s] ?? 0) > 0) s,
    ];
    if (strings.isEmpty) return null;
    return FingerSpot(strings.first, v.frets[strings.first]!, highString: strings.last);
  }

  late final List<TransitionStep> steps = _steps();

  List<TransitionStep> _steps() {
    final planted = role(FingerRole.planted).toList();
    final moving = moves.where((m) => m.moves).toList();
    final slides = role(FingerRole.slide).toList();
    final lifting = moving.where((m) => m.from != null && m.role != FingerRole.slide).toList();
    final landing = moving.where((m) => m.to != null).toList();
    Set<int> ids(Iterable<FingerMove> m) => {for (final x in m) x.finger};
    return [
      TransitionStep(
        StepKind.hold,
        'Hold $fromName',
        'Strum it once and check every string rings.',
        {
          for (final m in moves)
            if (m.from != null) m.finger,
        },
      ),
      if (moving.isEmpty)
        TransitionStep(
          StepKind.keep,
          'Nothing moves',
          'Your fingers are already there.',
          ids(planted),
        )
      else ...[
        if (planted.isNotEmpty)
          TransitionStep(
            StepKind.keep,
            'Keep ${_names(planted)} down',
            '${planted.length == 1 ? 'It is' : 'They are'} in both chords. '
                'Leave ${planted.length == 1 ? 'it' : 'them'} pressed the whole time.',
            ids(planted),
          ),
        if (lifting.isNotEmpty)
          TransitionStep(
            StepKind.lift,
            'Lift ${_names(lifting)}',
            'Just clear of the strings, no higher.',
            ids(lifting),
          ),
        TransitionStep(
          StepKind.travel,
          slides.length == moving.length ? 'Slide ${_names(slides)}' : 'Move across',
          landing.isEmpty
              ? '${_cap(_names(lifting))} rests above the strings.'
              : landing
                        .map(
                          (m) =>
                              '${_cap(fingerNames[m.finger]!)}${landing.length == 1 ? ' finger' : ''} to ${place(m.to!)}',
                        )
                        .join('. ') +
                    (slides.isEmpty ? '.' : '. Stay on the string when sliding.'),
          ids(moving),
        ),
        if (landing.isNotEmpty)
          TransitionStep(
            StepKind.land,
            'Press ${_names(landing)} down',
            'Together if you can, just behind the fret.',
            ids(landing),
          ),
      ],
      TransitionStep(StepKind.strum, 'Strum $toName', _strumWhich(), {
        for (final m in moves)
          if (m.to != null) m.finger,
      }),
    ];
  }

  String _strumWhich() {
    final muted = [
      for (final (s, f) in to.frets.indexed)
        if (f == null) stringNames[s],
    ];
    if (muted.isEmpty) return 'All six strings.';
    final first = to.frets.indexWhere((f) => f != null);
    final lowOnly = to.frets.skip(first).every((f) => f != null);
    return lowOnly
        ? 'Start from the ${stringNames[first]} string. Leave out ${_list(muted)}.'
        : 'Leave out ${_list(muted)}.';
  }

  static String place(FingerSpot s) => s.isBarre
      ? 'a barre at fret ${s.fret}, ${stringNames[s.string]} to ${stringNames[s.highString]}'
      : 'the ${stringNames[s.string]} string, fret ${s.fret}';

  static String _names(List<FingerMove> m) =>
      '${_list([for (final x in m) fingerNames[x.finger]!])} finger${m.length == 1 ? '' : 's'}';

  static String _list(List<String> n) =>
      n.length < 2 ? n.join() : '${n.take(n.length - 1).join(', ')} and ${n.last}';

  static String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
