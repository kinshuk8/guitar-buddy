import 'package:fretlight/core/music/music.dart';
import 'package:fretlight/features/songs/domain/chordpro.dart';
import 'package:fretlight/features/songs/domain/song_timeline.dart';
import 'package:meta/meta.dart';

enum StrumMove {
  down,
  up,

  /// The hand keeps moving, the strings aren't touched.
  rest,
}

/// One slot of a strum pattern, in beats from the start of the bar.
@immutable
final class StrumSlot {
  const StrumSlot(this.beat, this.move);

  final double beat;
  final StrumMove move;
}

/// One bar of strumming, written as equal slots: `D - D U`.
@immutable
final class StrumBar {
  const StrumBar(this.slots, this.beatsPerBar);

  /// One down-strum per beat: a neutral practice pattern for songs whose
  /// sheet has none. Always labelled as such, never as the song's own.
  factory StrumBar.everyBeat(int beatsPerBar) => StrumBar([
    for (var b = 0; b < beatsPerBar; b++) StrumSlot(b.toDouble(), StrumMove.down),
  ], beatsPerBar);

  final List<StrumSlot> slots;
  final int beatsPerBar;

  double get slotBeats => beatsPerBar / slots.length;
  Iterable<StrumSlot> get strokes => slots.where((s) => s.move != StrumMove.rest);

  String get spoken => slots.map((s) => s.move.name).join(', ');

  /// Null if [text] isn't a whole pattern for this time signature.
  static StrumBar? tryParse(String? text, int beatsPerBar) {
    if (text == null) return null;
    final tokens = text.trim().split(RegExp(r'\s+'));
    if (tokens.length % beatsPerBar != 0 || tokens.length > beatsPerBar * 4) return null;
    final slots = <StrumSlot>[];
    for (final (i, token) in tokens.indexed) {
      final move = switch (token.toUpperCase()) {
        'D' => StrumMove.down,
        'U' => StrumMove.up,
        '-' => StrumMove.rest,
        _ => null,
      };
      if (move == null) return null;
      slots.add(StrumSlot(i * beatsPerBar / tokens.length, move));
    }
    final bar = StrumBar(List.unmodifiable(slots), beatsPerBar);
    return bar.strokes.isEmpty ? null : bar;
  }
}

/// A melody note, or a rest when [string] is null. Tab and notation are both
/// drawn from this, so they can't disagree.
@immutable
final class MelodyNote {
  const MelodyNote({required this.beat, required this.beats, this.string, this.fret});

  /// From the start of the song.
  final double beat;
  final double beats;

  /// 0 = low E.
  final int? string;
  final int? fret;

  bool get isRest => string == null;

  /// Sounding pitch in standard tuning, as the part is written.
  Note? get note => string == null ? null : Tuning.standard.noteAt(string!, fret!);
}

/// One stroke of the song, on the song's timeline.
@immutable
final class SongStroke {
  const SongStroke(this.beat, this.move);

  final double beat;
  final StrumMove move;
}

/// A stretch of the song a learner works on.
@immutable
final class LessonSection {
  const LessonSection({
    required this.index,
    required this.label,
    required this.start,
    required this.end,
    required this.strum,
    required this.melody,
    this.suggested = false,
    this.melodyProblem,
  });

  /// Index into [Song.sections].
  final int index;
  final String label;
  final double start;
  final double end;

  /// Null when the sheet doesn't say how to strum it.
  final StrumBar? strum;

  /// Whether [strum] is only a suggestion that suits the song.
  final bool suggested;

  /// Empty when the sheet has no tab for it.
  final List<MelodyNote> melody;

  /// Why a written melody couldn't be used.
  final String? melodyProblem;
}

/// A song as something to learn: everything the sheet really contains,
/// placed on the song's one timeline. What a sheet lacks stays missing here
/// (null, empty) for the UI to say so; nothing is made up to fill it.
final class LessonContent {
  LessonContent._(this.timeline, this.sections, this.untimedTab);

  factory LessonContent.of(Song song, [SongTimeline? existing]) {
    final timeline = existing ?? SongTimeline.of(song);
    final bar = timeline.beatsPerBar;
    final sections = <LessonSection>[];
    for (final (i, s) in song.sections.indexed) {
      final span = timeline.sectionSpan(i);
      if (span == null) continue;
      final (melody, problem) = _melody(s.tab, span, bar);
      final own = StrumBar.tryParse(s.strum ?? song.strum, bar);
      final suggestion = own == null ? StrumBar.tryParse(song.suggestedStrum, bar) : null;
      sections.add(
        LessonSection(
          index: i,
          label: s.displayLabel.isEmpty ? 'Section ${sections.length + 1}' : s.displayLabel,
          start: span.$1,
          end: span.$2,
          strum: own ?? suggestion,
          suggested: suggestion != null,
          melody: melody,
          melodyProblem: problem,
        ),
      );
    }
    final untimed = [
      for (final s in song.sections)
        if (s.kind == SectionKind.tab) s.lines.map((l) => l.lyrics).join('\n'),
    ].join('\n\n');
    return LessonContent._(timeline, List.unmodifiable(sections), untimed.isEmpty ? null : untimed);
  }

  final SongTimeline timeline;
  final List<LessonSection> sections;

  /// Character-drawn tab from the sheet. It carries no timing, so it can be
  /// shown but not followed.
  final String? untimedTab;

  bool get hasStrumming => sections.any((s) => s.strum != null);
  bool get suggestsStrumming => sections.any((s) => s.suggested);
  bool get hasMelody => sections.any((s) => s.melody.isNotEmpty);

  LessonSection? sectionAt(double beat) {
    LessonSection? at;
    for (final s in sections) {
      if (s.start <= beat + 1e-9) at = s;
    }
    return at ?? sections.firstOrNull;
  }

  /// Strokes between two beats, from each section's own pattern, or from
  /// [fallback] where it has none.
  List<SongStroke> strokes(double from, double to, {StrumBar? fallback}) => [
    for (final s in sections)
      if (s.strum ?? fallback case final StrumBar p)
        for (var bar = s.start; bar < s.end - 1e-9; bar += timeline.beatsPerBar)
          for (final slot in p.slots)
            if (bar + slot.beat case final b when b >= from - 1e-9 && b < to - 1e-9)
              SongStroke(b, slot.move),
  ];

  List<MelodyNote> notes(double from, double to) => [
    for (final s in sections)
      for (final n in s.melody)
        if (n.beat >= from - 1e-9 && n.beat < to - 1e-9) n,
  ];

  static final _token = RegExp(r'^(?:([1-6])/(\d{1,2})|r):([whqe])(\.?)$');

  /// Every bar must add up and there must be one per chord bar; otherwise
  /// tab and chords would drift apart, so the part is refused with a reason.
  static (List<MelodyNote>, String?) _melody(String? text, (double, double) span, int bar) {
    if (text == null || text.trim().isEmpty) return (const [], null);
    final bars = [
      for (final b in text.split('|'))
        if (b.trim().isNotEmpty) b.trim(),
    ];
    final want = ((span.$2 - span.$1) / bar).round();
    if (bars.length != want) {
      return (const [], 'The tab has ${bars.length} bars; the chords have $want.');
    }
    final out = <MelodyNote>[];
    for (final (i, b) in bars.indexed) {
      var at = 0.0;
      for (final token in b.split(RegExp(r'\s+'))) {
        final m = _token.firstMatch(token);
        if (m == null) return (const [], 'Bar ${i + 1} of the tab: “$token” not understood.');
        final length =
            switch (m.group(3)) {
              'w' => 4.0,
              'h' => 2.0,
              'q' => 1.0,
              _ => 0.5,
            } *
            (m.group(4) == '.' ? 1.5 : 1);
        final string = m.group(1);
        out.add(
          MelodyNote(
            beat: span.$1 + i * bar + at,
            beats: length,
            string: string == null ? null : 6 - int.parse(string),
            fret: string == null ? null : int.parse(m.group(2)!),
          ),
        );
        at += length;
      }
      if ((at - bar).abs() > 1e-9) {
        return (const [], 'Bar ${i + 1} of the tab adds up to $at beats, not $bar.');
      }
    }
    return (List.unmodifiable(out), null);
  }
}
