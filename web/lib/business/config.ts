// Whether this viewer also serves PulsHealth for businesses (docs/business.md),
// and with what. Off by default, and only in accounts mode.
//
//   WEB_BUSINESS=true
//   WEB_BUSINESS_DATABASE_URL  the business_app role (103_business_roles.sh)
//   WEB_BUSINESS_SECRET        32+ characters; every link, person token and
//                              signing secret is derived from it (tokens.ts),
//                              so changing it cuts off everyone who joined
//   WEB_PUBLIC_URL             the address links are made on
//
// Once PulsHealth Share, the app for people a business invites, is on the App
// Store, invitations open it instead of PulsHealth:
//
//   WEB_SHARE_APP_URL          its App Store address
//   WEB_SHARE_APP_ID           TEAMID.bundle.id, so that iOS opens /join/ links in it
//
// WEB_APP_ID is the same for PulsHealth itself: data requests (/collect/) open in
// it, and so do invitations until PulsHealth Share is there.
//
// Anything missing leaves it off and says so at startup (instrumentation.ts).

import { APP_STORE_URL, publicBase } from "../accounts/mail";
import { type Env, isTrue, viewerMode } from "../mode";

export interface BusinessConfig {
  secret: string;
  databaseUrl: string;
  /** Origin of every link, no trailing slash. */
  base: string;
  /** Development only: servers and webhooks on private addresses and plain http. */
  allowPrivate: boolean;
}

export function businessProblem(env: Env = process.env): string | null {
  if (!isTrue(env.WEB_BUSINESS)) return null;
  if (viewerMode(env) !== "accounts") return "WEB_BUSINESS needs accounts mode (WEB_ACCOUNTS=true)";
  if (!env.WEB_BUSINESS_DATABASE_URL) return "WEB_BUSINESS_DATABASE_URL is not set";
  if ((env.WEB_BUSINESS_SECRET ?? "").length < 32) return "WEB_BUSINESS_SECRET must be at least 32 characters (openssl rand -hex 32)";
  if (!publicBase(env)) return "WEB_PUBLIC_URL is not set, so links would have no address";
  return null;
}

export function businessConfig(env: Env = process.env): BusinessConfig | null {
  if (!isTrue(env.WEB_BUSINESS) || businessProblem(env)) return null;
  return {
    secret: env.WEB_BUSINESS_SECRET!,
    databaseUrl: env.WEB_BUSINESS_DATABASE_URL!,
    base: publicBase(env),
    allowPrivate: env.NODE_ENV !== "production" && isTrue(env.WEB_BUSINESS_ALLOW_PRIVATE),
  };
}

/** The app an invitation opens. */
export function clientApp(env: Env = process.env): { name: string; scheme: string; store: string } {
  const store = env.WEB_SHARE_APP_URL ?? "";
  return store.startsWith("https://apps.apple.com/") ? { name: "PulsHealth Share", scheme: "pulsshare", store } : { name: "PulsHealth", scheme: "puls", store: APP_STORE_URL };
}
export const APP_LINKS_PATH = "/.well-known/apple-app-site-association";
const appId = (id = "") => (/^[A-Z0-9]{10}\.[A-Za-z0-9.-]{3,150}$/.test(id) ? id : null);
export function shareAppId(env: Env = process.env): string | null {
  return clientApp(env).scheme === "pulsshare" ? appId(env.WEB_SHARE_APP_ID) : null;
}
/** Which links iOS opens in which app instead of the browser. Requests need no business feature. */
export function appLinks(env: Env = process.env): { appIDs: string[]; components: { "/": string }[] }[] {
  if (viewerMode(env) !== "accounts") return [];
  const puls = appId(env.WEB_APP_ID), share = shareAppId(env), business = businessConfig(env) !== null;
  const links: { appIDs: string[]; components: { "/": string }[] }[] = [];
  if (puls) links.push({ appIDs: [puls], components: [{ "/": "/collect/*" }, ...(business && clientApp(env).scheme === "puls" ? [{ "/": "/join/*" }] : [])] });
  if (share && business) links.push({ appIDs: [share], components: [{ "/": "/join/*" }, { "/": "/fix/*" }] });
  return links;
}

/** The configuration, for code only reachable while the feature is on. */
export function requireBusiness(): BusinessConfig {
  const config = businessConfig();
  if (!config) throw new Error("PulsHealth for businesses is not configured");
  return config;
}

/** Pages reachable without signing in, beyond the machine API under /v1/. */
export function isPublicBusinessPath(pathname: string): boolean {
  return (
    ["/business", "/business/waitlist", "/business/terms", "/business/data-agreement", "/business/docs", "/business/link", "/business/contact", "/api/business/waitlist", "/api/business/contact"].includes(pathname) ||
    pathname === APP_LINKS_PATH ||
    /^\/(join|fix)\/[A-Za-z0-9-]{4,40}$/.test(pathname) ||
    /^\/business\/notice\/[0-9a-f-]{36}$/.test(pathname)
  );
}

/** Every path this feature owns: all of them are a 404 while it is off. */
export function isBusinessPath(pathname: string): boolean {
  return /^\/(business|api\/business|admin\/businesses|join|fix|v1)(\/|$)/.test(pathname);
}
