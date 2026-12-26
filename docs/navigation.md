# How the app is laid out

Three tabs, each answering one question. Every screen has one home.

| Tab | Question | What's there |
|---|---|---|
| **Learn** | What should I do now? | The next lesson, today's practice, and the course |
| **Songs** | What can I play? | Slow Tide, how to read a song, recent songs, your songs, traditional songs |
| **Practice** | What do I want to work on? | Daily workout, three ways to practise chords, four tools |

The tuner button is on every screen. Settings is the gear on Learn.

## Rules

- **One main action per screen**, in the solid button. The rest is a list.
- **Glass is for that one thing, and for controls that float.** Lists sit
  straight on the page with a hairline between rows.
- **An open song has the whole screen.** No tab bar. Play, place and one
  **Options** button are at the bottom. Options shows speed and sound; key, capo
  and the rest wait behind More options.
- **Three ways to look at a song, each saying what it's for:** Play along, Learn
  it, 3D guitar. (Called `simple`, `lesson` and `guitar` in the code.)
- **A song lesson opens on chords and strum arrows.** Notation and tab are behind
  Show the notes, and stay on once asked for.
- **Buttons say what they do.** Icons alone are only for Back, Close, plus,
  minus and the settings gear. The words should make sense to someone who has
  never used a music app: "Wait for me", not "Practise"; "What am I playing?",
  not "Identify".
- **Plain words in sentence case.** No all-caps labels, no facts strung together
  with dots.
- **Orange means here and now**: the next lesson, the chord to play.
- **The course is a guitar neck.** One lesson to a fret, with the inlays where a
  real neck has them. A finger goes down on each lesson you finish.
- **Tight layouts**: on a narrow phone or with large text (`context.tight`),
  things side by side stack and the tuner button becomes an icon.

Old links keep working: see `legacyRoutes` in `lib/app/router.dart`.
