// What each plan has, for the prices and the plan page.

export type Plan = "solo" | "team" | "organization";
/** `people` is how many it covers, or null for any number: business.rebalance (042) has the same numbers. */
export const PLANS: Record<Plan, { name: string; price: string; people: number | null; for: string; points: string[] }> = {
  solo: {
    name: "Solo", price: "$10", people: 15, for: "For one coach or trainer.",
    points: ["Up to 15 people", "See who joined and who needs help", "Your name and logo on invitations", "Teammates and email alerts", "Status API and webhooks", "No limit on data types or history"],
  },
  team: { name: "Team", price: "$49", people: 50, for: "For gyms and growing teams.", points: ["Up to 50 people", "Everything in Solo"] },
  organization: {
    name: "Organization", price: "$199", people: null, for: "For studies and large programs.",
    points: ["Any number of people", "Everything in Team", "Consent form", "Participant codes", "An end date"],
  },
};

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
