import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:fretlight/core/design/theme.dart';
import 'package:fretlight/core/design/tokens.dart';
import 'package:fretlight/core/music/music.dart';
import 'package:fretlight/features/reading/reading_phrase.dart';
import 'package:fretlight/features/songs/domain/lesson_content.dart';
import 'package:fretlight/features/songs/presentation/score_ink.dart';

/// Which rows of the score to show.
enum ScoreRow { strum, staff, tab }

/// A short phrase in the song score's own ink, larger, and tappable.
class ReadingScore extends StatelessWidget {
  const ReadingScore({
    required this.phrase,
    required this.rows,
    required this.beat,
    this.selected,
    this.names = false,
    this.counts = false,
    this.onTap,
    super.key,
  });

  final ReadingPhrase phrase;
  final Set<ScoreRow> rows;

  /// Where the sound is, or null while silent.
  final ValueListenable<double?> beat;

  /// Index of the note being looked at.
  final int? selected;

  /// Letter names under the notes.
  final bool names;

  /// The count under the notes.
  final bool counts;
  final ValueChanged<int>? onTap;

  /// Strums need the width more than the size, and have no clef to clear.
  bool get _strums => rows.contains(ScoreRow.strum);
  double get _scale => _strums ? 1.2 : 1.45;
  double get _left => _strums ? 14 : 48;

  double get _top => rows.contains(ScoreRow.strum)
      ? 0
      : rows.contains(ScoreRow.staff)
      ? 98
      : ScoreInk.tabTop - 10;

  double get _bottom =>
      (rows.contains(ScoreRow.tab)
          ? ScoreInk.tabTop + 5 * ScoreInk.tabGap + 10
          : rows.contains(ScoreRow.staff)
          ? ScoreInk.staffTop + 54
          : ScoreInk.countY + 10) +
      (names || counts ? 14 : 0);

  double _x(double beat, double width) =>
      _left + beat * (width / _scale - _left - 12) / phrase.beats;

  @override
  Widget build(BuildContext context) {
    final height = (_bottom - _top) * _scale;
    return Semantics(
      label: _spoken(),
      child: LayoutBuilder(
        builder: (context, box) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: onTap == null
              ? null
              : (d) {
                  final x = d.localPosition.dx / _scale;
                  int? best;
                  for (final (i, n) in phrase.notes.indexed) {
                    if (n.isRest) continue;
                    final away = (_x(n.beat, box.maxWidth) - x).abs();
                    if (best == null ||
                        away < (_x(phrase.notes[best].beat, box.maxWidth) - x).abs()) {
                      best = i;
                    }
                  }
                  if (best != null) onTap!(best);
                },
          child: CustomPaint(
            size: Size(box.maxWidth, height),
            painter: _ReadingPainter(this, context.stage),
          ),
        ),
      ),
    );
  }

  String _spoken() => [
    for (final c in phrase.chords) 'Chord ${c.name}',
    if (phrase.strum case final s?) 'Strum ${s.spoken}',
    for (final n in phrase.notes)
      n.isRest ? 'rest' : '${n.note!.pitchClass.name()}, string ${6 - n.string!} fret ${n.fret}',
  ].join('; ');
}

final class _ReadingPainter extends CustomPainter {
  _ReadingPainter(this.score, this.colors) : super(repaint: score.beat);

  final ReadingScore score;
  final StageColors colors;
  final _texts = <(String, double, int, Color), TextPainter>{};

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(score._scale)
      ..translate(0, -score._top);
    final phrase = score.phrase;
    final staff = score.rows.contains(ScoreRow.staff);
    final tab = score.rows.contains(ScoreRow.tab);
    final strum = score.rows.contains(ScoreRow.strum);
    final now = score.beat.value;
    double x(double b) => score._x(b, size.width);
    final right = size.width / score._scale - 1;
    final ink = ScoreInk(canvas, colors, Spelling.sharps, _texts)
      // Tab lines start after the names of the strings.
      ..lines(tab ? 28 : 0, right, staff: staff, tab: tab);
    final from = strum
        ? 30.0
        : staff
        ? ScoreInk.staffTop
        : ScoreInk.tabTop;
    final to = tab
        ? ScoreInk.tabTop + 5 * ScoreInk.tabGap
        : staff
        ? ScoreInk.staffTop + 4 * ScoreInk.line
        : ScoreInk.countY + 6;
    // Bar lines, one after every bar.
    final bar = Paint()
      ..color = colors.textTertiary
      ..strokeWidth = 1.2;
    const per = ReadingPhrase.beatsPerBar;
    for (var b = per; b <= phrase.beats; b += per) {
      final at = b == phrase.beats ? right : x(b.toDouble()) - (strum ? 7.5 : 10);
      canvas.drawLine(Offset(at, from), Offset(at, to), bar);
    }
    bool sounding(double at, double length) => now != null && now >= at - 1e-6 && now < at + length;

    for (final (i, c) in phrase.chords.indexed) {
      ink.text(
        Offset(x(i * per.toDouble()) - 5, 16),
        c.name,
        19,
        sounding(i * per.toDouble(), per.toDouble()) ? colors.textPrimary : colors.textSecondary,
        weight: 650,
        left: true,
      );
    }
    if (phrase.strum case final p? when strum) {
      for (var i = 0; i < phrase.beats / per; i++) {
        for (final slot in p.slots) {
          final b = i * per + slot.beat;
          final lit = sounding(b, p.slotBeats);
          ink.stroke(
            Offset(x(b), ScoreInk.strumY),
            slot.move,
            lit ? colors.accent : colors.textPrimary,
            big: slot.beat == 0,
          );
          _count(ink, x(b), slot.beat, ScoreInk.countY, lit: lit);
        }
      }
    }
    if (phrase.notes.isNotEmpty) {
      final picked = score.selected == null ? null : phrase.notes[score.selected!];
      ink.notes(
        phrase.notes,
        x,
        staff: staff,
        tab: tab,
        lit: (n) => now == null ? identical(n, picked) : sounding(n.beat, n.beats),
      );
      final y = score._bottom - 8;
      if (score.names) {
        for (final n in phrase.notes) {
          if (n.isRest) continue;
          ink.text(
            Offset(x(n.beat) + 2, y),
            n.note!.pitchClass.name(),
            12,
            (now == null ? identical(n, picked) : sounding(n.beat, n.beats))
                ? colors.accent
                : colors.textSecondary,
            weight: 650,
          );
        }
      }
      if (score.counts) {
        final step = phrase.notes.any((n) => n.beats % 1 != 0) ? 0.5 : 1.0;
        for (var b = 0.0; b < phrase.beats; b += step) {
          _count(ink, x(b) + 2, b % per, y, lit: sounding(b, step));
        }
      }
      ink.clefs(staff: staff, tab: tab);
    }
    if (now != null) {
      canvas.drawLine(
        Offset(x(now.clamp(0, phrase.beats)), math.max(from - 6, score._top + 2)),
        Offset(x(now.clamp(0, phrase.beats)), to + 4),
        Paint()
          ..color = colors.accent.withValues(alpha: 0.85)
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.restore();
  }

  void _count(ScoreInk ink, double x, double beat, double y, {required bool lit}) {
    final whole = beat % 1 == 0;
    ink.text(
      Offset(x, y),
      whole ? '${beat.toInt() + 1}' : '&',
      12,
      lit ? colors.accent : colors.textTertiary,
      weight: whole ? 600 : 400,
    );
  }

  @override
  bool shouldRepaint(_ReadingPainter old) => true;
}

/// One symbol on its own, for a legend.
class ScoreSymbol extends StatelessWidget {
  const ScoreSymbol.note(this.beats, {super.key}) : rest = false, move = null;
  const ScoreSymbol.rest(this.beats, {super.key}) : rest = true, move = null;
  const ScoreSymbol.strum(StrumMove this.move, {super.key}) : beats = 0, rest = false;

  final double beats;
  final bool rest;
  final StrumMove? move;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size(44, 44), painter: _SymbolPainter(this, context.stage));
}

final class _SymbolPainter extends CustomPainter {
  _SymbolPainter(this.symbol, this.colors);

  final ScoreSymbol symbol;
  final StageColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = ScoreInk(canvas, colors, Spelling.sharps, {});
    if (symbol.move case final move?) {
      ink.stroke(size.center(Offset.zero), move, colors.textPrimary, big: true);
      return;
    }
    final note = symbol.rest
        ? MelodyNote(beat: 0, beats: symbol.beats)
        // Fret 2 on the G string sits mid-staff, clear of extra lines.
        : MelodyNote(beat: 0, beats: symbol.beats, string: 3, fret: 2);
    const middle = ScoreInk.staffTop + 2 * ScoreInk.line;
    final drop = symbol.rest || symbol.beats >= 4 ? 0.0 : 4.0;
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(1.3)
      ..translate(-2, -middle + drop);
    ink.notes([note], (_) => 0, tab: false, lit: (_) => false);
  }

  @override
  bool shouldRepaint(_SymbolPainter old) => old.colors != colors;
}
