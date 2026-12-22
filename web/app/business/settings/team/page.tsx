import type { Metadata } from "next";

import { addTeammate, dropTeammate } from "@/app/business/actions";
import { ActionButton, ActionForm, KeepOutcome, When } from "@/components/business/client";
import { Settings } from "@/components/business/Frame";
import { listCollections } from "@/lib/business/collections";
import { read, requireStaff } from "@/lib/business/staff";
import { listTeam } from "@/lib/business/team";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Team — PulsHealth" };

export default async function TeamPage() {
  const staff = await requireStaff();
  const [collections, team] = await Promise.all([read(staff, listCollections), listTeam(staff.session.id)]);
  const owner = team.some((t) => t.you && t.owner);
  return (
    <Settings org={staff.org} collections={collections} page="team">
      <KeepOutcome copyValue="Copy link">
        {owner && (
          <section className="biz-panel biz-stack" style={{ maxWidth: 720 }}>
            <div><h2>Add a teammate</h2><p className="biz-muted">They can do everything you can, except change the team.</p></div>
            <ActionForm action={addTeammate} submit="Create link">
              <label className="biz-field"><span>Their email</span><input className="biz-input" name="email" type="email" required maxLength={254} autoComplete="off" /></label>
            </ActionForm>
          </section>
        )}
        <section className="biz-panel" style={{ maxWidth: 720 }}>
          <h2 style={{ marginBottom: 6 }}>Your team</h2>
          {team.map((t) => (
            <div className="biz-item" key={t.userId}>
              <div className="grow"><h3 style={{ overflowWrap: "anywhere" }}>{t.email}</h3><div className="biz-small biz-muted">{t.owner ? "Owner" : "Teammate"}{t.you ? ", you" : t.joined ? <>, last here <When at={t.lastSeenAt} none="a while ago" /></> : ", has not used the link yet"}</div></div>
              {owner && !t.owner && (
                <span className="biz-row" style={{ gap: 8 }}>
                  {!t.joined && <ActionButton action={addTeammate} hidden={{ email: t.email }} label="New link" className="biz-btn small quiet" />}
                  <ActionButton action={dropTeammate} hidden={{ user: t.userId }} label="Remove" confirm="They are signed out and their account is deleted. Remove?" className="biz-btn small danger" />
                </span>
              )}
            </div>
          ))}
        </section>
      </KeepOutcome>
    </Settings>
  );
}
