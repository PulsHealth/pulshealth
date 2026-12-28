import type { LocalePath } from "./list";
import type { LocaleText } from "./en";
import { de } from "./de";
import { es } from "./es";
import { fr } from "./fr";
import { zh } from "./zh";

export const TEXTS: Record<LocalePath, LocaleText> = { de, es, fr, zh };
