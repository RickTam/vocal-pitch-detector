"use client";

import { usePathname } from "next/navigation";

export function LanguageSwitch() {
  const path = usePathname();
  const isEnglish = path === "/en" || path.startsWith("/en/");
  const href = isEnglish ? path.slice(3) || "/" : path === "/" ? "/en" : "/en" + path;
  return (
    <a href={href} hrefLang={isEnglish ? "zh-CN" : "en"} lang={isEnglish ? "zh-CN" : "en"}>
      {isEnglish ? "简体中文" : "English"}
    </a>
  );
}
