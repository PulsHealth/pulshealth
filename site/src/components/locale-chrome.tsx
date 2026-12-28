"use client";

import { useEffect, type ReactNode } from "react";
import { usePathname } from "next/navigation";
import { LOCALES, localeOf } from "@/lib/locales/list";

/** The layout's header and footer are English. A translated page brings its own. */
export function EnglishOnly({ children }: { children: ReactNode }) {
  return localeOf(usePathname()) ? null : children;
}

/** Keeps <html lang> right when a link changes the language without a page load. */
export function PageLanguage() {
  const tag = localeOf(usePathname())?.tag ?? "en";
  useEffect(() => { document.documentElement.lang = tag; }, [tag]);
  return null;
}

/** Plain links, so that a change of language is a full page load. */
export function LanguageLinks({ label, className }: { label: string; className?: string }) {
  const current = localeOf(usePathname());
  // eslint-disable-next-line @next/next/no-html-link-for-pages
  const home = <a href="/" lang="en" hrefLang="en">English</a>;
  return (
    <nav aria-label={label} className={className}>
      {current ? home : <span lang="en">English</span>}
      {LOCALES.map(({ path, tag, name }) => current?.path === path
        ? <span key={path} lang={tag} aria-current="page">{name}</span>
        : <a key={path} href={`/${path}/`} lang={tag} hrefLang={tag}>{name}</a>)}
    </nav>
  );
}
