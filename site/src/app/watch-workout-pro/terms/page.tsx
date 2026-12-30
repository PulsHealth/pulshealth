import Link from "next/link";
import { notFound } from "next/navigation";
import { RepoMarkdown, readRepoFile, stripLeadingH1 } from "@/lib/markdown";

const CONTENT_PATH = "site/content/watchworkoutpro/terms.md";
const title = "My Watch Workouts Terms";
const description = "Terms for the optional ChatGPT and Claude connector and public workout links in My Watch Workouts, also known as Watch Workout Pro.";
const socialImage = { url: "/watch-workout-pro/workout-library.jpg", width: 396, height: 860, alt: "Workout library on iPhone" };

export const metadata = {
  title,
  description,
  alternates: { canonical: "/watch-workout-pro/terms/" },
  openGraph: { title, description, url: "/watch-workout-pro/terms/", images: [socialImage] },
  twitter: { card: "summary_large_image", images: [socialImage.url], title, description },
};

// Product-specific content; separate from the PulsHealth app's documents.
export default function WatchTermsPage() {
  const raw = readRepoFile(CONTENT_PATH);
  if (!raw) notFound();
  const { body } = stripLeadingH1(raw);

  return (
    <main className="min-h-screen bg-background pb-20">
      <div className="container mx-auto max-w-3xl px-4 py-12">
        <Link href="/watch-workout-pro/" className="mb-5 inline-block text-sm font-medium text-brand hover:underline">My Watch Workouts</Link>
        <h1 className="text-4xl font-bold tracking-tight mb-8">{title}</h1>
        <div className="prose prose-zinc dark:prose-invert max-w-none prose-a:text-brand prose-a:no-underline hover:prose-a:underline">
          <RepoMarkdown source={body} docRepoPath={CONTENT_PATH} />
        </div>
      </div>
    </main>
  );
}
