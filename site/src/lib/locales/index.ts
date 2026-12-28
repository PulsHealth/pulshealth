import type { LocalePath } from "./list";
import type { LocaleText } from "./en";
import { de } from "./de";
import { es } from "./es";
import { fr } from "./fr";
import { zh } from "./zh";

/**
 * Turn on when an app version in these languages is on the App Store. Until then
 * every translated page says that the app is in English.
 */
export const APP_IS_TRANSLATED = false;

export const TEXTS: Record<LocalePath, LocaleText> = { de, es, fr, zh };
