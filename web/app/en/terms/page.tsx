import Link from "next/link";
export const metadata = { title: "Terms of use" };
export default function Terms() {
  return <article className="legal">
    <p className="eyebrow">Updated December 29, 2026</p>
    <h1>Terms of use</h1>
    <p>By using Vocal Pitch Detector you agree to these terms. If you disagree, please stop using the app.</p>
    <h2>Using the app</h2>
    <p>You need a compatible device and microphone permission for live detection and recording. Pitch estimates depend on your microphone, surroundings and voice. Use them for practice. They cannot replace professional hearing assessments or medical advice. VocalFit is a separate app.</p>
    <h2>Free use and one-time purchase</h2>
    <p>The app is free to download, with no ads or time limits on live detection. You can record and replay the latest three saved recordings for free. Saving a fourth moves the oldest into local history.</p>
    <p>A single purchase unlocks unlimited saves, all local history and export. There is no subscription or automatic renewal. The price shown by your store at checkout applies. To restore access, use Restore purchases in Settings with the original store account. Restoring access cannot recover deleted files.</p>
    <h2>Recordings and your responsibilities</h2>
    <p>You retain your rights to recordings and imported content. Only record others with permission and comply with applicable laws. Back up files you need before deleting data, removing the app or changing devices.</p>
    <h2>Rights and limitations</h2>
    <p>The software, interface and branding are protected by law. Do not interfere with the service or copy, sell or reverse engineer it unless authorized or permitted by law. The app is provided as available. Nothing here limits rights you have under applicable law.</p>
    <h2>Changes and questions</h2>
    <p>We update the date above when the terms change. Continued use after an update indicates acceptance. For help, <Link href="/en/contact">contact us</Link> or read the <Link href="/en/privacy">privacy policy</Link>.</p>
  </article>;
}
