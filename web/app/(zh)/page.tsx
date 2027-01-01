import Image from "next/image";
import Link from "next/link";
import { site } from "@/lib/site";

const features = [
  {
    title: "实时音调曲线",
    body: "横轴是时间，纵轴是音名，每一格是一个半音。唱的时候就能看见音准有没有落在格子上。",
  },
  {
    title: "左侧琴键",
    body: "白键铺满音高轴，黑键落在相邻白键中间。键面够大时标出音名，点按或上下滑奏都会发声。",
  },
  {
    title: "回看和缩放",
    body: "停下以后可以播放回看。曲线能左右上下拖动，也能双指缩放，缩小后时间刻度会自动合并。",
  },
  {
    title: "节拍",
    body: "可以开节拍器，也可以在横轴上看节拍刻度。",
  },
  {
    title: "练声",
    body: "每日练声在 VocalFit。练习按你的音域安排，打开就能唱。音调仪继续用来看这一句准不准。",
    href: "https://vocalfit.app/",
  },
  {
    title: "导入和保存",
    body: "免费导入音频、录音并回放最近 3 条记录。一次买断后，可查看本机全部历史并导出录音。",
  },
  {
    title: "曲线滤波",
    body: "打开后会去掉短促的跳音和八度误判，曲线更容易看出这一句有没有唱稳。",
  },
];

export default function HomePage() {
  return (
    <>
      <section className="hero">
        <div className="hero-copy">
          <p className="eyebrow">唱歌用的音高监视器</p>
          <h1>{site.tagline}</h1>
          <p className="lede">{site.description}</p>
          <div className="hero-actions">
            <Link className="button" href="/contact">
              联系我们
            </Link>
            <Link className="text-link" href="/privacy">
              看隐私协议
            </Link>
          </div>
          <p className="platforms">iOS 18 及以上 · Android 8.0 及以上</p>
        </div>
        <figure className="phone">
          <Image
            src="/app-monitor.png"
            alt="音调仪监视器：左侧琴键，中间是音高格子，底部是录制按钮"
            width={1320}
            height={2868}
            priority
          />
        </figure>
      </section>

      <section className="section">
        <h2>练的时候能看见什么</h2>
        <div className="feature-grid">
          {features.map((feature) => (
            <article key={feature.title}>
              <h3>{feature.title}</h3>
              <p>
                {feature.body}
                {"href" in feature ? (
                  <>
                    {" "}
                    <a href={feature.href}>打开 VocalFit</a>
                  </>
                ) : null}
              </p>
            </article>
          ))}
        </div>
      </section>

      <section className="section split">
        <div>
          <h2>声音留在你这边</h2>
          <p>
            麦克风只用于检测音高和保存你主动录下的内容。录音记录、导入的音频和设置都保存在设备本地。音调仪不要求注册账号，也不会把录音上传到我们的服务器。
          </p>
        </div>
        <div>
          <h2>先看清楚再使用</h2>
          <p>
            使用前可以阅读
            <Link href="/terms">用户协议</Link>
            和
            <Link href="/privacy">隐私协议</Link>
            。检测结果用来辅助练唱，不能代替专业的听音或医疗判断。
          </p>
        </div>
      </section>
    </>
  );
}
