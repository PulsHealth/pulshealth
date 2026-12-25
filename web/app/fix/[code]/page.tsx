import type { Metadata } from "next";
import { notFound } from "next/navigation";

import "@/components/business/business.css";
import { BrandMark } from "@/components/BrandMark";
import { businessConfig, memberApp } from "@/lib/business/config";
import { named, onAndroid, phoneName } from "@/lib/business/help";
import { itemName } from "@/lib/business/definition";
import { readFix } from "@/lib/business/phone";
import { needsHelp, type Status } from "@/lib/business/status";

// Behind a fix-it link: how to turn sharing back on. It names the business
// and the data types, never the person, since the link may be forwarded.
export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Turn sharing back on — PulsHealth" };

// Where Health Connect and the battery page are differs between phones; the search
// in Settings finds the first on all of them.
const androidSteps = (types: string[]) => types.length
  ? ["Open Settings and search for Health Connect.", "Tap App permissions, then PulsHealth.", `Turn on ${types.map(itemName).join(", ")}.`, "Open PulsHealth. It sends what was missed."]
  : ["Open PulsHealth and leave it open for a minute.", "In Settings, tap Apps, then PulsHealth, then Battery, and allow it to run in the background.", "If you deleted the app, install it again and ask for a new link."];

export default async function FixPage({ params }: { params: Promise<{ code: string }> }) {
  if (!businessConfig()) notFound();
  const { code } = await params;
  const found = await readFix(code);
  if (!found) notFound();
  const working = !needsHelp(found.status as Status);
  const access = found.types.length > 0;
  const app = memberApp(found.appVersion);
  const android = onAndroid(found.iosVersion);
  const phone = phoneName(found.iosVersion);
  const steps = android ? androidSteps(found.types) : access
    ? ["Open the Health app and tap your picture, top right.", `Tap Apps, then ${app.name}.`, `Turn on ${found.types.map(itemName).join(", ")}.`, `Open ${app.name}. It sends what was missed.`]
    : [`Open ${app.name} and leave it open for a minute.`, `In Settings, tap Apps, then ${app.name}, and turn on Background App Refresh.`, "If you deleted the app, install it again and ask for a new link."];
  return (
    <div className="biz"><main className="biz-invite">
      <BrandMark size={36} />
      <div>
        <h1>{working ? "It is working" : access ? `Turn ${named(found.types)} back on` : "Start sending again"}</h1>
        <p className="biz-soft" style={{ marginTop: 8 }}>{working ? `Your ${phone} is connected to ${found.business}.` : access ? `${found.business} stopped getting this from your ${phone}. Health access is probably off.` : `${found.business} has not heard from your ${phone} for a while.`}</p>
      </div>
      {!working && (
        <>
          <ol className="biz-panel" style={{ listStyle: "none" }}>{steps.map((s, i) => <li className="biz-item" key={s}><span className="biz-avatar" aria-hidden="true">{i + 1}</span><span className="grow">{s}</span></li>)}</ol>
          {/* The Android app has no page for this link. */}
          {!android && <a className="biz-btn primary block" href={`${app.scheme}://fix?code=${encodeURIComponent(code)}`}>Open {app.name}</a>}
        </>
      )}
    </main></div>
  );
}
