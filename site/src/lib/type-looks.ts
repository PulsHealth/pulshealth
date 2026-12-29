import type { TypeLooks } from "@/components/file-request-panel";
import { getAllTypes } from "./api";
import { getCatalog } from "./catalog";

/** The viewer's group colors (`web/lib/colors.ts`), which are the app's. */
const GROUP_COLOR: Record<string, string> = {
  activity: "#ff453a", heart: "#ff2d55", body: "#bf5af2", respiratory: "#64d2ff", sleep: "#5e5ce6", nutrition: "#ff9f0a",
  vitals: "#ff6482", symptoms: "#0a84ff", cycle: "#cc5ca8", workouts: "#30d158",
};

/** Read at build time, so that the page can name every type without the whole catalog. */
export async function getTypeLooks(): Promise<TypeLooks> {
  const icons = new Map((await getAllTypes()).map((type) => [type.identifier, type.icon ?? null]));
  // Not in the knowledge base.
  icons.set("HKWorkoutTypeIdentifier", "figure.strengthtraining");
  return Object.fromEntries(getCatalog().types.map((type) => [type.identifier, {
    name: type.displayName, icon: icons.get(type.identifier) ?? null, color: GROUP_COLOR[type.group] ?? "#98989f",
  }]));
}
