import Image from 'next/image';

const paths = {
  down: 'M12 3v17m-6-6 6 6 6-6',
  upRight: 'M5 19 19 5M7 5h12v12',
  wave: 'M2 12h4l2-6 4 12 4-15 3 9h3',
  steps: 'M3 20h6v-5h6v-5h6V4M3 12l6-6 4 4 6-6m-5 0h5v5',
  tuner: 'M3 18a9 9 0 1 1 18 0H3Zm9 0 4-7M6 15l2 1m4-7v3m6 4 2-1',
  music: 'M9 18V5l11-2v13M9 18a3 2 0 1 1-6 0 3 2 0 0 1 6 0Zm11-2a3 2 0 1 1-6 0 3 2 0 0 1 6 0Z',
  lock: 'M7 10V7a5 5 0 0 1 10 0v3M5 10h14v11H5z',
  check: 'm5 12 4 4L19 6',
} as const;

export function Icon({ name }: { name: keyof typeof paths }) {
  return <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round"><path d={paths[name]} /></svg>;
}

export function Brand() {
  return <a href="/" className="brand" aria-label="Fretlight home"><Image src="/fretlight.svg" width={36} height={36} alt="" />Fretlight</a>;
}
