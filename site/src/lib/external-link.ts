/**
 * `rel` for a link that opens another site. App Store links leave out
 * `noreferrer`, so Apple can count a download as coming from pulshealth.com.
 * Browsers send only the site's address, never the page. /setup/, /once/ and
 * /link-builder/ still send nothing: their page-wide `no-referrer` applies.
 */
export function externalRel(href?: string): string {
  return href?.startsWith("https://apps.apple.com/") ? "noopener" : "noopener noreferrer";
}
