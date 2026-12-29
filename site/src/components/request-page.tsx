import { FileRequestPanel } from "@/components/file-request-panel";
import { getTypeLooks } from "@/lib/type-looks";

/** What `/request/` and `/request/scan/` show. */
export async function RequestPage({ scanned }: { scanned?: boolean }) {
  return (
    <main className="container mx-auto flex-1 px-5 py-10 md:py-16">
      <FileRequestPanel looks={await getTypeLooks()} scanned={scanned} />
      <noscript>
        <p className="mx-auto max-w-xl text-muted-foreground">
          This page reads the link in your browser and never sends it anywhere, so it needs JavaScript. Turn it on and
          reload the page.
        </p>
      </noscript>
    </main>
  );
}
