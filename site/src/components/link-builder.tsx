"use client";

import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { Check, Copy, X } from "lucide-react";

import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import {
  buildLink, defaultDetail, isUsableServer, isUserID, WORKOUTS, type Detail, type LinkDraft, type LinkType,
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

const control =
  "border-input dark:bg-input/30 focus-visible:border-ring focus-visible:ring-ring/50 h-9 rounded-md border bg-transparent px-2 text-base outline-none focus-visible:ring-[3px] md:text-sm";

export function LinkBuilder({ groups }: { groups: { label: string; types: LinkType[] }[] }) {
  const [draft, setDraft] = useState<LinkDraft>({
    kind: "setup", server: "", token: "", user: "", data: {}, enhanced: true, routes: false, from: "", to: "",
  });
  const change = (part: Partial<LinkDraft>) => setDraft((now) => ({ ...now, ...part }));
  const all = new Map(groups.flatMap(({ types }) => types.map((type) => [type.id, type])));
  const set = (type: LinkType, detail: Detail | null) =>
    setDraft((now) => {
      const data = { ...now.data };
      if (detail) data[type.id] = detail;
      else delete data[type.id];
      return { ...now, data };
    });

  const common = COMMON.flatMap((id) => all.get(id) ?? []);
  const added = Object.keys(draft.data).filter((id) => !COMMON.includes(id)).flatMap((id) => all.get(id) ?? []);
  const datesClash = draft.kind === "once" && !!draft.from && !!draft.to && draft.from > draft.to;
  const link = buildLink(draft);

  return (
    <form className="mt-10 space-y-10" autoComplete="off" onSubmit={(event) => event.preventDefault()}>
      <Part title="Your server">
        <Field
          label="Server address"
          hint="The address the app sends to, without /v1/batches."
          problem={draft.server && !isUsableServer(draft.server) ? "Enter a full address that starts with https://" : undefined}
        >
          {(props) => (
            <Input
              {...props} type="url" inputMode="url" spellCheck={false} placeholder="https://sync.example.com"
              value={draft.server} onChange={(event) => change({ server: event.target.value })}
            />
          )}
        </Field>
        <Field label="Token" hint="The app sends it with every request. Use a different one for each person, so you can switch one off.">
          {(props) => (
            <Input
              {...props} spellCheck={false} autoCapitalize="none"
              value={draft.token} onChange={(event) => change({ token: event.target.value })}
            />
          )}
        </Field>
        <Field
          label="Person"
          hint="A UUID you keep for this person. Their data arrives under it, so never give two people the same one."
          problem={draft.user && !isUserID(draft.user) ? "This is not a UUID" : undefined}
        >
          {(props) => (
            <div className="flex gap-2">
              <Input
                {...props} spellCheck={false} autoCapitalize="none"
                value={draft.user} onChange={(event) => change({ user: event.target.value })}
              />
              <Button type="button" variant="outline" onClick={() => change({ user: crypto.randomUUID() })}>
                New
              </Button>
            </div>
          )}
        </Field>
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
              Leave both empty for the 30 days before the person opens the link. Days that are not over yet are not sent. The
              app’s free plan sends the last 30 days at most.
            </p>
          </div>
        )}
      </Part>

      <Part title="What to ask for">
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
          {added.map((type) => (
            <TypeRow key={type.id} type={type} detail={draft.data[type.id]} removable onChange={(detail) => set(type, detail)} />
          ))}
        </ul>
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
        <p className="text-sm text-muted-foreground">
          People see this list and can switch any of it off.
          {draft.kind === "setup" && " The app’s free plan keeps up to five types connected."}
        </p>
      </Part>

      <Part title="Your link">
        {link ? <Result link={link} once={draft.kind === "once"} /> : (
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
  return (
    <li className="space-y-2 px-4 py-3">
      <div className="flex min-h-9 flex-wrap items-center justify-between gap-x-4 gap-y-2">
        {removable ? <span>{type.name}</span> : (
          <Toggle checked={!!detail} onChange={(on) => onChange(on ? defaultDetail(type) : null)}>{type.name}</Toggle>
        )}
        <span className="flex items-center gap-2">
          {detail && type.daily && (
            <select
              className={control} aria-label={`How much of ${type.name}`} value={detail}
              onChange={(event) => onChange(event.target.value as Detail)}
            >
              <option value="readings">Every reading</option>
              <option value="daily">One {type.daily} a day</option>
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

function Result({ link, once }: { link: string; once: boolean }) {
  const [status, setStatus] = useState<{ link: string; copied: boolean }>();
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
      <p ref={text} data-testid="link" className="font-mono text-sm [overflow-wrap:anywhere]">{link}</p>
      <div className="flex flex-wrap items-center gap-3">
        <Button type="button" onClick={copy}>
          {current?.copied ? <Check aria-hidden /> : <Copy aria-hidden />}
          {current?.copied ? "Copied" : "Copy link"}
        </Button>
        <p role="status" className="text-sm text-muted-foreground">
          {current && !current.copied && "Couldn’t copy. The link is selected, so you can copy it yourself."}
        </p>
      </div>
      <p className="text-sm text-muted-foreground">
        Send it to this one person. It works like a password for your server, so make a new one if it goes astray
        {once ? ", and switch its token off once you have their copy" : ""}. Tell them the server address to expect, because
        the app shows it as not verified.
      </p>
    </div>
  );
}
