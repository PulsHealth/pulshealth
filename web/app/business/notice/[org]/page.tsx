import type { Metadata } from "next";
import { notFound } from "next/navigation";

import "@/components/business/business.css";
import { requireBusiness } from "@/lib/business/config";
import { lookup } from "@/lib/business/db";
import { isUuid } from "@/lib/uuid";

// The privacy notice of a business that gave its text instead of a link. It
// is the business's own writing, so it is shown as plain text and the page
// says whose it is.
export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Privacy notice", robots: { index: false } };

export default async function NoticePage({ params }: { params: Promise<{ org: string }> }) {
  requireBusiness();
  const { org } = await params;
  const [found] = isUuid(org) ? await lookup<{ name: string; privacy_text: string }>("SELECT * FROM find_notice($1)", [org]) : [];
  if (!found) notFound();
  return (
    <div className="biz"><main style={{ flex: 1 }}>
      <article className="biz-page text">
        <div>
          <h1 style={{ overflowWrap: "anywhere" }}>{found.name} privacy notice</h1>
          <p className="biz-muted">Written by {found.name}. PulsHealth shows it for them.</p>
        </div>
        <div className="biz-soft" style={{ whiteSpace: "pre-wrap", overflowWrap: "anywhere" }}>{found.privacy_text}</div>
      </article>
    </main></div>
  );
}
