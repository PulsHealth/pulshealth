// What a survey is: its questions, and when each person is asked. The phone
// gets the dates worked out (docs/business.md, "Surveys"). No answer is ever
// here: it goes to the business's own server. Safe in the browser.

import { typeByIdentifier } from "../catalog";
import { InvalidInput, type Item, WORKOUT } from "./definition";
import type { Plan } from "./plans";

export const KINDS = ["scale", "text", "number", "choice", "yesno"] as const;
export type Kind = (typeof KINDS)[number];
export const KIND_LABELS: Record<Kind, string> = { scale: "Scale", text: "Text", number: "Number", choice: "Choices", yesno: "Yes or no" };

export interface Question {
  id: string;
  kind: Kind;
  text: string;
  help?: string;
  required: boolean;
  /** scale */
  min?: number;
  max?: number;
  minLabel?: string;
  maxLabel?: string;
  /** number */
  unit?: string;
  /** choice */
  options?: string[];
  multiple?: boolean;
}

export const hasSurveys = (plan: Plan): boolean => plan !== "solo";
export const MAX_QUESTIONS = 50;

const words = (value: unknown, name: string, max: number, required: boolean): string => {
  const text = typeof value === "string" ? value.replace(/[\u0000-\u001f\u007f]+/g, " ").trim() : "";
  if (required && !text) throw new InvalidInput(`${name} is empty.`);
  if (text.length > max) throw new InvalidInput(`${name} is longer than ${max} characters.`);
  return text;
};

export function parseQuestions(value: unknown): Question[] {
  if (!Array.isArray(value) || value.length === 0) throw new InvalidInput("Add at least one question.");
  if (value.length > MAX_QUESTIONS) throw new InvalidInput(`Keep it to ${MAX_QUESTIONS} questions.`);
  const ids = new Set<string>();
  return value.map((raw: unknown, i) => {
    const v = (raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>;
    const name = `Question ${i + 1}`;
    const { kind, id } = v;
    if (!(KINDS as readonly unknown[]).includes(kind)) throw new InvalidInput(`${name} needs a kind of answer.`);
    if (typeof id !== "string" || !/^[a-z0-9]{1,20}$/.test(id) || ids.has(id)) throw new InvalidInput(`${name} could not be read. Reload the page.`);
    ids.add(id);
    const help = words(v.help, `The help for question ${i + 1}`, 200, false);
    const q: Question = { id, kind: kind as Kind, text: words(v.text, name, 300, true), ...(help && { help }), required: v.required === true };
    if (kind === "scale") {
      const { min, max } = v;
      if ((min !== 0 && min !== 1) || typeof max !== "number" || !Number.isInteger(max) || max < 3 || max > 10) throw new InvalidInput(`${name} needs a scale from 0 or 1 up to at most 10.`);
      const [low, high] = [words(v.minLabel, `The lowest label of question ${i + 1}`, 40, false), words(v.maxLabel, `The highest label of question ${i + 1}`, 40, false)];
      return { ...q, min, max, ...(low && { minLabel: low }), ...(high && { maxLabel: high }) };
    }
    if (kind === "number") {
      const unit = words(v.unit, `The unit of question ${i + 1}`, 20, false);
      return { ...q, ...(unit && { unit }) };
    }
    if (kind === "choice") {
      const options = (Array.isArray(v.options) ? v.options : []).map((o) => words(o, "A choice", 120, false)).filter(Boolean);
      if (options.length < 2 || options.length > 20) throw new InvalidInput(`${name} needs between 2 and 20 choices.`);
      if (new Set(options).size < options.length) throw new InvalidInput(`${name} has the same choice twice.`);
      return { ...q, options, multiple: v.multiple === true };
    }
    return q;
  });
}

/** What kind of answer a question takes, in a few words. */
export function answerLabel(q: Question): string {
  const kind =
    q.kind === "scale" ? `${q.min} to ${q.max}` : q.kind === "number" ? (q.unit ? `Number, ${q.unit}` : "Number") : q.kind === "choice" ? `${q.options?.length ?? 0} choices` : KIND_LABELS[q.kind];
  return q.required ? kind : `${kind}, optional`;
}

/** "1 person", "13 people" */
export const persons = (n: number): string => (n === 1 ? "1 person" : `${n.toLocaleString("en-US")} people`);

// ── when ───────────────────────────────────────────────────────────────────
// Dates and times on each person's own clock, so they carry no zone. Only
// "which rounds to list" looks at now, and it leaves a day on either side.

export interface Schedule {
  /** `event`: the phone notices `when` itself, and nothing here says that it did. */
  repeat: "once" | "daily" | "weekly" | "monthly" | "joining" | "event";
  when?: When;
  /** Its question may be shown and answered on the lock screen (only with `event`, only when it is one tap). */
  lockScreen?: boolean;
  /** The first (or only) day; none for `joining` and `event`. */
  start: string | null;
  /** HH:MM */
  time: string;
  /** Days after it was asked that it can still be answered; 0 is the same day. */
  dueDays: number;
}
const DAY = 86_400_000;
const isDay = (v: unknown): v is string => typeof v === "string" && /^\d{4}-\d\d-\d\d$/.test(v) && !Number.isNaN(Date.parse(v)) && toDay(Date.parse(v)) === v;
export const toDay = (t: number): string => new Date(t).toISOString().slice(0, 10);
const plus = (day: string, days: number): string => toDay(Date.parse(day) + days * DAY);

// ── after something happens ────────────────────────────────────────────────

export const SLEEP = "HKCategoryTypeIdentifierSleepAnalysis";
export const HOURS = [4, 5, 6, 7] as const;
export const DAYS_OFF = [2, 3, 5, 7, 14] as const;
export const MINUTES = [5, 10, 20, 30, 45, 60] as const;
/** The names workouts are sent with (SampleMapper.swift). */
export const ACTIVITIES = [
  "running", "walking", "cycling", "hiking", "swimming", "strength_training", "functional_strength_training", "hiit", "yoga", "pilates", "rowing", "elliptical",
  "stair_climbing", "core_training", "cross_training", "flexibility", "mixed_cardio", "dance", "tennis", "pickleball", "basketball", "soccer", "golf", "skating",
  "snow_sports", "surfing", "paddle_sports", "climbing", "equestrian", "triathlon", "diving", "tai_chi", "hand_cycling", "wheelchair_walk", "wheelchair_run",
  "disc_sports", "fitness_gaming", "fishing", "hunting", "play", "recovery", "cooldown", "other",
] as const;
export const activityLabel = (name: string): string => (name === "hiit" ? "HIIT" : name.charAt(0).toUpperCase() + name.slice(1).replaceAll("_", " "));

/** Which workouts count; left out, all of them. */
export interface Workouts {
  minutes?: number;
  activities?: string[];
}
export type When =
  | ({ kind: "workout" } & Workouts)
  | { kind: "shortSleep"; hours: number }
  | ({ kind: "noWorkout"; days: number } & Workouts)
  | { kind: "reading"; type: string }
  /** No question is asked: a card the person fills in when they like. */
  | { kind: "anytime" };

/** What a collection's people share one by one: only that can set off a question. */
export type Readings = Pick<Item, "key" | "name">[];
export const canNotice = (w: When, shared: Readings): boolean => {
  const has = (key: string) => shared.some((i) => i.key === key);
  // Heart rate arrives all day, and a question after each would never stop.
  const isRare = (type: string) => type !== WORKOUT && (typeByIdentifier(type)?.perDay ?? Infinity) <= 10;
  return w.kind === "anytime" || (w.kind === "shortSleep" ? has(SLEEP) : w.kind === "reading" ? has(w.type) && isRare(w.type) : has(WORKOUT));
};

function parseWhen(value: unknown): When {
  const v = (value && typeof value === "object" ? value : {}) as Record<string, unknown>;
  if (v.kind === "workout") return { kind: v.kind, ...parseWorkouts(v) };
  if (v.kind === "anytime") return { kind: v.kind };
  if (v.kind === "shortSleep" && (HOURS as readonly unknown[]).includes(v.hours)) return { kind: "shortSleep", hours: v.hours as number };
  if (v.kind === "noWorkout" && (DAYS_OFF as readonly unknown[]).includes(v.days)) return { kind: "noWorkout", days: v.days as number, ...parseWorkouts(v) };
  if (v.kind === "reading" && typeof v.type === "string" && /^HK\w{1,80}$/.test(v.type)) return { kind: "reading", type: v.type };
  throw new InvalidInput("Choose what it is asked after.");
}
function parseWorkouts({ minutes, activities }: Record<string, unknown>): Workouts {
  const list = Array.isArray(activities) ? ACTIVITIES.filter((a) => activities.includes(a)) : [];
  if (Array.isArray(activities) && list.length < new Set(activities).size) throw new InvalidInput("Choose the kinds of workout from the list.");
  if (minutes !== undefined && !(MINUTES as readonly unknown[]).includes(minutes)) throw new InvalidInput("Choose how long a workout has to be.");
  return { ...(minutes !== undefined && { minutes: minutes as number }), ...(list.length > 0 && { activities: list }) };
}
const which = ({ minutes, activities = [] }: Workouts): string => {
  const kinds = activities.length === 0 ? "" : activities.length > 3 ? `, ${activities.length} kinds` : `: ${activities.map((a) => (a === "hiit" ? "HIIT" : activityLabel(a).toLowerCase())).join(", ")}`;
  return `${minutes ? ` of at least ${minutes} minutes` : ""}${kinds}`;
};
function whenLabel(w: When, person: boolean): string {
  switch (w.kind) {
    case "workout": return `After each workout${which(w)}`;
    case "shortSleep": return `After less than ${w.hours} hours of sleep`;
    case "noWorkout": return `After ${w.days} days without a workout${which(w)}`;
    case "reading": return `After a new reading: ${typeByIdentifier(w.type)?.name ?? w.type}`;
    case "anytime": return person ? "Whenever you like" : "Whenever they like";
  }
}

/** One tap answers it: the first question is yes or no, or one of at most 4 choices, and the rest can wait. */
export function isOneTap(questions: Question[]): boolean {
  const [first, ...rest] = questions;
  return Boolean(first) && (first.kind === "yesno" || (first.kind === "choice" && !first.multiple && (first.options?.length ?? 0) <= 4)) && rest.every((q) => !q.required);
}

export function parseSchedule(value: unknown, now = Date.now()): Schedule {
  const v = (value && typeof value === "object" ? value : {}) as Record<string, unknown>;
  const { repeat, start, time, dueDays } = v;
  if (repeat === "event") return { repeat, when: parseWhen(v.when), lockScreen: v.lockScreen === true, start: null, time: "00:00", dueDays: 1 };
  if (repeat !== "once" && repeat !== "daily" && repeat !== "weekly" && repeat !== "monthly" && repeat !== "joining") throw new InvalidInput("Choose when to send it.");
  const most = repeat === "daily" ? 0 : repeat === "weekly" ? 6 : repeat === "monthly" ? 27 : 60;
  if (typeof dueDays !== "number" || !Number.isInteger(dueDays) || dueDays < 0 || dueDays > most) throw new InvalidInput(`Give people ${most === 0 ? "the same day" : `between 0 and ${most} days`} to answer.`);
  if (repeat === "joining") return { repeat, start: null, time: "00:00", dueDays };
  if (!isDay(start) || start < plus(toDay(now), -400) || start > plus(toDay(now), 400)) throw new InvalidInput("Choose the first day.");
  if (typeof time !== "string" || !/^([01]\d|2[0-3]):[0-5]\d$/.test(time)) throw new InvalidInput("Choose a time.");
  return { repeat, start, time, dueDays };
}

const WEEKDAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
const nth = (n: number) => `${n}${n % 100 >= 11 && n % 100 <= 13 ? "th" : (["th", "st", "nd", "rd"][n % 10] ?? "th")}`;
export function dayLabel(day: string): string {
  return new Date(Date.parse(day)).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });
}
/** `person`: as the one who gets it reads it. */
export function scheduleLabel(s: Schedule, person = false): string {
  if (s.repeat === "event") return whenLabel(s.when!, person);
  if (s.repeat === "joining") return person ? "When you join" : "When someone joins";
  const start = s.start!;
  if (s.repeat === "daily") return "Every day";
  if (s.repeat === "weekly") return `Every ${WEEKDAYS[new Date(Date.parse(start)).getUTCDay()]}`;
  if (s.repeat === "monthly") return `Every month on the ${nth(Number(start.slice(8)))}`;
  return person ? "Once" : `Once, ${dayLabel(start)}`;
}

export interface Round {
  /** Its name: the day it is asked, or `joined`. */
  round: string;
  opens: string;
  due: string;
}
const roundOn = (s: Schedule, day: string): Round => ({ round: day, opens: `${day}T${s.time}`, due: plus(day, s.dueDays) });

/** Every round asked on a day from `from` to `to`, oldest first. */
export function roundsBetween(s: Schedule, from: string, to: string): Round[] {
  if (s.repeat === "joining" || s.repeat === "event" || s.start === null) return [];
  const out: Round[] = [];
  if (s.repeat === "monthly") {
    const [y, m, d] = s.start.split("-").map(Number);
    // The 31st of a shorter month is its last day.
    for (let i = 0; ; i += 1) {
      const last = new Date(Date.UTC(y, m + i, 0)).getUTCDate();
      const day = toDay(Date.UTC(y, m - 1 + i, Math.min(d, last)));
      if (day > to) break;
      if (day >= from) out.push(roundOn(s, day));
    }
    return out;
  }
  if (s.repeat === "once") return s.start >= from && s.start <= to ? [roundOn(s, s.start)] : [];
  const step = s.repeat === "daily" ? 1 : 7;
  const past = Math.max(0, Math.ceil((Date.parse(from) - Date.parse(s.start)) / (step * DAY)));
  for (let day = plus(s.start, past * step); day <= to; day = plus(day, step)) out.push(roundOn(s, day));
  return out;
}

/** The one round of a survey sent when someone joins. */
export function joinedRound(s: Schedule, joinedAt: number): Round {
  const day = toDay(joinedAt);
  // It is open at once wherever they are, including where it is still yesterday.
  return { round: "joined", opens: `${plus(day, -1)}T00:00`, due: plus(day, s.dueDays) };
}

export const PAST_DAYS = 90;
export const AHEAD_DAYS = 60;

export interface PersonRound extends Round {
  answeredAt: number | null;
}
/**
 * When `day` is over everywhere, in ms. Whoever joins later is not asked a round
 * of that day: the next one is theirs. One sent once is for them until it is due.
 */
export const dayOver = (day: string): number => Date.parse(day) + 36 * 3_600_000;
/** What one person's phone is told: what they answered lately, what is open, and what is coming. */
export function roundsFor(s: Schedule, person: { joinedAt: number; sentAt: number; done: Record<string, number> }, now = Date.now()): PersonRound[] {
  const today = toDay(now);
  const joined = plus(toDay(person.joinedAt), -1);
  if (s.repeat === "joining" && person.joinedAt < person.sentAt) return [];
  const all = s.repeat === "joining" ? [joinedRound(s, person.joinedAt)] : roundsBetween(s, plus(today, -PAST_DAYS), plus(today, AHEAD_DAYS)).filter((r) => (s.repeat === "once" ? r.due >= joined : person.joinedAt < dayOver(r.round)));
  return all
    .map((r) => ({ ...r, answeredAt: person.done[r.round] ?? null }))
    .filter((r) => (r.answeredAt === null ? r.due >= plus(today, -1) : r.answeredAt > now - PAST_DAYS * DAY));
}

/** The rounds asked so far, latest first: what the business looks at. */
export function askedRounds(s: Schedule, now = Date.now()): Round[] {
  const moment = new Date(now).toISOString().slice(0, 16);
  return roundsBetween(s, plus(toDay(now), -365), toDay(now)).filter((r) => r.opens <= moment).reverse();
}
export const isOpen = (r: Round, now = Date.now()): boolean => r.due >= plus(toDay(now), -1);

// ── to start from ──────────────────────────────────────────────────────────

export interface Template {
  key: string;
  title: string;
  about: string;
  questions: Omit<Question, "id">[];
  schedule: Pick<Schedule, "repeat" | "dueDays" | "when" | "lockScreen">;
}
const number = (text: string, unit: string, help?: string): Omit<Question, "id"> => ({ kind: "number", text, unit, required: false, ...(help && { help }) });
export const TEMPLATES: Template[] = [
  {
    key: "about", title: "About you", about: "Goals, experience, injuries", schedule: { repeat: "joining", dueDays: 14 },
    questions: [
      { kind: "text", text: "What do you want to achieve?", required: true },
      { kind: "choice", text: "How long have you been training?", options: ["Just starting", "Less than a year", "1 to 3 years", "More than 3 years"], multiple: false, required: true },
      { kind: "choice", text: "Which days suit you?", options: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"], multiple: true, required: false },
      { kind: "text", text: "Any injuries or pain to work around?", required: false },
    ],
  },
  {
    key: "measurements", title: "Measurements", about: "Waist, hips, chest, arms", schedule: { repeat: "monthly", dueDays: 5 },
    questions: [number("Waist", "cm", "Around your belly button."), number("Hips", "cm", "At the widest point."), number("Chest", "cm"), number("Upper arm", "cm")],
  },
  {
    key: "weekly", title: "Weekly reflection", about: "Effort, soreness, what went well", schedule: { repeat: "weekly", dueDays: 2 },
    questions: [
      { kind: "scale", text: "How hard did training feel this week?", min: 1, max: 10, minLabel: "very easy", maxLabel: "all I had", required: true },
      { kind: "choice", text: "How did you sleep?", options: ["Well", "OK", "Badly"], multiple: false, required: true },
      { kind: "text", text: "Anything sore or painful?", required: false },
      { kind: "text", text: "What went well?", required: false },
    ],
  },
  {
    key: "workout", title: "How did it feel?", about: "One tap after each workout", schedule: { repeat: "event", dueDays: 1, when: { kind: "workout" }, lockScreen: true },
    questions: [
      { kind: "choice", text: "How did it feel?", options: ["Great", "Good", "Hard", "Too much"], multiple: false, required: true },
      { kind: "scale", text: "How hard was it?", min: 1, max: 10, minLabel: "very easy", maxLabel: "all I had", required: false },
      { kind: "text", text: "Anything to add?", required: false },
    ],
  },
  {
    key: "sleep", title: "What kept you up?", about: "After a short night", schedule: { repeat: "event", dueDays: 1, when: { kind: "shortSleep", hours: 6 }, lockScreen: false },
    questions: [
      { kind: "choice", text: "What kept you up?", options: ["Stress", "Noise or light", "A late evening", "Something else"], multiple: false, required: true },
      { kind: "text", text: "Anything to add?", required: false },
    ],
  },
  {
    key: "pain", title: "Pain or injury", about: "They log it when it happens", schedule: { repeat: "event", dueDays: 1, when: { kind: "anytime" }, lockScreen: false },
    questions: [
      { kind: "text", text: "Where does it hurt?", required: true },
      { kind: "scale", text: "How bad is it?", min: 0, max: 10, minLabel: "nothing", maxLabel: "the worst", required: true },
      { kind: "yesno", text: "Did it stop you from training?", required: false },
    ],
  },
  {
    key: "note", title: "A note", about: "Anything they want you to know", schedule: { repeat: "event", dueDays: 1, when: { kind: "anytime" }, lockScreen: false },
    questions: [{ kind: "text", text: "What do you want to share?", required: true }],
  },
  { key: "blank", title: "", about: "Write your own questions", schedule: { repeat: "once", dueDays: 7 }, questions: [] },
];
