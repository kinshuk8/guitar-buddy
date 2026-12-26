import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fretlight/core/design/motion.dart';
import 'package:fretlight/core/design/theme.dart';
import 'package:fretlight/core/design/tokens.dart';
import 'package:fretlight/core/music/music.dart';
import 'package:fretlight/core/painting/chord_diagram.dart';
import 'package:fretlight/core/storage/local_store.dart';
import 'package:fretlight/core/widgets/glass.dart';
import 'package:fretlight/core/widgets/glass_controls.dart';
import 'package:fretlight/core/widgets/music_text.dart';
import 'package:fretlight/core/widgets/screen_header.dart';
import 'package:fretlight/core/widgets/stage_buttons.dart';
import 'package:fretlight/features/chords/application/chord_library_provider.dart';
import 'package:fretlight/features/chords/application/chord_player.dart';
import 'package:fretlight/features/guitar3d/presentation/guitar_view.dart';
import 'package:fretlight/features/learn/application/lesson_controller.dart';
import 'package:fretlight/features/practice/application/practice_controller.dart';
import 'package:fretlight/features/practice/presentation/practice_screen.dart';
import 'package:fretlight/features/settings/application/appearance.dart';
import 'package:fretlight/features/songs/application/song_transport.dart';
import 'package:fretlight/features/songs/application/songs_controller.dart';
import 'package:fretlight/features/songs/application/strum_practice.dart';
import 'package:fretlight/features/songs/domain/backing.dart';
import 'package:fretlight/features/songs/domain/chordpro.dart';
import 'package:fretlight/features/songs/domain/lesson_content.dart';
import 'package:fretlight/features/songs/domain/song_timeline.dart';
import 'package:fretlight/features/songs/presentation/lesson_view.dart';
import 'package:fretlight/features/songs/presentation/song_controls.dart';
import 'package:fretlight/features/songs/presentation/songs_screen.dart';
import 'package:fretlight/features/tuner/presentation/tuner_button.dart';
import 'package:go_router/go_router.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

class PlayAlongScreen extends ConsumerWidget {
  const PlayAlongScreen({required this.id, this.mode, super.key});

  final String id;

  /// Opens in this view; otherwise in the one last used.
  final SongMode? mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(songsProvider).value;
    final entry = songs?.where((e) => e.id == id).firstOrNull;
    return SafeArea(
      bottom: false,
      child: switch ((songs, entry)) {
        (null, _) => const Center(child: CircularProgressIndicator.adaptive(strokeWidth: 2)),
        (_, null) => Center(
          child: EmptyState(
            message: 'This song is no longer here.',
            action: 'Back to songs',
            onAction: () => context.go('/songs'),
          ),
        ),
        (_, final SongEntry e) => _Player(key: ValueKey(e.source), entry: e, mode: mode),
      },
    );
  }
}

class _Player extends ConsumerStatefulWidget {
  const _Player({required this.entry, this.mode, super.key});

  final SongEntry entry;
  final SongMode? mode;

  @override
  ConsumerState<_Player> createState() => _PlayerState();
}

class _PlayerState extends ConsumerState<_Player> with SingleTickerProviderStateMixin {
  static const _keepAwakeKey = 'songs.keepAwake';
  static const _soundKey = 'songs.sound';
  static const _patternKey = 'songs.pattern';
  static const _clickKey = 'songs.click';
  static const _modeKey = 'songs.mode';

  late final Song _song = widget.entry.song;
  late final SongTimeline _timeline = SongTimeline.of(_song);
  late SongPrefs _prefs = ref.read(songsProvider.notifier).prefs(widget.entry.id, _song);
  late final SongTransport _transport;
  late SongMode _mode;
  final _scroll = ScrollController();
  final _lineKeys = <(int, int), GlobalKey>{};

  @override
  void initState() {
    super.initState();
    _mode =
        widget.mode ??
        SongMode.values.asNameMap()[ref.read(localStoreProvider).setting(_modeKey)] ??
        SongMode.simple;
    _transport = SongTransport(
      vsync: this,
      content: LessonContent.of(_song, _timeline),
      // Read once: dispose must stop audio without touching providers.
      out: ref.read(audioOutputProvider),
      now: ref.read(lessonClockProvider),
      plan: _soundPlan,
      bpm: _tempo,
    )..addListener(_onTransport);
    // After the frame: providers can't change while the tree is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(recentSongsProvider.notifier).opened(widget.entry.id);
    });
  }

  @override
  void dispose() {
    _transport
      ..removeListener(_onTransport)
      ..dispose();
    _scroll.dispose();
    unawaited(_setAwake(on: false));
    super.dispose();
  }

  bool get _sound => ref.read(localStoreProvider).setting(_soundKey) != 'false';
  StrumPattern get _pattern =>
      StrumPattern.values.asNameMap()[ref.read(localStoreProvider).setting(_patternKey)] ??
      StrumPattern.bar;
  bool get _click => ref.read(localStoreProvider).setting(_clickKey) == 'true';

  int get _tempo => _prefs.tempo ?? _song.tempo ?? 90;
  Arrangement get _arrangement => _prefs.arrangement;

  int _shownIndex = 0;
  bool _awake = false;

  void _onTransport() {
    setState(() {});
    final busy = _transport.playing || _transport.run != null;
    if (busy != _awake) {
      _awake = busy;
      unawaited(_setAwake(on: busy && _keepAwake));
    }
    if (_transport.index != _shownIndex) {
      _shownIndex = _transport.index;
      _follow();
    }
  }

  /// Keeps the current line in the upper third, where the eye is.
  void _follow() {
    final e = _transport.current;
    if (e == null) return;
    final ctx = _lineKeys[(e.section, e.line)]?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.3,
      duration: Motion.of(context).standard,
      curve: MotionTokens.move,
    );
  }

  /// Whether the guitar part plays the song's strum, not the chosen style.
  bool get _followsArrows {
    final content = _transport.content;
    return content.hasStrumming && (!content.suggestsStrumming || _mode != SongMode.simple);
  }

  Future<SoundPlan> _soundPlan() async {
    if (!_sound) return const SoundPlan(events: [], on: false);
    final arrangement = _arrangement;
    final pattern = _pattern;
    final click = _click;
    final library = await ref.read(chordLibraryProvider.future);
    // Where the sheet says how to strum, the guitar part does too. A suggested
    // strum is heard where its arrows are shown; Play along keeps the player's
    // own choice.
    final written = {
      for (final s in _transport.content.sections)
        if (s.strum case final bar? when !s.suggested || _mode != SongMode.simple)
          s.index: [
            for (final x in bar.strokes)
              (
                x.beat,
                x.move == StrumMove.down,
                x.beat == 0
                    ? 1.0
                    : x.move == StrumMove.down
                    ? 0.75
                    : 0.55,
              ),
          ],
    };
    return SoundPlan(
      pattern: pattern,
      click: click,
      events: [
        for (final e in _timeline.events)
          BackingEvent(
            startBeat: e.startBeat,
            beats: e.beats,
            strokes: written[e.section],
            // Sound is the transposed chord; the capo changes shapes, not pitch.
            frets: e.chord == null
                ? null
                : library.byChord(e.chord!.transpose(arrangement.transpose))?.voicings.first.frets,
          ),
      ],
    );
  }

  void _playPause() {
    if (!_transport.playing) unawaited(HapticFeedback.lightImpact());
    ref.read(strumPracticeProvider.notifier).stop();
    _transport.toggle();
  }

  void _toggleLoop(int section) {
    if (_timeline.sectionSpan(section) == null) return;
    unawaited(HapticFeedback.selectionClick());
    ref.read(strumPracticeProvider.notifier).stop();
    _transport.loopOver(_transport.loopSection == section ? null : section);
  }

  void _setMode(SongMode mode) {
    if (mode == _mode) return;
    // Song, place, tempo and loop belong to the transport: nothing to carry.
    if (mode == SongMode.simple) ref.read(strumPracticeProvider.notifier).close();
    ref.read(localStoreProvider).setSetting(_modeKey, mode.name);
    final arrows = _mode != SongMode.simple;
    setState(() => _mode = mode);
    if (_transport.content.suggestsStrumming && arrows != (mode != SongMode.simple)) {
      _transport.resound();
    }
    if (mode == SongMode.simple) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _follow();
      });
    }
  }

  void _practise() {
    _transport.pause();
    final events = _timeline.events.where((e) => e.chord != null).toList();
    if (events.isEmpty) return;
    startPractice(
      context,
      ref,
      PracticePlan(
        title: _song.title,
        // The mic hears what sounds: transposed, capo or not.
        sounding: [for (final e in events) e.chord!.transpose(_arrangement.transpose)],
        capo: _arrangement.capo,
        lines: [for (final e in events) _song.sections[e.section].lines[e.line].lyrics],
      ),
    );
  }

  bool get _keepAwake => ref.read(localStoreProvider).setting(_keepAwakeKey) != 'false';

  Future<void> _setAwake({required bool on}) async {
    try {
      await (on ? WakelockPlus.enable() : WakelockPlus.disable());
    } on Object {
      // Not available (tests, some desktops): the screen just sleeps as usual.
    }
  }

  void _savePrefs(SongPrefs p) {
    ref.read(strumPracticeProvider.notifier).stop();
    final sameSound = p.arrangement.transpose == _arrangement.transpose;
    setState(() => _prefs = p);
    ref.read(songsProvider.notifier).savePrefs(widget.entry.id, p);
    // A new tempo restarts the sound by itself.
    if (_tempo != _transport.bpm) {
      _transport.setBpm(_tempo);
    } else if (!sameSound) {
      _transport.resound();
    }
  }

  void _setTempo(int bpm) =>
      _savePrefs(SongPrefs(arrangement: _arrangement, tempo: bpm.clamp(30, 240)));

  void _toggleSound() {
    ref.read(localStoreProvider).setSetting(_soundKey, '${!_sound}');
    setState(() {});
    _transport.resound();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.stageText;
    // Kept alive across Lesson and 3D so a chosen exercise survives the switch.
    ref.listen(strumPracticeProvider.select((s) => s.target), (_, _) {});
    final view = SongView(
      song: _song,
      transport: _transport,
      arrangement: _arrangement,
      songTempo: _song.tempo ?? 90,
      sound: _sound,
      onPlayPause: _playPause,
      onLoop: _toggleLoop,
      onTempo: _setTempo,
      onOptions: () => unawaited(_showOptions(context)),
      onMode: _setMode,
      onOriginalKey: () => _savePrefs(SongPrefs(tempo: _prefs.tempo)),
    );
    final subtitle = [
      if (_arrangement.soundingKey(_song.key) case final k?) 'Key of ${k.symbol()}',
      if (_arrangement.capo > 0) 'capo on fret ${_arrangement.capo}',
    ].join(', ');

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, Space.sm),
          child: Row(
            children: [
              GlassIconButton(
                icon: Icons.arrow_back_ios_new_rounded,
                semantics: 'Back',
                onTap: () => context.pop(),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        _song.title,
                        style: t.heading,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        style: t.caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              const TunerButton(),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, Space.sm),
          child: StageSegmented<SongMode>(
            options: SongMode.values,
            selected: _mode,
            labelOf: (m) => m.label,
            onChanged: _setMode,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, Space.md),
          child: Text(_mode.help, style: t.caption, textAlign: TextAlign.center),
        ),
        Expanded(
          child: switch (_mode) {
            SongMode.simple => _simple(context, view),
            SongMode.lesson => LessonView(view: view),
            SongMode.guitar => GuitarView(view: view),
          },
        ),
      ],
    );
  }

  /// The chord sheet with its dock: the song as it has always been.
  Widget _simple(BuildContext context, SongView view) => Stack(
    children: [
      SingleChildScrollView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.gutter, 340),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (si, section) in _song.sections.indexed)
              _Section(
                section: section,
                index: si,
                looping: _transport.loopSection == si,
                canLoop: _timeline.sectionSpan(si) != null,
                onLabelTap: () => _toggleLoop(si),
                current: _transport.current,
                display: (text) => _arrangement.display(text, _song.key),
                keyFor: (li) => _lineKeys.putIfAbsent((si, li), GlobalKey.new),
                onLineTap: (li) {
                  final e = _timeline.events.where((e) => e.section == si && e.line == li);
                  if (e.isNotEmpty) _transport.seek(e.first.startBeat);
                },
              ),
          ],
        ),
      ),
      SongDock(
        view: view,
        chords: _NowNext(view: view),
        action: GlassPill(
          label: 'Wait for me',
          icon: context.tight ? null : Icons.hearing_rounded,
          semantics: 'Wait for me: the song waits until it hears each chord',
          onTap: _practise,
        ),
      ),
    ],
  );

  Future<void> _showOptions(BuildContext context) {
    var more = false;
    return showGlassSheet<void>(
      context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          // Each change reads the *current* arrangement when tapped, so two
          // quick taps before a rebuild add up instead of repeating.
          void change({int transpose = 0, int capo = 0, int tempo = 0, int? setCapo}) {
            final now = _arrangement;
            _savePrefs(
              SongPrefs(
                arrangement: Arrangement(
                  transpose: (now.transpose + transpose).clamp(-6, 6),
                  capo: (setCapo ?? now.capo + capo).clamp(0, 9),
                ),
                tempo: tempo == 0 ? _prefs.tempo : (_tempo + tempo).clamp(30, 240),
              ),
            );
            setSheet(() {});
          }

          final a = _arrangement;
          final sounding = [for (final ch in _song.chords) ch.transpose(a.transpose)];
          final suggested = Transposer.suggestCapo(sounding);
          final t = sheetContext.stageText;
          final c = sheetContext.stage;
          final key = a.soundingKey(_song.key);
          Widget toggle(
            String label, {
            required bool value,
            required ValueChanged<bool> onChanged,
          }) => MergeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Space.touchTarget),
              child: Row(
                children: [
                  Expanded(child: Text(label, style: t.body)),
                  Switch.adaptive(
                    value: value,
                    activeTrackColor: c.textSecondary,
                    onChanged: (v) {
                      onChanged(v);
                      setSheet(() {});
                    },
                  ),
                ],
              ),
            ),
          );

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(Space.gutter, Space.lg, Space.gutter, Space.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(header: true, child: Text('Options', style: t.title)),
                const SizedBox(height: Space.lg),
                Text('Speed', style: t.body),
                const SizedBox(height: Space.sm),
                SpeedPills(
                  bpm: _tempo,
                  songTempo: _song.tempo ?? 90,
                  onTempo: (bpm) {
                    _setTempo(bpm);
                    setSheet(() {});
                  },
                ),
                const SizedBox(height: Space.md),
                toggle('Play the guitar for me', value: _sound, onChanged: (_) => _toggleSound()),
                // Most people never need these; those who do know the words.
                if (!more)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: GlassPill(
                      label: 'More options',
                      chevron: true,
                      semantics: 'More options: key, capo and exact speed',
                      onTap: () => setSheet(() => more = true),
                    ),
                  )
                else ...[
                  const SizedBox(height: Space.sm),
                  _Stepper(
                    label: 'Key',
                    value: [
                      if (key != null) key.symbol(),
                      if (a.transpose != 0) '(${a.transpose > 0 ? '+' : ''}${a.transpose})',
                    ].join(' '),
                    onMinus: a.transpose > -6 ? () => change(transpose: -1) : null,
                    onPlus: a.transpose < 6 ? () => change(transpose: 1) : null,
                  ),
                  _Stepper(
                    label: 'Capo',
                    value: a.capo == 0 ? 'None' : 'Fret ${a.capo}',
                    hint: suggested != a.capo ? 'Fret $suggested gives the easiest shapes' : null,
                    onHint: () => change(setCapo: suggested),
                    onMinus: a.capo > 0 ? () => change(capo: -1) : null,
                    onPlus: a.capo < 9 ? () => change(capo: 1) : null,
                  ),
                  _Stepper(
                    label: 'Exact speed',
                    value: '$_tempo BPM',
                    onMinus: _tempo > 30 ? () => change(tempo: -4) : null,
                    onPlus: _tempo < 240 ? () => change(tempo: 4) : null,
                  ),
                  const SizedBox(height: Space.md),
                  Text('How the guitar plays', style: t.body),
                  const SizedBox(height: Space.sm),
                  if (_followsArrows)
                    Text('It plays the strum shown by the arrows.', style: t.caption)
                  else
                    StageSegmented<StrumPattern>(
                      options: StrumPattern.values,
                      selected: _pattern,
                      labelOf: (p) => p.label,
                      onChanged: (p) {
                        ref.read(localStoreProvider).setSetting(_patternKey, p.name);
                        setSheet(() {});
                        _transport.resound();
                      },
                    ),
                  const SizedBox(height: Space.sm),
                  toggle(
                    'Click on every beat',
                    value: _click,
                    onChanged: (v) {
                      ref.read(localStoreProvider).setSetting(_clickKey, '$v');
                      _transport.resound();
                    },
                  ),
                  toggle(
                    'Keep screen on while playing',
                    value: _keepAwake,
                    onChanged: (v) {
                      ref.read(localStoreProvider).setSetting(_keepAwakeKey, '$v');
                      if (_awake) unawaited(_setAwake(on: v));
                    },
                  ),
                ],
                if (!widget.entry.bundled) ...[
                  const SizedBox(height: Space.md),
                  Row(
                    children: [
                      Expanded(
                        child: StageButton.glass(
                          label: 'Edit',
                          icon: Icons.edit_rounded,
                          expand: true,
                          onPressed: () {
                            Navigator.of(sheetContext).pop();
                            unawaited(showSongEditor(context, editing: widget.entry));
                          },
                        ),
                      ),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: StageButton.glass(
                          label: 'Delete',
                          icon: Icons.delete_outline_rounded,
                          expand: true,
                          onPressed: () {
                            Navigator.of(sheetContext).pop();
                            ref.read(songsProvider.notifier).delete(widget.entry.id);
                            context.pop();
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.section,
    required this.index,
    required this.looping,
    required this.canLoop,
    required this.onLabelTap,
    required this.current,
    required this.display,
    required this.keyFor,
    required this.onLineTap,
  });

  final SongSection section;
  final int index;
  final bool looping;
  final bool canLoop;
  final VoidCallback onLabelTap;
  final SongEvent? current;
  final String Function(String written) display;
  final GlobalKey Function(int line) keyFor;
  final void Function(int line) onLineTap;

  @override
  Widget build(BuildContext context) {
    final t = context.stageText;
    final c = context.stage;
    final label = section.displayLabel;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label.isNotEmpty || canLoop)
            Semantics(
              button: canLoop,
              label:
                  '${label.isEmpty ? 'Section' : label}. ${looping ? 'Repeating. Tap to stop' : 'Tap to repeat'}',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: canLoop ? onLabelTap : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.sm),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        looping ? 'Repeating ${label.isEmpty ? 'this part' : label}' : label,
                        style: t.part.copyWith(color: looping ? c.accent : null),
                      ),
                      if (canLoop) ...[
                        const SizedBox(width: Space.md),
                        Icon(
                          Icons.repeat_rounded,
                          size: 16,
                          color: looping ? c.accent : c.textTertiary,
                        ),
                        const SizedBox(width: Space.xs),
                        Text(
                          looping ? 'Stop' : 'Repeat',
                          style: t.caption.copyWith(color: looping ? c.accent : c.textTertiary),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          for (final (li, line) in section.lines.indexed)
            _Line(
              key: keyFor(li),
              line: line,
              isCurrent: current != null && current!.section == index && current!.line == li,
              currentSegment: current != null && current!.section == index && current!.line == li
                  ? current!.segment
                  : null,
              display: display,
              onTap: () => onLineTap(li),
            ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.line,
    required this.isCurrent,
    required this.currentSegment,
    required this.display,
    required this.onTap,
    super.key,
  });

  final SongLine line;
  final bool isCurrent;
  final int? currentSegment;
  final String Function(String written) display;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.stageText;
    final c = context.stage;
    if (line.comment case final text?) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.xs),
        child: Text(text, style: t.caption.copyWith(fontStyle: FontStyle.italic)),
      );
    }
    // Large enough to read from a music stand.
    final lyric = StageText.style(
      20,
      weight: 400,
      color: isCurrent ? c.textPrimary : c.textSecondary,
      height: 1.25,
    );
    final chordStyle = StageText.style(17, weight: 650, color: c.textSecondary, height: 1.2);
    final hasChords = line.hasChords;
    // Read the lyric as a sentence, then the chords: splicing chord names
    // mid-word ("A G mazing") is unreadable by ear.
    final chords = [for (final s in line.segments) ?s.chordText].map(display).toList();
    final words = line.lyrics.trim();
    final spoken = [
      if (words.isNotEmpty) words,
      if (chords.isNotEmpty) 'Chords: ${chords.join(', ')}',
    ].join('. ');
    return Semantics(
      button: hasChords,
      label: spoken,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: hasChords ? onTap : null,
        child: AnimatedContainer(
          duration: Motion.of(context).quick,
          margin: const EdgeInsets.only(bottom: Space.sm),
          padding: const EdgeInsets.only(left: Space.md),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: isCurrent ? c.accent : Colors.transparent, width: 3),
            ),
          ),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              for (final (i, seg) in line.segments.indexed)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasChords)
                      Padding(
                        padding: const EdgeInsets.only(right: Space.sm),
                        child: Text(
                          seg.chordText == null ? ' ' : display(seg.chordText!),
                          style: i == currentSegment
                              ? chordStyle.copyWith(color: c.accent)
                              : chordStyle,
                        ),
                      ),
                    Text(seg.text.isEmpty ? ' ' : seg.text, style: lyric),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Always in view: the chord to play now and the one coming.
class _NowNext extends ConsumerWidget {
  const _NowNext({required this.view});

  final SongView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.stageText;
    final c = context.stage;
    final library = ref.watch(chordLibraryProvider).value;
    final leftHanded = ref.watch(appearanceProvider.select((a) => a.leftHanded));

    Widget chordCard(SongEvent? e, {required bool now}) {
      final chord = view.shape(e);
      final voicing = chord == null ? null : library?.byChord(chord)?.voicings.first;
      return Opacity(
        opacity: now ? 1 : 0.55,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(now ? 'Now' : 'Next', style: t.part),
            const SizedBox(height: Space.xs),
            SizedBox(
              height: 34,
              child: chord == null
                  ? Text(e?.chordText ?? '–', style: t.title)
                  : ChordSymbol(
                      chord,
                      size: 30,
                      spelling: view.spelling,
                      color: now ? c.textPrimary : c.textSecondary,
                    ),
            ),
            // On a very short screen the words need the room more.
            if (MediaQuery.sizeOf(context).height >= 600) ...[
              const SizedBox(height: Space.xs),
              SizedBox(
                width: now ? 78 : 62,
                child: voicing == null
                    ? const SizedBox(height: 60)
                    : ChordDiagram(voicing: voicing, compact: true, leftHanded: leftHanded),
              ),
            ],
          ],
        ),
      );
    }

    return Row(
      children: [
        chordCard(view.transport.current, now: true),
        const SizedBox(width: Space.xl),
        chordCard(view.transport.next, now: false),
      ],
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.onMinus,
    required this.onPlus,
    this.hint,
    this.onHint,
  });

  final String label;
  final String value;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  final String? hint;
  final VoidCallback? onHint;

  @override
  Widget build(BuildContext context) {
    final t = context.stageText;
    final c = context.stage;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: t.body)),
              _round(context, Icons.remove_rounded, '$label down', onMinus),
              SizedBox(
                width: 112,
                child: Text(
                  value,
                  textAlign: TextAlign.center,
                  style: t.label.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
              _round(context, Icons.add_rounded, '$label up', onPlus),
            ],
          ),
          if (hint case final h?)
            GestureDetector(
              onTap: onHint,
              child: Padding(
                padding: const EdgeInsets.only(top: Space.xs),
                child: Text(
                  '$h. Use it',
                  style: t.caption.copyWith(
                    color: c.textSecondary,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _round(BuildContext context, IconData icon, String semantics, VoidCallback? onTap) {
    final c = context.stage;
    return Opacity(
      opacity: onTap == null ? 0.35 : 1,
      child: GlassIconButton(
        icon: icon,
        semantics: semantics,
        onTap: onTap ?? () {},
        color: c.textPrimary,
      ),
    );
  }
}
