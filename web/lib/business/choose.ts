// Choosing what to ask for: the ready-made sets the form offers, and the
// question and answer a business can take to an AI assistant of its own.
// Nothing here talks to one: the prompt is copied out and the answer pasted
// back, and it holds no token, address or name.

import { CATALOG_GROUPS } from "../catalog.generated";
import { type Aggregate, type Definition, hasDaily, HISTORY_LABELS, InvalidInput, KNOWN, KNOWN_LABELS, readAggregate, REQUESTABLE, typesOf, usualFunction, WORKOUT } from "./definition";
import type { HealthType } from "../catalog";

export type Asked = Pick<Definition, "types" | "daily" | "aggregates" | "workouts" | "routes">;

const typed = (id: string) => REQUESTABLE.find((t) => t.identifier === id);
/** What adds up, or arrives by the hundred, is one value a day unless asked otherwise. */
export const sendsDaily = (t: HealthType): boolean => hasDaily(t) && (t.aggregationStyle === "cumulative" || t.perDay > 100);

/** `ids` on top of what is asked for already, each sent the usual way. */
export function withTypes(asked: Asked, ids: readonly string[]): Asked {
  const fresh = ids.map(typed).filter((t) => t !== undefined && !typesOf(asked).includes(t.identifier)) as HealthType[];
  const workouts = fresh.some((t) => t.identifier === WORKOUT);
  return {
    ...asked,
    types: [...asked.types, ...fresh.filter((t) => !sendsDaily(t)).map((t) => t.identifier)],
    daily: [...asked.daily, ...fresh.filter(sendsDaily).map((t) => t.identifier)],
    workouts: workouts ? ["enhanced"] : asked.workouts,
    routes: workouts ? "optional" : asked.routes,
  };
}
export function withoutTypes(asked: Asked, ids: readonly string[]): Asked {
  const workouts = ids.includes(WORKOUT);
  return {
    types: asked.types.filter((t) => !ids.includes(t)),
    daily: asked.daily.filter((t) => !ids.includes(t)),
    // Named even when empty: a form lays this over what it had.
    aggregates: asked.aggregates?.filter((a) => !ids.includes(a.split(":")[0])),
    workouts: workouts ? [] : asked.workouts,
    routes: workouts ? "off" : asked.routes,
  };
}

/** How one type is sent: every reading, or one value for each period. Null when it is not asked for. */
export function amountOf(asked: Asked, t: HealthType): "each" | Pick<Aggregate, "fn" | "period"> | null {
  if (asked.types.includes(t.identifier)) return "each";
  if (asked.daily.includes(t.identifier)) return { fn: usualFunction(t), period: "day" };
  return (asked.aggregates ?? []).map(readAggregate).find((a) => a?.type === t.identifier) ?? null;
}
export function withAmount(asked: Asked, t: HealthType, how: "each" | Pick<Aggregate, "fn" | "period">): Asked {
  const rest = withoutTypes(asked, [t.identifier]);
  if (how === "each") return { ...rest, types: [...rest.types, t.identifier] };
  if (how.period === "day" && how.fn === usualFunction(t)) return { ...rest, daily: [...rest.daily, t.identifier] };
  return { ...rest, aggregates: [...(rest.aggregates ?? []), `${t.identifier}:${how.fn}:${how.period}`] };
}

export const NOTHING: Asked = { types: [], daily: [], aggregates: [], workouts: [], routes: "off" };
export const USUAL: Asked = withTypes(NOTHING, [WORKOUT, "HKQuantityTypeIdentifierBodyMass", "HKQuantityTypeIdentifierBodyFatPercentage", "HKQuantityTypeIdentifierStepCount"]);
/** The app's Common Set (RawSamplesPickerView.swift, TypePresets.common). */
export const COMMON: Asked = withTypes(NOTHING, [
  WORKOUT, "HKCategoryTypeIdentifierSleepAnalysis",
  ...["StepCount", "HeartRate", "RestingHeartRate", "HeartRateVariabilitySDNN", "ActiveEnergyBurned", "BasalEnergyBurned", "DistanceWalkingRunning", "AppleExerciseTime", "RespiratoryRate", "OxygenSaturation", "VO2Max", "BodyMass"].map((n) => `HKQuantityTypeIdentifier${n}`),
]);
export const EVERYTHING: Asked = withTypes(NOTHING, REQUESTABLE.map((t) => t.identifier));

// ── with an AI assistant ───────────────────────────────────────────────────

export type Loaded = Asked & Partial<Pick<Definition, "cadence" | "history" | "known">> & { title?: string };

/** `collection`: also what only a collection has (a title, how often, how far back). */
export function aiPrompt({ collection, studies = false }: { collection: boolean; studies?: boolean }): string {
  const groups = CATALOG_GROUPS.map(({ key, label }) => {
    const list = REQUESTABLE.filter((t) => t.group === key);
    return list.length ? [`${label}:`, ...list.map((t) => `- ${t.identifier}${hasDaily(t) ? " (daily)" : ""}: ${t.name}`)].join("\n") : "";
  }).filter(Boolean);
  const known = KNOWN.filter((k) => studies || k !== "code");
  const example = {
    ...(collection ? { title: "Share your training with your coach" } : {}),
    types: [WORKOUT, "HKQuantityTypeIdentifierBodyMass"],
    daily: ["HKQuantityTypeIdentifierStepCount"],
    aggregates: ["HKQuantityTypeIdentifierHeartRate:max:hour"],
    workouts: ["enhanced"],
    routes: "off",
    ...(collection ? { cadence: "ongoing", history: "12m", known: "name_email" } : {}),
  };
  return [
    "Help me choose which Apple Health data to ask people for. I use PulsHealth. People share the data from their iPhone with my server.",
    "",
    "First ask me what I do and what I want to learn from the data. Ask one short question at a time. Suggest only what I need, because people share more readily when they are asked for less. If I say I want everything, include everything.",
    "",
    "When I agree, answer with one JSON code block that I can paste into PulsHealth. Use only the identifiers below. This is the shape:",
    "",
    JSON.stringify(example, null, 2),
    "",
    "- types: sent as each single reading.",
    "- daily: sent as one value a day. Only identifiers marked (daily) can go here. Prefer it for steps, energy, distance and heart rate unless I need every reading. Never put one identifier in two lists.",
    `- aggregates: another value or period than one a day, as "identifier:function:period", such as "HKQuantityTypeIdentifierHeartRate:max:hour". Only for identifiers marked (daily). The function is sum or mostRecent for what adds up, such as steps, and average, min, max or mostRecent for the rest. The period is hour, day, week or month. Use [] unless I need it.`,
    `- workouts: ["enhanced"] adds heart rate, pace and splits during each workout. Use [] to leave them out. It needs ${WORKOUT} in types.`,
    `- routes: GPS maps of workouts. "off" or "optional"${collection ? ' or "required"' : ""}. They can show where someone lives, so use "off" unless I need them.`,
    ...(collection
      ? [
          "- title: what people see, under 60 characters.",
          '- cadence: "ongoing" or "once".',
          `- history: how far back to start. ${Object.entries(HISTORY_LABELS).map(([k, v]) => `"${k}" (${v})`).join(", ")}.`,
          `- known: how people say who they are. ${known.map((k) => `"${k}" (${KNOWN_LABELS[k].toLowerCase()})`).join(", ")}.${studies ? " Use a code when I give each person one, as a study does." : ""}`,
        ]
      : []),
    "",
    "The data types:",
    "",
    groups.join("\n\n"),
  ].join("\n");
}

const CHOICES = { routes: ["off", "optional", "required"], cadence: ["ongoing", "once"], history: ["today", "30d", "12m", "all"], known: KNOWN } as const;

/** Reads the assistant's answer, with or without words around the JSON. Throws InvalidInput with a sentence to show. */
export function readAnswer(text: string): { loaded: Loaded; skipped: string[] } {
  let v: Record<string, unknown> | null = null;
  const [from, to] = [text.indexOf("{"), text.lastIndexOf("}")];
  try {
    if (from >= 0 && to > from) v = JSON.parse(text.slice(from, to + 1)) as Record<string, unknown>;
  } catch {
    // Said below.
  }
  if (!v) throw new InvalidInput("There is no complete code in that. Copy the whole code block from the answer.");
  const list = (value: unknown): string[] => (Array.isArray(value) ? [...new Set(value.filter((x): x is string => typeof x === "string"))] : []);
  const [types, daily] = [list(v.types), list(v.daily)];
  // The first way of sending a type counts, and its usual daily value belongs in daily.
  let other: Asked = { ...NOTHING, types, daily };
  const unread: string[] = [];
  for (const text of list(v.aggregates)) {
    const a = readAggregate(text);
    if (!a || !typed(a.type)) unread.push(text);
    else if (!typesOf(other).includes(a.type)) other = withAmount(other, typed(a.type)!, a);
  }
  daily.splice(0, daily.length, ...other.daily);
  const aggregates = other.aggregates ?? [];
  const skipped = [...[...new Set([...types, ...daily])].filter((id) => !typed(id)), ...unread];
  // One the phone cannot send once a day is sent as readings instead.
  const once = daily.filter((id) => typed(id) && hasDaily(typed(id)!));
  const each = [...new Set([...types, ...daily.filter((id) => !once.includes(id))])].filter((id) => typed(id) && !once.includes(id));
  if (each.length + once.length + aggregates.length === 0) throw new InvalidInput("That code names no data type PulsHealth knows.");
  const choice = <K extends keyof typeof CHOICES>(key: K): (typeof CHOICES)[K][number] | undefined => (CHOICES[key] as readonly unknown[]).includes(v[key]) ? (v[key] as (typeof CHOICES)[K][number]) : undefined;
  const workouts = each.includes(WORKOUT);
  const [cadence, history, known] = [choice("cadence"), choice("history"), choice("known")];
  const title = typeof v.title === "string" ? v.title.trim().slice(0, 120) : "";
  return {
    loaded: {
      types: each,
      daily: once,
      aggregates,
      workouts: workouts && list(v.workouts).includes("enhanced") ? ["enhanced"] : [],
      routes: workouts ? (choice("routes") ?? "off") : "off",
      ...(cadence && { cadence }),
      ...(history && { history }),
      ...(known && { known }),
      ...(title && { title }),
    },
    skipped,
  };
}
