"use client";

import { useState } from "react";
import Link from "next/link";
import { Check, Copy } from "lucide-react";
import { Button } from "@/components/ui/button";
import { WithLink } from "@/components/marked-text";
import type { LocaleText } from "@/lib/locales/en";

export function AiSetupPrompt({ text }: { text: LocaleText["prompt"] }) {
  const [status, setStatus] = useState<"idle" | "copied" | "failed">("idle");

  async function copyPrompt() {
    try {
      await navigator.clipboard.writeText(text.prompt);
      setStatus("copied");
    } catch {
      setStatus("failed");
    }
  }

  return (
    <div className="overflow-hidden rounded-2xl border bg-card">
      <p className="border-b px-5 py-4 text-sm font-medium text-muted-foreground">{text.heading}</p>
      <p className="select-text px-5 py-6 text-lg leading-relaxed">{text.prompt}</p>
      <p className="px-5 pb-5 text-sm text-muted-foreground">
        <WithLink text={text.guide} link={(words) => <Link href="/docs/setup/" className="text-brand underline underline-offset-4">{words}</Link>} />
      </p>
      <div className="flex flex-wrap items-center gap-4 px-5 pb-5">
        <Button onClick={copyPrompt}>
          {status === "copied" ? <Check aria-hidden /> : <Copy aria-hidden />}
          {status === "copied" ? text.copied : text.copy}
        </Button>
        <p role="status" className="text-sm text-muted-foreground">
          {status === "failed" ? text.failedNote : status === "copied" ? text.copiedNote : text.idleNote}
        </p>
      </div>
    </div>
  );
}
