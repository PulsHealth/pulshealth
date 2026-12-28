import { notFound } from "next/navigation";
import { RepoMarkdown, readRepoFile, stripLeadingH1 } from "@/lib/markdown";

const TERMS_PATH = "docs/terms.md";

export const metadata = {
  title: "Terms of Service - PulsHealth",
  description: "What you agree to when you use the PulsHealth server, your account, and the connection to AI assistants.",
  alternates: {
    canonical: "/terms/",
  },
};

/** Renders `docs/terms.md` from the repository. Edit the Markdown, not this file. */
export default function TermsPage() {
  const raw = readRepoFile(TERMS_PATH);
  if (!raw) notFound();

  const { body } = stripLeadingH1(raw);
  const updated = body.match(/\*\*Last updated: ([^*]+)\*\*/)?.[1];
  const content = body.replace(/^\s*\*\*Last updated: [^*]+\*\*\s*\n/, "");

  return (
    <main className="min-h-screen bg-background pb-20">
      <div className="container mx-auto max-w-3xl px-4 py-12">
        <h1 className="text-4xl font-bold tracking-tight mb-4">Terms of Service</h1>
        {updated && <p className="text-muted-foreground mb-8">Last updated: {updated}</p>}
        <div className="prose prose-zinc dark:prose-invert max-w-none prose-a:text-brand prose-a:no-underline hover:prose-a:underline">
          <RepoMarkdown source={content} docRepoPath={TERMS_PATH} />
        </div>
      </div>
    </main>
  );
}
