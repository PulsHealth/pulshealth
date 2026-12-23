import type { Metadata } from "next";
import Link from "next/link";

import { PublicFrame } from "@/components/business/Frame";
import { requireBusiness } from "@/lib/business/config";
import { EVENTS } from "@/lib/business/events";
import { STATUS_MEANINGS } from "@/lib/business/status";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Developer documentation — PulsHealth for businesses" };

const CALLS: [string, string][] = [
  ["GET /v1/collections", "Your collections."],
  ["GET /v1/collections/{id}/members", "People, 100 at a time. ?status=help or a status name filters, ?offset= pages."],
  ["GET /v1/collections/{id}/members/{ref}", "One person, by your ID or their mem_ id."],
  ["POST /v1/collections/{id}/members/{ref}/pause", "Also /resume, /approve and /remove. Removing someone who waits for approval turns them down."],
  ["GET /v1/collections/{id}/invites", "Personal links and whether they were opened."],
  ["POST /v1/collections/{id}/invites", "A personal link. Body: {\"ref\": \"c-1074\", \"label\": \"Elio G.\"}. Both are optional."],
  ["DELETE /v1/collections/{id}/invites/{invite}", "Turn a link off before it is used."],
];
const ERRORS: [string, string][] = [
  ["400 invalid", "Something in the request is wrong; message says what."],
  ["401 unauthorized", "No valid key."],
  ["403 ended", "Your plan has ended."],
  ["404 no_collection, no_member", "Nothing of yours has that id."],
  ["429 too_many_requests", "Wait for Retry-After seconds. The limit is about 10 calls a second."],
];

const invite = (base: string) => `curl ${base}/v1/collections/col_…/invites \\
  -H "Authorization: Bearer puls_live_…" \\
  -H "Content-Type: application/json" \\
  -d '{"ref": "c-1074", "label": "Elio G."}'

{
  "id": "0b7f4c1e-…",
  "ref": "c-1074",
  "label": "Elio G.",
  "code": "7KQ2-M4XY-9TRB",
  "url": "${base}/join/…",
  "userId": "5ea4d000-0000-4000-8000-000000000001",
  "createdAt": 1797857280000,
  "openedAt": null,
  "usedAt": null
}`;
const member = (base: string) => `curl ${base}/v1/collections/col_…/members/c-1074 \\
  -H "Authorization: Bearer puls_live_…"

{
  "id": "mem_4F7K2M9QXW3T",
  "ref": "c-1074",
  "name": "Elio Garnier",
  "email": "elio@example.com",
  "status": "check_access",
  "statusSince": 1797857280000,
  "joinedAt": 1797080700000,
  "lastCheckIn": 1797857280000,
  "lastSent": 1797857280000,
  "covered": true,
  "types": [
    { "type": "HKQuantityTypeIdentifierBodyMass", "access": "probably_off", "lastSent": 1797080700000 }
  ],
  "unavailable": [],
  "turnedOff": [],
  "userId": "5ea4d000-0000-4000-8000-000000000001",
  "fixUrl": "${base}/fix/…"
}`;
const START: [string, string][] = [
  ["Create a collection", "Choose the data types and enter your server’s address."],
  ["Add its key to your server", "One line for the PulsHealth server, or the few lines of code below for your own. Then press “Test the connection”."],
  ["Create an API key", "It is on the Developers page and works for all your collections."],
  ["Make a link for each person", "Do it when they sign up in your app, and pass your own ID for them. The same ID finds them later."],
  ["Listen for changes", "Add a webhook, or ask for one person’s status when you show their page."],
];
const CONTENTS: [string, string][] = [["start", "Start here"], ["server", "Your server"], ["api", "API"], ["status", "Status"], ["surveys", "Surveys"], ["webhooks", "Webhooks"], ["errors", "Errors"]];

function Rows({ rows }: { rows: [string, string][] }) {
  return <div className="biz-panel flush biz-scroll"><table className="biz-table"><tbody>{rows.map(([k, v]) => <tr key={k}><td className="biz-mono" style={{ color: "var(--fg)", minWidth: 240 }}>{k}</td><td>{v}</td></tr>)}</tbody></table></div>;
}

export default function DocsPage() {
  const { base } = requireBusiness();
  return (
    <PublicFrame>
      <div className="biz-page biz-docs">
      <nav aria-label="On this page">{CONTENTS.map(([id, label]) => <a key={id} href={`#${id}`}>{label}</a>)}</nav>
      <article className="biz-stack" style={{ gap: 40, minWidth: 0 }}>
        <div>
          <h1>Developer documentation</h1>
          <p className="biz-lead">Readings go from each iPhone to your server. This API is about the connection: who joined, whether data arrives, and who needs help. It never returns a health value.</p>
        </div>

        <section className="biz-stack" id="start">
          <h2>Start here</h2>
          <ol className="biz-steps">
            {START.map(([title, words], i) => <li key={title} className="biz-item" style={{ alignItems: "flex-start", flexWrap: "nowrap" }}><span className="mark" aria-hidden="true">{i + 1}</span><div className="grow"><h3>{title}</h3><p className="biz-soft">{words}</p></div></li>)}
          </ol>
        </section>

        <section className="biz-stack" id="server">
          <h2>What your server needs</h2>
          <p className="biz-soft">The free <a className="biz-link" href="https://pulshealth.com/docs/server/">PulsHealth server</a> does all of this. Put your collection’s key in its .env file, then restart it:</p>
          <pre className="biz-code">PULS_COLLECTION_KEYS=pck_…</pre>
          <p className="biz-soft">Any server that reads the <a className="biz-link" href="https://pulshealth.com/docs/protocol/">sync protocol</a> works too. Every request carries the person’s id and a token made for that person:</p>
          <pre className="biz-code">{`X-User-ID: 5ea4d000-0000-4000-8000-000000000001
Authorization: Bearer pcm_…`}</pre>
          <p className="biz-soft">Accept it when the token matches the id. You keep one key, not a list of tokens:</p>
          <pre className="biz-code">{`import { createHmac, timingSafeEqual } from "node:crypto";

const id = req.headers["x-user-id"].toLowerCase();
const token = "pcm_" + createHmac("sha256", process.env.COLLECTION_KEY)
  .update(id).digest("base64url");
const sent = Buffer.from(req.headers.authorization.slice(7));
const ok = sent.length === token.length && timingSafeEqual(sent, Buffer.from(token));`}</pre>
          <p className="biz-soft">Answer 401 when it does not match. “Test the connection” on your collection’s page asks for GET /v1/capabilities with a made-up id, and expects 200.</p>
        </section>

        <section className="biz-stack" id="api">
          <h2>API</h2>
          <p className="biz-soft">Create a key on the Developers page and send it from your server, never from an app or a web page. Times are in milliseconds since 1970.</p>
          <pre className="biz-code">Authorization: Bearer puls_live_…</pre>
          <Rows rows={CALLS} />
          <h3>Make a link</h3>
          <pre className="biz-code">{invite(base)}</pre>
          <p className="biz-soft">Show url to the person as a link or a QR code, or code to type in the app. It works once. userId is the X-User-ID their iPhone will send to your server.</p>
          <h3>Look someone up</h3>
          <pre className="biz-code">{member(base)}</pre>
        </section>

        <section className="biz-stack" id="status">
          <h2>Status</h2>
          <p className="biz-soft">fixUrl is a page for that person with the steps to fix it. Show it in your app when the status is one they can fix.</p>
          <Rows rows={Object.entries(STATUS_MEANINGS)} />
          <p className="biz-soft">iPhones never tell an app that someone turned a Health permission off. The app sees a data type go empty, so check_access and probably_off are a strong hint, not a fact.</p>
          <p className="biz-soft">Each person also has two lists. unavailable: data types their iPhone is too old to have. turnedOff: optional ones they stopped sharing, sent as member.item_off, or member.item_on when back. Neither counts as missing.</p>
        </section>

        <section className="biz-stack" id="surveys">
          <h2>Survey answers</h2>
          <p className="biz-soft">Answers go from the phone to your server, with the same two headers as readings. The current PulsHealth server stores them and shows them in Grafana, on the dashboard “Survey answers”. With your own server, take this:</p>
          <pre className="biz-code">{`POST /v1/surveys

{ "id": "8c1d6a52-…", "survey": "3f0a7e19-…", "title": "Weekly reflection",
  "round": "2026-12-18", "person": "Elio Garnier", "answeredAt": 1797857280000,
  "answers": [
    { "id": "q1", "text": "How hard did training feel?", "kind": "scale", "value": 7 },
    { "id": "q2", "text": "How did you sleep?", "kind": "choice", "value": ["Well"] }
  ] }`}</pre>
          <p className="biz-soft">Keep one set for each person, survey and round, and let a later one replace it. Answer 200 with {"{"}&quot;stored&quot;: true{"}"}, and add &quot;surveys&quot; to the features list that GET /v1/capabilities returns.</p>
        </section>

        <section className="biz-stack" id="webhooks">
          <h2>Webhooks</h2>
          <p className="biz-soft">We post JSON when something changes for one person. Answer with any 2xx within 10 seconds. Otherwise we try again after 1 minute, 5 minutes, 30 minutes, 2 hours, 12 hours and a day. The same event always has the same id, so ignore one you have seen.</p>
          <pre className="biz-code">{`POST /hooks/puls
Puls-Signature: t=1797857280000,v1=5f2b…

{ "id": "43dc6b8f-…", "type": "member.check_access", "createdAt": 1797857280000,
  "collection": "col_…", "member": { "id": "mem_…", "ref": "c-1042", … } }`}</pre>
          <p className="biz-soft">Check the signature against the raw body, and refuse one more than five minutes old:</p>
          <pre className="biz-code">{`const [, t, v1] = req.headers["puls-signature"].match(/^t=(\\d+),v1=([0-9a-f]{64})$/);
const want = createHmac("sha256", process.env.SIGNING_SECRET)
  .update(t + "." + rawBody).digest("hex");
const ok = timingSafeEqual(Buffer.from(v1), Buffer.from(want))
  && Math.abs(Date.now() - Number(t)) < 300_000;`}</pre>
          <h3>Every event</h3>
          <Rows rows={EVENTS} />
        </section>

        <section className="biz-stack" id="errors">
          <h2>Errors</h2>
          <p className="biz-soft">Every error is {"{"}&quot;error&quot;: &quot;…&quot;, &quot;message&quot;: &quot;…&quot;{"}"}.</p>
          <Rows rows={ERRORS} />
        </section>
        <p className="biz-muted"><Link className="biz-link" href="/business/contact">Ask a question</Link></p>
      </article>
      </div>
    </PublicFrame>
  );
}
