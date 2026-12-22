import type { Metadata } from "next";

import { PublicFrame } from "@/components/business/Frame";
import { TERMS, TERMS_INTRO, TERMS_VERSION } from "@/lib/business/terms";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "PulsHealth terms for businesses" };

export default function TermsPage() {
  return (
    <PublicFrame>
      <article className="biz-page text">
        <div>
          <h1>PulsHealth terms for businesses</h1>
          <p className="biz-lead">Version {TERMS_VERSION}. {TERMS_INTRO}</p>
        </div>
        {TERMS.map((c, i) => (
          <section key={c.title} className="biz-stack" style={{ gap: 6 }}>
            <h2>{i + 1}. {c.title}</h2>
            <p className="biz-soft">{c.text}</p>
            {c.points && <ul className="biz-soft" style={{ paddingLeft: 22, listStyle: "disc" }}>{c.points.map((p) => <li key={p}>{p}</li>)}</ul>}
          </section>
        ))}
      </article>
    </PublicFrame>
  );
}
