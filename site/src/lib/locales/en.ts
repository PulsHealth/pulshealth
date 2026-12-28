import { faq } from "../faq";

/**
 * The words of the main page, its header and its footer. The English page shows
 * these; de.ts, es.ts, fr.ts and zh.ts hold the same words for the translated
 * main pages. After a change here (or to a home question in faq.ts), bring every
 * language in step and run `bun scripts/stamp-locales.ts`; the tests fail until then.
 *
 * "\n" is a line break, and [brackets] mark the words that are a link.
 */
export const en = {
  /** For search results of the translated pages. The English page has its own in layout.tsx. */
  title: "Export Apple Health Data to CSV or JSON | PulsHealth",
  description: "Export Apple Health data from your iPhone as CSV or JSON, or keep it synced to your own database. Free to start, open source.",

  header: {
    dashboard: "Dashboard",
    knowledge: "Knowledge Base",
    examples: "Examples",
    docs: "Docs",
    consulting: "Consulting",
    business: "For businesses",
    selfHosting: "Self-hosting",
    support: "Support & FAQ",
    about: "About",
    privacy: "Privacy",
    more: "More",
    search: "Search",
    searchLabel: "Search PulsHealth website",
    githubLabel: "PulsHealth on GitHub",
    primaryLabel: "Primary",
    menuLabel: "Website resources",
    openMenu: "Open navigation menu",
    closeMenu: "Close navigation menu",
  },

  hero: {
    /** The first line of the headline, one after the other, each followed by headline. */
    words: ["Unlock", "Explore", "Understand", "Analyze", "Export"],
    headline: "your health data.",
    subtitle: "Sync, export, and control your Apple\u00A0Health\u00A0data.",
    free: "Free to start",
    openSource: "Open source",
    noAccount: "No account required",
    getApp: "Download PulsHealth on the App Store",
    tryDashboard: "Try web dashboard",
  },

  flow: {
    files: "Export workouts as CSV or steps as JSON",
    screenshot: "PulsHealth on iPhone, showing real app screens for activity, heart rate, sleep, and workouts",
    databaseLabel: "Sync to your own database",
    database: "Your database",
    ai: "Your AI",
    aiLabel: "Explore AI connections: ChatGPT, Gemini, and Claude",
    caption: "Your Apple Health data flows from the app into exported files or your own database, ready to connect to AI.",
  },

  web: {
    heading: "Your health data.\nBeyond your phone.",
    text: "Open your dashboard in a browser. Explore your activity, sleep, and workouts together—or use the API to build with your data.",
    server: "Use your own server, or [create an account].",
    api: "Explore the API",
  },

  preview: {
    connectionLabel: "From your iPhone, through your database, to the web",
    iphone: "Your iPhone",
    database: "Your database",
    web: "On the web",
    label: "Web app preview",
    dashboard: "Dashboard",
    openDashboard: "Open dashboard",
    apiReference: "API reference",
    heading: "Your health, at a glance.",
    synced: "Synced from iPhone",
    metricsLabel: "Explore a health metric",
    steps: "Steps",
    stepsUnit: "steps",
    stepsTitle: "Your week in steps",
    sleep: "Sleep",
    sleepTitle: "Your week in sleep",
    heartRate: "Heart rate",
    heartRateTitle: "Your resting heart rate",
    bpm: "bpm",
    lastDays: "Last 7 days",
    days: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"],
    workout: "Morning run",
    latestWorkout: "Latest workout",
    min: "min",
    apiHeading: "Your data.\nIn your own tools.",
    apiText: "Use the same health data in your scripts, dashboards, and next idea.",
    apiLink: "Explore the API",
    request: "Example request",
    response: "Example response",
    restingHeartRate: "Resting heart rate",
    variability: "Heart rate variability",
    apiNote: "Example data. Connect to your server to make API requests.",
  },

  own: {
    heading: "Control your own\nhealth data.",
    intro: "Your database. Your server.",
    text1: "Run PulsHealth on a machine you own. Your health history lives in your own PostgreSQL database, ready for the dashboard, API, and AI tools you choose.",
    text2: "Give your coding assistant our setup prompt. It can walk you through deploying the server and connecting your iPhone.",
    aiLink: "Set up with AI",
    guideLink: "Self-hosting guide",
    fact1: "Your own database",
    fact2: "You choose who gets access",
    fact3: "Open source, free to self-host",
    assistantHeading: "A head start for your AI assistant",
    assistantText: "From setup to your first sync.",
    stepsLabel: "Setup steps",
    step1: "Deploy your server",
    step2: "Pair your iPhone",
    step3: "Start syncing",
  },

  prompt: {
    heading: "Set up with a coding assistant",
    prompt: "Help me set up PulsHealth on my server. Read https://pulshealth.com/llms.txt and https://pulshealth.com/docs/setup/ first. Check my machine, network and existing installation, then follow the guide. Preserve existing data and keep secrets out of chat. Help me pair my iPhone and verify that synced data arrived.",
    guide: "Use an assistant with terminal access to your server, or follow the [setup guide] yourself.",
    copy: "Copy setup prompt",
    copied: "Prompt copied",
    idleNote: "Bring your own server.",
    copiedNote: "Paste it into your coding assistant.",
    failedNote: "Couldn’t copy. Select the prompt above to copy it manually.",
  },

  examples: {
    heading: "What will you make\nwith your health data?",
    text: "A year in review, a marathon training story, or artwork made from your walks, runs, and rides. Explore interactive projects and inspiration, then make them your own.",
    link: "Explore cool examples",
  },

  app: {
    heading: "There’s more in the app.",
    text: "Make one-time exports with individual readings or custom summaries, or ask someone for a copy of their data.",
    link: "Explore app features",
  },

  business: {
    heading: "Working with clients?",
    text: "For coaches, gyms and research teams. Ask people for their Apple Health data with a link, keep it on your own server, and see who is connected.",
    link: "For businesses",
  },

  faqHeading: "A few things to know.",
  faq: faq.filter((item) => item.home).map(({ q, a }) => ({ q, a })),

  closing: {
    heading: "Your health. Your data. Your control.",
    text: "Start with an export. See where it takes you.",
  },

  footer: {
    text: "Sync, export, and control your Apple Health data. Your database. Your AI tools. Your choice.",
    getApp: "Get the app",
    features: "App features",
    pricing: "Pro & pricing",
    business: "For businesses",
    dashboard: "Dashboard",
    selfHosting: "Self-hosting",
    resources: "Resources",
    examples: "Examples",
    documentation: "Documentation",
    knowledge: "Knowledge base",
    blog: "Blog",
    support: "Support & FAQ",
    about: "About",
    consulting: "Consulting",
    developers: "Developers",
    protocol: "Sync protocol",
    ai: "Use with AI",
    changelog: "Changelog",
    roadmap: "Roadmap",
    discussions: "Discussions",
    moreApps: "More apps",
    legal: "Legal",
    privacy: "Privacy",
    security: "Security",
    license: "Apache-2.0 license",
    languages: "Languages",
  },
};

export type LocaleText = typeof en;
