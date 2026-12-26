# Memberships on Google Play

Decided by the maintainer on 2026-12-25: the same plans, prices and layout as on
the iPhone, shown from the start, with everything free for now.

## Phase 1: free for now (first release)

- The Pro page shows the three plans with their US prices and says "Free for
  now. Everything is included. You pay only if you choose a plan later."
- There is no purchase button, no Google Play billing code and no product in Play
  Console. Nobody can be charged.
- "Free for now" stays inside the app. The store listing may not carry
  promotional price wording.

## Phase 2: plans on sale

An update sets the last free day at least 30 days ahead. The Pro page and the
first screen show "Free until" with the date. Nobody is moved to a paid plan: who
does nothing gets the Free plan, with full Explore, exports of the last 30 days,
and sync of up to five types from the last 30 days. Data already on a server stays.

| Plan | Type in Play Console | Suggested ID | US price |
|---|---|---|---|
| Monthly | Subscription `pro`, base plan | `monthly` | $2.00 |
| Yearly | Subscription `pro`, base plan | `yearly` | $12.00 |
| Lifetime | One-time product | `pro_lifetime` | $24.00 |

No free trial. Google sets the local prices from the US price, and the app shows
the price Google Play returns. IDs can't be reused once taken.

Google's rules for that page:

- Price, billing period and automatic renewal are visible without another tap.
- For Yearly, $12.00 stands out more than $1.00 a month. An annual plan that
  leads with a monthly price is one of Google's examples of a violation.
- A way to close the page is easy to see.
- Settings has a link to manage or cancel in Google Play.
- Buying Lifetime does not end a running subscription. The page says so, as on
  the iPhone.

Purchases on iPhone and Android are separate, because each store keeps its own.
The Pro page and the FAQ should say so.

Selling needs a payments profile whose name and address match the D-U-N-S
record. Google's check of the bank account can take up to five days.

Before switching on: change the "Purchases" line of the privacy policy, the
content rating answer on digital purchases, the listing's note on Pro, and test
buying, cancelling, refund and restore with Google's license testers.
