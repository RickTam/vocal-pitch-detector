import Image from "next/image";
import Link from "next/link";

const features = [
  ["Follow each note", "Watch the line rise and fall as you sing. Each row is one semitone. Check the note name and see how many cents sharp or flat you are."],
  ["Find your starting pitch", "Tap or slide along the piano keys. Adjust the A4 reference to match an instrument."],
  ["Hear it again", "Record a phrase or import an audio file. Drag the chart and pinch to zoom in on a tricky transition."],
  ["Keep time", "Set the tempo and beats per bar. Use the metronome or turn on beat markers along the time axis."],
  ["Explore your range", "Sing from low to high, then review your range. Hold a note for at least two seconds to check pitch stability and vibrato."],
  ["Keep your recordings", "Play back the latest three recordings for free. One purchase unlocks all local history, unlimited saves, audio export and MIDI export. No subscription."],
];

export default function Home() {
  return <>
    <section className="hero">
      <div className="hero-copy">
        <p className="eyebrow">Vocal Pitch Detector</p>
        <h1>See the notes you sing</h1>
        <p className="lede">Sing a phrase and follow your pitch in real time. Replay it to hear where a note drifted or your vibrato settled in.</p>
        <div className="hero-actions">
          <Link href="/en/contact" className="button">Get support</Link>
          <Link href="/en/privacy" className="text-link">Privacy policy</Link>
        </div>
        <p className="platforms">iOS 18+ · Android 8.0+</p>
      </div>
      <figure className="phone"><Image src="/app-monitor.png" alt="A rising pitch curve beside a vertical piano keyboard" width={1320} height={2868} priority /></figure>
    </section>
    <section className="section">
      <h2>Practice at your own pace</h2>
      <div className="feature-grid">{features.map(([title, body]) => <article key={title}><h3>{title}</h3><p>{body}</p></article>)}</div>
    </section>
    <section className="section split">
      <div><h2>Free live detection</h2><p>There are no ads or time limits. You can start without an account. For guided daily practice, visit <a href="https://vocalfit.app/">VocalFit</a>, a separate app.</p></div>
      <div><h2>Your voice stays local</h2><p>Audio analysis happens on your device. Read our <Link href="/en/privacy">privacy policy</Link> and <Link href="/en/terms">terms of use</Link> for details.</p></div>
    </section>
  </>;
}
