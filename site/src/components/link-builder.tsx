"use client";

import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { Check, Copy, QrCode, X } from "lucide-react";

import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import {
  buildLink, defaultDetail, FUNCTIONS, isUsableServer, isUserID, PERIODS, qrRows, readPairing, WORKOUTS, type Detail, type Fn, type LinkDraft, type LinkType, type Period,
} from "@/lib/link-builder";

/** The ones most links ask for. Everything else is in the list below them. */
const COMMON = [
  WORKOUTS,
  "HKQuantityTypeIdentifierStepCount",
  "HKQuantityTypeIdentifierHeartRate",
  "HKQuantityTypeIdentifierRestingHeartRate",
  "HKCategoryTypeIdentifierSleepAnalysis",
  "HKQuantityTypeIdentifierBodyMass",
];

/** More added types than this are folded away. */
const MANY = 12;

const control =
  "border-input dark:bg-input/30 focus-visible:border-ring focus-visible:ring-ring/50 h-9 rounded-md border bg-transparent px-2 text-base outline-none focus-visible:ring-[3px] md:text-sm";

export function LinkBuilder({ groups }: { groups: { label: string; types: LinkType[] }[] }) {
  const [draft, setDraft] = useState<LinkDraft>({
    kind: "setup", server: "", token: "", user: "", data: {}, enhanced: true, routes: false, from: "", to: "",
  });
  // An ID typed by hand stays. Any other is replaced with the token, so that two people never share one.
  const [ownID, setOwnID] = useState(false);
  const change = (part: Partial<LinkDraft>) => setDraft((now) => ({ ...now, ...part }));
  const all = new Map(groups.flatMap(({ types }) => types.map((type) => [type.id, type])));
  const set = (type: LinkType, detail: Detail | null) =>
    setDraft((now) => {
      const data = { ...now.data };
      if (detail) data[type.id] = detail;
      else delete data[type.id];
      return { ...now, data };
    });

  const setToken = (token: string) => change(ownID ? { token } : { token, user: token.trim() ? crypto.randomUUID() : "" });
  /** Takes a pasted pairing link apart, whichever of the two fields it lands in. */
  const pasted = (text: string) => {
    const pairing = readPairing(text);
    if (pairing) {
      change(pairing);
      setOwnID(false);
    }
    return !!pairing;
  };
  const choose = (types: LinkType[]) => change({ data: Object.fromEntries(types.map((type) => [type.id, defaultDetail(type)])) });

  const common = COMMON.flatMap((id) => all.get(id) ?? []);
  const added = Object.keys(draft.data).filter((id) => !COMMON.includes(id)).flatMap((id) => all.get(id) ?? []);
  const addedRows = added.map((type) => (
    <TypeRow key={type.id} type={type} detail={draft.data[type.id]} removable onChange={(detail) => set(type, detail)} />
  ));
  const datesClash = draft.kind === "once" && !!draft.from && !!draft.to && draft.from > draft.to;
  const link = buildLink(draft);

  return (
    <form className="mt-10 space-y-10" autoComplete="off" onSubmit={(event) => event.preventDefault()}>
      <Part title="Your server">
        <Field
          label="Server address"
          hint="Or paste the pairing link your server made for this person."
          problem={draft.server && !isUsableServer(draft.server) ? "Enter a full address that starts with https://" : undefined}
        >
          {(props) => (
            <Input
              {...props} inputMode="url" autoCapitalize="none" spellCheck={false} placeholder="https://sync.example.com"
              value={draft.server} onChange={(event) => pasted(event.target.value) || change({ server: event.target.value })}
            />
          )}
        </Field>
        <Field label="Token" hint="A different one for each person.">
          {(props) => (
            <Input
              {...props} spellCheck={false} autoCapitalize="none"
              value={draft.token} onChange={(event) => pasted(event.target.value) || setToken(event.target.value)}
            />
          )}
        </Field>
        <details>
          <summary className="cursor-pointer text-sm font-medium text-muted-foreground">Advanced</summary>
          <div className="pt-4">
            <Field
              label="Person ID"
              hint="Their data arrives under it. If the token was made for an ID, use that one."
              problem={draft.user && !isUserID(draft.user) ? "This is not a UUID" : undefined}
            >
              {(props) => (
                <Input
                  {...props} spellCheck={false} autoCapitalize="none" placeholder="A new one for each token"
                  value={draft.user}
                  onChange={(event) => {
                    setOwnID(!!event.target.value.trim());
                    change({ user: event.target.value });
                  }}
                />
              )}
            </Field>
          </div>
        </details>
      </Part>

      <Part title="How often">
        <div className="grid gap-3 sm:grid-cols-2">
          <Choice
            name="kind" title="Ongoing" checked={draft.kind === "setup"} onSelect={() => change({ kind: "setup" })}
            detail="Their app connects to your server and keeps sending new data."
          />
          <Choice
            name="kind" title="Once" checked={draft.kind === "once"} onSelect={() => change({ kind: "once" })}
            detail="Their app sends one copy for the dates below, and nothing after that."
          />
        </div>
        {draft.kind === "once" && (
          <div className="space-y-2">
            <div className="grid gap-4 sm:grid-cols-2">
              <Field label="From">
                {(props) => (
                  <Input {...props} type="date" value={draft.from} onChange={(event) => change({ from: event.target.value })} />
                )}
              </Field>
              <Field label="Through" problem={datesClash ? "This is before the first day" : undefined}>
                {(props) => (
                  <Input {...props} type="date" value={draft.to} onChange={(event) => change({ to: event.target.value })} />
                )}
              </Field>
            </div>
            <p className="text-sm text-muted-foreground">
              Leave both empty for the last 30 days, the most the app’s free plan sends.
            </p>
          </div>
        )}
      </Part>

      <Part title="What to ask for">
        <div className="flex flex-wrap gap-2">
          <Button type="button" variant="outline" size="sm" onClick={() => choose(common)}>Common</Button>
          <Button type="button" variant="outline" size="sm" onClick={() => choose([...all.values()])}>Everything</Button>
          <Button type="button" variant="ghost" size="sm" disabled={!Object.keys(draft.data).length} onClick={() => choose([])}>
            Clear
          </Button>
        </div>
        <ul className="divide-y rounded-2xl border bg-card">
          {common.map((type) => (
            <TypeRow key={type.id} type={type} detail={draft.data[type.id]} onChange={(detail) => set(type, detail)}>
              {type.id === WORKOUTS && draft.data[type.id] && (
                <div className="space-y-2 pb-1 pl-7 text-sm">
                  <Toggle checked={draft.enhanced} onChange={(enhanced) => change({ enhanced })}>
                    Heart rate, pace and splits
                  </Toggle>
                  <Toggle checked={draft.routes} onChange={(routes) => change({ routes })}>
                    GPS routes, which can show where someone lives
                  </Toggle>
                </div>
              )}
            </TypeRow>
          ))}
          {added.length <= MANY && addedRows}
        </ul>
        {added.length > MANY && (
          <details className="rounded-2xl border bg-card">
            <summary className="cursor-pointer px-4 py-3">{added.length} more types</summary>
            <ul className="divide-y border-t">{addedRows}</ul>
          </details>
        )}
        {added.length + common.length < all.size && (
          <select
            className={`${control} w-full`} aria-label="Add another type" value=""
            onChange={(event) => {
              const type = all.get(event.target.value);
              if (type) set(type, defaultDetail(type));
            }}
          >
            <option value="">Add another type…</option>
            {groups.map(({ label, types }) => {
              const left = types.filter(({ id }) => !COMMON.includes(id) && !draft.data[id]);
              return left.length > 0 && (
                <optgroup key={label} label={label}>
                  {left.map(({ id, name }) => <option key={id} value={id}>{name}</option>)}
                </optgroup>
              );
            })}
          </select>
        )}
        {draft.kind === "setup" && Object.keys(draft.data).length > 5 && (
          <p className="text-sm text-muted-foreground">The app’s free plan connects up to five types.</p>
        )}
      </Part>

      <Part title="Your link">
        {link ? <Result link={link} /> : (
          <p className="rounded-2xl border border-dashed p-5 text-muted-foreground">
            Fill in your server and choose at least one type. The link appears here.
          </p>
        )}
      </Part>
    </form>
  );
}

function Part({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="space-y-5">
      <h2 className="text-xl font-semibold tracking-tight">{title}</h2>
      {children}
    </section>
  );
}

function Field({ label, hint, problem, children }: {
  label: string;
  hint?: string;
  problem?: string;
  children: (props: { id: string; "aria-describedby"?: string; "aria-invalid"?: boolean }) => ReactNode;
}) {
  const id = useId();
  const note = problem ?? hint;
  return (
    <div className="space-y-1.5">
      <label htmlFor={id} className="text-sm font-medium">{label}</label>
      {children({ id, "aria-describedby": note ? `${id}-note` : undefined, "aria-invalid": problem ? true : undefined })}
      {note && (
        <p id={`${id}-note`} className={`text-sm ${problem ? "text-destructive" : "text-muted-foreground"}`}>{note}</p>
      )}
    </div>
  );
}

function Choice({ name, title, detail, checked, onSelect }: {
  name: string; title: string; detail: string; checked: boolean; onSelect: () => void;
}) {
  return (
    <label className="flex cursor-pointer gap-3 rounded-2xl border bg-card p-4 has-checked:border-brand">
      <input type="radio" name={name} checked={checked} onChange={onSelect} className="mt-1 self-start accent-brand" />
      <span>
        <span className="font-semibold">{title}</span>
        <span className="mt-0.5 block text-sm text-muted-foreground">{detail}</span>
      </span>
    </label>
  );
}

function Toggle({ checked, onChange, children }: { checked: boolean; onChange: (on: boolean) => void; children: ReactNode }) {
  return (
    <label className="flex cursor-pointer items-start gap-3">
      <input type="checkbox" checked={checked} onChange={(event) => onChange(event.target.checked)} className="mt-1 size-4 accent-brand" />
      <span>{children}</span>
    </label>
  );
}

function TypeRow({ type, detail, removable = false, onChange, children }: {
  type: LinkType;
  detail: Detail | undefined;
  removable?: boolean;
  onChange: (detail: Detail | null) => void;
  children?: ReactNode;
}) {
  const value = detail && detail !== "readings" ? detail : null;
  return (
    <li className="space-y-2 px-4 py-3">
      <div className="flex min-h-9 flex-wrap items-center justify-between gap-x-4 gap-y-2">
        {removable ? <span>{type.name}</span> : (
          <Toggle checked={!!detail} onChange={(on) => onChange(on ? defaultDetail(type) : null)}>{type.name}</Toggle>
        )}
        <span className="flex items-center gap-2">
          {detail && type.functions.length > 0 && (
            <select
              className={control} aria-label={`What is sent of ${type.name}`} value={value ? value.fn : "readings"}
              onChange={({ target }) => onChange(target.value === "readings" ? target.value : { fn: target.value as Fn, period: value?.period ?? "day" })}
            >
              <option value="readings">Every reading</option>
              {type.functions.map((fn) => <option key={fn} value={fn}>{FUNCTIONS[fn]}</option>)}
            </select>
          )}
          {value && (
            <select
              className={control} aria-label={`How often for ${type.name}`} value={value.period}
              onChange={({ target }) => onChange({ fn: value.fn, period: target.value as Period })}
            >
              {(Object.keys(PERIODS) as Period[]).map((period) => <option key={period} value={period}>{PERIODS[period]}</option>)}
            </select>
          )}
          {removable && (
            <Button type="button" variant="ghost" size="icon" aria-label={`Remove ${type.name}`} onClick={() => onChange(null)}>
              <X aria-hidden />
            </Button>
          )}
        </span>
      </div>
      {children}
    </li>
  );
}

function Result({ link }: { link: string }) {
  const [status, setStatus] = useState<{ link: string; copied: boolean }>();
  const [showsCode, setShowsCode] = useState(false);
  const code = qrRows(link);
  const text = useRef<HTMLParagraphElement>(null);
  // Only for the link it was said about: a later change is not copied yet.
  const current = status?.link === link ? status : undefined;

  useEffect(() => {
    if (!status?.copied) return;
    const timer = setTimeout(() => setStatus(undefined), 2000);
    return () => clearTimeout(timer);
  }, [status]);

  async function copy() {
    try {
      await navigator.clipboard.writeText(link);
      setStatus({ link, copied: true });
    } catch {
      if (text.current) window.getSelection()?.selectAllChildren(text.current);
      setStatus({ link, copied: false });
    }
  }

  return (
    <div className="space-y-4 rounded-2xl border bg-card p-5">
      <p ref={text} data-testid="link" className="max-h-40 overflow-y-auto font-mono text-sm [overflow-wrap:anywhere]">{link}</p>
      <div className="flex flex-wrap items-center gap-3">
        <Button type="button" onClick={copy}>
          {current?.copied ? <Check aria-hidden /> : <Copy aria-hidden />}
          {current?.copied ? "Copied" : "Copy link"}
        </Button>
        {code && (
          <Button type="button" variant="outline" aria-expanded={showsCode} onClick={() => setShowsCode(!showsCode)}>
            <QrCode aria-hidden />
            {showsCode ? "Hide QR code" : "Show QR code"}
          </Button>
        )}
        <p role="status" className="text-sm text-muted-foreground">
          {current && !current.copied && "Couldn’t copy. The link is selected, so you can copy it yourself."}
        </p>
      </div>
      {code && showsCode && <Code rows={code} />}
      <p className="text-sm text-muted-foreground">
        Send it to this one person only. It works like a password for your server.
      </p>
    </div>
  );
}

/** Black on white in either theme, with the margin a camera needs. */
function Code({ rows }: { rows: boolean[][] }) {
  const path = rows
    .flatMap((row, y) => row.map((dark, x) => (dark ? `M${x} ${y}h1v1h-1z` : "")))
    .join("");
  return (
    <svg
      role="img" aria-label="QR code of the link" viewBox={`0 0 ${rows.length} ${rows.length}`}
      shapeRendering="crispEdges" className="w-full max-w-80 rounded-xl bg-white"
    >
      <path d={path} fill="#000" />
    </svg>
  );
}
