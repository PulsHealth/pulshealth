// What each plan has, for the prices and the plan page.

export type Plan = "solo" | "team" | "organization";
/**
 * `people` is how many it covers, or null for any number: business.rebalance (048) has the same numbers.
 * `monthly` is in US dollars. After changing it, run scripts/stripe-setup.mjs, and change
 * site/src/app/business/page.tsx; whoever already pays keeps the price they started with.
 */
export const PLANS: Record<Plan, { name: string; monthly: number; people: number | null; for: string; points: string[] }> = {
  solo: {
    name: "Solo", monthly: 20, people: 10, for: "For one coach or trainer.",
    points: ["Up to 10 people", "See who joined and who needs help", "Your name and logo on invitations", "Teammates and email alerts", "Status API and webhooks", "No limit on data types or history"],
  },
  team: { name: "Team", monthly: 49, people: 50, for: "For gyms and growing teams.", points: ["Up to 50 people", "Everything in Solo"] },
  organization: {
    name: "Organization", monthly: 199, people: null, for: "For studies and large programs.",
    points: ["Any number of people", "Everything in Team", "Consent form", "Participant codes", "An end date"],
  },
};

/** Two months free when paid for a year at once. */
export const MONTHS_PAID_YEARLY = 10;
export const yearly = (plan: Plan): number => PLANS[plan].monthly * MONTHS_PAID_YEARLY;
export const isPlan = (value: unknown): value is Plan => typeof value === "string" && Object.hasOwn(PLANS, value);
/** The name Stripe finds a price by; it moves to the new one when a price changes. */
export const lookupKey = (plan: Plan, perYear: boolean): string => `puls_${plan}_${perYear ? "year" : "month"}`;

/** Not built and not a plan yet: someone who wants one of these writes to us. */
export const CUSTOM = { name: "Custom", price: "$500", points: ["Your own brand in place of ours", "Servers and data managed for you"] };

/** The tools on a plan, written out rather than as "Everything in" the smaller one. */
export function toolsOf(plan: Plan): string[] {
  const own = PLANS[plan].points.slice(1).filter((x) => !x.startsWith("Everything in"));
  return plan === "solo" ? own : [...toolsOf(plan === "team" ? "solo" : "team"), ...own];
}

/** What the business holds, and what PulsHealth does. */
export const HOLDS: [string, string, string][] = [
  ["Health readings", "Yes", "Never"],
  ["Workout routes", "Yes", "Never"],
  ["Survey answers", "Yes", "Never"],
  ["Messages you send, and who answered a survey", "No", "Yes"],
  ["Names, emails and your IDs", "Yes", "Yes"],
  ["Time and size of the last delivery", "Yes", "Yes"],
  ["Which data types arrive", "Yes", "Yes"],
];
