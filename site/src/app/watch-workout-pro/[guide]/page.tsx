import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { AppStoreBadge } from "@/components/app-store-badge";
import { Breadcrumbs } from "@/components/breadcrumbs";
import { RepoMarkdown, readRepoFile } from "@/lib/markdown";
import { WATCH_APP_STORE_ID, WATCH_APP_STORE_URL, WATCH_GUIDES, watchGuideHref, watchGuideSource } from "@/lib/watch-workout-pro";

type Props = { params: Promise<{ guide: string }> };

export const dynamicParams = false;
export const generateStaticParams = () => WATCH_GUIDES.map(({ slug }) => ({ guide: slug }));

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { guide: slug } = await params;
  const guide = WATCH_GUIDES.find(item => item.slug === slug);
  if (!guide) return {};
  const { metaTitle: title, description } = guide;
  const image = { url: "/watch-workout-pro/social-card.png", width: 1200, height: 630, alt: "My Watch Workouts: custom workouts for Apple Watch" };
  return {
    title, description,
    itunes: { appId: WATCH_APP_STORE_ID },
    alternates: { canonical: watchGuideHref(slug) },
    openGraph: { type: "article", title, description, url: watchGuideHref(slug), images: [image] },
    twitter: { card: "summary_large_image", title, description, images: [image.url] },
  };
}

export default async function WatchGuidePage({ params }: Props) {
  const { guide: slug } = await params;
  const guide = WATCH_GUIDES.find(item => item.slug === slug);
  const source = watchGuideSource(slug);
  const body = guide && readRepoFile(source);
  if (!guide || !body) notFound();

  return (
    <main className="flex-1 bg-background pb-20">
      <article className="container mx-auto max-w-3xl px-5 py-12">
        <Breadcrumbs items={[{ name: "My Watch Workouts", href: "/watch-workout-pro/" }, { name: guide.title, href: watchGuideHref(slug) }]} />
        <h1 className="mb-8 text-4xl font-bold tracking-tight text-balance">{guide.title}</h1>
        <div className="prose prose-zinc max-w-none dark:prose-invert prose-a:text-brand prose-a:underline-offset-4">
          <RepoMarkdown source={body} docRepoPath={source} />
        </div>
      </article>
      <div className="container mx-auto max-w-3xl space-y-12 px-5">
        <section className="rounded-xl border bg-card p-6" aria-labelledby="get-app">
          <h2 id="get-app" className="text-xl font-semibold tracking-tight">Try it with My Watch Workouts</h2>
          <p className="mt-2 text-muted-foreground">Free to download, with 5 workouts and 2 scheduled sessions included. Requires iOS 18 or later and a paired Apple Watch.</p>
          <AppStoreBadge href={WATCH_APP_STORE_URL} appName="My Watch Workouts" placement="closing_cta" className="mt-5 [&_img]:h-12" />
        </section>
        <nav aria-labelledby="more-guides">
          <h2 id="more-guides" className="text-xl font-semibold tracking-tight">More guides</h2>
          <ul className="mt-4 space-y-3">
            {WATCH_GUIDES.filter(item => item.slug !== slug).map(item => <li key={item.slug}><Link className="text-brand underline-offset-4 hover:underline" href={watchGuideHref(item.slug)}>{item.title}</Link></li>)}
          </ul>
        </nav>
      </div>
    </main>
  );
}
