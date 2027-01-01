import { site } from "@/lib/site";
export const metadata = { title: "Support" };
export default function Support() {
  return <article className="legal contact">
    <p className="eyebrow">Vocal Pitch Detector</p>
    <h1>Get support</h1>
    <p>For technical help, suggestions or questions about privacy and terms, open a public issue on GitHub.</p>
    <a className="button" href={site.issuesUrl}>Open support page</a>
    <h2>What to include</h2>
    <p>Tell us your device model, operating system, app version, what you tried and what happened. For purchase issues, try Restore purchases with the original store account first.</p>
    <p className="note">Reports are public. Please leave out personal information, order details and recordings.</p>
  </article>;
}
