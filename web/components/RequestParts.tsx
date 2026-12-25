"use client";

import { useSyncExternalStore, type CSSProperties, type ReactNode } from "react";

import { BrandMark } from "@/components/BrandMark";
import { TypeIcon } from "@/components/Icons";
import { GOOGLE_PLAY_URL } from "@/lib/appStore/paths";
import type { Group } from "@/lib/catalog";
import { GROUP_COLOR } from "@/lib/colors";
import { qrSvg } from "@/lib/qr";
import styles from "./RequestInvitation.module.css";

// What a data request and a business's invitation have in common when they are
// opened without the app: the parts of the app's own review of a link
// (`LinkReviewParts.swift`), and the way to the app.

const never = () => () => {};
/** iPadOS calls itself a Mac; only its touch screen gives it away. */
const isIPhoneOrIPad = () =>
  /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.userAgent.includes("Macintosh") && navigator.maxTouchPoints > 1);
const device = () => (isIPhoneOrIPad() ? "iphone" : /Android/.test(navigator.userAgent) ? "android" : "other");
const useDevice = () => useSyncExternalStore(never, device, () => "iphone");

export interface App { name: string; store: string }

export function RequestPage({ app: iPhoneApp, appLink, scanHint, busy, children }: {
  app: App;
  /** Opens the same link in the app, for someone who has it. */
  appLink: string;
  scanHint?: ReactNode;
  busy?: boolean;
  children: ReactNode;
}) {
  const on = useDevice(), onPhone = on !== "other";
  // PulsHealth Share is only on iPhone: on Android, PulsHealth takes its links too.
  const app = on === "android" ? { name: "PulsHealth", store: GOOGLE_PLAY_URL } : iPhoneApp;
  const open = on === "android" ? appLink.replace(/^pulsshare:/, "puls:") : appLink;
  const address = useSyncExternalStore(never, () => window.location.href, () => "");
  return (
    <div className={styles.page} aria-busy={busy}>
      <div className={styles.top}>
        <Brand name={app.name} />
        {onPhone && <a className={styles.open} href={open}>Open in app</a>}
      </div>
      <div className={styles.columns}>
        <div>{children}</div>
        {onPhone ? (
          <div className={styles.bar}>
            <div>
              <a className={styles.download} href={app.store}>Download {app.name}</a>
              <p>Then tap the link again.</p>
            </div>
          </div>
        ) : (
          <aside className={styles.scan}>
            <h2>Open it on your iPhone</h2>
            {/* Our own SVG of this page's own address (lib/qr.ts). */}
            {address && <div className={styles.qr} dangerouslySetInnerHTML={{ __html: qrSvg(address) }} />}
            <p>Scan with your iPhone’s camera{scanHint}.</p>
          </aside>
        )}
      </div>
    </div>
  );
}

export function RequestGone({ title, children }: { title: string; children: ReactNode }) {
  return (
    <div className={`${styles.page} ${styles.gone}`}>
      <Brand name="PulsHealth" />
      <h1>{title}</h1>
      <p className={styles.message}>{children}</p>
    </div>
  );
}

/** Who asks, and whether anyone checked that. */
export function RequestFrom({ picture, name, children }: { picture: ReactNode; name: string; children: ReactNode }) {
  return (
    <div className={styles.from}>
      {picture}
      <div>
        <p className={styles.name}>{name}</p>
        <p className={styles.checked}>{children}</p>
      </div>
    </div>
  );
}

export interface RequestItem { key: string; type: string; group: Group; name: string; detail: string }

export function RequestItems({ items }: { items: RequestItem[] }) {
  return (
    <ul className={styles.list}>
      {items.map((item) => (
        <li key={item.key} style={{ "--tint": GROUP_COLOR[item.group] } as CSSProperties}>
          <span className={styles.tile}><TypeIcon identifier={item.type} group={item.group} size={20} /></span>
          <span>
            <span className={styles.metric}>{item.name}</span>
            <span className={styles.detail}>{item.detail}</span>
          </span>
        </li>
      ))}
    </ul>
  );
}

export function RequestFacts({ facts }: { facts: [string, string][] }) {
  return (
    <dl className={styles.list}>
      {facts.map(([name, value]) => <div key={name}><dt>{name}</dt><dd>{value}</dd></div>)}
    </dl>
  );
}

function Brand({ name }: { name: string }) {
  return <p className={styles.brand}><BrandMark size={24} />{name}</p>;
}
