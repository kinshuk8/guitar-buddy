'use client';

import { useEffect, useRef, useState } from 'react';
import { Icon } from './icons';

const strings = ['Low E', 'A', 'D', 'G', 'B', 'High E'];
const tuning = [40, 45, 50, 55, 59, 64];
const questions = [
  { name: 'Em', frets: [0, 2, 2, 0, 0, 0], options: ['Am', 'E', 'Em', 'G'], hint: 'Two fingers at fret 2: A and D. All the other strings ring open.' },
  { name: 'C', frets: [null, 3, 2, 0, 1, 0], options: ['C', 'Am', 'D', 'G'], hint: 'The fingers form a staircase: A at fret 3, D at fret 2, B at fret 1.' },
  { name: 'D', frets: [null, null, 0, 2, 3, 2], options: ['A', 'G', 'Dm', 'D'], hint: 'The G and high E strings are fretted at 2, with B at 3.' },
  { name: 'Dm', frets: [null, null, 0, 2, 3, 1], options: ['Em', 'Dm', 'D', 'Am'], hint: 'Compared with D major, the high E string moves down one fret.' },
];

function ChordDiagram({ frets }: { frets: (number | null)[] }) {
  const description = frets.map((fret, index) => `${strings[index]}: ${fret === null ? 'muted' : fret === 0 ? 'open' : `fret ${fret}`}`).join('; ');
  return (
    <svg className="quiz-diagram" viewBox="0 0 264 208" role="img" aria-label={`Chord diagram. ${description}`}>
      {[0, 1, 2, 3].map(fret => <line key={fret} x1="32" x2="232" y1={59 + fret * 45} y2={59 + fret * 45} strokeWidth={fret === 0 ? 4 : 1} />)}
      {frets.map((fret, index) => {
        const x = 32 + index * 40;
        return <g key={strings[index]}>
          <text x={x} y="17">{strings[index] === 'High E' ? 'e' : strings[index].at(-1)}</text>
          <line x1={x} x2={x} y1="59" y2="194" strokeWidth={index < 3 ? 2 : 1} />
          {fret === null ? <text x={x} y="43">×</text> : fret === 0 ? <circle className="quiz-open" cx={x} cy="37" r="6" /> : <circle className="quiz-finger" cx={x} cy={37 + fret * 45} r="11" />}
        </g>;
      })}
    </svg>
  );
}

export function ChordQuiz() {
  const [index, setIndex] = useState(0);
  const [answer, setAnswer] = useState<string | null>(null);
  const [score, setScore] = useState(0);
  const [finished, setFinished] = useState(false);
  const [audioNotice, setAudioNotice] = useState('');
  const audio = useRef<AudioContext | null>(null);
  const prompt = useRef<HTMLHeadingElement>(null);
  const question = questions[index];

  useEffect(() => () => {
    if (audio.current) void audio.current.close();
  }, []);

  async function listen() {
    try {
      const context = audio.current ??= new AudioContext();
      if (context.state === 'suspended') await context.resume();
      const start = context.currentTime + .015;
      question.frets.forEach((fret, string) => {
        if (fret === null) return;
        const time = start + string * .027;
        const tone = context.createOscillator();
        const volume = context.createGain();
        tone.type = 'triangle';
        tone.frequency.value = 440 * 2 ** ((tuning[string] + fret - 69) / 12);
        volume.gain.setValueAtTime(.0001, time);
        volume.gain.exponentialRampToValueAtTime(.085, time + .01);
        volume.gain.exponentialRampToValueAtTime(.0001, time + .68);
        tone.connect(volume).connect(context.destination);
        tone.start(time);
        tone.stop(time + .7);
        tone.onended = () => { tone.disconnect(); volume.disconnect(); };
      });
      setAudioNotice('');
    } catch {
      setAudioNotice('Audio is unavailable. You can still play by reading the diagram.');
    }
  }

  function choose(option: string) {
    if (answer !== null) return;
    setAnswer(option);
    if (option === question.name) setScore(current => current + 1);
  }

  function next() {
    setAnswer(null);
    setAudioNotice('');
    if (finished) {
      setIndex(0);
      setScore(0);
      setFinished(false);
    } else if (index + 1 === questions.length) {
      setFinished(true);
    } else {
      setIndex(index + 1);
    }
    prompt.current?.focus({ preventScroll: true });
  }

  return (
    <section className="chord-quiz" aria-labelledby="quiz-heading">
      <div className="quiz-stage">
        <div className="quiz-stage-bar label"><span>OPEN CHORDS</span><span>{finished ? 'COMPLETE' : `${index + 1} / ${questions.length}`}</span></div>
        <ChordDiagram frets={question.frets} />
        <button type="button" className="quiz-listen" onClick={listen}><Icon name="music" /> Hear this chord</button>
        <p className="quiz-audio-note" role="status">{audioNotice}</p>
      </div>
      <div className="quiz-copy">
        <p className="label section-label">TRY A FRETLIGHT LESSON</p>
        <h3 id="quiz-heading" ref={prompt} tabIndex={-1}>{finished ? 'Round complete.' : 'Name that chord.'}</h3>
        <p>{finished ? `You got ${score} of ${questions.length} right. Play again to practice reading the shapes.` : 'Read the shape and pick its name. Listen for a clue if you need one.'}</p>
        {!finished && <div className="quiz-choices" role="group" aria-label="Chord choices">
          {question.options.map(option => <button type="button" key={option} aria-disabled={answer !== null} onClick={() => choose(option)} data-result={answer === null ? undefined : option === question.name ? 'correct' : option === answer ? 'incorrect' : undefined}>{option}</button>)}
        </div>}
        <p className="quiz-feedback" role="status">{answer !== null ? `${answer === question.name ? 'Correct.' : `It was ${question.name}.`} ${question.hint}` : !finished ? '○ Open string · × Muted string' : ''}</p>
        {(answer !== null || finished) && <button type="button" className="button solid" onClick={next}>{finished ? 'Play again' : index + 1 === questions.length ? 'See your score' : 'Next chord'} <Icon name="upRight" /></button>}
      </div>
    </section>
  );
}
