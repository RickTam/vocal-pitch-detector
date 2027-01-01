import Link from "next/link";
import { nav, site } from "@/lib/site";

export function SiteFooter({ english = false }) {
  return (
    <footer className="site-footer">
      <p>{english ? "Recordings stay on your device." : site.name + " · 录音记录默认保存在你的设备上"}</p>
      <nav aria-label={english ? "Footer" : "页脚"}>
        {nav.map((item) => (
          <Link key={item.href} href={english ? item.enPath : item.href}>
            {english ? item.en : item.label}
          </Link>
        ))}
      </nav>
    </footer>
  );
}
