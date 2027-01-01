import type { Metadata } from "next";
import { site } from "@/lib/site";

export const metadata: Metadata = {
  title: "联系我们",
};

export default function ContactPage() {
  return (
    <article className="legal contact">
      <p className="eyebrow">反馈与问询</p>
      <h1>联系我们</h1>
      <p>
        使用问题、功能建议、用户协议或隐私协议相关的问询，可以通过项目的公开问题页联系我们。
      </p>
      <a className="button" href={site.issuesUrl}>
        打开问题反馈
      </a>
      <h2>请一并写上</h2>
      <ul>
        <li>设备型号，以及 iOS 或 Android 版本</li>
        <li>音调仪的版本，如果看得到</li>
        <li>你做了什么，以及实际看到的结果</li>
        <li>若是隐私请求，请说明你希望查询、更正或删除的内容</li>
      </ul>
      <p className="note">
        请不要在公开问题里粘贴完整录音，或他人的声音。需要补充材料时，我们会再说明提交方式。
      </p>
      <p>
        项目地址：
        <a href={site.repoUrl}>{site.repoUrl}</a>
      </p>
    </article>
  );
}
