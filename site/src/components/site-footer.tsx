import Link from "next/link"
import Image from "next/image"
import { GITHUB_URL } from "@/lib/github"
import { APP_STORE_URL } from "@/components/app-store-badge"
import { externalRel } from "@/lib/external-link"
import type { LocaleText } from "@/lib/locales/en"
import { LanguageLinks } from "@/components/locale-chrome"

type FooterLink = { title: string; href: string; external?: boolean }

const columnsOf = (text: LocaleText["footer"], appStoreUrl: string): { heading: string; links: FooterLink[] }[] => [
  {
    heading: "PulsHealth",
    links: [
      { title: text.getApp, href: appStoreUrl, external: true },
      { title: text.features, href: "/features/" },
      { title: text.pricing, href: "/pricing/" },
      { title: text.business, href: "/business/" },
      { title: text.dashboard, href: "https://app.pulshealth.com", external: true },
      { title: text.selfHosting, href: "/server/" },
    ],
  },
  {
    heading: text.resources,
    links: [
      { title: text.examples, href: "/examples/" },
      { title: text.documentation, href: "/docs/" },
      { title: text.knowledge, href: "/knowledge-base/" },
      { title: text.blog, href: "/blog/" },
      { title: text.support, href: "/support/" },
      { title: text.about, href: "/about/" },
      { title: text.consulting, href: "/consulting/" },
    ],
  },
  {
    heading: text.developers,
    links: [
      { title: "GitHub", href: GITHUB_URL, external: true },
      { title: text.protocol, href: "/docs/protocol/" },
      { title: text.ai, href: "/docs/ai/" },
      { title: text.changelog, href: "/docs/changelog/" },
      { title: text.roadmap, href: "/docs/roadmap/" },
      { title: text.discussions, href: `${GITHUB_URL}/discussions`, external: true },
    ],
  },
  {
    heading: text.moreApps,
    links: [
      { title: "Friend Flex", href: "/friend-flex/" },
      { title: "My Watch Workouts", href: "/watch-workout-pro/" },
    ],
  },
]

const legalLinksOf = (text: LocaleText["footer"]): FooterLink[] => [
  { title: text.privacy, href: "/privacy/" },
  { title: text.security, href: "/docs/security/" },
  { title: text.license, href: `${GITHUB_URL}/blob/main/LICENSE`, external: true },
]

function FooterLinkItem({ link }: { link: FooterLink }) {
  const className =
    "text-sm text-muted-foreground hover:text-foreground transition-colors"

  if (link.external) {
    return (
      <a href={link.href} data-analytics-placement={link.href.startsWith("https://apps.apple.com/") ? "footer" : undefined} target="_blank" rel={externalRel(link.href)} className={className}>
        {link.title}
      </a>
    )
  }

  return (
    <Link href={link.href} className={className}>
      {link.title}
    </Link>
  )
}

/** `home` is the main page in the language of `text`. */
export function SiteFooter({ text, home = "/", appStoreUrl = APP_STORE_URL }: { text: LocaleText["footer"]; home?: string; appStoreUrl?: string }) {
  return (
    <footer className="site-footer border-t">
      <div className="container mx-auto max-w-7xl px-4 py-12">
        <div className="grid grid-cols-2 gap-x-8 gap-y-10 md:grid-cols-4 lg:grid-cols-[1.4fr_repeat(4,1fr)]">
          <div className="col-span-2 md:col-span-4 lg:col-span-1">
            <Link href={home} className="flex items-center space-x-1.5">
              <Image src="/logo.svg" alt="" width={28} height={28} />
              <span className="font-semibold">PulsHealth</span>
            </Link>
            <p className="mt-4 max-w-xs text-sm leading-relaxed text-muted-foreground">
              {text.text}
            </p>
          </div>

          {columnsOf(text, appStoreUrl).map((column) => (
            <div key={column.heading}>
              <h2 className="mb-4 text-sm font-semibold">{column.heading}</h2>
              <ul className="space-y-2">
                {column.links.map((link) => (
                  <li key={link.title}>
                    <FooterLinkItem link={link} />
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </div>
        <nav aria-label={text.legal} className="mt-10 flex flex-wrap gap-x-6 gap-y-3 border-t pt-6">
          {legalLinksOf(text).map((link) => <FooterLinkItem key={link.title} link={link} />)}
        </nav>
        <LanguageLinks label={text.languages} className="mt-4 flex flex-wrap gap-x-6 gap-y-3 text-sm text-muted-foreground [&_a:hover]:text-foreground" />
      </div>
    </footer>
  )
}
