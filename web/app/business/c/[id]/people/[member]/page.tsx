import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";

import { memberAction, newLinkForMember } from "@/app/business/actions";
import { ActionButton, CopyButton, Refresh, When } from "@/components/business/client";
import { Console } from "@/components/business/Frame";
import { Decide } from "@/components/business/People";
import { Avatar, Spark, StatusMark } from "@/components/business/parts";
import { remindersFor } from "@/lib/business/collections";
import { requireBusiness } from "@/lib/business/config";
import { items, parseDefinition } from "@/lib/business/definition";
import { requestFor } from "@/lib/business/inbox";
import { helpFor, helpMessage, onAndroid, phoneName } from "@/lib/business/help";
import { eventLabel, fixUrl, memberByRef, memberEvents, memberTypeDays } from "@/lib/business/members";
import { reminderDue } from "@/lib/business/reminders";
import { read, requireCollectionPage } from "@/lib/business/staff";
import { needsHelp } from "@/lib/business/status";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "One person — PulsHealth" };

export default async function PersonPage({ params }: { params: Promise<{ id: string; member: string }> }) {
  const { id, member } = await params;
  const page = await requireCollectionPage(id);
  const { org, collection: c, collections } = page;
  const found = await read(page, async (q) => {
    const m = await memberByRef(q, c.id, decodeURIComponent(member));
    return m && { m, days: await memberTypeDays(q, m.id), events: await memberEvents(q, m.id), asked: await requestFor(q, { id: m.id, collectionId: c.id, joinedAt: new Date(m.joinedAt) }, parseDefinition(c.definition)) };
  });
  if (!found) notFound();
  const { m, days, events, asked } = found;
  const gone = m.status === "left" || m.status === "removed";
  const help = needsHelp(m.status) ? helpFor(m) : null;
  const message = help?.forPerson ? helpMessage(m, org.name, fixUrl(requireBusiness(), m.id)) : null;
  const reminder = m.status === "quiet" ? reminderDue(remindersFor(c), m.lastCheckInAt) : null;
  const hidden = { member: m.id };
  const waits = m.status === "asked";
  const details: [string, React.ReactNode][] = [
    ...(m.email ? [["Email, as they typed it", <span key="e" style={{ overflowWrap: "anywhere" }}>{m.email}</span>] as [string, React.ReactNode]] : []),
    ["Last check-in", <When key="c" at={m.lastCheckInAt} />],
    ["Background refresh", m.backgroundRefresh === null ? "Not known" : m.backgroundRefresh ? "On" : "Off"],
    onAndroid(m.iosVersion) ? ["System", m.iosVersion] : ["iOS", m.iosVersion ?? "Not known"],
    ["PulsHealth", m.appVersion ?? "Not known"],
    ["Covered by your plan", m.covered ? "Yes" : waits ? "Decided when you approve" : "No"],
    ["X-User-ID on your server", <span key="u" className="biz-mono biz-small">{m.personId}</span>],
  ];

  return (
    <Console org={org} collections={collections} current={c} tab="people">
      <Refresh />
      <div className="biz-between">
        <div>
                   <div className="biz-row" >
            <Avatar label={m.label} />
            <h2 style={{ fontSize: 24, lineHeight: "32px", overflowWrap: "anywhere" }}>{m.label}</h2>
            <StatusMark status={m.status} />
          </div>
          <p className="biz-muted" style={{ marginTop: 6 }}>{m.ref && <>Your ID <span className="biz-mono">{m.ref}</span> · </>}{waits ? "Asked" : "Joined"} <When at={m.joinedAt} day /></p>
        </div>
        {waits && <Decide member={m.id} />}
        {!gone && !waits && (
          <div className="biz-row">
            {m.status === "paused" ? m.pausedBy === "business" && <ActionButton action={memberAction} hidden={{ ...hidden, change: "resume" }} label="Resume" /> : m.status !== "done" && <ActionButton action={memberAction} hidden={{ ...hidden, change: "pause" }} label="Pause" />}
            <Link className="biz-btn small" href={`/business/messages?to=${m.publicId}`}>Message</Link>
            <ActionButton action={newLinkForMember} hidden={hidden} label="Link for a new phone" confirm="Their current phone keeps working until the new one joins. Make the link?" />
            <ActionButton action={memberAction} hidden={{ ...hidden, change: "remove" }} label="Remove" confirm="Their phone stops sending. What your server has stays. Remove?" className="biz-btn small danger" />
          </div>
        )}
      </div>

      {help && (
        <section className="biz-panel biz-stack" style={{ borderColor: "var(--warn)" }}>
          <div><h2>{help.title}</h2><p className="biz-soft">{help.why}</p>{reminder && <p className="biz-soft">{`Their ${phoneName(m.iosVersion)} ${reminder.past ? "was" : "is"} due to remind them on`} <When at={reminder.at} day />.</p>}</div>
          {message && (
            <>
              <p className="biz-code wrap" style={{ fontFamily: "inherit", fontSize: 14 }}>{message}</p>
              <div className="biz-row"><CopyButton text={message} label="Copy message" className="biz-btn primary" /><span className="biz-small biz-muted">This page updates by itself.</span></div>
            </>
          )}
        </section>
      )}
      {waits && <p className="biz-msg">They asked to join. Nothing is sent until you approve. They typed their details themselves, and PulsHealth has not checked them.</p>}
      {m.status === "paused" && <p className="biz-msg">{m.pausedBy === "business" ? "You paused this. Nothing is sent until you resume." : "They paused this in the app. Only they can resume it."}</p>}

      <section className="biz-panel flush">
        <div className="biz-tablehead"><h2 style={{ flex: 1 }}>What is arriving</h2><span className="biz-small biz-muted">Last 30 days</span></div>
        <div className="biz-scroll">
          <table className="biz-table" style={{ minWidth: 760 }}>
            <thead><tr><th scope="col">Data type</th><th scope="col">Last sent</th><th scope="col">This week</th><th scope="col">Each day</th><th scope="col">State</th></tr></thead>
            <tbody>
              {items(c.definition).map((i) => {
                const t = m.types.find((x) => x.type === i.key);
                return (
                  <tr key={i.key}>
                    <th scope="row">{i.name}<div className="biz-small biz-muted" style={{ fontWeight: 400 }}>{i.detail}</div></th>
                    <td className="nowrap">{t ? <When at={t.lastSent} /> : ""}</td>
                    <td>{t ? (days[i.key]?.weekRecords ?? 0).toLocaleString("en-US") : ""}</td>
                    <td>{t && <Spark values={days[i.key]?.days ?? Array.from({ length: 30 }, () => 0)} label={`${i.name}, records each day for 30 days`} />}</td>
                    <td className="nowrap">{!t ? <span className="biz-muted">{m.unavailable.includes(i.key) ? `Not available on this ${phoneName(m.iosVersion)}` : m.turnedOff.includes(i.key) ? "They turned it off" : asked?.items.some((x) => x.key === i.key) ? "Asked, no answer yet" : "They chose not to share it"}</span> : t.access === "probably_off" ? <span className="biz-status help"><i aria-hidden="true" />Probably off</span> : t.access === "ok" ? <span className="biz-status good"><i aria-hidden="true" />Arriving</span> : <span className="biz-status"><i aria-hidden="true" />Nothing yet</span>}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      </section>

      <div className="biz-cols">
        <section className="biz-panel biz-stack" style={{ flex: "1 1 320px" }}>
          <h2>Phone</h2>
          <dl className="biz-dl">{details.map(([k, v]) => <div key={k} style={{ display: "contents" }}><dt>{k}</dt><dd>{v}</dd></div>)}</dl>
        </section>
        <section className="biz-panel biz-stack" style={{ flex: "1 1 320px" }}>
          <h2>History</h2>
          <dl className="biz-dl" style={{ gridTemplateColumns: "1fr auto" }}>
            {events.map((e) => <div key={e.id} style={{ display: "contents" }}><dt style={{ color: "var(--fg)" }}>{eventLabel(e, m.iosVersion)}</dt><dd className="biz-muted"><When at={e.at} /></dd></div>)}
          </dl>
        </section>
      </div>
    </Console>
  );
}
