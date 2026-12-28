"use client";

import { Search } from "lucide-react";
import { useSearch } from "@/components/search-context";
import type { LocaleText } from "@/lib/locales/en";

export function SearchTrigger({ text }: { text: LocaleText["header"] }) {
  const { setOpen } = useSearch();
  return <button type="button" className="site-action site-outline site-search" onClick={() => setOpen(true)} aria-label={text.searchLabel}>
    <Search aria-hidden /><span>{text.search}</span><kbd><span>⌘</span>K</kbd>
  </button>;
}
