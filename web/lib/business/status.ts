// One word for how a person's connection is doing, from what their phone last
// reported. Pure, and safe in the browser.

export const STATUSES = ["active", "asked", "waiting", "quiet", "check_access", "limited", "server_refused", "paused", "done", "left", "removed"] as const;
export type Status = (typeof STATUSES)[number];

export const QUIET_DAYS = 3;

export const STATUS_LABELS: Record<Status, string> = {
  active: "Active",
  asked: "Waiting for your approval",
  waiting: "Waiting for first data",
  quiet: "Quiet",
  check_access: "Check Health access",
  limited: "Limited history",
  server_refused: "Your server refused",
  paused: "Paused",
  done: "Sent",
  left: "Left",
  removed: "Removed",
};

export const STATUS_MEANINGS: Record<Status, string> = {
  active: "Connected and sending",
  asked: "Asked to join. Nothing is sent until you approve",
  waiting: "Joined but nothing has arrived yet",
  quiet: `No contact for ${QUIET_DAYS} days`,
  check_access: "A data type that used to arrive now comes back empty",
  limited: "iPhone shares less history than you asked for",
  server_refused: "Your server is turning the phone away",
  paused: "Paused by the person or by you",
  done: "Sent their one copy",
  left: "Left the collection",
  removed: "You removed them",
};

/** The statuses someone can do something about. */
export const NEEDS_HELP: readonly Status[] = ["check_access", "quiet", "server_refused", "limited"];
export const needsHelp = (s: Status): boolean => NEEDS_HELP.includes(s);

export interface StatusFacts {
  state: "asked" | "joined" | "paused" | "done" | "left" | "removed";
  firstDataAt: number | null;
  lastCheckInAt: number | null;
  serverError: string | null;
  /** A type that used to have readings now returns none at all. */
  someTypeEmpty: boolean;
  readableSince: number | null;
  /** First moment the collection asks this person for; null for everything. */
  wantedSince: number | null;
}

export function statusOf(f: StatusFacts, now: number): Status {
  if (f.state !== "joined") return f.state;
  // Never sent, and never will be "quiet": nothing has stopped yet.
  if (f.firstDataAt === null) return f.serverError ? "server_refused" : "waiting";
  if (f.lastCheckInAt === null || now - f.lastCheckInAt > QUIET_DAYS * 86_400_000) return "quiet";
  if (f.serverError) return "server_refused";
  if (f.someTypeEmpty) return "check_access";
  // A day's slack: HealthKit's date and ours are rounded differently.
  if (f.readableSince !== null && f.readableSince > (f.wantedSince ?? 0) + 86_400_000) return "limited";
  return "active";
}

/** The webhook a change of status sends, if any. */
export function eventFor(before: Status, after: Status): string | null {
  if (before === after) return null;
  if (after === "active" || (after === "limited" && before !== "waiting" && before !== "active")) {
    return needsHelp(before) ? "member.recovered" : null;
  }
  if (["quiet", "check_access", "server_refused", "limited"].includes(after)) return `member.${after}`;
  return null;
}
