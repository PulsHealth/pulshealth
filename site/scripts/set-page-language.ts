/**
 * The root layout is shared, so Next writes <html lang="en"> on every page. The
 * translated pages get their own language here, after the export.
 */
import fs from "node:fs";
import { LOCALES } from "../src/lib/locales/list";

for (const { path, tag } of LOCALES) {
  const file = `out/${path}/index.html`;
  const html = fs.readFileSync(file, "utf8");
  const changed = html.replace(/<html\b[^>]*>/, (element) => element.replace(/\blang="[^"]*"/, `lang="${tag}"`));
  if (!changed.includes(`lang="${tag}"`)) throw new Error(`${file}: no language attribute to set`);
  fs.writeFileSync(file, changed);
}
