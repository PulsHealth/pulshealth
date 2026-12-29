/**
 * Writes the file that lets iOS open a setup link, a one-time link or a request in PulsHealth
 * instead of the browser. NEXT_PUBLIC_IOS_APP_ID (TEAMID.bundle.id) stays out of
 * the repository: set it for the build, or in site/.env.local.
 */
import fs from "node:fs";
import path from "node:path";

export function appLinks(appID: string): string {
  if (!/^[A-Z0-9]{10}\.[A-Za-z0-9.-]{3,150}$/.test(appID)) throw new Error("NEXT_PUBLIC_IOS_APP_ID must be TEAMID.bundle.id");
  // Only a whole link: without anything after the "#" the page itself explains.
  const components = ["/setup/", "/setup", "/once/", "/once", "/request/", "/request"].map((page) => ({ "/": page, "#": "?*" }));
  return JSON.stringify({ applinks: { details: [{ appIDs: [appID], components }] } });
}

if (import.meta.main) {
  const appID = process.env.NEXT_PUBLIC_IOS_APP_ID;
  if (!appID) {
    console.log("app links: NEXT_PUBLIC_IOS_APP_ID is not set, so links open in the browser");
  } else {
    fs.mkdirSync("out/.well-known", { recursive: true });
    fs.writeFileSync(path.join("out/.well-known", "apple-app-site-association"), appLinks(appID));
    console.log("app links: written");
  }
}
