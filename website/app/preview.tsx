'use client';

import Image from 'next/image';
import { useState } from 'react';

const screens = [
  { name: 'Home', file: 'home', alt: 'Home screen showing the next lesson and today’s practice goal', title: 'Pick up where you left off.', detail: 'Jump into your next lesson, run a daily chord workout, or open the tuner right from home.' },
  { name: 'Lessons', file: 'lessons', alt: 'Beginner lesson path showing first chords and strumming exercises', title: 'One lesson at a time.', detail: 'Work through short exercises at your own pace, from naming the strings to playing barre chords.' },
  { name: 'Songs', file: 'song-practice', alt: 'Song practice showing a lyric, a recognized G chord, and upcoming chords', title: 'Play through a song.', detail: 'See the current lyric and chord. Fretlight waits for you to play the chord before moving on.' },
  { name: 'Tuner', file: 'tuner', alt: 'Tuner showing the A string seven cents sharp', title: 'Start in tune.', detail: 'Pluck a string to see whether it’s flat, sharp, or right where it should be.' },
];

export function Preview() {
  const [selected, setSelected] = useState(0);

  return (
    <div className="viewer">
      <div className="viewer-copy">
        <div className="screen-picker" role="group" aria-label="Choose an app screen">
          {screens.map(({ name }, index) => <button key={name} type="button" aria-pressed={selected === index} aria-controls="screen-preview screen-art" onClick={() => setSelected(index)}>{name}</button>)}
        </div>
        <div className="viewer-captions" id="screen-preview" aria-live="polite" aria-atomic="true">
          {screens.map((screen, index) => <div key={screen.file} className="viewer-caption" data-active={selected === index} aria-hidden={selected !== index}><h3>{screen.title}</h3><p>{screen.detail}</p></div>)}
        </div>
      </div>
      <div id="screen-art" className="viewer-art">
        <div className="viewer-phone">
          {screens.map((screen, index) => <Image key={screen.file} src={`/${screen.file}.jpg`} alt={screen.alt} aria-hidden={selected !== index} width={441} height={960} className="viewer-screen" data-active={selected === index} />)}
        </div>
      </div>
    </div>
  );
}
