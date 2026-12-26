import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:fretlight/core/design/theme.dart';
import 'package:fretlight/core/design/tokens.dart';
import 'package:fretlight/core/music/music.dart';
import 'package:fretlight/core/widgets/glass.dart';
import 'package:fretlight/core/widgets/glass_controls.dart';
import 'package:fretlight/features/songs/application/song_transport.dart';
import 'package:fretlight/features/songs/domain/chordpro.dart';
import 'package:fretlight/features/songs/domain/song_timeline.dart';

/// Three ways to look at the same song.
enum SongMode {
  simple('Play along', 'Press play and follow the words and chords.'),
  lesson('Learn it', 'Take it one part at a time.'),
  guitar('3D guitar', 'Watch where each finger goes.');

  SongMode(this.label, this.help);

  final String label;

  /// Shown under the switch, so nobody has to guess what a view is for.
  final String help;
}

/// What the Lesson and 3D views need from the open song.
@immutable
final class SongView {
  const SongView({
    required this.song,
    required this.transport,
    required this.arrangement,
    required this.songTempo,
    required this.sound,
    required this.onPlayPause,
    required this.onLoop,
    required this.onTempo,
    required this.onOptions,
    required this.onMode,
    required this.onOriginalKey,
  });

  final Song song;
  final SongTransport transport;
  final Arrangement arrangement;

  /// As written, whatever tempo it's being played at.
  final int songTempo;
  final bool sound;
  final VoidCallback onPlayPause;
  final ValueChanged<int> onLoop;
  final ValueChanged<int> onTempo;
  final VoidCallback onOptions;
  final ValueChanged<SongMode> onMode;
  final VoidCallback onOriginalKey;

  Chord? shape(SongEvent? e) => e?.chord == null ? null : arrangement.shape(e!.chord!);
  Spelling get spelling => arrangement.spelling(song.key);
  String nameOf(SongEvent? e) => shape(e)?.symbol(spelling) ?? e?.chordText ?? '';

  /// Tab is written for the original fingering: another key moves the notes.
  bool get asWritten => arrangement.transpose == arrangement.capo;
}

/// The song's own speed, and two easier ones to work up from.
class SpeedPills extends StatelessWidget {
  const SpeedPills({required this.bpm, required this.songTempo, required this.onTempo, super.key});

  final int bpm;
  final int songTempo;
  final ValueChanged<int> onTempo;

  static const _speeds = [(0.6, 'Slow'), (0.8, 'Medium'), (1.0, 'Normal')];

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: Space.sm,
    runSpacing: Space.sm,
    children: [
      for (final (rate, label) in _speeds)
        GlassPill(
          label: label,
          selected: bpm == (songTempo * rate).round(),
          semantics: '$label: ${(songTempo * rate).round()} beats per minute',
          onTap: () => onTempo((songTempo * rate).round()),
        ),
    ],
  );
}

class PlayButton extends StatelessWidget {
  const PlayButton({
    required this.playing,
    required this.preparing,
    required this.onTap,
    this.size = 64,
    super.key,
  });

  final bool playing;
  final bool preparing;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.stage;
    return Semantics(
      button: true,
      label: playing ? 'Pause' : 'Play',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: c.primaryFill, shape: BoxShape.circle),
          child: preparing
              ? Padding(
                  padding: EdgeInsets.all(size * 0.31),
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: c.onPrimary),
                )
              : Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: size * 0.53,
                  color: c.onPrimary,
                ),
        ),
      ),
    );
  }
}

/// Beat within the bar: a quiet pulse to count along to.
class BeatDots extends StatelessWidget {
  const BeatDots({required this.beat, required this.beatsPerBar, required this.active, super.key});

  final ValueListenable<double> beat;
  final int beatsPerBar;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = context.stage;
    return ValueListenableBuilder<double>(
      valueListenable: beat,
      builder: (context, b, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < beatsPerBar; i++)
            Container(
              width: 6,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active && (b % beatsPerBar).floor() == i ? c.accent : c.glassBorder,
              ),
            ),
        ],
      ),
    );
  }
}

/// Where you are in the song. Drag to move; it lands on a bar line.
class SongPosition extends StatefulWidget {
  const SongPosition({required this.view, super.key});

  final SongView view;

  @override
  State<SongPosition> createState() => _SongPositionState();
}

class _SongPositionState extends State<SongPosition> {
  /// While dragging, the thumb follows the finger; the song jumps on release.
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final transport = widget.view.transport;
    final beatsPerBar = transport.timeline.beatsPerBar;
    final total = math.max(1, transport.timeline.totalBeats).toDouble();
    final bars = (total / beatsPerBar).ceil();
    return SliderTheme(
      data: _sliderTheme(context),
      child: ValueListenableBuilder<double>(
        valueListenable: transport.beat,
        builder: (context, b, _) {
          final value = (_drag ?? b).clamp(0, total).toDouble();
          final bar = math.min((value / beatsPerBar).floor() + 1, bars);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Bar $bar of $bars', style: _numbers(context)),
              SizedBox(
                height: 28,
                child: Slider(
                  value: value,
                  max: total,
                  semanticFormatterCallback: (v) => 'Bar ${(v / beatsPerBar).floor() + 1} of $bars',
                  onChanged: (v) => setState(() => _drag = v),
                  onChangeEnd: (v) {
                    // Land on a bar line: songs restart on the downbeat.
                    setState(() => _drag = null);
                    transport.seek((v / beatsPerBar).floor() * beatsPerBar.toDouble());
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

TextStyle _numbers(BuildContext context) =>
    context.stageText.caption.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

SliderThemeData _sliderTheme(BuildContext context) {
  final c = context.stage;
  return SliderThemeData(
    trackHeight: 3,
    activeTrackColor: c.textSecondary,
    inactiveTrackColor: c.glassBorder,
    thumbColor: c.primaryFill,
    overlayColor: c.glassFill,
    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
    overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
    // Lines up with the words above it.
    padding: const EdgeInsets.symmetric(horizontal: 7),
    showValueIndicator: ShowValueIndicator.never,
  );
}

/// Play, place and options, floating at the bottom of an open song. The same
/// in every view; [chords] adds what's played now and next.
class SongDock extends StatelessWidget {
  const SongDock({required this.view, this.chords, this.action, super.key});

  final SongView view;
  final Widget? chords;

  /// One more thing to do from here, beside the options.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final transport = view.transport;
    final play = PlayButton(
      playing: transport.playing,
      preparing: transport.preparing,
      onTap: view.onPlayPause,
      size: chords == null ? 52 : 64,
    );
    final options = GlassPill(
      label: 'Options',
      semantics: 'Options: speed, sound, key and capo',
      onTap: view.onOptions,
    );
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          Space.md,
          0,
          Space.md,
          math.max(Space.md, MediaQuery.viewPaddingOf(context).bottom),
        ),
        child: GlassPanel(
          blur: true,
          strong: true,
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.md),
          child: chords == null
              ? Row(
                  children: [
                    play,
                    const SizedBox(width: Space.md),
                    Expanded(child: SongPosition(view: view)),
                    const SizedBox(width: Space.md),
                    if (context.tight)
                      Flexible(
                        child: FittedBox(fit: BoxFit.scaleDown, child: options),
                      )
                    else
                      options,
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(child: chords!),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            play,
                            const SizedBox(height: Space.sm),
                            BeatDots(
                              beat: transport.beat,
                              beatsPerBar: transport.timeline.beatsPerBar,
                              active: transport.playing,
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: Space.xs),
                    SongPosition(view: view),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        options,
                        const SizedBox(width: Space.sm),
                        if (action case final a?)
                          Flexible(
                            child: FittedBox(fit: BoxFit.scaleDown, child: a),
                          ),
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
