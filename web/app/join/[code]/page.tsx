import type { Metadata } from "next";
import { notFound } from "next/navigation";

import { OrgTile } from "@/components/business/OrgTile";
import { Opened } from "@/components/business/client";
import { VerifiedIcon } from "@/components/Icons";
import { RequestFacts, RequestFrom, RequestGone, RequestItems, RequestPage } from "@/components/RequestParts";
import styles from "@/components/RequestInvitation.module.css";
import { typeByIdentifier } from "@/lib/catalog";
import { businessConfig, clientApp } from "@/lib/business/config";
import { DAILY, ROUTES } from "@/lib/business/definition";
import { Refusal, readInvitation } from "@/lib/business/phone";
import { displayCode, normalizeCode } from "@/lib/business/tokens";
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
    return <main className="auth-shell"><RequestGone title={found.code === "used" ? "This link was used" : "This link does not work"}>{found.message}</RequestGone></main>;
  }
  const app = clientApp(code);
  const { business, collection } = found;
  const orgId = business.logoUrl?.split("/").pop() ?? "";
  // The reader's own day is the app's to say: here it is the server's, in UTC.
  const day = (at: number) => new Date(at).toLocaleDateString("en-US", { day: "numeric", month: "short", year: "numeric", timeZone: "UTC" });
  const once = collection.cadence === "once";
  const facts: [string, string][] = [
    ["Goes to", collection.server],
    ["Age", "18 or older"],
    ["Starts from", collection.historyStart === null ? "Your first reading" : day(collection.historyStart)],
    once ? ["How often", "Once"] : ["Ends", collection.endsAt === null ? "When you leave" : day(collection.endsAt)],
  ];
  // The business typed this itself, so it stays apart from "Verified business".
  if (collection.ethicsRef) facts.push(["Ethics approval", collection.ethicsRef]);
  return (
    <main className="auth-shell">
      <Opened code={code} />
      <RequestPage
        app={app}
        appLink={`${app.scheme}://join?code=${code}&host=${encodeURIComponent(new URL(config.base).host)}`}
        scanHint={code.length <= 12 && <>, or type <span className="mono">{displayCode(code)}</span> in the app</>}
      >
        <RequestFrom picture={<OrgTile org={{ id: orgId, name: business.name, hasLogo: orgId !== "" }} size={56} />} name={business.name}>
          <VerifiedIcon size={16} />Verified business
        </RequestFrom>
        <h1 style={{ overflowWrap: "anywhere" }}>{collection.title}</h1>
        <h2>What they get</h2>
        <RequestItems items={collection.items.map((item) => {
          const type = item.key.replace(DAILY, "");
          return { key: item.key, type, group: item.key === ROUTES ? "workouts" : typeByIdentifier(type)?.group ?? "other", name: item.name, detail: `${item.detail}${item.optional ? ", optional" : ""}` };
        })} />
        <h2>How it works</h2>
        <RequestFacts facts={facts} />
        <p className={styles.notice}>Nothing is shared until you tap Continue in the app.{business.privacyUrl && <> <a href={business.privacyUrl}>Privacy notice</a></>}</p>
      </RequestPage>
    </main>
  );
}
