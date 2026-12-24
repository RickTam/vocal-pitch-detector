import type { ReactNode } from "react";
import { site } from "@/lib/site";

export function LegalPage({
  title,
  children,
}: {
  title: string;
  children: ReactNode;
}) {
  return (
    <article className="legal">
      <p className="eyebrow">更新日期 {site.updatedOn}</p>
      <h1>{title}</h1>
      {children}
    </article>
  );
}
