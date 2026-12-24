import type { Metadata } from "next";
import Link from "next/link";

import { inviteList, invitePerson, makeGroupLink, newLink, turnOffLink } from "@/app/business/actions";
import { ActionButton, ActionForm, CopyButton, When } from "@/components/business/client";
import { ApproveSwitch } from "@/components/business/ApproveSwitch";
import { Console } from "@/components/business/Frame";
import { ListedChoice } from "@/components/business/ListedChoice";
import { param } from "@/lib/accounts/messages";
import { coverage, isOpenToAll, isOver, listInvites, needsPlan } from "@/lib/business/collections";
import { KNOWN_ASKS } from "@/lib/business/definition";
import { read, requireCollectionPage } from "@/lib/business/staff";
import { displayCode } from "@/lib/business/tokens";
import { qrSvg } from "@/lib/qr";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Invite people — PulsHealth" };
const PER_PAGE = 20;

export default async function InvitePage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const page = await requireCollectionPage((await params).id);
  const { org, collection: c, collections } = page;
  const at = Math.max(1, Math.min(100_000, Number.parseInt(param((await searchParams).page) ?? "1", 10) || 1));
  const [personal, group, cover] = await read(page, async (q) => [
    await listInvites(q, c.id, "personal", PER_PAGE, (at - 1) * PER_PAGE),
    await listInvites(q, c.id, "group", 1),
    await coverage(q, org.plan),
  ] as const);
  const hidden = { collection: c.publicId };
  const codes = c.definition.known === "code";
  const everyone = group.invites[0];
  const href = (p: number) => `/business/c/${c.publicId}/invite?page=${p}`;

  if (isOver(c)) {
    return (
      <Console org={org} collections={collections} current={c} tab="invite">
        <p className="biz-msg">This collection is closed. <Link className="biz-link" href="/business/new">Create a new one</Link></p>
      </Console>
    );
  }
  if (needsPlan(org)) {
    return (
      <Console org={org} collections={collections} current={c} tab="invite">
        <p className="biz-msg">Choose a plan, and you can invite people. <Link className="biz-link" href="/business/settings/plan">See the plans</Link></p>
      </Console>
    );
  }
  return (
    <Console org={org} collections={collections} current={c} tab="invite">
      <p className="biz-muted">People tap a link and choose what to share. They need no account.{cover.limit !== null && ` ${cover.covered} of ${cover.limit} people are covered by your plan.`}</p>
      {c.serverResult !== "ok" && <p className="biz-msg">Your server does not accept this collection’s key yet. Phones cannot send until it does. <Link className="biz-link" href={`/business/c/${c.publicId}/collected#server`}>Set up your server</Link></p>}
      <div className="biz-column">
        <section className="biz-panel biz-stack">
          <div>
            <h2>One link for everyone</h2>
            <p className="biz-muted">Good for a poster or a group chat. The app asks each person for their {KNOWN_ASKS[c.definition.known].replace("their ", "")}.</p>
          </div>
          {everyone ? (
            <div className="biz-everyone">
              {/* Our own SVG of our own URL (lib/qr.ts): no input of anyone's reaches it. */}
              <div className="biz-qr" dangerouslySetInnerHTML={{ __html: qrSvg(everyone.url) }} />
              <div className="biz-stack">
                <p className="biz-code wrap">{everyone.url}</p>
                <div className="biz-row"><CopyButton text={everyone.url} label="Copy link" className="biz-btn primary" /><ActionButton action={turnOffLink} hidden={{ ...hidden, invite: everyone.id }} label="Turn off" confirm="Nobody else can join with it. Turn it off?" className="biz-btn quiet" /></div>
                <p className="biz-small biz-muted">Or they type this code in the app: <strong className="biz-mono">{displayCode(everyone.code)}</strong></p>
              </div>
            </div>
          ) : (
            <div><ActionButton action={makeGroupLink} hidden={hidden} label="Create the link" className="biz-btn primary" /></div>
          )}
          {!codes && <ApproveSwitch collection={c.publicId} initial={c.approve} />}
        </section>
        <section className="biz-panel flush">
          <div className="biz-stack" style={{ padding: "18px 20px" }}>
            <div>
              <h2>Personal links</h2>
              <p className="biz-muted">{codes ? "One link for each participant code. Each works once." : "Each works once. They tap the link, or type the invite code in the app."}</p>
            </div>
            <ActionForm action={invitePerson} hidden={hidden} submit="Create link" copyValue="Copy link">
              <div className="biz-row">
                {!codes && <label className="biz-field"><span>Name</span><input className="biz-input" name="label" maxLength={120} /></label>}
                <label className="biz-field"><span>{codes ? "Participant code" : "Your ID (optional)"}</span><input className="biz-input" name="ref" maxLength={80} required={codes} /></label>
              </div>
            </ActionForm>
            <details>
              <summary className="biz-link" style={{ cursor: "pointer" }}>{codes ? "Paste a list of codes" : "Paste a list of names"}</summary>
              <div style={{ paddingTop: 12 }}>
                <ActionForm action={inviteList} hidden={hidden} submit="Create links" tone="">
                  <label className="biz-field"><span className="biz-muted" style={{ fontWeight: 400 }}>{codes ? "One code on each line" : "One person on each line. You can add your ID after a comma."}</span><textarea className="biz-input biz-mono" name="list" rows={6} required placeholder={codes ? "HS-4471\nHS-4472" : "Rosa Klein, c-1072\nTheo Baptiste, c-1073"} /></label>
                </ActionForm>
              </div>
            </details>
          </div>
          {personal.total > 0 && (
            <>
              <div className="biz-scroll">
                <table className="biz-table" style={{ minWidth: 560 }}>
                  <thead><tr>{!codes && <th scope="col">Person</th>}<th scope="col">{codes ? "Participant code" : "Your ID"}</th><th scope="col">Invite code</th><th scope="col">State</th><th scope="col"><span className="biz-trap">Actions</span></th></tr></thead>
                  <tbody>
                    {personal.invites.map((i) => (
                      <tr key={i.id}>
                        {!codes && <th scope="row">{i.label || "No name"}</th>}
                        <td className="biz-mono">{i.ref}</td>
                        <td className="biz-mono nowrap">{i.usedAt ? "" : i.code.length <= 12 && displayCode(i.code)}</td>
                        <td className="nowrap">{i.usedAt ? (i.sending ? <>Joined <When at={i.usedAt} day /></> : "Joined, no data yet") : i.openedAt ? <>Opened <When at={i.openedAt} day /></> : "Not opened"}</td>
                        <td className="right">
                          {i.usedAt ? (
                            <ActionButton action={newLink} hidden={{ ...hidden, invite: i.id }} label="New link" confirm="For their new phone?" className="biz-btn small quiet" />
                          ) : (
                            <span className="biz-row" style={{ justifyContent: "flex-end", gap: 8 }}><CopyButton text={i.url} label="Copy link" /><ActionButton action={turnOffLink} hidden={{ ...hidden, invite: i.id }} label="Turn off" confirm="Turn it off?" className="biz-btn small quiet" /></span>
                          )}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
              {personal.total > PER_PAGE && (
                <div className="biz-tablefoot">
                  <span>{(at - 1) * PER_PAGE + 1} to {Math.min(at * PER_PAGE, personal.total)} of {personal.total.toLocaleString("en-US")}</span>
                  <span className="biz-row">{at > 1 && <Link className="biz-link" href={href(at - 1)}>Previous</Link>}{at * PER_PAGE < personal.total && <Link className="biz-link" href={href(at + 1)}>Next</Link>}</span>
                </div>
              )}
            </>
          )}
        </section>
        <section className="biz-panel biz-stack">
          <div><h2>Show in PulsHealth Share</h2><p className="biz-muted">The app’s first screen can list your name, your logo and this collection.</p></div>
          <ListedChoice key={c.listed} collection={c.publicId} initial={c.listed} canAnyone={isOpenToAll(c.definition)} approve={c.approve} />
        </section>
        <section className="biz-panel biz-stack">
          <div><h2>From your own app</h2><p className="biz-muted">Create a link when someone signs up.</p></div>
          <pre className="biz-code">{`POST /v1/collections/${c.publicId}/invites
{ "ref": "c-1074", "label": "Elio G." }`}</pre>
          <Link className="biz-link" href="/business/developers">Get an API key</Link>
        </section>
      </div>
    </Console>
  );
}
