import type { Metadata } from "next";
import { HomePage } from "@/components/home-page";
import { SiteFooter } from "@/components/site-footer";
import { SiteHeader } from "@/components/site-header";
import { externalRel } from "@/lib/external-link";
import { TEXTS } from "@/lib/locales";
import { LANGUAGE_ALTERNATES, LOCALES, type LocalePath } from "@/lib/locales/list";
import styles from "@/app/home.module.css";

export function localeMetadata(locale: LocalePath): Metadata {
  const text = TEXTS[locale];
  const url = `https://pulshealth.com/${locale}/`;
  const image = { url: "/og-pulshealth-navy.png", width: 1200, height: 630, alt: "PulsHealth" };
  return {
    title: text.title,
    description: text.description,
    alternates: { canonical: url, languages: LANGUAGE_ALTERNATES },
    openGraph: { siteName: "PulsHealth", url, title: text.title, description: text.description, images: [image] },
    twitter: { card: "summary_large_image", title: text.title, description: text.description, images: [image.url] },
  };
}

/** Without a country in the address, the App Store opens the visitor's own store. */
const APP_STORE_URL = "https://apps.apple.com/app/pulshealth/id6757657354";

/** The main page in another language, with its own header and footer: the layout's are English. */
export function LocalePage({ locale }: { locale: LocalePath }) {
  const text = TEXTS[locale];
  const { tag } = LOCALES.find(({ path }) => path === locale)!;
  const home = `/${locale}/`;
  // Apple's badge has English words, so this is a button in the page's language.
  const appStore = (placement: string) => (
    <a href={APP_STORE_URL} data-analytics-placement={placement} target="_blank" rel={externalRel(APP_STORE_URL)} className={styles.primaryButton}>
      {text.hero.getApp}
    </a>
  );
  return (
    <>
      <SiteHeader text={text.header} home={home} />
      <HomePage text={text} language={tag} appStore={appStore} />
      <SiteFooter text={text.footer} home={home} appStoreUrl={APP_STORE_URL} />
    </>
  );
}
