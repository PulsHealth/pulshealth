// What a business accepts, as text the pages show. Change a word and
// TERMS_VERSION changes too: every business is then asked to sign again, and
// every phone that is reading an invitation reads it again.
//
// Draft wording (December 2026): the plans are free of charge and given by
// hand to people the operator knows, until the company that will sell them
// exists. Review it before that changes.

export const TERMS_VERSION = "2026-12-22.2";

export interface Clause {
  title: string;
  text: string;
  points?: string[];
}

export const TERMS_INTRO = "These terms are between you, the business, study or person collecting data, and Sean Wade, operating PulsHealth (“PulsHealth”, “we”).";

export const TERMS: Clause[] = [
  {
    title: "What PulsHealth does",
    text: "PulsHealth is software. It lets a person send Apple Health data from their iPhone to a server you choose. We do not decide what you collect or why, and we do not check the readings. Readings go straight from the phone to your server and never reach us.",
  },
  {
    title: "You are responsible for the data",
    text: "You decide what to ask for and what you do with it. You must:",
    points: [
      "have a legal reason to collect it, and any consent the law requires;",
      "tell people who you are, why you want the data, how long you keep it and how to reach you, in a privacy notice they can read before they join;",
      "keep it secure, and protect it at least as well as the PulsHealth privacy policy describes;",
      "answer people who ask to see, correct or delete their data;",
      "if it is lost or exposed, tell the people and authorities the law requires, and tell us.",
    ],
  },
  {
    title: "What you may not do",
    text: "Use the data only for the health, fitness or medical research purpose people agreed to. Do not sell it, use it for advertising, or pass it to data brokers. Do not use it to decide on someone’s job, insurance or credit. Do not make anyone join, and do not invite anyone under 18. Do not try to identify people who joined under a code. Do not pretend to be someone else.",
  },
  {
    title: "Studies and clinics",
    text: "A research study needs approval from an ethics board and each person’s informed consent before it starts. If US health privacy law (HIPAA) covers you, do not use this for patients unless we have both signed a HIPAA agreement.",
  },
  {
    title: "What we hold for you",
    text: "We keep each person’s name or email, or the code you gave them, your ID for them, which data types arrive, and when their phone last sent and how much. We use this only to run the service for you, on your instructions, which are these terms and the data processing agreement. We delete it within 30 days after you close the collection or your plan ends, and a person’s details sooner if you ask us to.",
  },
  {
    title: "Do not rely on it in an emergency",
    text: "Data can arrive late, incomplete or not at all. iPhones send when iOS allows it, and people can turn sharing off. PulsHealth is not a medical device and is not for diagnosis, urgent care or live monitoring.",
  },
  {
    title: "Paying and ending",
    text: "There is nothing to pay while plans are given by invitation, and none of them turns into a paid one by itself. You can stop at any time. If we end your plan, we tell you 30 days before. We may pause a collection at once if it breaks these terms, the law or Apple’s rules. Data on your own server stays with you, and so does your responsibility for it.",
  },
  {
    title: "If something goes wrong",
    text: "We provide PulsHealth as it is, without a promise that it will always work. If someone makes a claim against us because of how you collected or used data, or because you broke these terms, you cover the cost. The most we owe you in total is what you paid us in the last 12 months, or US $100 if you paid nothing. Nothing here limits what the law does not allow us to limit, the rights of the people whose data it is, or the EU transfer clauses.",
  },
  {
    title: "Law and changes",
    text: "The law of California, USA applies, and its courts decide disputes, unless the law where you are says otherwise. We will email you 30 days before we change these terms. Whoever accepts them confirms they may do so for the business or study.",
  },
];

export const DATA_AGREEMENT: [string, string][] = [
  ["Roles", "The business is the controller, PulsHealth the processor"],
  ["Service", "Showing the business who has joined and whose phone is sending"],
  ["People", "Those who join the business’s collections"],
  ["Data", "Name or email, or a code; the business’s ID; data types arriving; time and size of each phone’s last delivery"],
  ["Special category data", "Yes. The list of data types can hint at someone’s health"],
  ["Not included", "Health readings, workouts and routes, which PulsHealth never receives"],
  ["Duration", "While the plan is active, then deleted within 30 days. Backups expire 7 days later"],
  ["Where", "A server PulsHealth runs in the United States"],
  ["Other companies involved", "Cloudflare, which carries the web traffic, and Amazon Web Services, which sends email"],
  ["Security", "Encrypted connections; keys and access tokens stored only as hashes; each business limited to its own rows by the database; restricted administrator access; daily backups"],
  ["People in the EU, UK or Switzerland", "Not covered yet. Ask us before you invite anyone there"],
  ["Security contact", "support@pulshealth.com"],
];

export const BOXES = [
  { name: "terms", label: "We accept the PulsHealth terms for businesses, and we are responsible for the data we collect.", detail: "You need a legal reason to collect it, you answer people’s requests about it, and you delete it when they ask.", link: ["Read the terms, one page", "/business/terms"] },
  { name: "no_sale", label: "We will not sell the data or use it for advertising.", detail: "Apple requires this of every app that reads Health data.", link: null },
  { name: "data", label: "We accept the data processing agreement for the member details PulsHealth holds for us.", detail: "Names or emails, your IDs, which data types arrive, and when each phone last sent and how much.", link: ["Read the agreement", "/business/data-agreement"] },
] as const;
