import fs from "node:fs";
import path from "node:path";
import { execFileSync } from "node:child_process";
import { loadPosts } from "../src/lib/blog";
import { DOCS, docRoutes } from "../src/lib/docs";
import { renderMachineMarkdown } from "../src/lib/llms";
import { STATIC_PAGES } from "../src/lib/pages";
import { campaigns } from "../src/lib/campaigns";
import type { BlogPost } from "../src/lib/types";
import { EXAMPLE_TYPES } from "../src/lib/public-demo-types";
import { LANGUAGE_ALTERNATES, LOCALES } from "../src/lib/locales/list";

export function filesIn(directory: string): string[] {
  return fs.readdirSync(directory, { withFileTypes: true }).flatMap(entry => {
    const file = path.join(directory, entry.name);
    return entry.isDirectory() ? filesIn(file) : [file];
  });
}

function requireFile(file: string): string {
  if (!fs.existsSync(file) || !fs.statSync(file).isFile()) throw new Error(`Export missing file: ${file}`);
  return fs.readFileSync(file, "utf8");
}

function sameSet(actual: string[], expected: string[], label: string): void {
  if (JSON.stringify([...actual].sort()) !== JSON.stringify([...expected].sort())) {
    throw new Error(`${label}: expected ${expected.join(", ")}; got ${actual.join(", ")}`);
  }
}

export function checkKnowledgeTypePaths(outDir: string, identifiers: string[], exampleIds: string[]): void {
  const directory = path.join(outDir, "knowledge-base/types");
  const actual = filesIn(directory).filter(file => file.endsWith(`${path.sep}index.html`))
    .map(file => path.relative(directory, path.dirname(file)).split(path.sep).join("/"))
    .filter(route => route !== "HKCategoryTypeIdentifierToothbrushing");
  sameSet(actual, [...identifiers, ...exampleIds.map(id => `${id}/example`)], "Knowledge-base article and example pages");
}

function decode(value: string): string {
  return value.replace(/&(?:amp|quot|apos|lt|gt|#\d+|#x[\da-f]+);/gi, entity => {
    const names: Record<string, string> = { "&amp;": "&", "&quot;": '"', "&apos;": "'", "&lt;": "<", "&gt;": ">" };
    if (names[entity]) return names[entity];
    return String.fromCodePoint(parseInt(entity.slice(entity.startsWith("&#x") ? 3 : 2, -1), entity.startsWith("&#x") ? 16 : 10));
  });
}

/** Fail deployment when a public sitemap page cannot be indexed or discovered. */
export function checkIndexableExport(outDir: string, expectedUrls: string[]): void {
  const urls = [...requireFile(path.join(outDir, "sitemap.xml")).matchAll(/<loc>([^<]+)<\/loc>/g)].map(match => decode(match[1]));
  sameSet(urls, expectedUrls, "Public sitemap entries");
  const titles = new Set<string>();
  const linked = new Set<string>();
  for (const url of urls) {
    const pathname = new URL(url).pathname;
    const html = requireFile(path.join(outDir, pathname, "index.html"));
    const markup = html.replace(/<(script|style)\b[^>]*>[\s\S]*?<\/\1>/gi, "");
    const canonicals: string[] = [];
    for (const tag of markup.match(/<[a-z][^>]*>/gi) ?? []) {
      const attributes = Object.fromEntries([...tag.matchAll(/\b([\w-]+)\s*=\s*["']([^"']*)["']/g)].map(match => [match[1].toLowerCase(), decode(match[2])]));
      if (/^<link\b/i.test(tag) && attributes.rel === "canonical") canonicals.push(attributes.href);
      if (/^<meta\b/i.test(tag) && /^(robots|googlebot)$/i.test(attributes.name ?? "") && /\b(noindex|none)\b/i.test(attributes.content ?? "")) {
        throw new Error(`${url}: sitemap page blocks indexing`);
      }
      if (/^<meta\b/i.test(tag) && attributes["http-equiv"]?.toLowerCase() === "refresh") throw new Error(`${url}: redirect in sitemap`);
      if (/^<a\b/i.test(tag) && attributes.href) {
        const target = new URL(attributes.href, url);
        if (target.origin === "https://pulshealth.com" && target.pathname !== pathname) linked.add(target.pathname.replace(/\/$/, ""));
      }
    }
    sameSet(canonicals, [url], `${url}: canonical`);
    const title = /<title>([^<]+)<\/title>/i.exec(markup)?.[1];
    if (!title || titles.has(title)) throw new Error(`${url}: missing or duplicate title`);
    titles.add(title);
    checkLocalLinks(html, pathname, outDir);
  }
  for (const url of urls) {
    if (!linked.has(new URL(url).pathname.replace(/\/$/, ""))) throw new Error(`${url}: no incoming public page link`);
  }
  console.log(`discovery: ${urls.length} sitemap pages, canonicals, indexability and internal links checked`);
}

/** Check generated HTML, so MDX components and Markdown reference links are covered too. */
export function checkLocalLinks(html: string, pageUrl: string, outDir: string): void {
  const markup = html.replace(/<(script|style)\b[^>]*>[\s\S]*?<\/\1>/gi, "").replace(/<!--[\s\S]*?-->/g, "");
  for (const tag of markup.match(/<[a-z][^>]*>/gi) ?? []) {
    for (const attribute of tag.matchAll(/\b(href|src|srcset|content)\s*=\s*["']([^"']*)["']/gi)) {
      if (attribute[1].toLowerCase() === "content" && !/\b(?:property|name)=["'](?:og:image|twitter:image)["']/i.test(tag)) continue;
      const values = attribute[1].toLowerCase() === "srcset" ? attribute[2].split(",").map(value => value.trim().split(/\s+/)[0]) : [attribute[2]];
      for (const value of values) {
        if (!value || /^(?:mailto:|tel:|data:|javascript:)/i.test(value)) continue;
        const url = new URL(decode(value), `https://pulshealth.com${pageUrl}`);
        if (url.origin !== "https://pulshealth.com") continue;
        const pathname = decodeURIComponent(url.pathname);
        const direct = path.resolve(outDir, `.${pathname}`);
        if (!direct.startsWith(`${path.resolve(outDir)}${path.sep}`) && direct !== path.resolve(outDir)) throw new Error(`Invalid local URL: ${value}`);
        const file = fs.existsSync(direct) && fs.statSync(direct).isFile() ? direct : path.join(direct, "index.html");
        const target = requireFile(file);
        if (url.hash && file.endsWith(".html")) {
          const ids = [...target.matchAll(/\bid=["']([^"']+)["']/g)].map(match => decode(match[1]));
          if (!ids.includes(decodeURIComponent(url.hash.slice(1)))) throw new Error(`${pageUrl}: missing anchor ${value}`);
        }
      }
    }
  }
}

/** Google ignores language links that do not point at each other, so every page must carry the same full set. */
export function checkLanguages(outDir: string): void {
  const expected = Object.entries(LANGUAGE_ALTERNATES).map(([tag, url]) => `${tag} ${url}`);
  for (const { path: locale, tag } of [{ path: "", tag: "en" }, ...LOCALES]) {
    const html = requireFile(path.join(outDir, locale, "index.html"));
    if (/<html\b[^>]*\blang="([^"]+)"/i.exec(html)?.[1] !== tag) throw new Error(`/${locale}: page language must be ${tag}`);
    const links = [...html.matchAll(/<link\b[^>]*>/gi)].map(([link]) => [/\bhreflang="([^"]+)"/i.exec(link)?.[1], /\bhref="([^"]+)"/i.exec(link)?.[1]]);
    sameSet(links.filter(([language]) => language).map(link => link.join(" ")), expected, `/${locale}: language links`);
  }
}

export function checkBlogExport(outDir: string, posts: BlogPost[]): void {
  const published = posts.filter(post => !post.draft);
  const blogDir = path.join(outDir, "blog");
  const routes = filesIn(blogDir).filter(file => file.endsWith(`${path.sep}index.html`) && file !== path.join(blogDir, "index.html"));
  sameSet(routes.map(file => path.relative(blogDir, path.dirname(file))), published.map(post => post.slug), "Blog pages");
  const feed = requireFile(path.join(outDir, "feed.xml"));
  const sitemap = requireFile(path.join(outDir, "sitemap.xml"));
  const search = JSON.parse(requireFile(path.join(outDir, "search-index.json"))) as Array<{ type: string; href: string }>;
  sameSet(search.filter(item => item.type === "blog").map(item => new URL(item.href, "https://pulshealth.com").pathname.replace(/\/$/, "")), published.map(post => `/blog/${post.slug}`), "Blog search entries");
  const feedUrls = [...feed.matchAll(/<item>[\s\S]*?<link>([^<]+)<\/link>[\s\S]*?<\/item>/g)].map(match => decode(match[1]));
  const sitemapUrls = [...sitemap.matchAll(/<loc>([^<]+)<\/loc>/g)].map(match => decode(match[1])).filter(url => /^https:\/\/pulshealth\.com\/blog\/[^/]+\/$/.test(url));
  const urls = published.map(post => `https://pulshealth.com/blog/${post.slug}/`);
  sameSet(feedUrls, urls, "Blog RSS entries");
  sameSet(sitemapUrls, urls, "Blog sitemap entries");
  for (const draft of posts.filter(post => post.draft)) {
    if (fs.existsSync(path.join(blogDir, draft.slug))) throw new Error(`Draft page or images leaked into export: ${draft.slug}`);
  }
  checkLocalLinks(requireFile(path.join(blogDir, "index.html")), "/blog/", outDir);
  for (const post of published) {
    const html = requireFile(path.join(blogDir, post.slug, "index.html"));
    checkLocalLinks(html, `/blog/${post.slug}/`, outDir);
  }
  console.log(`blog: ${published.length} pages, feed/search/sitemap entries and local links checked; ${posts.length - published.length} drafts excluded`);
}

export function checkExport(siteDir = process.cwd()): void {
  const root = path.resolve(siteDir, "..");
  const outDir = path.join(siteDir, "out");
  const posts = loadPosts({ articlesDir: path.join(root, "blog/articles"), includeDrafts: true });
  checkBlogExport(outDir, posts);
  // Retain the tracked-source gate: deleting/moving sources must not shrink expectations.
  const tracked = execFileSync("git", ["ls-files", "--", "knowledge-base/**/*.yaml"], { cwd: root, encoding: "utf8" }).trim().split("\n").filter(file => file && !file.endsWith("schema.yaml"));
  for (const file of tracked) requireFile(path.join(root, file));
  const sources = filesIn(path.join(root, "knowledge-base")).filter(file => file.endsWith(".yaml") && !file.endsWith("schema.yaml"));
  const identifiers = sources.map(file => {
    const identifier = /^identifier:\s*["']?([A-Za-z0-9]+)["']?\s*$/m.exec(requireFile(file))?.[1];
    if (!identifier) throw new Error(`Missing knowledge-base identifier: ${file}`);
    const html = requireFile(path.join(outDir, "knowledge-base/types", identifier, "index.html"));
    if (!html.includes('href="/docs/recording-behavior/"')) {
      throw new Error(`Recording guide link missing from ${identifier}`);
    }
    if (/^recording_behavior:/m.test(requireFile(file)) &&
        (!html.includes('id="recording-behavior"') || !html.includes("Recording guidance reviewed"))) {
      throw new Error(`Recording guidance missing from ${identifier}`);
    }
    return identifier;
  });
  const legacyType = "HKCategoryTypeIdentifierToothbrushing";
  const legacyHtml = requireFile(path.join(outDir, "knowledge-base/types", legacyType, "index.html"));
  if (!legacyHtml.includes('content="0;url=/knowledge-base/types/HKCategoryTypeIdentifierToothbrushingEvent/"')) throw new Error("Missing legacy Toothbrushing redirect");
  checkLocalLinks(legacyHtml, `/knowledge-base/types/${legacyType}/`, outDir);
  checkKnowledgeTypePaths(outDir, identifiers, [...EXAMPLE_TYPES]);
  for (const identifier of EXAMPLE_TYPES) {
    const route = `/knowledge-base/types/${identifier}/example/`;
    const html = requireFile(path.join(outDir, route, "index.html"));
    if (!html.includes('content="noindex, follow"')) throw new Error(`Sample example must be noindex: ${identifier}`);
    const article = requireFile(path.join(outDir, "knowledge-base/types", identifier, "index.html"));
    if (!article.includes(`href="${route}"`)) throw new Error(`Article missing sample link: ${identifier}`);
    checkLocalLinks(html, route, outDir);
  }
  const docs = filesIn(path.join(outDir, "docs")).filter(file => file.endsWith(`${path.sep}index.html`)).map(file => path.relative(path.join(outDir, "docs"), path.dirname(file))).filter(slug => slug !== "" && slug !== "self-hosting");
  sameSet(docs, DOCS.map(doc => doc.slug), "Documentation pages");
  for (const doc of DOCS) requireFile(path.join(root, doc.repoPath));
  for (const file of ["index.html", "docs/index.html", "docs/self-hosting/index.html", "openapi.json"]) requireFile(path.join(outDir, file));
  const llms = requireFile(path.join(outDir, "llms.txt"));
  const indexSource = fs.readFileSync(path.resolve("../llms.txt"), "utf8");
  if (llms !== renderMachineMarkdown(indexSource, "llms.txt", docRoutes)) throw new Error("Exported llms.txt differs from its source");
  for (const route of ["setup", "protocol"]) {
    if (!llms.includes(`https://pulshealth.com/docs/${route}/`)) throw new Error(`Exported llms.txt missing ${route} link`);
  }
  const fullDocs = requireFile(path.join(outDir, "llms-full.txt"));
  const markdownDocs = DOCS.filter(doc => doc.format !== "openapi");
  sameSet(fs.readdirSync(path.join(outDir, "docs")).filter(name => name.endsWith(".md")), markdownDocs.map(doc => `${doc.slug}.md`), "Plain Markdown docs");
  for (const doc of markdownDocs) {
    const source = fs.readFileSync(path.resolve("..", doc.repoPath), "utf8");
    const expected = `Source: https://pulshealth.com/docs/${doc.slug}/\n\n${renderMachineMarkdown(source, doc.repoPath, docRoutes)}`;
    if (requireFile(path.join(outDir, "docs", `${doc.slug}.md`)) !== expected) throw new Error(`Stale Markdown export: ${doc.slug}`);
    if (!fullDocs.includes(expected)) throw new Error(`Full AI documentation missing or stale: ${doc.slug}`);
  }
  if (!requireFile(path.join(outDir, "docs/api-reference/index.html")).includes('id="getDailyMetrics"')) throw new Error("API reference missing endpoint");
  const withSlash = (href: string) => href.endsWith("/") ? href : `${href}/`;
  checkIndexableExport(outDir, [
    ...STATIC_PAGES.filter(page => !page.href.startsWith("/docs/")).map(page => `https://pulshealth.com${withSlash(page.href)}`),
    ...LOCALES.map(({ path: locale }) => `https://pulshealth.com/${locale}/`),
    ...DOCS.map(doc => `https://pulshealth.com/docs/${doc.slug}/`),
    ...posts.filter(post => !post.draft).map(post => `https://pulshealth.com/blog/${post.slug}/`),
    ...identifiers.map(identifier => `https://pulshealth.com/knowledge-base/types/${identifier}/`),
  ]);
  checkLanguages(outDir);
  // They hold a link for one reader, most with a token: not for search, and see isUnmeasuredPage.
  for (const route of ["setup", "once", "request", "link-builder"]) {
    const html = requireFile(path.join(outDir, route, "index.html"));
    if (!html.includes('content="noindex, nofollow"')) throw new Error(`/${route}/ must be noindex`);
    if (!html.includes('name="referrer" content="no-referrer"')) throw new Error(`/${route}/ must send no referrer`);
    checkLocalLinks(html, `/${route}/`, outDir);
  }
  const campaignDir = path.join(outDir, "go");
  sameSet(filesIn(campaignDir).filter(file => file.endsWith(`${path.sep}index.html`)).map(file => path.basename(path.dirname(file))), campaigns.map(item => item.id), "Campaign pages");
  for (const item of campaigns) {
    const html = requireFile(path.join(campaignDir, item.id, "index.html"));
    if (!html.includes('content="noindex, follow"')) throw new Error(`Campaign must be noindex: ${item.id}`);
    if (!html.includes('http-equiv="refresh" content="0;url=/"')) throw new Error(`Campaign must redirect to homepage: ${item.id}`);
    if (!html.includes('rel="canonical" href="https://pulshealth.com/"')) throw new Error(`Campaign canonical must be homepage: ${item.id}`);
    if (decode(html).includes(item.headline) || html.includes(`ct=${item.id}`)) throw new Error(`Retired campaign content remains: ${item.id}`);
    checkLocalLinks(html, item.path, outDir);
  }
  console.log(`export: ${identifiers.length} knowledge-base pages and ${DOCS.length} documentation pages checked`);
}

if (process.argv[1]?.endsWith("check-export.ts")) checkExport();
