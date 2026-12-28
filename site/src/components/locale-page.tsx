import type { Metadata } from "next";
import Image from "next/image";
import { ArrowRight, Check } from "lucide-react";
import { FaqList } from "@/components/faq-list";
import { externalRel } from "@/lib/external-link";
import { GITHUB_URL } from "@/lib/github";
import { APP_IS_TRANSLATED, TEXTS } from "@/lib/locales";
import { LANGUAGE_ALTERNATES, LOCALES, type LocalePath } from "@/lib/locales/list";
import home from "@/app/home.module.css";
import styles from "./locale-page.module.css";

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

// Plain <a> links on purpose: a full page load gives the next page its own <html lang>.
export function LocalePage({ locale }: { locale: LocalePath }) {
  const text = TEXTS[locale];
  const { tag } = LOCALES.find(({ path }) => path === locale)!;

  const appStore = (placement: string) => (
    <a href={APP_STORE_URL} data-analytics-placement={placement} target="_blank" rel={externalRel(APP_STORE_URL)} className={home.primaryButton}>
      {text.getApp}
    </a>
  );
  const english = (href: string, label: string) => (
    <a href={href} hrefLang="en">{label} ({text.inEnglish})</a>
  );

  return (
    <main lang={tag} className={`${home.home} ${styles.page}`}>
      <section className={home.hero}>
        <div className={home.heroCopy}>
          <h1 className={styles.heading}>{text.heading}</h1>
          <p className={home.subtitle}>{text.intro}</p>
          <div className={home.promises}>
            <span><Check aria-hidden />{text.free}</span>
            <a href={GITHUB_URL}><Check aria-hidden />{text.openSource}</a>
            <span><Check aria-hidden />{text.noAccount}</span>
          </div>
          <div className={home.heroActions}>
            {appStore("hero")}
            <a href="https://app.pulshealth.com/demo" className={home.secondaryButton}>{text.tryDemo} <ArrowRight size={16} aria-hidden /></a>
          </div>
          <p className={styles.note}>{APP_IS_TRANSLATED ? text.webInEnglish : text.appInEnglish}</p>
        </div>
      </section>

      <section id="export" className={`${home.section} ${styles.export}`}>
        <div>
          <h2>{text.exportHeading}</h2>
          <ol className={styles.steps}>
            {[text.exportStep1, text.exportStep2, text.exportStep3].map((step) => <li key={step}>{step}</li>)}
          </ol>
        </div>
        <Image src="/screenshots/app-explore.webp" alt={text.screenshotAlt} width={600} height={1304} sizes="260px" className={styles.phone} />
      </section>

      <section id="sync" className={home.ownershipSection}>
        <div className={`${home.section} ${styles.block}`}>
          <h2>{text.syncHeading}</h2>
          <p>{text.syncText}</p>
          <p className={home.inlineLinks}>{english("/server/", text.syncLink)}</p>
        </div>
      </section>

      <section id="pro" className={`${home.section} ${styles.block}`}>
        <h2>{text.priceHeading}</h2>
        <p>{text.priceFree}</p>
        <p>{text.pricePro}</p>
      </section>

      <section className={`${home.section} ${home.faq} ${styles.faq}`}>
        <h2>{text.faqHeading}</h2>
        <FaqList items={[
          { q: text.whereQuestion, a: text.whereAnswer },
          { q: text.writeQuestion, a: text.writeAnswer },
          { q: text.accountQuestion, a: text.accountAnswer },
        ]} />
      </section>

      <footer className={`${home.section} ${styles.footer}`}>
        {appStore("closing_cta")}
        <nav aria-label="PulsHealth" className={home.inlineLinks}>
          {english("/features/", text.linkFeatures)}
          {english("/pricing/", text.linkPricing)}
          {english("/privacy/", text.linkPrivacy)}
          {english("/support/", text.linkSupport)}
        </nav>
      </footer>
    </main>
  );
}
