"use client";

import type { CSSProperties, ReactNode } from "react";
import { Mail, Route, Server, TriangleAlert, UserRound } from "lucide-react";

import { APP_STORE_URL, AppStoreBadge } from "@/components/app-store-badge";
import { HealthIcon } from "@/components/health-icon";
import { QrCode } from "@/components/qr-code";
import { BrokenLink, CopyAddress, Lede, Title, useOpenedLink } from "@/components/setup-link-panel";
import { Button } from "@/components/ui/button";
import { readRequestLink, WORKOUT, type FileRequest } from "@/lib/file-request";
import { qrRows } from "@/lib/link-builder";

/** A type's name, icon and color, by identifier. */
export type TypeLooks = Record<string, { name: string; icon: string | null; color: string }>;

/** The longest address shown as a QR code. The panel's is large enough to read off a screen. */
const QR_LIMIT = 1800;

/**
 * A request for a file, for someone whose browser opened the link: the same
 * things in the same order as the app's own review (`FileRequestReview`), and
 * the way to the app, where they answer it. Its words are its author's, so the
 * name always stands with "Not verified".
 *
 * `scanned`: the reader came from the QR code, not from a link to tap again.
 */
export function FileRequestPanel({ looks, scanned = false }: { looks: TypeLooks; scanned?: boolean }) {
  const { hash, onIPhone } = useOpenedLink();
  // The export cannot know either; the browser fills both in at once.
  if (hash === undefined || onIPhone === undefined) return <div className="min-h-[60vh]" aria-busy="true" />;

  const link = readRequestLink(hash);
  if (link.state === "none") {
    return (
      <Message>
        <Title>This page opens data requests</Title>
        <Lede>
          A data request asks PulsHealth on an iPhone to make a file of some Health data. If someone sent you one, open
          the whole link from their message.
        </Lede>
      </Message>
    );
  }
  if (link.state === "broken") return <Message><BrokenLink /></Message>;
  if (link.state === "expired") {
    return (
      <Message>
        <Title>This request has expired</Title>
        <Lede>Ask whoever sent it for a new link.</Lede>
      </Message>
    );
  }

  return (
    <div className={onIPhone ? "mx-auto max-w-xl" : "mx-auto grid max-w-xl gap-10 lg:max-w-4xl lg:grid-cols-[minmax(0,1fr)_19rem] lg:gap-12"}>
      <div className="min-w-0">
        {link.request ? <Review request={link.request} looks={looks} /> : (
          <>
            <Title>Share a copy of your data?</Title>
            <Lede>Open this request in the newest version of PulsHealth to see what it asks for.</Lede>
          </>
        )}
        <p className="mt-8 px-4 text-sm text-muted-foreground">
          Continue only if you know who sent you this link. Your browser never sends the request to pulshealth.com.
        </p>
      </div>
      {onIPhone ? <GetTheApp appLink={link.appLink} scanned={scanned} /> : <OpenOnIPhone hash={hash} />}
    </div>
  );
}

function Review({ request, looks }: { request: FileRequest; looks: TypeLooks }) {
  const facts: [string, string][] = [["How often", "Once"], ["Dates", request.dates]];
  if (request.title) facts.unshift(["Request", request.title]);
  if (!request.goesTo) facts.push(["Goes to", "Wherever you choose"]);
  if (request.contact) facts.push(["Contact", request.contact]);
  const ToIcon = request.goesTo?.includes("@") ? Mail : Server;

  return (
    <>
      <div className="flex items-center gap-4">
        <span className="flex size-14 shrink-0 items-center justify-center rounded-2xl bg-muted text-muted-foreground">
          <UserRound className="size-7" aria-hidden />
        </span>
        <div className="min-w-0">
          <p className="text-lg font-semibold [overflow-wrap:anywhere]"><bdi>{request.name ?? "No name given"}</bdi></p>
          <p className="mt-0.5 flex items-center gap-1.5 text-sm text-muted-foreground">
            <TriangleAlert className="size-4 shrink-0 text-amber-500" aria-hidden />
            Not verified
          </p>
        </div>
      </div>
      <div className="mt-5"><Title>Share a copy of your data?</Title></div>
      {request.message && (
        <p className="mt-3 text-lg leading-relaxed text-muted-foreground [overflow-wrap:anywhere]">“<bdi>{request.message}</bdi>”</p>
      )}
      {request.goesTo && (
        <p className="mt-3 flex items-start gap-2 text-lg">
          <ToIcon className="mt-1 size-5 shrink-0 text-muted-foreground" aria-hidden />
          <span className="min-w-0 [overflow-wrap:anywhere]">Goes to <strong className="font-semibold">{request.goesTo}</strong></span>
        </p>
      )}

      <Heading>What it asks for</Heading>
      <ul className="overflow-hidden rounded-2xl bg-card">
        {request.types.flatMap(({ type, detail }) => {
          const { name, icon, color } = Object.hasOwn(looks, type) ? looks[type] : { name: "Health data", icon: null, color: "#98989f" };
          const row = <TypeRow key={type} color={color} name={name} detail={detail} icon={<HealthIcon iconName={icon} className="size-5" aria-hidden />} />;
          return type === WORKOUT && request.routes
            ? [row, <TypeRow key="routes" color={color} name="GPS routes" detail="GPS maps" icon={<Route className="size-5" aria-hidden />} />]
            : [row];
        })}
      </ul>

      <Heading>How it works</Heading>
      <dl className="overflow-hidden rounded-2xl bg-card pl-4">
        {facts.map(([name, value]) => (
          <div key={name} className="flex justify-between gap-5 border-t py-3.5 pr-4 first:border-t-0">
            <dt className="shrink-0">{name}</dt>
            <dd className="min-w-0 text-right text-muted-foreground [overflow-wrap:anywhere]"><bdi>{value}</bdi></dd>
          </div>
        ))}
      </dl>
    </>
  );
}

function TypeRow({ color, icon, name, detail }: { color: string; icon: ReactNode; name: string; detail: string }) {
  return (
    <li className="group flex items-center gap-3.5 pl-4">
      <span
        style={{ "--tint": color } as CSSProperties}
        className="flex size-9 shrink-0 items-center justify-center rounded-[10px] bg-[color-mix(in_srgb,var(--tint)_18%,transparent)] text-(--tint)"
      >
        {icon}
      </span>
      <span className="min-w-0 flex-1 border-t py-3 pr-4 group-first:border-t-0">
        <span className="block">{name}</span>
        <span className="block text-sm text-muted-foreground">{detail}</span>
      </span>
    </li>
  );
}

/** Always in reach, however long the list is, like the app's own button. */
function GetTheApp({ appLink, scanned }: { appLink: string; scanned: boolean }) {
  const button = "h-12 flex-1 rounded-full text-base font-semibold";
  return (
    <div data-bottom-bar className="fixed inset-x-0 bottom-0 z-40 border-t bg-background px-5 pt-3 pb-[calc(0.75rem+env(safe-area-inset-bottom))]">
      <div className="mx-auto max-w-xl text-center">
        <div className="flex gap-3">
          <Button asChild size="lg" variant={scanned ? "outline" : "default"} className={button}>
            <a href={APP_STORE_URL}>{scanned ? "Download" : "Download PulsHealth"}</a>
          </Button>
          {scanned && <Button asChild size="lg" className={button}><a href={appLink}>Open the app</a></Button>}
        </div>
        <p className="mt-2 text-sm text-muted-foreground">
          {scanned ? <span className="inline-block py-1">New to PulsHealth? Download it first.</span> : (
            <>
              Then tap the link again. Have it already?{" "}
              <a href={appLink} className="inline-block py-1 font-medium text-brand">Open the app</a>
            </>
          )}
        </p>
      </div>
    </div>
  );
}

/**
 * The code leads to `/request/scan/`, which iOS leaves to the browser: PulsHealth
 * up to 2.8 opens for a web link read by the Camera, but never gets its address.
 */
function OpenOnIPhone({ hash }: { hash: string }) {
  const code = qrRows(`${window.location.origin}/request/scan/${hash}`, QR_LIMIT);
  return (
    <aside className="self-start rounded-2xl bg-card p-6 text-center lg:sticky lg:top-24">
      <h2 className="text-lg font-semibold">Open it on your iPhone</h2>
      {code && <QrCode rows={code} className="mx-auto mt-4 w-full max-w-64 rounded-xl bg-white" />}
      <p className="mt-4 text-muted-foreground">
        {code ? "Scan with your iPhone’s camera." : "Copy the address and send it to yourself."}
      </p>
      <div className="flex justify-center"><CopyAddress /></div>
      <div className="mt-6 border-t pt-5">
        <p className="text-sm text-muted-foreground">You need PulsHealth, a free iPhone app.</p>
        <AppStoreBadge className="mt-3" />
      </div>
    </aside>
  );
}

function Heading({ children }: { children: ReactNode }) {
  return <h2 className="mt-8 mb-2.5 pl-4 text-sm font-semibold text-muted-foreground">{children}</h2>;
}

function Message({ children }: { children: ReactNode }) {
  return <div className="mx-auto max-w-xl">{children}</div>;
}
