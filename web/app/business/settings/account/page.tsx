import type { Metadata } from "next";

import { When } from "@/components/business/client";
import { Settings } from "@/components/business/Frame";
import { describeAgent } from "@/lib/accounts/agent";
import { errorMessage, noticeMessage, param } from "@/lib/accounts/messages";
import { PASSWORD_MIN_LENGTH } from "@/lib/accounts/password";
import { listSessions } from "@/lib/accounts/session";
import { requireSettings } from "@/lib/business/staff";

// The same forms as /account; `from` brings the answer back here.
export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Your sign-in — PulsHealth" };

export default async function SignInPage({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const staff = await requireSettings();
  const { session } = staff;
  const sessions = await listSessions(session.accountId, session.id);
  const search = await searchParams;
  const error = errorMessage(param(search.error));
  const notice = noticeMessage(param(search.notice));
  return (
    <Settings org={staff.org} collections={staff.collections} page="account">
      {error && <p className="biz-msg error" role="alert">{error}</p>}
      {notice && <p className="biz-msg good" role="status">{notice}</p>}
      <div className="biz-cols" style={{ alignItems: "flex-start" }}>
        <section className="biz-panel biz-stack" style={{ flex: "1 1 340px" }}>
          <h2>Password</h2>
          <p className="biz-muted">You sign in as {session.email}.</p>
          <form method="post" action="/api/auth/password" className="biz-stack">
            <input type="hidden" name="from" value="business" />
            <input type="text" name="username" value={session.email} autoComplete="username" readOnly hidden />
            <label className="biz-field"><span>Current password</span><input className="biz-input" name="current" type="password" autoComplete="current-password" required /></label>
            <label className="biz-field"><span>New password</span><input className="biz-input" name="password" type="password" autoComplete="new-password" minLength={PASSWORD_MIN_LENGTH} required /></label>
            <label className="biz-field"><span>New password again</span><input className="biz-input" name="confirm" type="password" autoComplete="new-password" minLength={PASSWORD_MIN_LENGTH} required /></label>
            <p className="biz-small biz-muted">At least {PASSWORD_MIN_LENGTH} characters. This signs out your other browsers.</p>
            <div><button className="biz-btn primary" type="submit">Change password</button></div>
          </form>
        </section>
        <section className="biz-panel" style={{ flex: "1 1 340px" }}>
          <h2 style={{ marginBottom: 6 }}>Where you are signed in</h2>
          {sessions.map((s) => (
            <div className="biz-item" key={s.id}>
              <div className="grow"><h3>{describeAgent(s.userAgent)}</h3><div className="biz-small biz-muted">{s.current ? "This browser" : <>Last used <When at={s.lastSeenAt} /></>}</div></div>
              {!s.current && (
                <form method="post" action="/api/auth/sessions"><input type="hidden" name="from" value="business" /><input type="hidden" name="session" value={s.id} /><button className="biz-btn small" type="submit">Sign out</button></form>
              )}
            </div>
          ))}
          {sessions.length > 2 && (
            <form method="post" action="/api/auth/sessions" style={{ paddingTop: 12 }}><input type="hidden" name="from" value="business" /><input type="hidden" name="session" value="others" /><button className="biz-btn small quiet" type="submit">Sign out everywhere else</button></form>
          )}
        </section>
      </div>
    </Settings>
  );
}
