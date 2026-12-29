export const WATCH_APP_STORE_ID = "6822902745";
export const WATCH_APP_STORE_URL = `https://apps.apple.com/us/app/my-watch-workouts-make-send/id${WATCH_APP_STORE_ID}`;

export interface WatchGuide {
  slug: string;
  /** Page heading and link text. */
  title: string;
  /** Search result title. */
  metaTitle: string;
  description: string;
}

/** Guides at /watch-workout-pro/<slug>/, written in site/content/watchworkoutpro/guides/<slug>.md. */
export const WATCH_GUIDES: WatchGuide[] = [
  { slug: "interval-workouts", title: "How to create interval workouts for Apple Watch", metaTitle: "How to Create Interval Workouts for Apple Watch", description: "Three ways to build a custom interval workout for Apple Watch, on the watch or on iPhone, with five sessions to copy, including Norwegian 4×4 and 400s." },
  { slug: "photo-pdf-to-apple-watch", title: "Turn a photo or PDF into an Apple Watch workout", metaTitle: "Turn a Workout Photo or PDF into an Apple Watch Workout", description: "Take a photo of a workout, or import a screenshot or PDF, and follow it step by step in Apple’s Workout app on Apple Watch." },
  { slug: "swim-workouts-apple-watch", title: "Pool swim workouts with send-offs on Apple Watch", metaTitle: "Apple Watch Swim Workouts with Sets and Send-Offs", description: "Build a structured pool workout for Apple Watch with sets, rest and send-offs such as 8 × 100 on 1:45. Includes three swim workouts to copy." },
  { slug: "ai-workouts-apple-watch", title: "Send a ChatGPT or Claude workout to Apple Watch", metaTitle: "How to Send a ChatGPT or Claude Workout to Apple Watch", description: "Ask ChatGPT, Claude or Apple Intelligence for a workout, check the steps on your iPhone, and run it in Apple’s Workout app on Apple Watch." },
  { slug: "schedule-apple-watch-workouts", title: "How to schedule workouts on Apple Watch", metaTitle: "How to Schedule Workouts on Apple Watch from iPhone", description: "Plan structured workouts on an iPhone calendar and have them ready in Apple’s Workout app on the day. Includes fixes when a workout does not show up." },
];

export const watchGuideHref = (slug: string) => `/watch-workout-pro/${slug}/`;
export const watchGuideSource = (slug: string) => `site/content/watchworkoutpro/guides/${slug}.md`;

/** US prices. Keep in step with the App Store products. */
export const WATCH_PRICES = { monthly: "1.99", lifetime: "19.99" } as const;

const offer = (name: string, price: string) => ({ "@type": "Offer", name, price, priceCurrency: "USD", url: WATCH_APP_STORE_URL });

export const watchAppJsonLd = {
  "@context": "https://schema.org",
  "@type": "MobileApplication",
  "@id": "https://pulshealth.com/watch-workout-pro/#app",
  name: "My Watch Workouts",
  alternateName: ["My Watch Workouts: Make & Send", "Watch Workout Pro"],
  url: "https://pulshealth.com/watch-workout-pro/",
  installUrl: WATCH_APP_STORE_URL,
  sameAs: [WATCH_APP_STORE_URL, "https://github.com/smwade/watch-workout-pro"],
  operatingSystem: "iOS 18 or later",
  applicationCategory: "HealthApplication",
  description: "Create, import and schedule custom workouts on iPhone, then follow them in Apple’s Workout app on Apple Watch.",
  image: "https://pulshealth.com/watch-workout-pro/workout-library.jpg",
  featureList: [
    "Custom intervals with warmup, repeats, recovery and cooldown",
    "Pace, heart rate, power and cadence alerts for supported activities",
    "Pool swim sets with send-offs",
    "Workouts from a photo, PDF or description with Apple Intelligence",
    "Import of workouts written by ChatGPT, Claude and other assistants",
    "Workout calendar and multiweek programs",
  ],
  offers: [offer("Free", "0"), offer("Pro monthly", WATCH_PRICES.monthly), offer("Pro Lifetime", WATCH_PRICES.lifetime)],
};

export const WATCH_FAQ = [
  { q: "Is this the same app as Watch Workout Pro?", a: "Yes. Watch Workout Pro is now called My Watch Workouts. Your saved workouts, schedule and Pro purchase stay with you when the app updates." },
  { q: "Is My Watch Workouts free?", a: "It is free to download. The free version includes 5 workouts and 2 scheduled sessions in total, and sending a workout to your watch uses a session. Workouts made with AI count toward the 5. You can keep editing and sharing what you saved." },
  { q: "Does it work with Apple’s Workout app?", a: "Yes. You create the workout on iPhone, and Apple’s Workout app runs and records it on your Apple Watch. There is no separate watch app to learn." },
  { q: "Can’t I make custom workouts in Apple’s Fitness app?", a: "Yes. With watchOS 26 or later, Apple’s Fitness app on iPhone can build custom interval workouts for free. My Watch Workouts adds ready-made sessions, creation from a photo, PDF or AI, swim send-offs, a calendar, and multiweek programs." },
  { q: "Can I use a workout from ChatGPT or Claude?", a: "Yes. Copy a prompt from the app into your assistant, then paste its reply back. You see a preview before anything is saved." },
  { q: "Which devices do I need?", a: "An iPhone with iOS 18 or later and a compatible paired Apple Watch. Creating workouts with Apple Intelligence needs iOS 26 or later and a supported iPhone." },
  { q: "Does it count reps or log weights?", a: "No. Strength steps can show the exercise, reps and weight as instructions, and you move to the next step on your watch." },
];
