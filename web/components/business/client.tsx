"use client";

import { useRouter } from "next/navigation";
import { createContext, startTransition, useActionState, useContext, useEffect, useRef, useState, useSyncExternalStore } from "react";

import type { Result } from "@/app/business/actions";

type Action = (previous: Result, form: FormData) => Promise<Result>;

export function CopyButton({ text, label = "Copy", className = "biz-btn small" }: { text: string; label?: string; className?: string }) {
  const [copied, setCopied] = useState(false);
  useEffect(() => {
    if (!copied) return;
    const t = setTimeout(() => setCopied(false), 1800);
    return () => clearTimeout(t);
  }, [copied]);
  return (
    <button
      type="button"
      className={className}
      onClick={() => {
        navigator.clipboard.writeText(text).then(() => setCopied(true), () => window.prompt("Copy this:", text));
      }}
    >
      <span aria-live="polite">{copied ? "Copied" : label}</span>
    </button>
  );
}

function Outcome({ state, copyValue }: { state: Result; copyValue?: string }) {
  if (!state) return null;
  if (!state.ok) return <p className="biz-msg error" role="alert">{state.error}</p>;
  if (state.value) {
    return (
      <div className="biz-msg good biz-row" role="status" style={{ justifyContent: "space-between" }}>
        {state.message && <span style={{ flex: "1 0 100%" }}>{state.message}</span>}
        <span className="biz-mono">{state.value}</span>
        <CopyButton text={state.value} label={copyValue ?? "Copy"} />
      </div>
    );
  }
  return state.message ? <p className="biz-msg good" role="status">{state.message}</p> : null;
}

const Keeping = createContext<((r: Result) => void) | null>(null);

/**
 * Shows what the forms inside answered, above them. For a list whose entry
 * leaves with the decision about it, and would take the answer along.
 */
export function KeepOutcome({ copyValue, children }: { copyValue: string; children: React.ReactNode }) {
  const [kept, setKept] = useState<Result>(null);
  return (
    <Keeping.Provider value={setKept}>
      <Outcome state={kept} copyValue={copyValue} />
      {children}
    </Keeping.Provider>
  );
}
function useAction(action: Action) {
  const keep = useContext(Keeping);
  const [state, run, pending] = useActionState(async (previous: Result, form: FormData) => {
    const result = await action(previous, form);
    if (keep && result?.ok) keep(result);
    return result;
  }, null);
  return [keep && state?.ok ? null : state, run, pending] as const;
}

/** A form whose action answers with a sentence, or with a value to copy. */
export function ActionForm({
  action,
  hidden = {},
  children,
  submit,
  tone = "primary",
  copyValue,
}: {
  action: Action;
  hidden?: Record<string, string>;
  children?: React.ReactNode;
  submit: string;
  tone?: "primary" | "";
  copyValue?: string;
}) {
  const [state, run, pending] = useAction(action);
  const form = useRef<HTMLFormElement>(null);
  useEffect(() => {
    if (state?.ok) form.current?.reset();
  }, [state]);
  return (
    <form
      ref={form}
      action={run}
      className="biz-stack"
      onSubmit={(e) => {
        // React empties a form after every action; a refused one keeps what was typed.
        e.preventDefault();
        const data = new FormData(e.currentTarget);
        startTransition(() => run(data));
      }}
    >
      {Object.entries(hidden).map(([name, value]) => <input key={name} type="hidden" name={name} value={value} />)}
      {children}
      <div className="biz-row">
        <button className={`biz-btn ${tone}`} type="submit" disabled={pending}>{pending ? "Working…" : submit}</button>
      </div>
      <Outcome state={state} copyValue={copyValue} />
    </form>
  );
}

/** One button. With `confirm`, the first tap asks and the second does it. */
export function ActionButton({
  action,
  hidden = {},
  label,
  confirm,
  className = "biz-btn small",
}: {
  action: Action;
  hidden?: Record<string, string>;
  label: string;
  confirm?: string;
  className?: string;
}) {
  const [state, run, pending] = useAction(action);
  const [asking, setAsking] = useState(false);
  return (
    <form action={(form) => { setAsking(false); run(form); }} style={{ display: "inline-flex", flexWrap: "wrap", gap: 8, alignItems: "center", maxWidth: "100%" }}>
      {Object.entries(hidden).map(([name, value]) => <input key={name} type="hidden" name={name} value={value} />)}
      {confirm && !asking ? (
        <button key="ask" type="button" className={className} disabled={pending} onClick={() => setAsking(true)}>{pending ? "Working…" : label}</button>
      ) : (
        <>
          {asking && <span className="biz-small biz-soft">{confirm}</span>}
          <button key="do" type="submit" className={className} disabled={pending}>{pending ? "Working…" : asking ? "Yes" : label}</button>
          {asking && <button type="button" className="biz-btn small quiet" onClick={() => setAsking(false)}>No</button>}
        </>
      )}
      <Outcome state={state} copyValue="Copy" />
    </form>
  );
}

const never = () => () => {};
/** A moment in the reader's own time zone, which the server does not know: its first render says UTC. */
export function When({ at, day = false, none = "Not yet" }: { at: number | null; day?: boolean; none?: string }) {
  const here = useSyncExternalStore(never, () => true, () => false);
  if (at === null) return <>{none}</>;
  const zone = here ? undefined : "UTC";
  const d = new Date(at);
  const key = (x: Date) => x.toLocaleDateString("en-CA", { timeZone: zone });
  // Read once per render on purpose: the page refreshes itself (Refresh).
  // eslint-disable-next-line react-hooks/purity
  const now = Date.now();
  const time = d.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit", timeZone: zone });
  const thisYear = key(d).slice(0, 4) === key(new Date(now)).slice(0, 4);
  const date = d.toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: zone, ...(thisYear ? {} : { year: "numeric" }) });
  let words: string;
  if (!here) words = date;
  else if (key(d) === key(new Date(now))) words = day ? "today" : `Today, ${time}`;
  else if (key(d) === key(new Date(now - 86_400_000))) words = day ? "yesterday" : `Yesterday, ${time}`;
  else words = day ? date : `${date}, ${time}`;
  return <time dateTime={d.toISOString()} suppressHydrationWarning>{words}</time>;
}

/** Keeps a page about people current while someone is looking at it. */
export function Refresh({ seconds = 20 }: { seconds?: number }) {
  const router = useRouter();
  useEffect(() => {
    const t = setInterval(() => {
      if (document.visibilityState === "visible") router.refresh();
    }, seconds * 1000);
    return () => clearInterval(t);
  }, [router, seconds]);
  return null;
}

/** Reports that a person (not a link preview) opened an invitation. */
export function Opened({ code }: { code: string }) {
  useEffect(() => {
    void fetch(`/v1/join/${code}/opened`, { method: "POST" }).catch(() => {});
  }, [code]);
  return null;
}
