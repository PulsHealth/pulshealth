import type { ReactNode } from "react";
import Link from "next/link";
import { ArrowRight, Check, Code2, Database, GitBranch, LockKeyhole, Smartphone, Users } from "lucide-react";
import { AiSetupPrompt } from "@/components/ai-setup-prompt";
import { AnimatedWord } from "@/components/animated-word";
import { FaqList } from "@/components/faq-list";
import { HealthDataFlow } from "@/components/health-data-flow";
import { Lines, WithLink } from "@/components/marked-text";
import { WebAppPreview } from "@/components/web-app-preview";
import { GITHUB_URL } from "@/lib/github";
import type { LocaleText } from "@/lib/locales/en";
import { screenshotOf } from "@/lib/locales/list";
import styles from "@/app/home.module.css";

const DEMO_URL = "https://app.pulshealth.com/demo";

/** The main page in every language: the same sections, with the words of `text`. */
export function HomePage({ text, language, appStore }: {
  text: LocaleText;
  language: string;
  appStore: (placement: "hero" | "closing_cta") => ReactNode;
}) {
  return (
    <main lang={language} className={styles.home}>
      <section className={styles.hero}>
        <div className={styles.heroCopy}>
          <h1><AnimatedWord words={text.hero.words} />{text.hero.headline}</h1>
          <p className={styles.subtitle}>{text.hero.subtitle}</p>
          <div className={styles.promises}>
            <span><Check aria-hidden />{text.hero.free}</span>
            <a href={GITHUB_URL}><Check aria-hidden />{text.hero.openSource}</a>
            <span><Check aria-hidden />{text.hero.noAccount}</span>
          </div>
          <div className={styles.heroActions}>
            {appStore("hero")}
            <a href={DEMO_URL} className={styles.secondaryButton}>{text.hero.tryDashboard} <ArrowRight size={16} aria-hidden /></a>
          </div>
        </div>
        <HealthDataFlow text={text.flow} screenshot={screenshotOf(language)} />
      </section>

      <section id="web-app" className={`${styles.section} ${styles.webSection}`}>
        <div id="how-it-works" className={styles.sectionHeading}>
          <div>
            <h2><Lines text={text.web.heading} /></h2>
            <p>{text.web.text}</p>
          </div>
          <a href={DEMO_URL} className={styles.primaryButton}>{text.hero.tryDashboard} <ArrowRight size={17} aria-hidden /></a>
        </div>
        <WebAppPreview text={text.preview} language={language} />
        <div className={styles.webDetails}>
          <p><WithLink text={text.web.server} link={(words) => <a href="https://app.pulshealth.com/signup">{words}</a>} /></p>
          <Link href="/docs/api-reference/"><Code2 size={17} aria-hidden />{text.web.api}</Link>
        </div>
      </section>

      <section id="sync" className={styles.ownershipSection}>
        <div className={`${styles.section} ${styles.ownershipGrid}`}>
          <div>
            <h2><Lines text={text.own.heading} /></h2>
            <p className={styles.sectionIntro}>{text.own.intro}</p>
            <p className={styles.bodyCopy}>{text.own.text1}</p>
            <p className={styles.bodyCopy}>{text.own.text2}</p>
            <div className={styles.inlineLinks}>
              <Link href="/blog/set-up-pulshealth-with-ai/">{text.own.aiLink} <ArrowRight size={16} aria-hidden /></Link>
              <Link href="/server/">{text.own.guideLink}</Link>
            </div>
            <div className={styles.ownershipFacts}>
              <span><Database size={17} aria-hidden />{text.own.fact1}</span>
              <span><LockKeyhole size={17} aria-hidden />{text.own.fact2}</span>
              <span><GitBranch size={17} aria-hidden />{text.own.fact3}</span>
            </div>
          </div>
          <div className={styles.setupVisual}>
            <div className={styles.setupHeader}><span className={styles.assistantIcon}><Code2 size={22} aria-hidden /></span><div><strong>{text.own.assistantHeading}</strong><p>{text.own.assistantText}</p></div></div>
            <AiSetupPrompt text={text.prompt} />
            <div className={styles.setupSteps} aria-label={text.own.stepsLabel}><span>{text.own.step1}</span><ArrowRight size={14} aria-hidden /><span>{text.own.step2}</span><ArrowRight size={14} aria-hidden /><span>{text.own.step3}</span></div>
          </div>
        </div>
      </section>

      <section className={`${styles.section} ${styles.examplesSection}`}>
        <div className={styles.sectionHeading}>
          <div><h2><Lines text={text.examples.heading} /></h2><p>{text.examples.text}</p></div>
          <Link href="/examples/" className={styles.secondaryButton}>{text.examples.link} <ArrowRight size={17} aria-hidden /></Link>
        </div>
      </section>

      <section id="iphone" className={`${styles.section} ${styles.appDetails}`}>
        <div className={styles.appDetailsIcon}><Smartphone size={32} strokeWidth={1.5} aria-hidden /></div>
        <div><h2>{text.app.heading}</h2><p>{text.app.text}</p></div>
        <Link href="/features/" className={styles.secondaryButton}>{text.app.link} <ArrowRight size={16} aria-hidden /></Link>
      </section>

      <section id="business" className={`${styles.section} ${styles.appDetails}`}>
        <div className={styles.appDetailsIcon}><Users size={32} strokeWidth={1.5} aria-hidden /></div>
        <div><h2>{text.business.heading}</h2><p>{text.business.text}</p></div>
        <Link href="/business/" className={styles.secondaryButton}>{text.business.link} <ArrowRight size={16} aria-hidden /></Link>
      </section>

      <section className={`${styles.section} ${styles.faq}`}>
        <h2>{text.faqHeading}</h2>
        <FaqList items={text.faq} />
      </section>
      <section className={`${styles.section} ${styles.finalCta}`}>
        <h2>{text.closing.heading}</h2>
        <p>{text.closing.text}</p>
        {appStore("closing_cta")}
      </section>
    </main>
  );
}
