import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fretlight/core/design/motion.dart';
import 'package:fretlight/core/design/theme.dart';
import 'package:fretlight/core/design/tokens.dart';
import 'package:fretlight/core/music/music.dart';
import 'package:fretlight/core/storage/local_store.dart';
import 'package:fretlight/core/widgets/glass.dart';
import 'package:fretlight/core/widgets/glass_controls.dart';
import 'package:fretlight/core/widgets/stage_buttons.dart';
import 'package:fretlight/features/chords/application/chord_library_provider.dart';
import 'package:fretlight/features/chords/application/chord_player.dart';
import 'package:fretlight/features/guitar3d/domain/chord_transition.dart';
import 'package:fretlight/features/guitar3d/domain/guitar_model.dart';
import 'package:fretlight/features/guitar3d/domain/hand_pose.dart';
import 'package:fretlight/features/guitar3d/domain/voicing_finder.dart';
import 'package:fretlight/features/guitar3d/presentation/frame_watch.dart';
import 'package:fretlight/features/guitar3d/render/flat_neck_painter.dart';
import 'package:fretlight/features/guitar3d/render/guitar_meshes.dart';
import 'package:fretlight/features/guitar3d/render/guitar_painter.dart';
import 'package:fretlight/features/guitar3d/render/hand_skin.dart';
import 'package:fretlight/features/guitar3d/render/scene3d.dart';
import 'package:fretlight/features/settings/application/appearance.dart';
import 'package:fretlight/features/songs/application/strum_practice.dart';
import 'package:fretlight/features/songs/domain/lesson_content.dart';
import 'package:fretlight/features/songs/presentation/lesson_view.dart';
import 'package:fretlight/features/songs/presentation/practice_panel.dart';
import 'package:fretlight/features/songs/presentation/score_lane.dart';
import 'package:fretlight/features/songs/presentation/song_controls.dart';
import 'package:fretlight/features/tuner/application/tuner_controller.dart';

/// The hand on the neck: how to get from this chord to the next.
///
/// Stopped, it walks through the change step by step. Playing or practising,
/// the same hand follows the song's own clock.
class GuitarView extends ConsumerStatefulWidget {
  const GuitarView({required this.view, super.key});

  final SongView view;

  @override
  ConsumerState<GuitarView> createState() => _GuitarViewState();
}

class _GuitarViewState extends ConsumerState<GuitarView> with TickerProviderStateMixin {
  static const _flatKey = 'guitar3d.flat';
  static const _modelKey = 'guitar3d.model';

  late final _walk = AnimationController(vsync: this);
  late final _ring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
    value: 1,
  );
  late GuitarMeshes _meshes = GuitarMeshes(
    GuitarModel.byId(ref.read(localStoreProvider).setting(_modelKey)),
  );
  final _shapes = <(Chord, String), Voicing?>{};
  final _watch = FrameWatch();

  int _step = 0;
  bool _walking = false;
  bool _loop = false;
  Timer? _hold;

  /// Null follows the system's reduced-motion setting.
  late bool? _flatChoice = switch (ref.read(localStoreProvider).setting(_flatKey)) {
    'true' => true,
    'false' => false,
    _ => null,
  };
  bool _tooSlow = false;

  // How the learner turned the guitar, on top of the framing camera.
  double _yaw = 0;
  double _pitch = _basePitch;
  double _zoom = 1;
  double _zoomStart = 1;
  static const _basePitch = 0.95;

  SongView get _view => widget.view;
  bool get _following => _view.transport.playing || _view.transport.run != null;

  @override
  void initState() {
    super.initState();
    if (!HandSkin.isReady) {
      unawaited(
        HandSkin.prepare().then((_) {
          if (mounted) setState(() {});
        }),
      );
    }
    // Debug builds are slow by nature; judge only what people run.
    if (!kDebugMode) SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  @override
  void dispose() {
    if (!kDebugMode) SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _hold?.cancel();
    _walk.dispose();
    _ring.dispose();
    super.dispose();
  }

  void _onTimings(List<FrameTiming> timings) {
    if (_flat || !(_following || _walk.isAnimating)) return;
    for (final t in timings) {
      if (_watch.add(t.buildDuration + t.rasterDuration) && mounted) {
        setState(() => _tooSlow = true);
        return;
      }
    }
  }

  bool get _flat => _flatChoice ?? (_tooSlow || Motion.of(context).reduced);

  void _setFlat(bool flat) {
    ref.read(localStoreProvider).setSetting(_flatKey, '$flat');
    _watch.reset();
    setState(() => _flatChoice = flat);
  }

  /// The shape for a chord on the guitar as it's tuned; null if there is no
  /// playable one.
  Voicing? _shape(Chord chord, Tuning tuning) => _shapes.putIfAbsent(
    (chord, tuning.id),
    () => VoicingFinder.find(
      chord,
      tuning,
      library: ref.read(chordLibraryProvider).value?.byChord(chord)?.voicings ?? const [],
    ),
  );

  // ---- The step-by-step walk ----

  void _goTo(ChordTransition change, int step, {bool auto = false}) {
    _hold?.cancel();
    if (!auto) _walking = false;
    final kind = change.steps[step].kind;
    final to = HandPose.after(kind);
    final distance = (to - _walk.value).abs();
    final ms = Motion.of(context).reduced ? 0 : (distance * 3200).round();
    setState(() => _step = step);
    if (ms == 0) {
      _walk.value = to;
    } else {
      _walk.animateTo(to, duration: Duration(milliseconds: ms));
    }
    if (kind == StepKind.hold || kind == StepKind.strum) {
      _sound(kind == StepKind.hold ? change.from : change.to);
    }
    if (!auto) return;
    // Long enough to read, and to do it along.
    _hold = Timer(Duration(milliseconds: ms + (kind == StepKind.travel ? 1700 : 1500)), () {
      if (!mounted || !_walking) return;
      if (step + 1 < change.steps.length) {
        _goTo(change, step + 1, auto: true);
      } else if (_loop) {
        _walk.value = 0;
        _goTo(change, 0, auto: true);
      } else {
        setState(() => _walking = false);
      }
    });
  }

  void _playWalk(ChordTransition change) {
    if (_walking) {
      _hold?.cancel();
      setState(() => _walking = false);
      return;
    }
    _walking = true;
    final again = _step == change.steps.length - 1;
    if (again) _walk.value = 0;
    _goTo(change, again ? 0 : _step, auto: true);
  }

  void _stopWalk() {
    _hold?.cancel();
    _walking = false;
    _step = 0;
    _walk.value = 0;
  }

  void _sound(Voicing v) {
    if (!_view.sound) return;
    final capo = _view.arrangement.capo;
    final tuning = ref.read(tunerProvider).tuning;
    unawaited(
      ref
          .read(chordPlayerProvider)
          .strum(
            capo == 0
                ? v
                : Voicing(
                    frets: [for (final f in v.frets) f == null ? null : f + capo],
                    fingers: v.fingers,
                    tuning: v.tuning,
                  ),
            tuning: tuning,
          ),
    );
    if (!Motion.of(context).reduced) _ring.forward(from: 0);
  }

  // ---- Following the song ----

  /// How far into the change the hand is at [beat]: it moves within the last
  /// beat before the new chord and has landed when the chord is due.
  static double progress(double beat, double changeAt) => (1 - (changeAt - beat)).clamp(0, 1);

  List<double> _shake(List<int?> frets, double beat) {
    if (Motion.of(context).reduced) return const [0, 0, 0, 0, 0, 0];
    double level;
    if (_following) {
      if (_view.transport.countIn.value != null) return const [0, 0, 0, 0, 0, 0];
      final e = _view.transport.current;
      if (e == null) return const [0, 0, 0, 0, 0, 0];
      final last = _view.transport.content
          .strokes(
            e.startBeat,
            beat + 1e-6,
            fallback: StrumBar.everyBeat(_view.transport.timeline.beatsPerBar),
          )
          .where((s) => s.move != StrumMove.rest)
          .lastOrNull;
      if (last == null) return const [0, 0, 0, 0, 0, 0];
      level = math.exp(-(beat - last.beat) * 60 / _view.transport.bpm * 3.2);
    } else {
      level = _ring.isAnimating ? math.exp(-_ring.value * 4.5) : 0;
    }
    return [for (var s = 0; s < 6; s++) frets[s] == null ? 0 : level];
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(chordLibraryProvider);
    final practice = ref.watch(strumPracticeProvider);
    final running = practice.run != null || practice.starting;
    final tuning = ref.watch(tunerProvider.select((s) => s.tuning));
    final leftHanded = ref.watch(appearanceProvider.select((a) => a.leftHanded));
    final transport = _view.transport;
    final now = transport.current;
    final next = transport.change;
    final fromChord = _view.shape(now);
    final toChord = _view.shape(next?.to);
    final library = ref.read(chordLibraryProvider).value;
    final from = fromChord == null || library == null ? null : _shape(fromChord, tuning);
    final to = toChord == null || library == null ? null : _shape(toChord, tuning);
    final t = context.stageText;

    if (from == null || (toChord != null && to == null)) {
      final name = from == null ? _view.nameOf(now) : _view.nameOf(next?.to);
      return Stack(
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, lessonBottomPadding),
              child: Text(
                library == null
                    ? 'Loading shapes…'
                    : tuning.id == Tuning.standard.id
                    ? 'There is no shape for $name yet.'
                    : 'There is no easy shape for $name in ${tuning.name}. '
                          'Choose standard tuning in the tuner to see one.',
                style: t.bodySecondary,
                textAlign: TextAlign.center,
              ),
            ),
          ),
          SongDock(view: _view),
        ],
      );
    }
    final change = ChordTransition(
      from: from,
      to: to ?? from,
      fromName: _view.nameOf(now),
      toName: _view.nameOf(next?.to ?? now),
    );
    // Another change on show: start its walk from the top.
    final id = (fromChord, toChord, tuning.id);
    if (id != _shown || (_following && (_walking || _step != 0))) {
      _shown = id;
      _stopWalk();
    }
    final step = change.steps[_step.clamp(0, change.steps.length - 1)];
    final notes = [for (final n in tuning.strings) n.pitchClass.name()];

    final lane = ValueListenableBuilder<double>(
      valueListenable: transport.beat,
      builder: (context, _, _) => ScoreLane(
        view: _view,
        melody: false,
        locked: running,
        marks: practiceMarks(practice, _view),
        fallback: practice.target == null
            ? null
            : StrumBar.everyBeat(transport.timeline.beatsPerBar),
      ),
    );

    return Stack(
      children: [
        Column(
          children: [
            _stage(context, change, next?.at, step, notes, leftHanded),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.sm,
                  Space.gutter,
                  lessonBottomPadding,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (practice.target != null) ...[
                      lane,
                      const SizedBox(height: Space.md),
                      PracticePanel(view: _view),
                    ] else ...[
                      if (_following) ...[
                        _nowNext(context, change, next?.at),
                        const SizedBox(height: Space.sm),
                        lane,
                      ] else
                        _steps(context, change, step),
                      const SizedBox(height: Space.md),
                      _changes(context),
                      if (changeTarget(_view) case final target?)
                        StageButton.glass(
                          label: 'Try it yourself',
                          icon: Icons.mic_rounded,
                          expand: true,
                          onPressed: () {
                            _stopWalk();
                            transport.pause();
                            ref.read(strumPracticeProvider.notifier).choose(target);
                          },
                        ),
                      _notes(context),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
        if (practice.target == null) SongDock(view: _view),
      ],
    );
  }

  Object? _shown;

  Widget _stage(
    BuildContext context,
    ChordTransition change,
    double? changeAt,
    TransitionStep step,
    List<String> notes,
    bool leftHanded,
  ) {
    final c = context.stage;
    final base = cameraFor(change, _meshes.model, mirrored: leftHanded);
    final flat = _flat;
    final turned = _yaw != 0 || _pitch != _basePitch || _zoom != 1;
    return Semantics(
      label:
          '${change.fromName} to ${change.toName}, '
          '${flat ? 'flat view' : '3D view'}. ${step.title}. ${step.detail}',
      child: SizedBox(
        height: 248,
        child: Stack(
          children: [
            Positioned.fill(
              child: ExcludeSemantics(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onScaleStart: flat ? null : (_) => _zoomStart = _zoom,
                  onScaleUpdate: flat
                      ? null
                      : (d) => setState(() {
                          final side = leftHanded ? 1 : -1;
                          _yaw = (_yaw + side * d.focalPointDelta.dx * 0.006).clamp(-0.7, 0.7);
                          // Never under the neck: the fingers would be hidden.
                          _pitch = (_pitch + d.focalPointDelta.dy * 0.006).clamp(0.5, 1.5);
                          _zoom = (_zoomStart * d.scale).clamp(0.22, 1.8);
                        }),
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_walk, _ring, _view.transport.beat]),
                    builder: (context, _) {
                      final beat = _view.transport.beat.value;
                      final t = _following
                          ? (changeAt == null ? 0.0 : progress(beat, changeAt))
                          : _walk.value;
                      final frets = t < HandPose.stageTravel ? change.from.frets : change.to.frets;
                      final frame = GuitarFrame(
                        change: change,
                        t: t,
                        focus: _following ? const {} : step.fingers,
                        shake: _shake(frets, beat),
                        time: _following ? beat * 60 / _view.transport.bpm : _ring.value * 1.4,
                      );
                      return CustomPaint(
                        size: Size.infinite,
                        painter: flat
                            ? FlatNeckPainter(
                                model: _meshes.model,
                                frame: frame,
                                colors: c,
                                openNotes: notes,
                                mirrored: leftHanded,
                              )
                            : GuitarPainter(
                                showHand: HandSkin.isReady,
                                meshes: _meshes,
                                camera: OrbitCamera(
                                  target: base.target,
                                  distance: base.distance / _zoom,
                                  yaw: _yaw,
                                  pitch: _pitch,
                                  mirrored: leftHanded,
                                ),
                                frame: frame,
                                colors: c,
                                openNotes: notes,
                              ),
                      );
                    },
                  ),
                ),
              ),
            ),
            if (!flat && turned)
              Positioned(
                // Above the headstock: the one corner without labels or hand.
                left: leftHanded ? null : Space.gutter,
                right: leftHanded ? Space.gutter : null,
                top: 0,
                child: GlassPill(
                  label: 'Reset',
                  semantics: 'Reset the camera',
                  onTap: () => setState(() {
                    _yaw = 0;
                    _pitch = _basePitch;
                    _zoom = 1;
                  }),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _steps(BuildContext context, ChordTransition change, TransitionStep step) {
    final t = context.stageText;
    final last = change.steps.length - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                // Room for the longest step, so the buttons below don't jump.
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 84),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(step.title, style: t.heading),
                      Text(step.detail, style: t.caption),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: Space.sm),
            _viewButton(context),
          ],
        ),
        const SizedBox(height: Space.sm),
        StageButton(
          label: _walking
              ? 'Stop'
              : _step == last
              ? 'Show me again'
              : 'Show me how',
          icon: _walking ? Icons.stop_rounded : Icons.play_arrow_rounded,
          expand: true,
          onPressed: () => _playWalk(change),
        ),
        const SizedBox(height: Space.sm),
        Row(
          children: [
            Expanded(
              child: StageButton.glass(
                label: 'Previous step',
                expand: true,
                onPressed: _step == 0 ? null : () => _goTo(change, _step - 1),
              ),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: StageButton.glass(
                label: 'Next step',
                expand: true,
                onPressed: _step == last ? null : () => _goTo(change, _step + 1),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _nowNext(BuildContext context, ChordTransition change, double? at) {
    final t = context.stageText;
    final c = context.stage;
    final stays = change.role(FingerRole.planted).map((m) => m.finger).toList();
    return ValueListenableBuilder<double>(
      valueListenable: _view.transport.beat,
      builder: (context, beat, _) => Row(
        children: [
          Text(change.fromName, style: t.title),
          const SizedBox(width: Space.lg),
          if (at != null)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Next ${change.toName} in ${math.max(1, (at - beat).ceil())}',
                    style: t.heading.copyWith(color: at - beat <= 1 ? c.accent : c.textSecondary),
                  ),
                  if (stays.isNotEmpty)
                    Text(
                      'Keep ${stays.length == 1 ? 'finger' : 'fingers'} ${stays.join(' and ')} down',
                      style: t.caption,
                    ),
                ],
              ),
            )
          else
            const Spacer(),
          _viewButton(context),
        ],
      ),
    );
  }

  /// Every different change in the song; tapping one goes to where it is.
  Widget _changes(BuildContext context) {
    final events = _view.transport.timeline.events;
    final seen = <(Chord, Chord)>{};
    final change = _view.transport.change;
    final pills = <Widget>[];
    for (var i = 0; i + 1 < events.length; i++) {
      final a = events[i];
      final b = events[i + 1];
      if (a.chord == null || b.chord == null || a.chord == b.chord) continue;
      if (!seen.add((a.chord!, b.chord!))) continue;
      final selected = change?.from.chord == a.chord && change?.to.chord == b.chord;
      pills.add(
        GlassPill(
          label: '${_view.nameOf(a)} to ${_view.nameOf(b)}',
          selected: selected,
          semantics: 'Change from ${_view.nameOf(a)} to ${_view.nameOf(b)}',
          onTap: () {
            // A loop elsewhere would pull the position back out.
            final loop = _view.transport.loop;
            if (loop != null && (a.startBeat < loop.$1 || b.endBeat > loop.$2)) {
              _view.transport.loopOver(null);
            }
            _view.transport.seek(a.startBeat);
          },
        ),
      );
    }
    if (pills.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Wrap(spacing: Space.sm, runSpacing: Space.sm, children: pills),
    );
  }

  Widget _viewButton(BuildContext context) => GlassPill(
    label: 'View',
    semantics: 'View: 3D or flat, and which guitar',
    onTap: () => unawaited(_viewSettings(context)),
  );

  /// Only what you need to know: why it's flat, and where to count from.
  Widget _notes(BuildContext context) {
    final t = context.stageText;
    final lines = [
      if (_flatChoice == null && _flat)
        _tooSlow
            ? 'Showing the flat view because 3D was not smooth on this phone.'
            : 'Showing the flat view because Reduce Motion is on.',
      if (_view.arrangement.capo > 0)
        'Capo on fret ${_view.arrangement.capo}: count these frets from the capo.',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.only(top: Space.md),
            child: Text(l, style: t.caption),
          ),
      ],
    );
  }

  Future<void> _viewSettings(BuildContext context) => showGlassSheet<void>(
    context,
    builder: (sheet) {
      final t = sheet.stageText;
      final c = sheet.stage;
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.gutter, Space.lg, Space.gutter, Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: Text('View', style: t.title)),
            const SizedBox(height: Space.md),
            StageSegmented<bool>(
              options: const [false, true],
              selected: _flat,
              labelOf: (flat) => flat ? 'Flat' : '3D',
              onChanged: (flat) {
                _setFlat(flat);
                Navigator.of(sheet).pop();
              },
            ),
            const SizedBox(height: Space.sm),
            StatefulBuilder(
              builder: (context, setSheet) => MergeSemantics(
                child: Row(
                  children: [
                    Expanded(child: Text('Repeat “Show me how”', style: t.body)),
                    Switch.adaptive(
                      value: _loop,
                      activeTrackColor: c.textSecondary,
                      onChanged: (v) {
                        setState(() => _loop = v);
                        setSheet(() {});
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SectionLabel('Guitar'),
            for (final g in GuitarModel.all)
              Semantics(
                button: g.ready,
                enabled: g.ready,
                selected: g == _meshes.model,
                label: g.ready ? g.name : '${g.name}, not available yet',
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: !g.ready
                      ? null
                      : () {
                          ref.read(localStoreProvider).setSetting(_modelKey, g.id);
                          setState(() => _meshes = GuitarMeshes(g));
                          Navigator.of(sheet).pop();
                        },
                  child: SizedBox(
                    height: Space.touchTarget,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            g.name,
                            style: t.body.copyWith(color: g.ready ? null : c.textTertiary),
                          ),
                        ),
                        if (!g.ready)
                          Text(
                            'Not available yet',
                            style: t.caption.copyWith(color: c.textTertiary),
                          )
                        else if (g == _meshes.model)
                          Icon(Icons.check_rounded, color: c.textPrimary, size: 20),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
