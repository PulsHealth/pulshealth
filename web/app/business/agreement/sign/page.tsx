import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";

import { resendCode, sign } from "@/app/business/actions";
import { ActionButton, ActionForm } from "@/components/business/client";
import { SetupFrame } from "@/components/business/Frame";
import { hasNotice } from "@/lib/business/collections";
import { requireStaff } from "@/lib/business/staff";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Sign with a code — PulsHealth" };

export default async function SignPage() {
  const { org } = await requireStaff();
  if (!hasNotice(org)) redirect("/business/agreement");
  return (
    <SetupFrame org={org}>
      <div className="biz-page narrow">
        <h1>Sign with a code</h1>
        <p className="biz-soft">We sent a code to <b>{org.contactEmail}</b>. Entering it signs the terms and the data agreement. That includes sections 7 (paying and ending), 8 (limits on what we owe) and 9 (law and courts).</p>
        <div className="biz-panel biz-stack">
          <ActionForm action={sign} submit="Sign">
            <label className="biz-field"><span>Code from the email</span><input className="biz-input" name="code" required inputMode="numeric" pattern="[0-9]{6}" maxLength={6} autoComplete="one-time-code" autoFocus /></label>
          </ActionForm>
          <div className="biz-row"><ActionButton action={resendCode} label="Send a new code" className="biz-btn small quiet" /><Link className="biz-link" href="/business/agreement">Back to the agreement</Link></div>
          <p className="biz-small biz-muted">We will email you a copy. We save your name and email with the time and version you signed.</p>
        </div>
      </div>
    </SetupFrame>
  );
}
