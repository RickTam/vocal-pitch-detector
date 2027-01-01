export const site = {
  name: "音调仪",
  tagline: "把唱出来的音，画成可以回看的曲线",
  description:
    "音调仪是一款唱歌用的音高监视器。对着麦克风清唱，屏幕上实时画出音调曲线，用来看音准、气息是否稳住，以及颤音的起伏。",
  repoUrl: "https://github.com/RickTam/vocal-pitch-detector",
  issuesUrl: "https://github.com/RickTam/vocal-pitch-detector/issues",
  updatedOn: "2026年12月29日",
} as const;

export const nav = [
  { href: "/", enPath: "/en", en: "Overview", label: "介绍" },
  { href: "/terms", enPath: "/en/terms", en: "Terms", label: "用户协议" },
  { href: "/privacy", enPath: "/en/privacy", en: "Privacy", label: "隐私协议" },
  { href: "/contact", enPath: "/en/contact", en: "Support", label: "联系我们" },
] as const;
