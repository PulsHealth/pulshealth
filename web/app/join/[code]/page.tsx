import type { Metadata } from "next";
import { notFound } from "next/navigation";

import { OrgTile } from "@/components/business/OrgTile";
import { Opened } from "@/components/business/client";
import { BrandMark } from "@/components/BrandMark";
import { businessConfig, clientApp } from "@/lib/business/config";
import { Refusal, readInvitation } from "@/lib/business/phone";
import { displayCode, normalizeCode } from "@/lib/business/tokens";
import { qrSvg } from "@/lib/qr";
import { requestPreview } from "@/lib/requestPreview";

// An invitation, for someone who opens the link in a browser. The app opens
// the same link itself once it is installed.
export const dynamic = "force-dynamic";
export const generateMetadata = (): Metadata => requestPreview("You’re invited to share health data");

export default async function JoinPage({ params }: { params: Promise<{ code: string }> }) {
  const config = businessConfig();
  if (!config) notFound();
  const code = normalizeCode((await params).code);
  const found = await readInvitation(code).catch((e: unknown) => {
    if (e instanceof Refusal) return e;
    throw e;
  });
  if (found instanceof Refusal) {
    return (
      <div className="biz"><main className="biz-invite">
        <BrandMark size={36} />
        <h1>{found.code === "used" ? "This link was used" : "This link does not work"}</h1>
        <p className="biz-soft">{found.message}</p>
      </main></div>
    );
  }
  const app = clientApp();
  const url = `${config.base}/join/${code}`;
  const orgId = found.business.logoUrl?.split("/").pop() ?? "";
  return (
    <div className="biz"><main className="biz-invite">
      <Opened code={code} />
      <div className="biz-stack" style={{ alignItems: "center", textAlign: "center" }}>
        <OrgTile org={{ id: orgId, name: found.business.name, hasLogo: orgId !== "" }} size={64} />
        <div><strong>{found.business.name}</strong><div className="biz-small biz-muted">Verified</div></div>
        <h1 style={{ overflowWrap: "anywhere" }}>{found.collection.title}</h1>
      </div>
      <div className="biz-panel">
        {found.collection.items.map((i) => <div className="biz-item" key={i.key}><h3 className="grow">{i.name}</h3><span className="biz-muted">{i.detail}</span></div>)}
        {/* The business typed this itself, so it stays apart from "Verified". */}
        {found.collection.ethicsRef ? <div className="biz-item"><h3 className="grow">Ethics approval</h3><span className="biz-muted" style={{ overflowWrap: "anywhere" }}>{found.collection.ethicsRef}</span></div> : null}
      </div>
      <a className="biz-btn primary block" href={`${app.scheme}://join?code=${code}&host=${encodeURIComponent(new URL(config.base).host)}`}>Open in {app.name}</a>
      <a className="biz-btn block" href={app.store}>Get {app.name} first</a>
      <details>
        <summary className="biz-link" style={{ cursor: "pointer", textAlign: "center" }}>On a computer?</summary>
        <div className="biz-stack" style={{ alignItems: "center", paddingTop: 16 }}>
          {/* Our own SVG of our own URL (lib/qr.ts). */}
          <div style={{ width: 180, background: "#fff", borderRadius: 12, padding: 10 }} dangerouslySetInnerHTML={{ __html: qrSvg(url) }} />
          <p className="biz-muted biz-small">Scan it with your iPhone{code.length <= 12 ? <>, or type <span className="biz-mono">{displayCode(code)}</span> in the app</> : null}.</p>
        </div>
      </details>
      <p className="biz-small biz-muted" style={{ textAlign: "center" }}>Nothing is shared until you review it in the app and tap Continue.</p>
    </main></div>
  );
}
