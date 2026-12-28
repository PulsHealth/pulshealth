/**
 * The source text of the translated pages. It is not a page of its own: English
 * readers have the home page. Change it here first, then in every language, then
 * run `bun scripts/stamp-locales.ts` (tests/locales.test.ts fails until you do).
 */
export const en = {
  title: "Export Apple Health Data to CSV or JSON | PulsHealth",
  description: "Export Apple Health data from your iPhone as CSV or JSON, or keep it synced to your own database. Free to start, open source.",
  heading: "Your Apple Health data, in files or in your own database.",
  intro: "PulsHealth is an iPhone app. It exports your Apple Health data as CSV or JSON, or keeps a database that you control up to date.",
  free: "Free to start",
  openSource: "Open source",
  noAccount: "No account needed to export",
  getApp: "Get PulsHealth on the App Store",
  tryDemo: "Try the web dashboard with sample data",
  /** Shown while APP_IS_TRANSLATED is false. */
  appInEnglish: "The app, the web dashboard and the guides are in English for now.",
  /** Shown once APP_IS_TRANSLATED is true. */
  webInEnglish: "The web dashboard and the guides are in English.",
  screenshotAlt: "PulsHealth on an iPhone, with charts for activity, heart rate, sleep and workouts",

  exportHeading: "Open your health data on a Mac or PC",
  exportStep1: "Install PulsHealth and allow it to read the data you choose.",
  exportStep2: "In the export tab, choose the data, the period and the file format.",
  exportStep3: "Save or share the file. CSV files open in Excel, Numbers and other spreadsheet apps.",

  syncHeading: "Or sync it to your own database",
  syncText: "The app can send new data to your own server in the background. There you can use it in the web dashboard, through an API, or with AI assistants such as Claude and ChatGPT. iOS decides when an app may work in the background, so new data can arrive with a delay.",
  syncLink: "Set up your own server",

  priceHeading: "Free and Pro",
  priceFree: "Free: export every supported data type from the last 30 days, and sync up to 5 data types from the same period.",
  pricePro: "Pro: the full history available in Apple Health, and sync for every supported data type. The App Store shows the price in your currency before you buy.",

  faqHeading: "Common questions",
  whereQuestion: "Where does my data go?",
  whereAnswer: "Exported files stay on your iPhone until you share them. Sync sends data to the database that you set up in the app. If it is your own, the developer receives nothing. If you use the PulsHealth server instead, your data is stored there under your account.",
  writeQuestion: "Does PulsHealth change anything in Apple Health?",
  writeAnswer: "No. The app only asks for permission to read.",
  accountQuestion: "Do I need an account?",
  accountAnswer: "Not for looking at your data in the app or exporting it. To sync, you need your own server or an account on the PulsHealth server, which has to be approved first.",

  /** After the name of a linked page that exists in English only. */
  inEnglish: "in English",
  linkFeatures: "App features",
  linkPricing: "Prices",
  linkPrivacy: "Privacy policy",
  linkSupport: "Help and contact",
  languages: "Languages",
};

export type LocaleText = typeof en;
