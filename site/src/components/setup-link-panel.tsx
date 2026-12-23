"use client";

import { useEffect, useState, useSyncExternalStore, type ReactNode } from "react";
import Image from "next/image";
import Link from "next/link";
import { Check, Copy, TriangleAlert } from "lucide-react";

import { APP_STORE_URL } from "@/components/app-store-badge";
import { Button } from "@/components/ui/button";
import { readSetupLink, type LinkKind, type SetupLink } from "@/lib/setup-link";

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
    title: "You’re asked to share health data",
    often: "Keeps sending until you stop.",
    emptyTitle: "This page opens setup links",
    empty: "A setup link connects PulsHealth on an iPhone to a server and lists the Health data that server asks for.",
  },
  once: {
    title: "You’re asked for a copy of your health data",
    often: "One copy, and nothing after that.",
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
  const hash = useSyncExternalStore(onHashChange, () => window.location.hash, () => undefined);
  const onIPhone = useSyncExternalStore(never, isIPhoneOrIPad, () => undefined);
  // The export cannot know either; the browser fills both in at once.
  if (hash === undefined || onIPhone === undefined) return <div className="min-h-[60vh]" aria-busy="true" />;

  const link = readSetupLink(hash, kind);
  if (link.state === "none") return <NoLink kind={kind} />;
  if (link.state === "broken") return <BrokenLink />;
  return <ReadyLink kind={kind} link={link} onIPhone={onIPhone} />;
}

function ReadyLink({ kind, link, onIPhone }: {
  kind: LinkKind;
  link: Extract<SetupLink, { state: "ready" }>;
  onIPhone: boolean;
}) {
  return (
    <div className="mx-auto flex w-full max-w-md flex-col items-center text-center">
      <span className="grid size-26 place-items-center rounded-3xl bg-white shadow-[0_24px_60px_-20px_#0092ff80]">
        <Image src="/logo.svg" alt="" width={92} height={92} />
      </span>
      <h1 className="mt-7 text-[2.125rem] leading-[1.08] font-bold tracking-tight text-balance sm:text-[2.75rem]">
        {WORDS[kind].title}
      </h1>
      {/* The one fact to check. The link's own words are never shown here. */}
      <p className="mt-4 text-xl font-semibold [overflow-wrap:anywhere]">{link.server}</p>
      <p className="mt-1 flex items-center gap-1.5 text-amber-400">
        <TriangleAlert className="size-4 shrink-0" aria-hidden />
        {link.encrypted ? "Not verified" : "Not verified, not encrypted"}
      </p>

      {onIPhone ? (
        <>
          <a className="mt-9 block w-full max-w-[330px]" href={APP_STORE_URL} aria-label="Download PulsHealth on the App Store">
            <Image src="/download_app_store_white.svg" alt="" width={330} height={110} className="h-auto w-full" />
          </a>
          <p className="mt-4 text-[1.0625rem] text-muted-foreground">Then come back and tap the link again.</p>
          <Button asChild variant="outline" className="mt-7 h-14 w-full max-w-[330px] rounded-2xl text-lg font-semibold">
            <a href={link.appLink}>I already have PulsHealth</a>
          </Button>
        </>
      ) : (
        <div className="mt-9 w-full rounded-2xl border bg-card p-5">
          <h2 className="text-lg font-semibold">Open this page on your iPhone</h2>
          <CopyAddress />
        </div>
      )}

      <details className="mt-9 w-full">
        <summary className="cursor-pointer list-none p-2 text-[1.0625rem] font-medium text-brand">Details</summary>
        <div className="mt-2 space-y-3 text-left text-muted-foreground">
          <p>
            {WORDS[kind].often} The app lists what this server asks for, and you can switch off anything you don’t want to
            send.
          </p>
          <p>
            Continue only if you know who sent you this link.
            {!link.encrypted && " This server’s connection is not encrypted, so use it only on a network you trust."}
          </p>
          <p>
            Keep the link to yourself. It works like a password for this server. Your browser never sends that part of the
            address to pulshealth.com.
          </p>
        </div>
      </details>
    </div>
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
    <div className="mt-4 flex flex-wrap items-center justify-center gap-3">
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
