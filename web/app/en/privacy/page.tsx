import Link from "next/link";
export const metadata = { title: "Privacy policy" };
export default function Privacy() {
  return <article className="legal">
    <p className="eyebrow">Updated December 29, 2026</p>
    <h1>Privacy policy</h1>
    <p>Vocal Pitch Detector works without an account. We do not upload your recordings, imported audio or pitch curves to our servers or to RevenueCat.</p>
    <h2>Audio and microphone access</h2>
    <p>With your permission the app uses the microphone for live pitch detection and for recordings you start. You can withdraw permission in device settings. Live detection and recording require this permission. Imported audio is analyzed on your device.</p>
    <h2>Local storage and deletion</h2>
    <p>Recordings, pitch curves and preferences stay on your device. Free playback covers the latest three recordings. Older recordings move into local history and still use storage. They are accessible after a one-time purchase. Delete recordings in the app or clear app data to remove local copies. Device backups depend on your system settings.</p>
    <p>When you export a file, the destination you choose controls its copy. Removing a recording from the app does not remove exported copies.</p>
    <h2>Purchases and analytics</h2>
    <p>Your app store handles payment. RevenueCat processes an anonymous app user ID, app and device information, purchase history and interactions with the purchase screen. We use these to display the offer, verify and restore access, and analyze purchases and use of the purchase screen. We do not use this information to track you across other companies’ apps or websites for advertising. Read the <a href="https://www.revenuecat.com/privacy/">RevenueCat privacy policy</a>.</p>
    <h2>Website and support</h2>
    <p>We do not sell recordings or use microphone data for advertising. We do not knowingly collect personal details from children. This website has no ads or sign-in. Cloudflare may process technical logs such as IP address, request time and page for security and troubleshooting.</p>
    <p>We update the date above when this policy changes. For questions or requests about access, correction or deletion, <Link href="/en/contact">contact us</Link>. Please keep personal information out of public reports.</p>
  </article>;
}
