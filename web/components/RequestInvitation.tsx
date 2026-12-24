"use client";

import { useEffect, useState, useSyncExternalStore } from "react";

import { ChevronRight, PeopleIcon, WarningIcon } from "@/components/Icons";
import { RequestFacts, RequestFrom, RequestGone, RequestItems, RequestPage } from "@/components/RequestParts";
import { APP_STORE_URL } from "@/lib/appStore/paths";
import { typeByIdentifier } from "@/lib/catalog";
import { requestWords, type CollectionRequest } from "@/lib/collections/model";
import styles from "./RequestInvitation.module.css";

const never = () => () => {};

/**
 * A request, for someone whose iPhone did not open it in PulsHealth: the same
 * things in the same order as the app's own review (`CollectionReviewView`),
 * and the way to the app, where they answer it.
 */
export function RequestInvitation({ id }: { id: string }) {
  const code = useSyncExternalStore(never, () => window.location.hash.slice(1), () => "");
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

  if (request === null) return <RequestGone title="This link no longer works">Ask for a new one.</RequestGone>;

  // Getting the app waits for nothing: only the request's own words do.
  const words = request && requestWords(request);
  return (
    <RequestPage
      app={{ name: "PulsHealth", store: APP_STORE_URL }}
      appLink={`puls://collection?id=${id}${code ? `&invite=${encodeURIComponent(code)}` : ""}`}
      busy={request === undefined && !failed}
    >
      {words && (
        <RequestFrom picture={<span className={styles.person}><PeopleIcon size={28} /></span>} name={words.name ?? "No name given"}>
          {/* Anyone can type any name, as the app's own review says. */}
          <WarningIcon size={16} />Not verified
        </RequestFrom>
      )}
      <h1>{words?.heading ?? "Share your health data?"}</h1>
      {words?.message && <p className={styles.message}>“{words.message}”</p>}

      {request && words && (
        <>
          <h2>What it asks for</h2>
          <RequestItems items={request.metrics.map((metric) => {
            const type = typeByIdentifier(metric.type);
            return {
              key: `${metric.type}:${metric.function}`,
              type: metric.type,
              group: type?.group ?? "other",
              name: type?.name ?? "Health data",
              detail: `${metric.function === "raw" ? "Raw samples" : `Daily ${metric.function}`}${metric.required ? "" : ", optional"}`,
            };
          })} />

          <h2>How it works</h2>
          <RequestFacts facts={words.facts} />

          <details className={styles.agree}>
            <summary>What you agree to<ChevronRight size={18} /></summary>
            <p>{request.consentText}</p>
          </details>
        </>
      )}
    </RequestPage>
  );
}
