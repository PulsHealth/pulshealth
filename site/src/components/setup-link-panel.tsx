"use client";

import { useEffect, useState, useSyncExternalStore, type ReactNode } from "react";
import Link from "next/link";
import { Check, Copy, Server, TriangleAlert } from "lucide-react";

import { AppStoreBadge } from "@/components/app-store-badge";
import { Button } from "@/components/ui/button";
import { readRequestLink, readSetupLink, type LinkKind, type SetupLink } from "@/lib/setup-link";

const onHashChange = (notify: () => void) => {
  window.addEventListener("hashchange", notify);
  return () => window.removeEventListener("hashchange", notify);
};
const never = () => () => {};

/** iPadOS calls itself a Mac; only its touch screen gives it away. */
const isIPhoneOrIPad = () =>
  /iPhone|iPad|iPod/.test(navigator.userAgent)
  || (navigator.userAgent.includes("Macintosh") && navigator.maxTouchPoints > 1);

const WORDS = {
  setup: {
    title: "Send Health data to this server?",
    lede: "Whoever sent you this link wants PulsHealth, an iPhone app, to send some of your Health data here:",
    choose: "The app lists what this server asks for. Switch off anything you don’t want to send, then tap Continue.",
    emptyTitle: "This page opens setup links",
    empty: "A setup link connects PulsHealth on an iPhone to a server and lists the Health data that server asks for.",
  },
  once: {
    title: "Send a copy of your Health data to this server?",
    lede: "Whoever sent you this link wants PulsHealth, an iPhone app, to send one copy of some of your Health data here. Nothing is sent after that.",
    choose: "The app lists what this server asks for and for which dates. Switch off anything you don’t want to send, then tap Continue.",
    emptyTitle: "This page opens one-time links",
    empty: "A one-time link asks PulsHealth on an iPhone to send one copy of some Health data to a server, and nothing after that.",
  },
} satisfies Record<LinkKind, object>;

/**
 * The page's one job is to say who asks and hand the link to the app. What the
 * server asks for is listed in the app, which can also refuse it. The link's
 * own words are never shown: anyone can write one, and this page's address
 * would vouch for them.
 */
export function SetupLinkPanel({ kind }: { kind: LinkKind }) {
  const { hash, onIPhone } = useOpenedLink();
  // The export cannot know either; the browser fills both in at once.
  if (hash === undefined || onIPhone === undefined) return <div className="min-h-[60vh]" aria-busy="true" />;

  const link = readSetupLink(hash, kind);
  if (link.state === "none") return <NoLink kind={kind} />;
  if (link.state === "broken") return <BrokenLink />;
  return <ReadyLink kind={kind} link={link} onIPhone={onIPhone} />;
}

function useOpenedLink() {
  const hash = useSyncExternalStore(onHashChange, () => window.location.hash, () => undefined);
  const onIPhone = useSyncExternalStore(never, isIPhoneOrIPad, () => undefined);
  return { hash, onIPhone };
}

/** The same for a request for a file, which goes to no server. */
export function RequestLinkPanel() {
  const { hash, onIPhone } = useOpenedLink();
  if (hash === undefined || onIPhone === undefined) return <div className="min-h-[60vh]" aria-busy="true" />;

  const link = readRequestLink(hash);
  if (link.state === "broken") return <BrokenLink />;
  if (link.state === "none") {
    return (
      <>
        <Title>This page opens data requests</Title>
        <Lede>
          A data request asks PulsHealth on an iPhone to make a file of some Health data. If someone sent you one, open
          the whole link from their message.
        </Lede>
      </>
    );
  }
  return (
    <>
      <Title>Someone asks for a copy of your Health data</Title>
      <Lede>
        PulsHealth, an iPhone app, shows you who asks, what for and which dates. It makes a file, and you send it.
      </Lede>
      <p className="mt-4 text-muted-foreground">Continue only if you know who sent you this link.</p>
      <OpenInApp appLink={link.appLink} onIPhone={onIPhone}>
        Switch off anything you don’t want in the file, then tap Create File and send it.
      </OpenInApp>
      <p className="mt-10 border-t pt-6 text-sm text-muted-foreground">
        Your browser never sends the request in this address to pulshealth.com.
      </p>
    </>
  );
}

function ReadyLink({ kind, link, onIPhone }: {
  kind: LinkKind;
  link: Extract<SetupLink, { state: "ready" }>;
  onIPhone: boolean;
}) {
  return (
    <>
      <Title>{WORDS[kind].title}</Title>
      <Lede>{WORDS[kind].lede}</Lede>

      <div className="mt-6 flex items-center gap-4 rounded-2xl border bg-card p-5">
        <span className="flex size-12 shrink-0 items-center justify-center rounded-xl bg-brand-muted text-brand">
          <Server className="size-6" aria-hidden />
        </span>
        <div className="min-w-0">
          <p className="text-lg font-semibold [overflow-wrap:anywhere]">{link.server}</p>
          <p className="mt-0.5 flex items-center gap-1.5 text-sm text-amber-400">
            <TriangleAlert className="size-4 shrink-0" aria-hidden />
            Not verified
          </p>
        </div>
      </div>
      <p className="mt-4 text-muted-foreground">
        Continue only if you know who sent you this link.
        {!link.encrypted && " This server’s connection is not encrypted, so use it only on a network you trust."}
      </p>

      <OpenInApp appLink={link.appLink} onIPhone={onIPhone}>{WORDS[kind].choose}</OpenInApp>

      <p className="mt-10 border-t pt-6 text-sm text-muted-foreground">
        Keep this link to yourself. It works like a password for this server. Your browser never sends that part of the
        address to pulshealth.com.
      </p>
    </>
  );
}

function OpenInApp({ appLink, onIPhone, children }: { appLink: string; onIPhone: boolean; children: ReactNode }) {
  return (
    <>
      {onIPhone ? (
        <ol className="mt-8 space-y-7">
          <Step number={1} title="Get PulsHealth">
            <p>It’s free. If you already have it, make sure it’s up to date.</p>
            <AppStoreBadge className="mt-3" />
          </Step>
          <Step number={2} title="Come back here and open the link">
            <Button asChild size="lg" className="mt-2 h-12 w-full text-base">
              <a href={appLink}>Open in PulsHealth</a>
            </Button>
            <p className="mt-3 text-sm">If nothing happens, open this page in Safari and try again.</p>
          </Step>
          <Step number={3} title="Choose what to send">
            <p>{children}</p>
          </Step>
        </ol>
      ) : (
        <div className="mt-8 rounded-2xl border bg-card p-5">
          <h2 className="font-semibold">Open this page on your iPhone</h2>
          <p className="mt-1 text-muted-foreground">
            Open the message with the link there, or copy the address and send it to yourself.
          </p>
          <CopyAddress />
        </div>
      )}
    </>
  );
}

function BrokenLink() {
  return (
    <>
      <Title>This link isn’t complete</Title>
      <Lede>
        Part of it is missing or can’t be read. That can happen when a link is copied by hand or split over two lines. Go
        back to the message and open the whole link, or ask whoever sent it for a new one.
      </Lede>
    </>
  );
}

function NoLink({ kind }: { kind: LinkKind }) {
  return (
    <>
      <Title>{WORDS[kind].emptyTitle}</Title>
      <Lede>
        {WORDS[kind].empty} If someone sent you one, open the whole link from their message.
      </Lede>
      <p className="mt-6">
        <Link href="/link-builder/" className="text-brand underline-offset-4 hover:underline">
          Make a link for your own server
        </Link>
      </p>
    </>
  );
}

function Title({ children }: { children: ReactNode }) {
  return <h1 className="text-3xl font-semibold tracking-tight text-balance md:text-4xl">{children}</h1>;
}

function Lede({ children }: { children: ReactNode }) {
  return <p className="mt-3 text-lg leading-relaxed text-muted-foreground text-pretty">{children}</p>;
}

function Step({ number, title, children }: { number: number; title: string; children: ReactNode }) {
  return (
    <li className="flex gap-4">
      <span
        aria-hidden
        className="flex size-8 shrink-0 items-center justify-center rounded-full bg-brand-muted text-sm font-semibold text-brand"
      >
        {number}
      </span>
      <div className="min-w-0 flex-1 text-muted-foreground">
        <h2 className="pt-1 font-semibold text-foreground">{title}</h2>
        <div className="mt-1">{children}</div>
      </div>
    </li>
  );
}

function CopyAddress() {
  const [status, setStatus] = useState<"idle" | "copied" | "failed">("idle");

  useEffect(() => {
    if (status !== "copied") return;
    const timer = setTimeout(() => setStatus("idle"), 2000);
    return () => clearTimeout(timer);
  }, [status]);

  async function copy() {
    try {
      await navigator.clipboard.writeText(window.location.href);
      setStatus("copied");
    } catch {
      setStatus("failed");
    }
  }

  return (
    <div className="mt-4 flex flex-wrap items-center gap-3">
      <Button onClick={copy} variant="outline">
        {status === "copied" ? <Check aria-hidden /> : <Copy aria-hidden />}
        {status === "copied" ? "Copied" : "Copy the address"}
      </Button>
      <p role="status" className="text-sm text-muted-foreground">
        {status === "failed" && "Couldn’t copy. Select the address at the top of your browser instead."}
      </p>
    </div>
  );
}
