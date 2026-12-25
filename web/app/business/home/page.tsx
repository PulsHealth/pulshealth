import type { Metadata } from "next";
import Link from "next/link";

import { Refresh, When } from "@/components/business/client";
import { CollectionsTable } from "@/components/business/CollectionsTable";
import { Console } from "@/components/business/Frame";
import { DailyChart, NeedsHelp, OverviewStats, ToApprove } from "@/components/business/People";
import { isOver, isReady, listCollections, needsPlan } from "@/lib/business/collections";
import { countByCollection, eventLabel, listMembers, overview, recentActivity } from "@/lib/business/members";
import { read, requireStaff } from "@/lib/business/staff";

// Where signing in leads: what to do next, then how everyone is doing.
export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Home — PulsHealth" };

export default async function HomePage() {
  const staff = await requireStaff();
  const { org } = staff;
  const [collections, o, help, asked, activity, counts] = await read(staff, async (q) => [
    await listCollections(q),
    await overview(q, null),
    await listMembers(q, null, { filter: "help", limit: 4, offset: 0 }),
    await listMembers(q, null, { filter: "asked", limit: 5, offset: 0 }),
    await recentActivity(q, 8),
    await countByCollection(q),
  ] as const);
  const open = collections.filter((c) => !isOver(c));
  const first = open[0];
  const ready = isReady(org);
  const connected = open.some((c) => c.serverResult === "ok");
  const joined = o.counts.all + o.counts.asked > 0;
  const steps: { done: boolean; title: string; why: string; href: string; action: string }[] = [
    { done: ready, title: "Sign the agreement", why: "Add your privacy notice and sign with a code we email you.", href: "/business/agreement", action: "Sign" },
    { done: collections.length > 0, title: "Create a collection", why: "Choose the data you want and where it goes.", href: "/business/new", action: "Create" },
    { done: connected, title: "Connect your server", why: "Add one key to your server, then test it.", href: first ? `/business/c/${first.publicId}/collected#server` : "/business/collections", action: "Connect" },
    ...(org.billing === "paid" ? [{ done: !needsPlan(org), title: "Choose a plan", why: "Then people can join.", href: "/business/settings/plan", action: "Choose" }] : []),
    { done: joined || o.invited > 0, title: "Invite someone", why: "Send a personal link, or one link for everyone.", href: first ? `/business/c/${first.publicId}/invite` : "/business/collections", action: "Invite" },
  ];
  const next = steps.find((s) => !s.done);

  return (
    <Console org={org} collections={collections} tab="home">
      <Refresh />
      <div className="biz-between">
        <div>
          <h1 style={{ overflowWrap: "anywhere" }}>{org.name}</h1>
          <p className="biz-lead">{next && !joined ? `${steps.length === 5 ? "Five" : "Four"} steps and data starts arriving.` : o.counts.help > 0 ? `${o.counts.help === 1 ? "1 person needs" : `${o.counts.help.toLocaleString("en-US")} people need`} help.` : o.counts.asked > 0 ? `${o.counts.asked === 1 ? "1 person waits" : `${o.counts.asked.toLocaleString("en-US")} people wait`} for you to approve them.`: joined ? "Everything is running." : "Waiting for the first person to join."}</p>
        </div>
        {ready && first && !needsPlan(org) && <div className="biz-row"><Link className="biz-btn quiet" href="/business/new">New collection</Link><Link className="biz-btn primary" href={open.length === 1 ? `/business/c/${first.publicId}/invite` : "/business/collections"}>Invite people</Link></div>}
      </div>

      {org.billing === "paid" && org.subscription?.failed && org.endsAt !== null && <p className="biz-msg error" role="status">Your last payment did not go through. Your plan ends <When at={org.endsAt} day />. <Link className="biz-link" href="/business/settings/plan">Update your card</Link></p>}
      <ToApprove o={o} asked={asked.members} collections={collections} all="/business/people?show=asked" />
      {next && (
        <section className="biz-panel">
          <div className="biz-row" style={{ justifyContent: "space-between", marginBottom: 6 }}><h2>Get started</h2><span className="biz-small biz-muted">{steps.filter((s) => s.done).length} of {steps.length} done</span></div>
          <ol className="biz-steps">
            {steps.map((s, i) => (
              <li key={s.title} className={`biz-item ${s.done ? "done" : ""}`}>
                <span className="mark" aria-hidden="true">{s.done ? "✓" : i + 1}</span>
                <div className="grow"><h3>{s.title}{s.done && <span className="biz-trap">, done</span>}</h3>{!s.done && <div className="biz-small biz-muted">{s.why}</div>}</div>
                {s === next && <Link className="biz-btn primary small" href={s.href}>{s.action}</Link>}
              </li>
            ))}
          </ol>
        </section>
      )}

      {joined && (
        <>
          <OverviewStats o={o} />
          <div className="biz-cols">
            <NeedsHelp o={o} help={help.members} business={org.name} collections={collections} all="/business/people?show=help" />
            <DailyChart o={o} />
          </div>
        </>
      )}
      {collections.length > 0 && (
        <section className="biz-panel flush">
          <div className="biz-tablehead"><h2 style={{ flex: 1 }}>Collections</h2><Link className="biz-link biz-small" href="/business/collections">See all</Link></div>
          <CollectionsTable collections={(open.length > 0 ? open : collections).slice(0, 5)} counts={counts} />
        </section>
      )}
      {activity.length > 0 && (
        <section className="biz-panel">
          <h2 style={{ marginBottom: 6 }}>Recent activity</h2>
          {activity.map((e) => {
            const c = collections.find((x) => x.id === e.collectionId);
            return (
              <div className="biz-item" key={e.id}>
                <div className="grow"><Link href={`/business/c/${c?.publicId}/people/${e.memberId}`} style={{ fontWeight: 600, textDecoration: "none" }}>{e.member}</Link><div className="biz-small biz-soft">{eventLabel(e, e.iosVersion)}{collections.length > 1 && <span className="biz-muted"> · {c?.title}</span>}</div></div>
                <span className="biz-small biz-muted"><When at={e.at} /></span>
              </div>
            );
          })}
        </section>
      )}
    </Console>
  );
}
