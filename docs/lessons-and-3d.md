# Strum timing, song lessons and the 3D guitar

What was built, how a song describes its lesson, and what has and has not been
checked on real hardware.

## Why strums were missed

The old onset detector found 9 of 24 strums on a synthesised steel-string
guitar at phone level (peak -18 dB). Three causes:

1. **Ringing strings were learned as room noise.** The noise floor rose while a
   chord sustained (-63 to -38 dB in the test), and the next strum had to beat
   it. The floor now rises only while the level is steady; a decaying chord
   isn't.
2. **Quiet playing used a gain made for loud playing.** Detection now scales to
   how loud the playing has recently been, and subtracts the room's own
   spectrum.
3. **Beats were compared on the wrong clock.** Loading the count-in took a
   varying time that was not accounted for, and 150 ms of audio delay at 100 BPM
   eighth notes scored 0 of 32. Beat 1 is now tied to the click you hear, and
   the delay is measured from the count-in, or estimated if it can't be heard.

The app is silent while it scores, so it can't hear itself. With headphones the
click can continue; if the microphone hears it anyway, it is turned off.

Only timing is scored. Chord accuracy and stroke direction are not, because
neither has been shown to be reliable on a real guitar. The arrows are
instructions.

## How a song describes its lesson

Songs are ChordPro. Fretlight adds three lines, using the `x_` prefix other apps
are told to ignore. They go inside a section; the strum line can also go at the
top for the whole song.

```
{x_fretlight_strum: D - D U D - D U}
{x_fretlight_suggested_strum: D - D U - U D U}
{x_fretlight_tab: 3/2:q 2/1:q 1/0:h | 2/1:q 3/2:q 3/2:h}
```

- **strum**: one bar in equal slots. `D` down, `U` up, `-` rest.
- **suggested strum**: for the whole song, when it has no pattern of its own.
  Always labelled as a suggestion. The guitar plays it in Learn it and 3D guitar;
  Play along keeps the style chosen in Options.
- **tab**: `string/fret:length`, one bar per chord. String 1 is high e. Lengths
  are `w h q e`, `.` for dotted, `r` for a rest. Tab and notation are both drawn
  from this.

A bar that doesn't add up is refused with a reason. Anything a sheet lacks is
shown as missing, never filled in. `{start_of_tab}` blocks are shown as written,
without following along, because they carry no timing.

"Slow Tide" is an original exercise written for this app.

## Adding a guitar

`GuitarModel.all` in `lib/features/guitar3d/domain/guitar_model.dart` holds each
guitar's measurements. The acoustic is finished. Classical and electric are
listed as not available yet: each still needs a body outline (and the electric
its pickups), then `ready: true`. Finger placement is calculated from the
measurements, so it needs no work per guitar.

The 3D view is drawn with the normal Flutter canvas, without a 3D package.

The hand (`render/hand_skin.dart`) is one skin, sculpted once in the background
as rounded bones blended together, then bent each frame by the same finger
positions the flat view uses. Changing how it looks can't change the fingering.

## Reading guide

"How to read a song" (Songs, or the **?** button in a lesson) explains chord
charts, tab, notes and rhythm beside a tappable guitar neck, then asks six
questions. It draws with `score_ink.dart`, the same code as the song's score.

## What was checked, and how

| | Automated tests | iOS Simulator | Real phone and guitar |
|---|---|---|---|
| Strums found: steel, bright, nylon, old and thin strings | Yes, synthesised | No | **No** |
| Timing score with audio delay | Yes, simulated | No | **No** |
| Headphone click heard by the microphone | Yes, simulated | No | **No** |
| Microphone blocked | Yes | Yes | **No** |
| Lesson, tab, notation and strum lane in step | Yes | Yes, by eye | **No** |
| Am to C: planted and moving fingers | Yes | Yes, by eye | **No** |
| Place, tempo and loop kept between views | Yes | Yes | **No** |
| Flat view, chosen by hand | Yes | Yes | **No** |
| Flat view with Reduce Motion | Yes | No | **No** |
| Smoothness of the 3D view | No | No | **No** |

Known limit: soft up-strums on bright strings in a noisy room are still missed
at times (about 34 of 48 in the hardest synthesised case).

### To check on a phone

1. Songs, Slow Tide, **Strum Part A**. Play in time: most strums should count.
   Then stop playing on purpose for a bar: those should not.
2. Repeat with Bluetooth headphones, which add the most delay.
3. Repeat on Android and iPhone, and with a nylon-string guitar.
4. Play next to a fan or a television, and watch the level meter.
5. Rotate the 3D guitar and play the song on an older phone. If it stutters it
   should switch to the flat view by itself.
