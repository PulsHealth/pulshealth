import { test } from "node:test";
import assert from "node:assert/strict";
import { TEXTS } from "../src/lib/locales";
import { en, type LocaleText } from "../src/lib/locales/en";
import { stampFor } from "../src/lib/locales/stamp";
import stamps from "../src/lib/locales/stamps.json";

test("every translation was compared with the current English", () => {
  for (const [path, text] of Object.entries(TEXTS)) {
    assert.deepEqual(stamps[path as keyof typeof stamps], stampFor(text),
      `${path}: the English text, a fact in faq.ts or this translation changed. Bring them in step, then run: bun scripts/stamp-locales.ts`);
  }
});

test("translations keep numbers and product names", () => {
  const kept = (value: string) => (value.match(/\d+|PulsHealth|CSV|JSON|Excel|Numbers|Claude|ChatGPT|iOS|iPhone|App Store|Pro\b/g) ?? []).sort();
  for (const [path, text] of Object.entries(TEXTS)) {
    for (const key of Object.keys(en) as Array<keyof LocaleText>) {
      assert.ok(text[key].trim(), `${path}.${key} is empty`);
      for (const word of kept(en[key])) assert.ok(text[key].includes(word), `${path}.${key} lost "${word}"`);
    }
  }
});
