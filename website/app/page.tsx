import Image from 'next/image';
import { FaqItem } from './faq-item';
import { Brand, Icon } from './icons';
import { ChordQuiz } from './chord-quiz';
import { Preview } from './preview';

const repo = 'https://github.com/kinshuk8/guitar-buddy';
const version = '0.10.2';
const apk = `${repo}/releases/download/v${version}/fretlight-${version}-universal.apk`;

const features = [
  { icon: 'wave', title: 'Feedback on your actual playing', description: 'Lessons listen for the right note or chord and wait for you to play it. Rhythm drills tell you if your strum lands on the beat.' },
  { icon: 'steps', title: 'Practice what trips you up', description: 'Work through 55 interactive lessons, from open strings to barre chords. Your daily workout focuses on the chords you need most.' },
  { icon: 'music', title: 'Make a song playable', description: 'Start with a built-in song or import your own chord sheet. Slow it down, loop a tricky section, or let practice mode wait for each chord.' },
  { icon: 'tuner', title: 'Keep your guitar tools together', description: 'Tune up, set a tempo, identify a chord by strumming it, or listen to any of 3,000+ chord shapes before you try it.' },
] as const;

export default function Home() {
  return (
    <>
      <a className="skip" href="#main">Skip to content</a>
      <header className="shell header">
        <Brand />
        <nav aria-label="Main"><a href="#features">Features</a><a href="#privacy">Privacy</a><a href="#preview">Look inside</a></nav>
        <a className="button outline header-download" href="#download">Get the app <Icon name="upRight" /></a>
      </header>

      <main id="main">
        <section className="shell hero" aria-labelledby="heading">
          <div className="hero-copy">
            <p className="label kicker"><span /> FREE GUITAR PRACTICE FOR ANDROID</p>
            <h1 id="heading">Play guitar.<br /><em>Be heard.</em></h1>
            <p className="lede">Play your own guitar and get instant feedback on notes, chords, and strumming. It all happens on your phone, even offline.</p>
            <div className="actions"><a className="button solid" href={apk}>Download for Android <Icon name="down" /></a><a className="text-link" href="#preview">Look inside <Icon name="upRight" /></a></div>
            <ul className="hero-promises" aria-label="Fretlight app privacy"><li><a href="#privacy">No saved audio</a></li><li>No tracking</li><li>No account</li></ul>
          </div>
          <div className="hero-art">
            <div className="art-top label" aria-hidden="true"><span>FIG. 01 <b>/</b> CHORD DRILL</span><span>LIVE FEEDBACK</span></div>
            <div className="fretboard" aria-hidden="true"><span /><span /><span /></div>
            <span className="art-letter" aria-hidden="true">E</span>
            <Image className="hero-phone" src="/chord-drill.jpg" width={441} height={960} alt="Fretlight recognizes an E major chord and confirms the strum with a check mark" preload />
            <div className="detected" aria-hidden="true"><span className="detected-icon"><Icon name="check" /></span><span>Chord detected<small>E MAJOR</small></span></div>
            <div className="art-bottom label" aria-hidden="true"><span>STANDARD TUNING</span><span>E A D G B E</span></div>
          </div>
        </section>

        <div className="shell stats" aria-label="Fretlight at a glance">
          <div><strong>55</strong><span>interactive lessons</span></div>
          <div><strong>3,000+</strong><span>playable chord shapes</span></div>
          <div><strong>100%</strong><span>offline after install</span></div>
        </div>

        <section className="shell section" id="features" aria-labelledby="features-heading">
          <p className="label section-label">01 / WHAT MAKES IT DIFFERENT</p>
          <h2 id="features-heading">Learn by playing, not just watching.</h2>
          <div className="features">
            {features.map((feature, index) => <article key={feature.icon} className="feature"><div><Icon name={feature.icon} /><span className="label">0{index + 1}</span></div><h3>{feature.title}</h3><p>{feature.description}</p></article>)}
          </div>
        </section>

        <section className="shell section" id="privacy" aria-labelledby="privacy-heading">
          <div className="privacy">
            <div>
              <p className="label section-label">02 / PRIVACY</p>
              <h2 id="privacy-heading">Your playing stays on your phone.</h2>
              <p>The mic is only active on screens that listen. Fretlight analyzes the sound in real time on your device without saving or uploading recordings.</p>
            </div>
            <ul>
              <li><Icon name="lock" /><span><strong>Your practice stays yours</strong><span>Progress, songs, and settings are stored on your phone.</span></span></li>
              <li><Icon name="check" /><span><strong>No accounts, ads, or analytics</strong><span>There’s no sign-in, tracking, or internet connection needed to practice.</span></span></li>
            </ul>
          </div>
        </section>

        <section className="shell section" id="preview" aria-labelledby="preview-heading">
          <p className="label section-label">03 / THE APP</p>
          <h2 id="preview-heading">Take a look inside.</h2>
          <Preview />
          <ChordQuiz />
        </section>

        <section className="shell section" id="download" aria-labelledby="download-heading">
          <div className="download">
            <div><p className="label">04 / FREE DOWNLOAD</p><h2 id="download-heading">Got your guitar?</h2><p>Grab your Android phone and play your first note.</p></div>
            <div><a className="button solid" href={apk}>Download Android APK <Icon name="down" /></a><p className="fine">Android 7+ · v{version} preview · 74 MB</p><a className="text-link" href={`${repo}/releases`}>Release notes &amp; other builds <Icon name="upRight" /></a></div>
          </div>
          <div className="faq">
            <FaqItem question="How do I install it?">Open the downloaded APK on your Android phone. If prompted, allow installs from your browser or file manager, then turn that permission off again after installing. Allow microphone access when Fretlight first listens for your guitar.</FaqItem>
            <FaqItem question="Is it available for iPhone or the web?">There’s no App Store or browser version. Developers can <a href={`${repo}#build-from-source`}>build it from source</a> for iOS 15 and up.</FaqItem>
            <FaqItem question="Do I need an electric guitar or a cable?">No cable is needed. Fretlight listens through your phone’s microphone, so you can practice with a steel-string or nylon-string acoustic guitar.</FaqItem>
          </div>
        </section>
      </main>

      <footer className="shell footer"><Brand /><span>Free software · GPL-3.0</span><a className="text-link code-link" href={repo}>Steal our code (legally) <Icon name="upRight" /></a></footer>
    </>
  );
}
