/**
 * Writes the files that let iOS and Android open a setup or one-time link in
 * PulsHealth instead of the browser. NEXT_PUBLIC_IOS_APP_ID (TEAMID.bundle.id)
 * and ANDROID_CERT_SHA256 (Google Play Console > App integrity > App signing
 * key certificate; several with commas) stay out of the repository: set them
 * for the build, or in site/.env.local.
 */
import fs from "node:fs";
import path from "node:path";

export function appLinks(appID: string): string {
  if (!/^[A-Z0-9]{10}\.[A-Za-z0-9.-]{3,150}$/.test(appID)) throw new Error("NEXT_PUBLIC_IOS_APP_ID must be TEAMID.bundle.id");
  // Only a whole link: without anything after the "#" the page itself explains.
  const components = ["/setup/", "/setup", "/once/", "/once"].map((page) => ({ "/": page, "#": "?*" }));
  return JSON.stringify({ applinks: { details: [{ appIDs: [appID], components }] } });
}

export function assetLinks(certificates: string): string {
  const prints = certificates.split(",").map((print) => print.trim().toUpperCase());
  if (!prints.every((print) => /^[0-9A-F]{2}(:[0-9A-F]{2}){31}$/.test(print))) {
    throw new Error("ANDROID_CERT_SHA256 must be SHA-256 fingerprints, AB:CD:…");
  }
  return JSON.stringify([{
    relation: ["delegate_permission/common.handle_all_urls"],
    target: { namespace: "android_app", package_name: "com.pulshealth.app", sha256_cert_fingerprints: prints },
  }]);
}

function write(name: string, content: string) {
  fs.mkdirSync("out/.well-known", { recursive: true });
  fs.writeFileSync(path.join("out/.well-known", name), content);
  console.log(`app links: ${name} written`);
}

if (import.meta.main) {
  const appID = process.env.NEXT_PUBLIC_IOS_APP_ID;
  if (!appID) {
    console.log("app links: NEXT_PUBLIC_IOS_APP_ID is not set, so links open in the browser on an iPhone");
  } else {
    write("apple-app-site-association", appLinks(appID));
  }
  const certificates = process.env.ANDROID_CERT_SHA256;
  if (!certificates) {
    console.log("app links: ANDROID_CERT_SHA256 is not set, so links open in the browser on Android");
  } else {
    write("assetlinks.json", assetLinks(certificates));
  }
}
