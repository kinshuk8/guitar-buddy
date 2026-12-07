import type { Metadata } from 'next';
import localFont from 'next/font/local';
import './site.css';

const inter = localFont({ src: './fonts/inter-latin.woff2', weight: '100 900', variable: '--font-inter' });

export const metadata: Metadata = {
  title: 'Fretlight — Guitar practice that listens',
  description: 'Get instant feedback on real guitar notes, chords, and strumming. Fretlight is free and offline, with no account, no analytics, and no saved audio.',
  icons: { icon: { url: '/fretlight.svg', type: 'image/svg+xml' } },
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return <html lang="en" className={inter.variable} data-scroll-behavior="smooth"><body>{children}</body></html>;
}
