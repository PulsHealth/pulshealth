"use client";

import { useEffect, useState, useSyncExternalStore, type CSSProperties } from "react";

import { BrandMark } from "@/components/BrandMark";
import { ChevronRight, PeopleIcon, TypeIcon, WarningIcon } from "@/components/Icons";
import { APP_STORE_URL } from "@/lib/appStore/paths";
import { typeByIdentifier } from "@/lib/catalog";
import { GROUP_COLOR } from "@/lib/colors";
import { requestWords, type CollectionRequest } from "@/lib/collections/model";
import { qrSvg } from "@/lib/qr";
import styles from "./RequestInvitation.module.css";

const never = () => () => {};
/** iPadOS calls itself a Mac; only its touch screen gives it away. */
const isIPhoneOrIPad = () =>
  /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.userAgent.includes("Macintosh") && navigator.maxTouchPoints > 1);

/**
 * A request, for someone whose iPhone did not open it in PulsHealth: the same
 * things in the same order as the app's own review (`CollectionReviewView`),
 * and the way to the app, where they answer it.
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
      <main className={`${styles.page} ${styles.gone}`}>
        <Brand />
        <h1>This link no longer works</h1>
        <p className={styles.message}>Ask for a new one.</p>
      </main>
    );
  }

  // Getting the app waits for nothing: only the request's own words do.
  const words = request && requestWords(request);
  return (
    <main className={styles.page} aria-busy={request === undefined && !failed}>
      <div className={styles.top}>
        <Brand />
        {onIPhone && <a className={styles.open} href={`puls://collection?id=${id}${code ? `&invite=${encodeURIComponent(code)}` : ""}`}>Open in app</a>}
      </div>
      <div className={styles.columns}>
        <div>
          <header>
            {words && (
              <div className={styles.from}>
                <span className={styles.person}><PeopleIcon size={28} /></span>
                <div>
                  <p className={styles.name}>{words.name ?? "No name given"}</p>
                  {/* Anyone can type any name, as the app's own review says. */}
                  <p className={styles.unverified}><WarningIcon size={16} />Not verified</p>
                </div>
              </div>
            )}
            <h1>{words?.heading ?? "Share your health data?"}</h1>
            {words?.message && <p className={styles.message}>“{words.message}”</p>}
          </header>

          {request && words && (
            <>
              <h2>What it asks for</h2>
              <ul className={styles.list}>
                {request.metrics.map((metric) => {
                  const type = typeByIdentifier(metric.type);
                  const group = type?.group ?? "other";
                  return (
                    <li key={`${metric.type}:${metric.function}`} style={{ "--tint": GROUP_COLOR[group] } as CSSProperties}>
                      <span className={styles.tile}><TypeIcon identifier={metric.type} group={group} size={20} /></span>
                      <span>
                        <span className={styles.metric}>{type?.name ?? "Health data"}</span>
                        <span className={styles.detail}>
                          {metric.function === "raw" ? "Raw samples" : `Daily ${metric.function}`}{metric.required ? "" : ", optional"}
                        </span>
                      </span>
                    </li>
                  );
                })}
              </ul>

              <h2>How it works</h2>
              <dl className={styles.list}>
                {words.facts.map(([name, value]) => <div key={name}><dt>{name}</dt><dd>{value}</dd></div>)}
              </dl>

              <details className={styles.agree}>
                <summary>What you agree to<ChevronRight size={18} /></summary>
                <p>{request.consentText}</p>
              </details>
            </>
          )}
        </div>

        {onIPhone ? (
          <div className={styles.bar}>
            <div>
              <a className={styles.download} href={APP_STORE_URL}>Download PulsHealth</a>
              <p>Then tap the link again.</p>
            </div>
          </div>
        ) : (
          <aside className={styles.scan}>
            <h2>Open it on your iPhone</h2>
            {/* Our own SVG of this page's own address (lib/qr.ts). */}
            {address && <div className={styles.qr} dangerouslySetInnerHTML={{ __html: qrSvg(address) }} />}
            <p>Scan with your iPhone’s camera.</p>
          </aside>
        )}
      </div>
    </main>
  );
}

function Brand() {
  return <p className={styles.brand}><BrandMark size={24} />PulsHealth</p>;
}
