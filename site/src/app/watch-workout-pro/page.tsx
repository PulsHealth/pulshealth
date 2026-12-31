import Image from "next/image";
import Link from "next/link";
import { CalendarDays, Share2, Sparkles, Activity, Bike, Dumbbell, Footprints } from "lucide-react";
import { AppStoreBadge } from "@/components/app-store-badge";
import { Button } from "@/components/ui/button";
import { FaqList } from "@/components/faq-list";
import { serializeJsonLd } from "@/lib/json-ld";
import { WATCH_APP_STORE_ID, WATCH_APP_STORE_URL as appStoreURL, WATCH_FAQ, WATCH_GUIDES, WATCH_PRICES, watchAppJsonLd, watchGuideHref } from "@/lib/watch-workout-pro";
import styles from "./workouts.module.css";

const title = "Custom Workouts for Apple Watch | My Watch Workouts";
const description = "Create custom interval, running, cycling, strength and swim workouts on iPhone and follow them in Apple’s Workout app on Apple Watch. Free to download.";
const socialImage = { url: "/watch-workout-pro/social-card.png", width: 1200, height: 630, alt: "My Watch Workouts: custom workouts for Apple Watch" };
export const metadata = {
  title, description,
  itunes: { appId: WATCH_APP_STORE_ID },
  alternates: { canonical: "/watch-workout-pro/" },
  openGraph: { title, description, url: "/watch-workout-pro/", images: [socialImage] },
  twitter: { card: "summary_large_image", title, description, images: [socialImage.url] },
};

function Phone({ name, alt, priority = false }: { name: string; alt: string; priority?: boolean }) {
  return <div className={styles.phone}><Image src={`/watch-workout-pro/${name}.jpg`} alt={alt} width={396} height={860} priority={priority} sizes="(max-width: 640px) 65vw, 300px" /></div>;
}

const features = [
  { icon: Activity, title: "Build intervals your way.", text: "Run repeats. Ride intervals. A strength circuit or a pool session. Choose your activity, add warmup and cooldown, and build work and recovery steps with time, distance, or open goals where supported. Set a pace, heart rate, power, or cadence alert on a step for supported activities.", name: "builder", alt: "Example workout structures for running, cycling, and strength", color: "blue" },
  { icon: Sparkles, title: "Turn a photo, PDF, or idea into a workout.", text: "Describe the session you have in mind, photograph a workout, or import a screenshot or PDF. Apple Intelligence turns it into editable steps for your Apple Watch. Review it, adjust it, and make it yours. Source processing stays on your iPhone.", name: "apple-intelligence", alt: "Apple Intelligence workout creation on iPhone", color: "lilac" },
  { icon: CalendarDays, title: "Schedule workouts on your watch.", text: "Use a workout today or choose a date. See upcoming sessions in your calendar, and add weekly repeats with Pro. Apple’s Workout app runs and records the workout on your paired Apple Watch.", name: "schedule-calendar", alt: "A calendar of scheduled workouts in My Watch Workouts", color: "mint" },
  { icon: Share2, title: "Share a workout with a link.", text: "Send a workout link with a readable browser preview. Friends can open it in the app and save their own copy. Keep sessions together in collections, with optional collaboration through iCloud.", name: "workout-sharing", alt: "A workout ready to share or add to a collection", color: "blue" },
];

export default function WatchWorkoutsPage() {
  return <main className={styles.product}>
    <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: serializeJsonLd(watchAppJsonLd) }} />
    <section className="border-b">
      <div className={`container mx-auto max-w-7xl px-5 ${styles.hero}`}>
        <div>
          <p className={styles.name}>My Watch Workouts <span className="block text-sm font-normal tracking-normal text-muted-foreground">Formerly Watch Workout Pro</span></p>
          <h1 className={styles.headline}>Custom workouts for your Apple Watch.</h1>
          <p className="mt-7 max-w-lg text-xl leading-relaxed text-muted-foreground">Build a workout on your iPhone. Save the ones you love. Have your next session ready in Apple’s Workout app on your watch.</p>
          <div className="mt-8 flex flex-wrap items-center gap-3">
            <AppStoreBadge href={appStoreURL} appName="My Watch Workouts" placement="hero" className="[&_img]:h-12" />
            <Button asChild size="lg" variant="outline"><Link href="/watch-workout-pro/support/">Get support</Link></Button>
          </div>
          <p className="mt-4 text-sm text-muted-foreground">Free to download. <a href="#pricing" className="underline underline-offset-4">See Pro pricing</a>.</p>
        </div>
        <div className={styles.heroVisual}>
          <Phone name="workout-library" alt="My Watch Workouts library with saved running, strength, and swimming workouts" priority />
          <div className={styles.workoutNote}><Activity aria-hidden /><p>Your next favorite session.</p><span>Your activity. Your intervals. Your kind of workout.</span><div className={styles.intervals} aria-hidden="true">{[24, 55, 32, 55, 32, 55, 32, 24].map((height, i) => <i key={i} style={{ height }} />)}</div></div>
        </div>
      </div>
      <nav aria-label="My Watch Workouts features" className="container mx-auto flex max-w-7xl flex-wrap justify-between gap-4 border-t px-5 py-6 text-sm font-medium md:text-base"><a href="#build">Build your session</a><a href="#apple-intelligence">Create with Apple Intelligence</a><a href="#schedule">Choose a date</a><a href="#sharing">Share a favorite</a></nav>
    </section>

    <div className="container mx-auto max-w-6xl space-y-24 px-5 py-20 md:space-y-32 md:py-28">
      <section id="workouts" className="scroll-mt-24">
        <h2 className={styles.sectionTitle}>36 ready-made workouts.<br />Or make your own.</h2>
        <p className="mt-6 max-w-2xl text-lg leading-relaxed text-muted-foreground">Start from scratch or explore ready-made workouts for running, cycling, strength, HIIT, core, rowing, and swimming. Add warmups, work and recovery intervals, repeats, and cooldowns. Edit and reuse your favorites whenever you need them.</p>
      </section>
      {features.map(({ icon: Icon, title, text, name, alt, color }, i) => <section key={name} id={["build", "apple-intelligence", "schedule", "sharing"][i]} className={styles.feature}>
        <div className={i % 2 === 0 ? styles.copyAfter : undefined}><Icon className="mb-5 h-8 w-8 text-brand" aria-hidden /><h2 className={styles.sectionTitle}>{title}</h2><p className="mt-6 max-w-lg text-lg leading-relaxed text-muted-foreground">{text}</p>{name === "apple-intelligence" && <p className="mt-4 max-w-lg text-sm leading-relaxed text-muted-foreground">Requires iOS 26 or later, a supported device, and available Apple Intelligence.</p>}{name === "workout-sharing" && <p className="mt-4 max-w-lg text-sm leading-relaxed text-muted-foreground">Public links include workout notes. Anyone with the link can view and download the session.</p>}</div>
        <div className={`${styles.featureVisual} ${styles[color]}`}>{name === "builder" ? <div className={styles.activityExamples} aria-label={alt}>
          <p className={styles.examplesTitle}>Make it your workout.</p>
          {[{ icon: Footprints, activity: "Run", title: "Find your pace", steps: "Warmup · Work and recovery · Cooldown" }, { icon: Bike, activity: "Ride", title: "Change up the effort", steps: "Easy start · Repeat intervals · Easy finish" }, { icon: Dumbbell, activity: "Strength", title: "Build your circuit", steps: "Named exercises · Rest · Repeat" }].map(({ icon: ExampleIcon, activity, title: exampleTitle, steps }) => <div key={activity} className={styles.activityExample}><ExampleIcon aria-hidden /><div><span>{activity}</span><h3>{exampleTitle}</h3><p>{steps}</p></div></div>)}
          <p className={styles.examplesCaption}>Plus swimming, HIIT, core, rowing, and more.</p>
        </div> : <Phone name={name} alt={alt} />}</div>
      </section>)}

      <section id="guides" className="scroll-mt-24">
        <h2 className={styles.sectionTitle}>Guides</h2>
        <ul className="mt-8 grid gap-x-12 md:grid-cols-2">
          {WATCH_GUIDES.map(guide => <li key={guide.slug} className="border-t py-6">
            <Link href={watchGuideHref(guide.slug)} className="text-lg font-medium text-brand underline-offset-4 hover:underline">{guide.title}</Link>
            <p className="mt-2 leading-relaxed text-muted-foreground">{guide.description}</p>
          </li>)}
        </ul>
      </section>

      <section id="pricing" className="scroll-mt-24">
        <h2 className={styles.sectionTitle}>Start free. Go Pro when you need more.</h2>
        <div className="mt-8 grid gap-5 md:grid-cols-2">
          <div className="rounded-xl border bg-card p-6">
            <h3 className="text-xl font-semibold">Free</h3>
            <p className="mt-2 text-2xl font-semibold">$0</p>
            <ul className="mt-5 list-disc space-y-2 pl-5 text-muted-foreground"><li>5 workouts in total, made by hand or with AI</li><li>2 scheduled sessions in total. Sending a workout to your watch uses one</li><li>Edit and share the workouts you saved</li></ul>
          </div>
          <div className="rounded-xl border bg-card p-6">
            <h3 className="text-xl font-semibold">Pro</h3>
            <p className="mt-2 text-2xl font-semibold">${WATCH_PRICES.monthly} a month, or ${WATCH_PRICES.lifetime} once</p>
            <ul className="mt-5 list-disc space-y-2 pl-5 text-muted-foreground"><li>No app limit on workouts, AI creation, or scheduling</li><li>Weekly repeats</li><li>Lifetime is a one-time purchase, not a subscription</li></ul>
          </div>
        </div>
        <p className="mt-4 text-sm text-muted-foreground">US prices. The app shows the price in your country before you buy.</p>
      </section>

      <section id="questions" className="scroll-mt-24">
        <h2 className={`${styles.sectionTitle} mb-8`}>Questions</h2>
        <FaqList items={WATCH_FAQ} />
      </section>

      <div>
        <h2 className={styles.sectionTitle}>Your next workout starts here.</h2>
        <p className="mt-6 max-w-2xl text-lg leading-relaxed text-muted-foreground">Create, save, and schedule workouts for your paired Apple Watch.</p>
        <AppStoreBadge href={appStoreURL} appName="My Watch Workouts" placement="closing_cta" className="mt-8 [&_img]:h-12" />
        <p className="mt-4 text-sm text-muted-foreground">Requires iOS 18 or later and a compatible paired Apple Watch for scheduling. <a className="underline" href="https://github.com/smwade/watch-workout-pro">View the source on GitHub</a>.</p>
      </div>

      <div className="flex flex-wrap gap-x-8 gap-y-4 font-medium text-brand">
        <Link href="/watch-workout-pro/privacy/" className="hover:underline">Read the privacy policy</Link>
        <a href="mailto:support@pulshealth.com?subject=My%20Watch%20Workouts%20support" className="hover:underline">support@pulshealth.com</a>
      </div>
    </div>
  </main>;
}
