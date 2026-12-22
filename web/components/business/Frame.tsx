import Link from "next/link";

import { BrandMark } from "@/components/BrandMark";
import type { Collection, Org } from "@/lib/business/collections";
import "./business.css";

export function OrgTile({ org, size = 40 }: { org: { id: string; name: string; hasLogo: boolean }; size?: number }) {
  return org.hasLogo ? (
    // Served by this viewer from the business's own upload; nothing to optimise.
    // eslint-disable-next-line @next/next/no-img-element
    <img className="biz-tile" src={`/v1/logo/${org.id}`} alt="" width={size} height={size} />
  ) : (
    <div className="biz-tile" aria-hidden="true" style={{ width: size, height: size, fontSize: size * 0.45 }}>
      {org.name.slice(0, 1).toUpperCase()}
    </div>
  );
}

const Brand = () => (
  <Link className="biz-brand" href="/business">
    <BrandMark size={26} />
    <div>
      PulsHealth <span>Enterprise</span>
    </div>
  </Link>
);

/** A public page: the offer, the waitlist, the terms. */
export function PublicFrame({ children, signedIn = false }: { children: React.ReactNode; signedIn?: boolean }) {
  return (
    <div className="biz">
      <header className="biz-header">
        <Brand />
        <nav aria-label="Main">
          <Link href="/business#plans">Plans</Link>
          <Link href="/business/docs">Developers</Link>
          <a href="mailto:support@pulshealth.com">Contact</a>
          <Link href={signedIn ? "/business/home" : "/login?next=%2Fbusiness%2Fhome"}>{signedIn ? "Your business" : "Sign in"}</Link>
        </nav>
      </header>
      <main style={{ flex: 1 }}>{children}</main>
      <footer className="biz-footer">
        Using PulsHealth for yourself?{" "}
        <a className="biz-link" href="https://pulshealth.com">The app and its prices are on pulshealth.com</a>
      </footer>
    </div>
  );
}

const TABS = [
  ["people", "People"],
  ["invite", "Invite"],
  ["collected", "What is collected"],
  ["developers", "Developers"],
] as const;

const Signed = ({ org }: { org: Org }) => (
  <div className="biz-org">
    <span>{org.name}</span>
    <OrgTile org={org} />
    <form method="post" action="/api/auth/logout">
      <button className="biz-btn small quiet" type="submit">Sign out</button>
    </form>
  </div>
);

/** A signed-in business's page. */
export function Console({
  org,
  collections = [],
  current,
  tab,
  children,
}: {
  org: Org;
  collections?: Collection[];
  current?: Collection;
  tab?: (typeof TABS)[number][0] | "plan" | "new";
  children: React.ReactNode;
}) {
  const shown = current ?? collections[0];
  const here = (t: string) => (tab === t ? ("page" as const) : undefined);
  return (
    <div className="biz">
      <header className="biz-header">
        <Brand />
        <Signed org={org} />
      </header>
      <div className="biz-body">
        <nav className="biz-nav" aria-label="Collection">
          <details className="biz-switch">
            <summary>
              <span>
                <span className="biz-small biz-muted">Collection</span>
                <b>{current ? current.title : tab === "new" ? "New collection" : "Choose one"}</b>
              </span>
              <span aria-hidden="true">▾</span>
            </summary>
            <div className="menu">
              {collections.map((c) => (
                <Link key={c.id} href={`/business/c/${c.publicId}/people`}>
                  {c.title}
                  {c.status === "closed" && <span className="biz-muted"> · closed</span>}
                </Link>
              ))}
              <Link href="/business/new">＋ New collection</Link>
            </div>
          </details>
          {shown &&
            TABS.map(([key, label]) => (
              <Link key={key} href={`/business/c/${shown.publicId}/${key}`} aria-current={here(key)}>
                {label}
              </Link>
            ))}
          <Link href="/business/plan" aria-current={here("plan")}>Plan and settings</Link>
        </nav>
        <main className="biz-main">{children}</main>
      </div>
    </div>
  );
}

/** A signed-in page before there is anything to navigate. */
export function SetupFrame({ org, children }: { org: Org; children: React.ReactNode }) {
  return (
    <div className="biz">
      <header className="biz-header">
        <Brand />
        <Signed org={org} />
      </header>
      <main style={{ flex: 1 }}>{children}</main>
    </div>
  );
}
