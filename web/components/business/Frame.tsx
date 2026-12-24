import Link from "next/link";
import { Fragment } from "react";

import { BrandMark } from "@/components/BrandMark";
import { type Collection, hasEnded, isOver, type Org } from "@/lib/business/collections";
import { currentStaff } from "@/lib/business/staff";
import { OrgTile } from "./OrgTile";
import "./business.css";

const Brand = ({ home }: { home: string }) => (
  <Link className="biz-brand" href={home}>
    <BrandMark size={26} />
    <div>
      PulsHealth <span>Enterprise</span>
    </div>
  </Link>
);

/** A public page: the offer, the documentation, the terms. */
export async function PublicFrame({ children }: { children: React.ReactNode }) {
  const signedIn = (await currentStaff().catch(() => null)) !== null;
  return (
    <div className="biz">
      <header className="biz-header">
        <Brand home={signedIn ? "/business/home" : "/business"} />
        <nav aria-label="Main">
          {!signedIn && <Link href="/business#how">How it works</Link>}
          {!signedIn && <Link href="/business#plans">Prices</Link>}
          <Link href="/business/docs">Developers</Link>
          <Link href="/business/contact">Contact</Link>
          <Link href={signedIn ? "/business/home" : "/login?next=%2Fbusiness%2Fhome"} className="biz-btn small">{signedIn ? "Your business" : "Sign in"}</Link>
        </nav>
      </header>
      <main style={{ flex: 1 }}>{children}</main>
      <footer className="biz-footer">
        <nav aria-label="More">
          <Link href="/business/docs">Developers</Link>
          <a href="https://pulshealth.com/link-builder/">Free link</a>
          <Link href="/business/terms">Terms</Link>
          <Link href="/business/data-agreement">Data agreement</Link>
          <a href="https://pulshealth.com/privacy">Privacy</a>
          <Link href="/business/contact">Contact</Link>
          <a href="https://pulshealth.com">PulsHealth for yourself</a>
        </nav>
      </footer>
    </div>
  );
}

const Signed = ({ org }: { org: Org }) => (
  <div className="biz-org">
    <span>{org.name}</span>
    <Link href="/business/settings" aria-label="Your business’s settings"><OrgTile org={org} /></Link>
    <form method="post" action="/api/auth/logout">
      <button className="biz-btn small quiet" type="submit">Sign out</button>
    </form>
  </div>
);

const ICONS = {
  home: "M3 11l9-8 9 8v9a1 1 0 0 1-1 1h-5v-7H9v7H4a1 1 0 0 1-1-1z",
  people: "M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM2 21c0-4 3-7 7-7s7 3 7 7M16 3.5a4 4 0 0 1 0 7.5M18 14.5c2.5 1 4 3.5 4 6.5",
  messages: "M4 5h16a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1h-8l-5 4v-4H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1z",
  surveys: "M6 3h12a1 1 0 0 1 1 1v16a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1zM8.5 9l1.5 1.5L12.5 8M15 9.5h1M8.5 15l1.5 1.5 2.5-2.5M15 15.5h1",
  collections: "M4 7h16M4 12h16M4 17h10",
  developers: "M8 6l-6 6 6 6M16 6l6 6-6 6",
  settings: "M4 6h10M18 6h2M4 12h2M10 12h10M4 18h8M16 18h4M14 4v4M6 10v4M12 16v4",
  help: "M9 9a3 3 0 1 1 4 3c-1 .5-1 1-1 2M12 18h.01M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20z",
} as const;
const Icon = ({ name }: { name: keyof typeof ICONS }) => (
  <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d={ICONS[name]} /></svg>
);

const NAV = [
  ["home", "Home"],
  ["people", "People"],
  ["messages", "Messages"],
  ["surveys", "Surveys"],
  ["collections", "Collections"],
  ["developers", "Developers"],
  ["settings", "Settings"],
] as const;
const TABS = [
  ["people", "People"],
  ["invite", "Invite"],
  ["collected", "Setup"],
] as const;
const LISTED = 6;

/** A signed-in business's page. With `current`, a page about that collection. */
export function Console({
  org,
  collections = [],
  current,
  tab,
  actions,
  children,
}: {
  org: Org;
  collections?: Collection[];
  current?: Collection;
  tab: (typeof NAV)[number][0] | (typeof TABS)[number][0];
  /** Beside a collection's title. */
  actions?: React.ReactNode;
  children: React.ReactNode;
}) {
  const section = current ? "collections" : tab;
  // Nothing but settings is open once a plan ended, and nothing to list before the agreement.
  const nav = hasEnded(org) ? NAV.filter(([key]) => key === "settings") : NAV;
  const open = collections.filter((c) => !isOver(c) || c.id === current?.id);
  return (
    <div className="biz">
      <header className="biz-header">
        <Brand home={hasEnded(org) ? "/business/settings/plan" : "/business/home"} />
        <Signed org={org} />
      </header>
      <div className="biz-body">
        <nav className="biz-nav" aria-label="Your business">
          {nav.map(([key, label]) => (
            <Fragment key={key}>
              <Link href={`/business/${key}`} aria-current={section === key ? (current ? "true" : "page") : undefined}><Icon name={key} />{label}</Link>
              {key === "collections" && open.length > 0 && (
                <div className="sub">
                  {open.slice(0, LISTED).map((c) => <Link key={c.id} href={`/business/c/${c.publicId}/people`} aria-current={c.id === current?.id ? "page" : undefined}>{c.title}</Link>)}
                </div>
              )}
            </Fragment>
          ))}
          <Link href="/business/contact" className="last"><Icon name="help" />Contact us</Link>
        </nav>
        <main className="biz-main">
          {current && (
            <div>
              <div className="biz-between">
                <div style={{ minWidth: 0 }}>
                  <p className="biz-small"><Link className="biz-link" href="/business/collections">Collections</Link></p>
                  <h1 style={{ overflowWrap: "anywhere" }}>{current.title}</h1>
                </div>
                {actions && <div className="biz-row">{actions}</div>}
              </div>
              <nav className="biz-tabs" aria-label="This collection">
                {TABS.map(([key, label]) => <Link key={key} href={`/business/c/${current.publicId}/${key}`} aria-current={tab === key ? "page" : undefined}>{label}</Link>)}
              </nav>
            </div>
          )}
          {children}
        </main>
      </div>
    </div>
  );
}

const SETTINGS = [
  ["", "Business"],
  ["team", "Team"],
  ["privacy", "Privacy and consent"],
  ["plan", "Plan"],
  ["agreement", "Agreement"],
  ["account", "Your sign-in"],
] as const;

/** One page of a business's settings. */
export function Settings({ org, collections, page, children }: { org: Org; collections: Collection[]; page: (typeof SETTINGS)[number][0]; children: React.ReactNode }) {
  const shown = hasEnded(org) ? SETTINGS.filter(([key]) => key === "plan" || key === "account") : SETTINGS;
  return (
    <Console org={org} collections={collections} tab="settings">
      <div>
        <h1>Settings</h1>
        <nav className="biz-tabs" aria-label="Settings">
          {shown.map(([key, label]) => <Link key={key} href={`/business/settings${key && `/${key}`}`} aria-current={page === key ? "page" : undefined}>{label}</Link>)}
        </nav>
      </div>
      {children}
    </Console>
  );
}

/** Signing the agreement: one thing to do, so no menu. */
export function SetupFrame({ org, children }: { org: Org; children: React.ReactNode }) {
  return (
    <div className="biz">
      <header className="biz-header">
        <Brand home="/business/home" />
        <Signed org={org} />
      </header>
      <main style={{ flex: 1 }}>{children}</main>
    </div>
  );
}
