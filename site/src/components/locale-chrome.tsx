"use client";

import type { ReactNode } from "react";
import { usePathname } from "next/navigation";
import { LOCALES, localeOf } from "@/lib/locales/list";

/** The shared header and footer are English, so a translated page shows a short one of its own instead. */
export function EnglishOnly({ children, fallback }: { children: ReactNode; fallback?: ReactNode }) {
  return localeOf(usePathname()) ? fallback : children;
}

/** Plain links: a full page load gives the next page its own <html lang>. */
export function LanguageLinks({ className }: { className?: string }) {
  const current = localeOf(usePathname());
  // eslint-disable-next-line @next/next/no-html-link-for-pages
  const home = <a href="/" lang="en" hrefLang="en">English</a>;
  return (
    <nav aria-label="Languages" className={className}>
      {current ? home : <span lang="en">English</span>}
      {LOCALES.map(({ path, tag, name }) => current?.path === path
        ? <span key={path} lang={tag} aria-current="page">{name}</span>
        : <a key={path} href={`/${path}/`} lang={tag} hrefLang={tag}>{name}</a>)}
    </nav>
  );
}

export function LocaleHeader() {
  return (
    <header className="flex flex-wrap items-center justify-between gap-x-8 gap-y-3 px-5 py-5 md:px-8">
      {/* eslint-disable-next-line @next/next/no-html-link-for-pages */}
      <a href="/" className="flex items-center gap-1.5 font-semibold">
        {/* eslint-disable-next-line @next/next/no-img-element */}
        <img src="/logo.svg" alt="" width={28} height={28} />PulsHealth
      </a>
      <LanguageLinks className="flex flex-wrap gap-x-5 gap-y-2 text-sm text-muted-foreground [&_a:hover]:underline [&_[aria-current]]:text-foreground" />
    </header>
  );
}
