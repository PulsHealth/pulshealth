import { existsSync } from "node:fs";
import { test } from "node:test";
import assert from "node:assert/strict";
import { TEXTS } from "../src/lib/locales";
import { en } from "../src/lib/locales/en";
import { flatten, stampFor } from "../src/lib/locales/stamp";
import { LOCALES, screenshotOf } from "../src/lib/locales/list";
import stamps from "../src/lib/locales/stamps.json";

test("every translation was compared with the current English", () => {
  for (const [path, text] of Object.entries(TEXTS)) {
    assert.deepEqual(stamps[path as keyof typeof stamps], stampFor(text),
      `${path}: the English main page, a home question in faq.ts or this translation changed. Bring them in step, then run: bun scripts/stamp-locales.ts`);
  }
});

test("translations have every text and keep numbers, links and product names", () => {
  const kept = (value: string) => value.match(/\d+|https:[^\s]+\/[\w.]*|[[\]]|PulsHealth|CSV|JSON|Claude|ChatGPT|Gemini|Cursor|Qwen|MCP|PostgreSQL|API|SDK|iPhone|App Store|Lifetime|Pro\b/g) ?? [];
  const english = flatten(en);
  for (const [path, text] of Object.entries(TEXTS)) {
    const translated = flatten(text);
    assert.deepEqual(Object.keys(translated).sort(), Object.keys(english).sort(), `${path}: not the same set of texts`);
    for (const [place, value] of Object.entries(english)) {
      assert.ok(translated[place].trim(), `${path}.${place} is empty`);
      for (const word of kept(value)) assert.ok(translated[place].includes(word), `${path}.${place} lost "${word}"`);
    }
  }
});

test("every language has its own picture of the app", () => {
  const pictures = ["en", ...LOCALES.map(({ tag }) => tag)].map(screenshotOf);
  assert.equal(new Set(pictures).size, pictures.length);
  for (const picture of pictures) assert.ok(existsSync(new URL(`../public${picture}`, import.meta.url)), `${picture} is missing`);
});
