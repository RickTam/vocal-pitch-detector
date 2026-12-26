export const site = {
  name: "音调仪",
  tagline: "把唱出来的音，画成可以回看的曲线",
  description:
    "音调仪是一款唱歌用的音高监视器。对着麦克风清唱，屏幕上实时画出音调曲线，用来看音准、气息是否稳住，以及颤音的起伏。",
  repoUrl: "https://github.com/RickTam/vocal-pitch-detector",
  issuesUrl: "https://github.com/RickTam/vocal-pitch-detector/issues",
  updatedOn: "2026年12月24日",
} as const;

export const nav = [
  { href: "/", label: "介绍" },
  { href: "/terms", label: "用户协议" },
  { href: "/privacy", label: "隐私协议" },
  { href: "/contact", label: "联系我们" },
] as const;
