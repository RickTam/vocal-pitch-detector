import type { Metadata } from "next";
import { SiteFooter } from "@/components/SiteFooter";
import { SiteHeader } from "@/components/SiteHeader";
import "../globals.css";

export const metadata: Metadata = {
  title: { default: "Vocal Pitch Detector", template: "%s · Vocal Pitch Detector" },
  description: "See each note as you sing, check your tuning and play back your recordings.",
};

export default function EnglishLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>
        <SiteHeader english />
        <main>{children}</main>
        <SiteFooter english />
      </body>
    </html>
  );
}
