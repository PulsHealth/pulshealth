/** The languages that have the main page. Everything else on the site is English only. */
export const LOCALES = [
  { path: "de", tag: "de", name: "Deutsch" },
  { path: "es", tag: "es", name: "Español" },
  { path: "fr", tag: "fr", name: "Français" },
  { path: "zh", tag: "zh-Hans", name: "简体中文" },
] as const;

export type LocalePath = (typeof LOCALES)[number]["path"];

export function localeOf(pathname: string) {
  const path = pathname.replace(/^\/|\/$/g, "");
  return LOCALES.find((locale) => locale.path === path);
}

/** The app's Explore screen in the page's language, for the picture at the top. */
export function screenshotOf(language: string) {
  const locale = LOCALES.find(({ tag }) => tag === language);
  return `/screenshots/app-explore${locale ? `-${locale.path}` : ""}.webp`;
}

/** hreflang entries: the same set on the English home page and on every translated page. */
export const LANGUAGE_ALTERNATES: Record<string, string> = {
  "x-default": "https://pulshealth.com/",
  en: "https://pulshealth.com/",
  ...Object.fromEntries(LOCALES.map(({ path, tag }) => [tag, `https://pulshealth.com/${path}/`])),
};
