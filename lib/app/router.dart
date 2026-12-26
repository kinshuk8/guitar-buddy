import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fretlight/app/shell.dart';
import 'package:fretlight/core/widgets/glass.dart';
import 'package:fretlight/features/chords/presentation/chord_detail_screen.dart';
import 'package:fretlight/features/chords/presentation/chords_screen.dart';
import 'package:fretlight/features/gallery/presentation/gallery_screen.dart';
import 'package:fretlight/features/identify/presentation/identify_screen.dart';
import 'package:fretlight/features/learn/presentation/learn_screen.dart';
import 'package:fretlight/features/metronome/presentation/metronome_screen.dart';
import 'package:fretlight/features/onboarding/application/onboarding.dart';
import 'package:fretlight/features/onboarding/presentation/welcome_screen.dart';
import 'package:fretlight/features/practice/presentation/chord_practice.dart';
import 'package:fretlight/features/practice/presentation/practice_hub_screen.dart';
import 'package:fretlight/features/practice/presentation/practice_screen.dart';
import 'package:fretlight/features/progressions/presentation/progressions_screen.dart';
import 'package:fretlight/features/reading/reading_screen.dart';
import 'package:fretlight/features/settings/presentation/settings_screen.dart';
import 'package:fretlight/features/songs/presentation/play_along_screen.dart';
import 'package:fretlight/features/songs/presentation/song_controls.dart';
import 'package:fretlight/features/songs/presentation/songs_screen.dart';
import 'package:fretlight/features/tuner/presentation/tuner_screen.dart';
import 'package:go_router/go_router.dart';

/// Where screens lived in earlier versions. Old paths keep working.
const legacyRoutes = {
  // 0.10: Home, Practice, Songs, Tools.
  '/home': '/learn',
  '/practice/lessons': '/learn',
  '/practice/progress': '/learn/progress',
  '/tools': '/practice',
  '/tools/metronome': '/practice/metronome',
  '/tools/identify': '/practice/identify',
  '/tools/chords': '/practice/library',
  '/tools/chords/chord': '/practice/library/chord',
  // 0.9 and earlier: six tabs.
  '/tune': '/tuner',
  '/identify': '/practice/identify',
  '/chords': '/practice/library',
  '/chords/chord': '/practice/library/chord',
  '/tempo': '/practice/metronome',
};

final routerProvider = Provider<GoRouter>((ref) {
  final root = GlobalKey<NavigatorState>();
  final router = GoRouter(
    navigatorKey: root,
    initialLocation: '/learn',
    redirect: (context, state) {
      final path = state.uri.path;
      // First launch: two quick questions before anything else.
      if (ref.read(onboardingProvider)) return path == '/welcome' ? null : '/welcome';
      if (path == '/welcome') return '/learn';
      if (legacyRoutes[path] case final moved?) {
        return state.uri.replace(path: moved).toString();
      }
      return null;
    },
    routes: [
      // One branch per tab; IndexedStack keeps each tab's place (the lesson
      // list's scroll position, the song you had open) while you visit
      // another.
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => StageShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/learn',
                builder: (context, state) => const LearnScreen(),
                routes: [
                  GoRoute(path: 'progress', builder: (context, state) => const ProgressScreen()),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/songs',
                builder: (context, state) => const SongsScreen(),
                routes: [
                  // An open song gets the whole screen: no tab bar under its
                  // own controls.
                  GoRoute(
                    path: 'play',
                    parentNavigatorKey: root,
                    builder: (context, state) => Scaffold(
                      body: AmbientBackground(
                        child: PlayAlongScreen(
                          id: state.uri.queryParameters['id'] ?? '',
                          mode: SongMode.values.asNameMap()[state.uri.queryParameters['view']],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/practice',
                builder: (context, state) => const PracticeHubScreen(),
                routes: [
                  GoRoute(
                    path: 'chords',
                    builder: (context, state) => const ChordsPracticeScreen(),
                  ),
                  GoRoute(path: 'changes', builder: (context, state) => const ChangesScreen()),
                  GoRoute(
                    path: 'progressions',
                    builder: (context, state) => const ProgressionsScreen(),
                  ),
                  GoRoute(path: 'metronome', builder: (context, state) => const MetronomeScreen()),
                  GoRoute(path: 'identify', builder: (context, state) => const IdentifyScreen()),
                  GoRoute(
                    path: 'library',
                    builder: (context, state) => const ChordsScreen(),
                    routes: [
                      // Symbol as a query parameter: `C#` and `G/B` stay intact.
                      GoRoute(
                        path: 'chord',
                        builder: (context, state) =>
                            ChordDetailScreen(symbol: state.uri.queryParameters['s'] ?? ''),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      // Full-attention screens sit above the tabs: one task, then Back.
      GoRoute(path: '/drill', builder: (context, state) => const PracticeScreen()),
      GoRoute(path: '/tuner', builder: (context, state) => const TunerScreen()),
      GoRoute(
        path: '/reading',
        builder: (context, state) => ReadingScreen(
          key: ValueKey(state.uri.query),
          topic: ReadingTopic.values.asNameMap()[state.uri.queryParameters['topic']],
        ),
      ),
      GoRoute(path: '/settings', builder: (context, state) => const SettingsScreen()),
      GoRoute(path: '/welcome', builder: (context, state) => const WelcomeScreen()),
      // Developer tool: compiled out of release builds.
      if (kDebugMode) GoRoute(path: '/gallery', builder: (context, state) => const GalleryScreen()),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
