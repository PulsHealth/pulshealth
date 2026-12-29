import { createHash } from "node:crypto";
import { en, type LocaleText } from "./en";

const hash = (value: unknown) => createHash("sha256").update(JSON.stringify(value)).digest("hex").slice(0, 12);

/** Changes with the English page (its questions from faq.ts included) or with the translation itself. */
export const stampFor = (text: LocaleText) => ({ english: hash(en), translation: hash(text) });

/** Every text by its place, such as "hero.words.0". */
export function flatten(value: unknown, place = ""): Record<string, string> {
  if (typeof value === "string") return { [place]: value };
  return Object.assign({}, ...Object.entries(value as object).map(([key, item]) => flatten(item, place ? `${place}.${key}` : key)));
}
