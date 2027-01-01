import Link from "next/link";
import Image from "next/image";
import icon from "@/app/icon.png";
import { nav, site } from "@/lib/site";
import { LanguageSwitch } from "./LanguageSwitch";

export function SiteHeader({ english = false }) {
  return (
    <header className="site-header">
      <Link className="brand" href={english ? "/en" : "/"}>
        <Image src={icon} alt="" width={36} height={36} className="brand-mark" />
        {english ? "Vocal Pitch Detector" : site.name}
      </Link>
      <nav aria-label={english ? "Navigation" : "页面"}>
        {nav.map((item) => (
          <Link key={item.href} href={english ? item.enPath : item.href}>
            {english ? item.en : item.label}
          </Link>
        ))}
        <LanguageSwitch />
      </nav>
    </header>
  );
}
