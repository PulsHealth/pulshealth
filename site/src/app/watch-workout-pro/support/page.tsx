import Link from "next/link";
import { notFound } from "next/navigation";
import { WATCH_APP_STORE_ID } from "@/lib/watch-workout-pro";
import { RepoMarkdown, readRepoFile, stripLeadingH1 } from "@/lib/markdown";

const CONTENT_PATH = "site/content/watchworkoutpro/support.md";
const socialImage = { url: "/watch-workout-pro/workout-library.jpg", width: 396, height: 860, alt: "My Watch Workouts workout library on iPhone" };
const description = "Help with My Watch Workouts (formerly Watch Workout Pro), Apple Intelligence, Apple Watch scheduling, and sharing.";

export const metadata = {
  title: "My Watch Workouts Support",
  description,
  itunes: { appId: WATCH_APP_STORE_ID },
  alternates: { canonical: "/watch-workout-pro/support/" },
  openGraph: { title: "My Watch Workouts Support", description, url: "/watch-workout-pro/support/", images: [socialImage] },
  twitter: { card: "summary_large_image", images: [socialImage.url], title: "My Watch Workouts Support", description },
};

// Product-specific content; separate from the PulsHealth app policy.
export default function WatchWorkoutsPage() {
  const raw = readRepoFile(CONTENT_PATH);
  if (!raw) notFound();
  const { body } = stripLeadingH1(raw);

  return (
    <main className="min-h-screen bg-background pb-20">
      <div className="container mx-auto max-w-3xl px-4 py-12">
        <Link href="/watch-workout-pro/" className="mb-5 inline-block text-sm font-medium text-brand hover:underline">My Watch Workouts</Link>
        <h1 className="text-4xl font-bold tracking-tight mb-8">My Watch Workouts Support</h1>
        <div className="prose prose-zinc dark:prose-invert max-w-none prose-a:text-brand prose-a:no-underline hover:prose-a:underline">
          <RepoMarkdown source={body} docRepoPath={CONTENT_PATH} />
        </div>
      </div>
    </main>
  );
}
