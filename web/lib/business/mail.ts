// What the business pages email, and to whom: the operator, someone an
// administrator just approved, and an approved business's own address. The
// public waitlist and contact forms can mail nobody else.

import { DailyCap, NOTICES_PER_DAY, publicBase } from "../accounts/mail";
import { mailConfig, sendMail } from "../email";
import { PEOPLE_LABELS, type People } from "./admin";
import { BOXES, DATA_AGREEMENT, TERMS, TERMS_INTRO, TERMS_VERSION } from "./terms";

const waitlistNotices = new DailyCap(NOTICES_PER_DAY);

export async function notifyWaitlist(e: { email: string; name: string; people: People; note: string }): Promise<boolean> {
  const config = mailConfig();
  if (!config?.admin || !waitlistNotices.allow()) return false;
  return sendMail(
    {
      to: config.admin,
      replyTo: e.email,
      subject: `PulsHealth: ${e.name} joined the business waitlist`,
      text: [`${e.name} (${e.email})`, `People: ${PEOPLE_LABELS[e.people]}`, ...(e.note ? ["", e.note] : []), "", `Approve or decline: ${publicBase()}/admin/businesses`].join("\n"),
    },
    config,
  );
}

const contactNotices = new DailyCap(NOTICES_PER_DAY);
/** A message from the contact page, to the operator; false when it could not be sent. */
export async function sendContact(m: { email: string; message: string }): Promise<boolean> {
  const config = mailConfig();
  if (!config?.admin || !contactNotices.allow()) return false;
  return sendMail({ to: config.admin, replyTo: m.email, subject: "PulsHealth: a message about PulsHealth for businesses", text: `From ${m.email}\n\n${m.message}` }, config);
}

export function businessApprovalText(name: string, inviteToken: string | null, days: number, pays = false, base = publicBase()): string {
  return [
    `${name} can now use PulsHealth for businesses. ${pays ? "You can set everything up first, and choose and pay for a plan before you invite people." : "There is nothing to pay."}`,
    "",
    ...(inviteToken ? [`Choose a password (this link works once, for ${days} days):`, `${base}/invite/${inviteToken}`, "", "After that, sign in at:"] : ["Sign in with your PulsHealth account at:"]),
    `${base}/business/home`,
    "",
    "If you did not ask for this, ignore this email.",
  ].join("\n");
}
export async function sendBusinessApproval(to: string, name: string, inviteToken: string | null, days: number, pays: boolean): Promise<boolean> {
  const config = mailConfig();
  if (!config || !publicBase()) return false;
  return sendMail({ to, subject: "Your PulsHealth business access is approved", text: businessApprovalText(name, inviteToken, days, pays), replyTo: config.admin ?? undefined }, config);
}

/** The code that signs the agreement. Without email set up, development prints it; production says it cannot. */
export async function sendSignCode(to: string, code: string): Promise<boolean> {
  if (!mailConfig() && process.env.NODE_ENV !== "production") {
    console.log(`[puls-web] development only: the agreement code is ${code}`);
    return true;
  }
  return sendMail({ to, subject: `${code} is your PulsHealth code`, text: `Enter ${code} to sign the PulsHealth terms for businesses. It works for 15 minutes.\n\nIf you did not ask for this, ignore this email.` });
}

export interface Signed {
  to: string;
  business: string;
  name: string;
  at: Date;
}
/** Everything the business just signed, for it to keep. */
export function signedCopyText({ to, business, name, at }: Signed, base = publicBase()): string {
  return [
    `${name} (${to}) signed for ${business} on ${at.toISOString().slice(0, 16).replace("T", " ")} UTC. Keep this email as your copy.`,
    "",
    ...BOXES.map((b) => `- ${b.label}`),
    "",
    `PULSHEALTH TERMS FOR BUSINESSES, version ${TERMS_VERSION}`,
    `${base}/business/terms`,
    "",
    TERMS_INTRO,
    ...TERMS.flatMap((c, i) => ["", `${i + 1}. ${c.title}`, c.text, ...(c.points ?? []).map((p) => `- ${p}`)]),
    "",
    `DATA PROCESSING AGREEMENT, version ${TERMS_VERSION}`,
    "Common Paper Data Processing Agreement, version 1.1, unedited, with this cover page.",
    "https://commonpaper.com/standards/data-processing-agreement/",
    `${base}/business/data-agreement`,
    "",
    ...DATA_AGREEMENT.map(([k, v]) => `${k}: ${v}`),
  ].join("\n");
}
export async function sendSignedCopy(signed: Signed): Promise<boolean> {
  const config = mailConfig();
  if (!config) return false;
  return sendMail({ to: signed.to, subject: "Your signed PulsHealth agreement", text: signedCopyText(signed), replyTo: config.admin ?? undefined }, config);
}

/** How many people wait for approval or need help, and where to see who. No names: email is not the place for them. */
export function helpAlertText(people: number, asked: number, base = publicBase()): string {
  const count = (n: number, one: string, many: string) => (n === 1 ? `1 ${one}` : `${n.toLocaleString("en-US")} ${many}`);
  return [
    ...(asked > 0 ? [count(asked, "person waits for you to approve them.", "people wait for you to approve them."), `Approve them: ${base}/business/people?show=asked`, ""] : []),
    ...(people > 0 ? [count(people, "person’s data has stopped or is incomplete.", "people’s data has stopped or is incomplete."), `See who, and send them the fix: ${base}/business/people?show=help`, ""] : []),
    `Turn these emails off: ${base}/business/settings`,
  ].join("\n");
}
export async function sendHelpAlert(to: string, people: number, asked = 0): Promise<boolean> {
  const n = people + asked;
  const what = people === 0 ? (n === 1 ? "waits for approval" : "wait for approval") : asked === 0 ? (n === 1 ? "needs help" : "need help") : "wait for you";
  return sendMail({ to, subject: `PulsHealth: ${n === 1 ? "1 person" : `${n.toLocaleString("en-US")} people`} ${what}`, text: helpAlertText(people, asked) });
}
