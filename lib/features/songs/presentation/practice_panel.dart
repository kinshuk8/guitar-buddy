import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fretlight/core/audio/input/mic_lifecycle.dart';
import 'package:fretlight/core/design/theme.dart';
import 'package:fretlight/core/design/tokens.dart';
import 'package:fretlight/core/widgets/glass.dart';
import 'package:fretlight/core/widgets/glass_controls.dart';
import 'package:fretlight/core/widgets/listening.dart';
import 'package:fretlight/core/widgets/mic_level.dart';
import 'package:fretlight/core/widgets/stage_buttons.dart';
import 'package:fretlight/features/songs/application/strum_practice.dart';
import 'package:fretlight/features/songs/presentation/song_controls.dart';

/// Hits and misses of the pass being played, by beat, for the lane.
Map<double, bool> practiceMarks(StrumPracticeState s, SongView view) {
  final m = s.match ?? s.result?.match;
  final target = s.target;
  if (m == null || target == null || s.strokes.isEmpty) return const {};
  final run = view.transport.run;
  final perPass = s.strokes.length ~/ target.passes;
  // Judge a stroke once its moment, and any delay in hearing it, has passed.
  final elapsed = run == null
      ? double.infinity
      : (view.transport.runSeconds ?? 0) - 0.25 - m.latency;
  var pass = target.passes - 1;
  if (run != null) {
    pass = ((view.transport.runSeconds ?? 0) / (run.span * run.beatSeconds)).floor().clamp(
      0,
      target.passes - 1,
    );
  }
  return {
    for (var i = pass * perPass; i < (pass + 1) * perPass; i++)
      if (m.offsets[i] != null)
        s.strokes[i].beat: true
      else if (s.times[i] < elapsed)
        s.strokes[i].beat: false,
  };
}

/// Strumming to the count, listened to: whether the mic hears you, and how
/// your timing was. It says nothing about the chord or the stroke direction,
/// because it can't tell reliably.
class PracticePanel extends ConsumerWidget {
  const PracticePanel({required this.view, super.key});

  final SongView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(strumPracticeProvider);
    final ctl = ref.read(strumPracticeProvider.notifier);
    final target = s.target;
    if (target == null) return const SizedBox.shrink();
    final t = context.stageText;
    final c = context.stage;
    return ListenWhileVisible(
      onChanged: ({required active}) => unawaited(ctl.setActive(active: active)),
      child: GlassPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(target.label, style: t.heading)),
                GlassIconButton(
                  icon: Icons.close_rounded,
                  semantics: 'Close strumming practice',
                  onTap: ctl.close,
                ),
              ],
            ),
            const SizedBox(height: Space.sm),
            ...switch (s.status) {
              MicStatus.needsPermission => [
                MicBlocked(
                  title: 'Microphone needed',
                  body: 'To hear when you strum. Nothing is recorded.',
                  action: 'Allow microphone',
                  onAction: () => unawaited(ctl.requestPermission()),
                ),
              ],
              MicStatus.permanentlyDenied => [
                MicBlocked(
                  title: 'Microphone is off',
                  body: 'Turn on microphone access for Fretlight in Settings to practise with timing.',
                  action: 'Open Settings',
                  onAction: () => unawaited(ctl.openSettings()),
                ),
              ],
              MicStatus.error => [
                MicBlocked(
                  title: 'The microphone did not start',
                  body: 'Another app may be using it.',
                  action: 'Try again',
                  onAction: () => unawaited(ctl.retry()),
                ),
              ],
              MicStatus.interrupted => [MicPaused(onResume: () => unawaited(ctl.resumeMic()))],
              MicStatus.idle ||
              MicStatus.starting => [Text('Opening the microphone…', style: t.caption)],
              MicStatus.listening => _ready(context, s, ctl),
            },
            if (s.status == MicStatus.listening) ...[
              const SizedBox(height: Space.sm),
              Text(
                'Only your timing is scored, not the chord or stroke direction.',
                style: t.caption.copyWith(color: c.textTertiary),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _ready(BuildContext context, StrumPracticeState s, StrumPracticeController ctl) {
    final t = context.stageText;
    final c = context.stage;
    final running = s.run != null || s.starting;
    return [
      const Align(alignment: Alignment.centerLeft, child: MicLevelMeter()),
      const SizedBox(height: Space.md),
      if (running) ...[
        ValueListenableBuilder<int?>(
          valueListenable: view.transport.countIn,
          builder: (context, left, _) => Semantics(
            liveRegion: true,
            child: Text(
              s.starting
                  ? 'Get ready…'
                  : left != null
                  ? 'Starts in $left. Listen, don’t play yet.'
                  : s.heard == 0
                  ? 'Now strum'
                  : '${s.match?.hits ?? 0} in time so far',
              style: t.heading,
            ),
          ),
        ),
        if (s.clickHeard)
          Text(
            'Your microphone can hear the click, so it was turned off.',
            style: t.caption.copyWith(color: c.sharp),
          ),
        const SizedBox(height: Space.md),
        StageButton.glass(
          label: 'Stop',
          icon: Icons.stop_rounded,
          expand: true,
          onPressed: ctl.stop,
        ),
      ] else ...[
        if (s.result case final r?) ...[
          _Result(result: r, state: s),
          const SizedBox(height: Space.md),
        ],
        SpeedPills(bpm: view.transport.bpm, songTempo: view.songTempo, onTempo: view.onTempo),
        const SizedBox(height: Space.md),
        StageButton(
          label: s.result == null ? 'Count me in' : 'Again',
          icon: Icons.play_arrow_rounded,
          expand: true,
          onPressed: () => unawaited(ctl.start(view.transport)),
        ),
        const SizedBox(height: Space.sm),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('I’m wearing headphones', style: t.body),
                  Text(
                    s.headphones
                        ? 'The click keeps going while you play.'
                        : 'Off: the click counts you in, then stops, so it isn’t mistaken for you.',
                    style: t.caption.copyWith(color: c.textTertiary),
                  ),
                ],
              ),
            ),
            Switch.adaptive(
              value: s.headphones,
              activeTrackColor: c.textSecondary,
              onChanged: (v) => ctl.setHeadphones(on: v),
            ),
          ],
        ),
        if (!view.transport.content.sections.any(
          (x) => x.strum != null && x.start < s.target!.to && x.end > s.target!.from,
        ))
          Text(
            'This song has no strum pattern. You’ll practise one strum per beat instead.',
            style: t.caption,
          )
        else if (view.transport.content.suggestsStrumming)
          Text('This is a suggested strum, not an official one.', style: t.caption),
      ],
    ];
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.result, required this.state});

  final PracticeResult result;
  final StrumPracticeState state;

  @override
  Widget build(BuildContext context) {
    final t = context.stageText;
    final c = context.stage;
    final r = result;
    final notes = [
      if (r.heard == 0)
        'No strums came through. Check the level above while you play, and move closer.'
      else ...[
        if (r.changes case final n?) '${r.changeHits} of $n chord changes landed on the beat.',
        if (r.drift case final d? when d < -0.02) 'You sped up as you went.',
        if (r.drift case final d? when d > 0.02) 'You slowed down as you went.',
        if (r.match.extras > r.strokes ~/ 6)
          '${r.match.extras} extra strums were heard between the beats.',
        if (r.match.spread case final s? when r.match.hits > 1)
          'Your strums landed within about ${(s * 1000).round()} ms of the beat.',
        if (!state.latencyMeasured)
          'The count-in was not heard, so a constant lead or lag is not counted, only steadiness.',
      ],
    ];
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${r.match.hits} of ${r.strokes} strums in time', style: t.title),
          for (final n in notes)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Text(n, style: t.caption.copyWith(color: c.textSecondary)),
            ),
        ],
      ),
    );
  }
}
