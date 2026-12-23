"use client";

import { useEffect, useState, useSyncExternalStore } from "react";

import { BrandMark } from "@/components/BrandMark";
import { APP_STORE_URL } from "@/lib/appStore/paths";
import { typeByIdentifier } from "@/lib/catalog";
import { requestWords, type CollectionRequest } from "@/lib/collections/model";
import { qrSvg } from "@/lib/qr";
import badge from "./app-store-badge.svg";
import styles from "./RequestInvitation.module.css";

const never = () => () => {};
/** iPadOS calls itself a Mac; only its touch screen gives it away. */
const isIPhoneOrIPad = () =>
  /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.userAgent.includes("Macintosh") && navigator.maxTouchPoints > 1);

/**
 * A request, for someone whose iPhone did not open it in PulsHealth. Its one
 * job is getting them the app: the review, and the agreement, are in there.
 */
export function RequestInvitation({ id }: { id: string }) {
  const code = useSyncExternalStore(never, () => window.location.hash.slice(1), () => "");
  const address = useSyncExternalStore(never, () => window.location.href, () => "");
  const onIPhone = useSyncExternalStore(never, isIPhoneOrIPad, () => true);
  const [request, setRequest] = useState<CollectionRequest | null>();
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    const invite = window.location.hash.slice(1);
    let active = true;
    fetch(`/api/sharing?id=${encodeURIComponent(id)}`, { headers: invite ? { "x-collection-invite": invite } : {} })
      .then(async (response) => {
        if (!response.ok) throw new Error();
        const { result } = await response.json();
        if (active) setRequest(result[0] ?? null);
      })
      .catch(() => active && setFailed(true));
    return () => { active = false; };
  }, [id]);

  if (request === null) {
    return (
      <main className={styles.page}>
        <AppIcon />
        <h1>This link no longer works</h1>
        <p className={styles.message}>Ask for a new one.</p>
      </main>
    );
  }

  // Nothing on the page waits for the request except its own words.
  const words = request && requestWords(request);
  return (
    <main className={styles.page} aria-busy={request === undefined && !failed}>
      <AppIcon />
      <h1>{words?.heading ?? "You’re asked to share health data"}</h1>
      {words?.message && <p className={styles.message}>“{words.message}”</p>}

      {onIPhone ? (
        <>
          <a className={styles.store} href={APP_STORE_URL} aria-label="Download PulsHealth on the App Store">
            {/* Apple's own badge, which may be scaled but not redrawn. */}
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={badge.src} alt="" />
          </a>
          <p className={styles.next}>Then come back and tap the link again.</p>
          <a className={styles.open} href={`puls://collection?id=${id}${code ? `&invite=${encodeURIComponent(code)}` : ""}`}>
            I already have PulsHealth
          </a>
        </>
      ) : (
        <>
          {/* Our own SVG of this page's own address (lib/qr.ts). */}
          {address && <div className={styles.qr} dangerouslySetInnerHTML={{ __html: qrSvg(address) }} />}
          <p className={styles.next}>Scan with your iPhone’s camera.</p>
        </>
      )}

      {request && words && (
        <details className={styles.details}>
          <summary>What’s asked for</summary>
          <ul>
            {request.metrics.map((metric) => (
              <li key={`${metric.type}:${metric.function}`}>
                <span>{typeByIdentifier(metric.type)?.name ?? "Health data"}</span>
                <span>{metric.function === "raw" ? "Raw samples" : `Daily ${metric.function}`}{metric.required ? "" : ", optional"}</span>
              </li>
            ))}
          </ul>
          <dl>
            {words.facts.map(([name, value]) => <div key={name}><dt>{name}</dt><dd>{value}</dd></div>)}
          </dl>
          <p>{request.consentText}</p>
        </details>
      )}
    </main>
  );
}

function AppIcon() {
  return <div className={styles.icon}><BrandMark size={92} /></div>;
}
