import type { Metadata } from "next";
import Link from "next/link";

import { PublicFrame } from "@/components/business/Frame";
import { param } from "@/lib/accounts/messages";
import { currentStaff } from "@/lib/business/staff";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Contact — PulsHealth for businesses" };

const ERRORS: Record<string, string> = {
  email: "Enter a valid email address.",
  missing: "Write a message first.",
  throttled: "Too many messages from your network. Wait an hour, then try again.",
  unavailable: "Your message could not be sent. Write to support@pulshealth.com instead.",
};
const STARTS: Record<string, string> = {
  team: "We would like the Team plan.",
  organization: "We would like the Organization plan.",
  custom: "We are interested in Custom. We need: ",
  details: "Please change our name or email to: ",
};

export default async function ContactPage({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const search = await searchParams;
  const staff = await currentStaff().catch(() => null);
  const error = ERRORS[param(search.error) ?? ""];
  if (search.sent) {
    return (
      <PublicFrame>
        <div className="biz-page narrow">
          <h1>Message sent</h1>
          <p className="biz-soft">We will answer by email.</p>
          <div><Link className="biz-btn" href={staff ? "/business/home" : "/business"}>Back</Link></div>
        </div>
      </PublicFrame>
    );
  }
  return (
    <PublicFrame>
      <div className="biz-page narrow">
        <h1>Contact us</h1>
        <p className="biz-soft">Ask about plans, setup or your server.</p>
        {error && <p className="biz-msg error" role="alert">{error}</p>}
        <form method="post" action="/api/business/contact" className="biz-panel biz-stack">
          <label className="biz-field"><span>Your email</span><input className="biz-input" name="email" type="email" required maxLength={254} autoComplete="email" defaultValue={staff?.session.email} /></label>
          <label className="biz-field"><span>Message</span><textarea className="biz-input" name="message" rows={7} required maxLength={4000} defaultValue={STARTS[param(search.about) ?? ""]} /><span className="biz-small biz-muted" style={{ fontWeight: 400 }}>Please do not include health information.</span></label>
          {/* Left empty by people; filled by bots that fill every field. */}
          <div className="biz-trap" aria-hidden="true"><label>Website <input name="website" tabIndex={-1} autoComplete="off" /></label></div>
          <button className="biz-btn primary block" type="submit">Send</button>
          <p className="biz-small biz-muted">Or write to <a className="biz-link" href="mailto:support@pulshealth.com">support@pulshealth.com</a>.</p>
        </form>
      </div>
    </PublicFrame>
  );
}
