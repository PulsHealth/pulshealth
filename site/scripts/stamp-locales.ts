/** Records that every translation was compared with the current English. Run it only after doing so. */
import fs from "node:fs";
import { TEXTS } from "../src/lib/locales";
import { stampFor } from "../src/lib/locales/stamp";

const stamps = Object.fromEntries(Object.entries(TEXTS).map(([path, text]) => [path, stampFor(text)]));
fs.writeFileSync("src/lib/locales/stamps.json", `${JSON.stringify(stamps, null, 2)}\n`);
