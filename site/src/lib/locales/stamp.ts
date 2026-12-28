import { createHash } from "node:crypto";
import { faq } from "../faq";
import { en, type LocaleText } from "./en";

/** Answers whose facts the translated pages repeat, such as the free limits. */
const WATCHED = [
  "Is the app really free?",
  "Where does my data go?",
  "Which AI can I connect?",
  "Does it write anything into Apple Health?",
];

const hash = (value: unknown) => createHash("sha256").update(JSON.stringify(value)).digest("hex").slice(0, 12);

/** Changes with the English source, the watched answers or the translation itself. */
export function stampFor(text: LocaleText) {
  const facts = WATCHED.map((question) => {
    const item = faq.find(({ q }) => q === question);
    if (!item) throw new Error(`The translated pages rely on a question that is gone from faq.ts: ${question}`);
    return item.a;
  });
  return { english: hash(en), facts: hash(facts), translation: hash(text) };
}
