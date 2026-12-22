import type { Metadata } from "next";
import Link from "next/link";

import { PublicFrame } from "@/components/business/Frame";
import { param } from "@/lib/accounts/messages";
import { PEOPLE_LABELS } from "@/lib/business/admin";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Join the waitlist — PulsHealth for businesses" };

const ERRORS: Record<string, string> = {
  email: "Enter a valid email address.",
  missing: "Enter your business’s name and pick how many people.",
  throttled: "Too many requests from your network. Wait an hour, then try again.",
  unavailable: "Something went wrong on our side. Try again in a moment.",
};

export default async function WaitlistPage({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const search = await searchParams;
  const error = ERRORS[param(search.error) ?? ""];
  if (search.joined) {
    return (
      <PublicFrame>
        <div className="biz-page narrow">
          <h1>You are on the list</h1>
          <p className="biz-soft">We will write to you when you can start. You have not agreed to buy anything.</p>
          <p className="biz-muted">Free links work with your own server today. <Link className="biz-link" href="/business/link">Build a link</Link></p>
        </div>
      </PublicFrame>
    );
  }
  return (
    <PublicFrame>
      <div className="biz-page narrow">
        <h1>Join the waitlist</h1>
        <p className="biz-soft">Team and Organization open in 2027. Leave your email and we will write to you when you can start. There is nothing to pay now.</p>
        {error && <p className="biz-msg error" role="alert">{error}</p>}
        <form method="post" action="/api/business/waitlist" className="biz-panel biz-stack">
          <label className="biz-field"><span>Business or study name</span><input className="biz-input" name="name" required maxLength={80} autoComplete="organization" /></label>
          <label className="biz-field"><span>Work email</span><input className="biz-input" name="email" type="email" required maxLength={254} autoComplete="email" /></label>
          <fieldset style={{ border: 0, margin: 0, padding: 0 }}>
            <legend className="biz-label" style={{ marginBottom: 6 }}>How many people would share with you?</legend>
            <div className="biz-seg">
              {Object.entries(PEOPLE_LABELS).map(([key, label]) => (
                <label key={key}><input type="radio" name="people" value={key} required defaultChecked={key === (param(search.people) ?? "up_to_50")} />{label}</label>
              ))}
            </div>
          </fieldset>
          <label className="biz-field">
            <span>What would you use it for? Optional</span>
            <textarea className="biz-input" name="note" rows={3} maxLength={2000} placeholder="Coaching, a study, a sports team" />
            <span className="biz-small biz-muted" style={{ fontWeight: 400 }}>Please do not include health information.</span>
          </label>
          {/* Left empty by people; filled by bots that fill every field. */}
          <div className="biz-trap" aria-hidden="true"><label>Website <input name="website" tabIndex={-1} autoComplete="off" /></label></div>
          <button className="biz-btn primary block" type="submit">Join the waitlist</button>
          <p className="biz-small biz-muted">We use this only to tell you about PulsHealth for organizations. Write to support@pulshealth.com to be removed at any time. <a className="biz-link" href="https://pulshealth.com/privacy">Privacy policy</a></p>
        </form>
      </div>
    </PublicFrame>
  );
}
