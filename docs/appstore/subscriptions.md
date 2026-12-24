# PulsHealth Pro purchase setup

Source implementation for issue #251. Both products were configured in App
Store Connect on 2026-10-15 for internal TestFlight testing with 2.2 (23).
The products were submitted with 2.2 (28) on 2026-10-19. Approval and public
availability must be checked separately; see the [release record](README.md#release-record).

| Setting | Monthly | Annual |
|---|---|---|
| Product ID | `com.pulsHealth.PulsHealth.pro.monthly` | `com.pulsHealth.PulsHealth.pro.annual` |
| Reference/display name | PulsHealth Pro Monthly | PulsHealth Pro Annual |
| Duration | 1 month | 1 year |
| US base price | $2.00 | $12.00 |

Create both auto-renewable subscriptions in one **PulsHealth Pro** group, at the
same service level. Add the lifetime product below as a **non-consumable**,
separate from the subscription group. Every purchase option unlocks all current
and future PulsHealth app features. PulsHealth server, hosting and other services
are excluded. There is no introductory trial or consumable export credit. Use Apple's standard EULA.
The app displays Apple's localized price, not a hard-coded USD amount.

## US prices

| Product | US base price | Before |
|---|---|---|
| Monthly | $2.00 | $1.99 |
| Annual | $12.00 | $9.99 |
| Lifetime | $24.00 | $20.00 |

Other territories use Apple-calculated prices from the US base price. App Store
Connect, checked 2026-12-11, shows Monthly and Annual moved to the new prices
on **2026-11-11**: Monthly in 138 countries or regions and Annual in 171. The
rest kept prices that already matched, such as Japan's ¥300 Monthly. Both
subscriptions still list their **Starting Price** (US $1.99 and $9.99) as
preserved pricing, so existing subscribers keep their earlier price. Public
storefronts showed, for Monthly, Annual and Lifetime: UK £2/£12/£25, Germany
€2/€14/€29, Japan ¥300/¥2,000/¥4,000, Canada $3/$17/$35, Australia
$3/$19/$39 and India ₹199/₹1,199/₹2,499. The paywall and local `Pro.storekit`
use the same prices; the app always shows Apple's localized price.

## Lifetime option (issue #299)

- Product ID: `com.pulsHealth.PulsHealth.pro.lifetime`
- Reference/display name: PulsHealth Pro Lifetime
- Type: non-consumable; US base price: **$24.00**, charged once
- Description: All app features for life. Server/services excluded.
- Use Apple-calculated localized prices and the parent app tax category.
- [x] Created the non-consumable in App Store Connect on 2026-10-19, Apple ID
      `6824617733`, with a $20.00 US base price at creation (now $24.00; see
      [US prices](#us-prices)), Apple-calculated localized prices,
      all 175 current territories, English metadata, review notes and the parent
      app tax category. This creation status predates the combined submission recorded below.
- [x] Added an actual plan-page screenshot showing all three options for App
      Review on 2026-10-19.
- [x] Maintainer confirmed that the purchase lifecycle has been tested on
      2026-10-20. This is an overall sign-off; no new per-scenario results or
      device/sandbox details were supplied with that confirmation.
- Detailed scenario inventory (individual results not recorded here): native
      purchase, pending approval, offline relaunch, fresh-install restore,
      refund/revocation, coexistence with a subscription, gift-to-Lifetime and
      subscriber-to-Lifetime checkout.
- [x] Staged the non-consumable with app version 2.2 in the combined review draft
      on 2026-10-19, alongside the subscription group and both subscriptions.
- [x] Submitted the combined draft with build 2.2 (28) on 2026-10-19; all five
      items report Waiting for Review.
- [ ] Verify approval separately from release.

Lifetime uses only a verified, unrevoked non-consumable current entitlement. It
has no expiration and takes priority over subscriptions and the early-user gift.
Subscription expiration or billing status cannot remove lifetime access. A
lifetime refund falls back to any other active paid access or unexpired gift.
Buying Lifetime does **not** cancel an existing subscription; the app keeps
Apple subscription management available and explains how to stop its renewal.
Existing subscribers and gift recipients can buy Lifetime from their plan page.

Free: full Explore; unlimited manual file exports in CSV, JSON and JSONL of all
types from the most recent 30 days; automatic sync of up to five distinct health
data types from the most recent 30 days. Raw readings and enabled aggregates of
the same type count once. An aggregate also sends its last finished period when
that began earlier: a 31-day month is longer than 30 days. Pro removes the type and history limits, subject to
Apple Health permissions. Data Requests follow the manual-export history limit.
Expiry keeps selections and server data. An over-five selection pauses in full,
with a visible explanation and a way to reduce it or upgrade. A free server can
keep accumulating data over time; this is an app read limit, not server retention.

## Local test boundaries

Hosted tests run serially through the repository runner. They use SKTestSession
for actual locally verified transactions and exercise the app's purchase-result
handling with injected checkout actions. Restore tests refresh those verified
entitlements through the native `AppStore.sync()` API in the local test
environment. Production defaults call
`Product.purchase()` and `AppStore.sync()` directly. Local passing tests do not
establish that native purchase sheets or real sandbox-account restore work. Those remain
physical-device release gates below. No sandbox account credentials are needed
for these automated tests.

A Debug build, such as one installed from Xcode, does not see purchases made in
the App Store version. To try Pro in one, tap the version at the bottom of
Settings seven times and turn on **Pro in this test build** under Developer
tools. The switch and its check are compiled only into Debug builds
(`SubscriptionStore.testProKey`), so an archive has neither. It says nothing
about purchases, which still need the checks below.

The iOS 26.5 runtime cannot save StoreKitTest configuration
([Apple DTS, FB22237318](https://developer.apple.com/forums/thread/826971)).
This was reproduced both in unsigned CI and a signed local host. Its
StoreKit fixture tests explicitly skip only on that runtime; the pure
entitlement race test and all other tests remain enabled. The iOS 27 CI job
must pass the real StoreKit lifecycle tests. These skips are a platform test
limitation, not purchase acceptance on iOS 26.5.

## Release acceptance

Build **2.2 (28)** received the maintainer's overall physical-device sign-off on
2026-10-19. Individually confirmed checks were native cancellation, Lifetime
purchase/relaunch/Restore Purchases, offline Lifetime access, managed browser
pairing/Save & Apply/upload, and CSV/JSON/JSONL exports opened in Files. The
private candidate record binds that confirmation to the exported IPA; the
[release record](README.md#release-record) distinguishes it from simulator/CI
coverage and from App Review submission. On 2026-10-20 the maintainer additionally
confirmed that the purchase lifecycle has been tested. This overall sign-off is
accepted; it does not supply new automated runs or individual scenario receipts.

- [x] Create both products in App Store Connect; configure territories, tax
      category, localizations, subscription review screenshots and descriptions.
      Group ID `22482263`; monthly Apple ID `6823288020`, annual `6823289442`.
      Both are level 1, available in all 175 current territories, with English
      metadata and the parent app tax category.
- [x] Confirm the Paid Apps Agreement, tax and banking readiness: verified
      Active on 2026-10-15 (USD banking, U.S. W-9 and compliance also Active).
- [x] Set US base prices above and Apple-calculated localized prices. Annual
      billing is one upfront yearly payment, not monthly installments.
- [ ] Confirm each localized product is returned by StoreKit on a sandbox
      physical device.
- [x] Maintainer confirmed purchase-lifecycle testing on 2026-10-20.
- Detailed lifecycle scenario inventory (individual results not recorded here):
      purchase, fresh-install restore, cancellation retaining access through the
      paid period, expiration, refund/revocation, Ask to Buy, billing grace,
      offline launch and app relaunch for both subscription durations.
- [ ] Verify five versus six types, raw/aggregate deduplication, recent dates
      versus old custom ranges, all file formats and Data Request delivery.
- [ ] Verify background/observer/continued sync after expiry, preserving existing
      uploads, and historical backfill resumption after purchasing or restoring.
- [x] Maintainer updated the transition on 2026-10-17: pre-Pro users receive
      30 complimentary days, then Free limits apply. This replaces the earlier
      decision to apply Free limits immediately. There is no lifetime grant.
- [x] Updated the 2.2 store description and review notes, checked the existing
      iPhone/iPad screenshots and eleven privacy declarations against the
      candidate, and deployed/verified the Lifetime pricing and privacy pages
      on 2026-10-19. This does not record App Review submission or acceptance.

### Managing TestFlight subscriptions

TestFlight purchases made with the tester's regular Apple Account cannot be
cleared through Sandbox Apple Account settings. The plan page's **Manage Apple
Subscriptions** action presents Apple's native subscription sheet on iPhone and
iPad; cancel renewal there. Cancellation preserves access through the current
test billing period. TestFlight renewals use accelerated periods, so a displayed
yearly plan does not require waiting a year. See
[Apple's TestFlight guidance](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testing-subscriptions-and-in-app-purchases-in-testflight/).

For repeatable immediate resets, use a dedicated Sandbox Apple Account and its
Clear Purchase History control. Follow
[Apple's account setup instructions](https://developer.apple.com/documentation/storekit/testing-in-app-purchases-with-sandbox).
Clearing purchase history does not reset the separate device-local Pro gift.
- [x] Submitted the first subscription group, both subscriptions and Lifetime
      with app version 2.2 (28) on 2026-10-19; all report Waiting for Review.
- [ ] Verify Apple approval and public release separately.

`PulsHealth/Configuration/Pro.storekit` supplies all three prices for local StoreKit
tests. It is bundled only with hosted tests and selected by the Debug Run scheme
for local purchases. It does not create production products. Disable the local
StoreKit configuration when checking real App Store Connect products on a
sandbox device; archives never use this local configuration.

The Quiet Native plan page opens from the PulsHealth Free/Pro row in Settings
and from contextual upgrade prompts. Older exports, older sync history, an over-five sync selection and Data
Requests explain the relevant limit. Before purchase the page is a short paywall:
the app logo, one headline, three benefits (full history, every sync type, future
app features with hosting stated as separate) and plan cards for Yearly, Lifetime
and Monthly, each showing its localized price. Yearly is selected initially and
shows its saving against twelve months of Monthly and its per-month price, both
computed from live StoreKit prices. A pinned Continue button starts purchase of
the selected product; directly under it one line states the selected price and
period and that it renews automatically until canceled in the App Store (Lifetime:
a one-time price, no subscription). Restore, Redeem code, Terms and Privacy links
follow. All three purchase options offer the same app access.

Active subscribers see their verified plan and renewal or end date rather than
another sales pitch. A free offer-code transaction is described as complimentary
with no automatic charge only when verified renewal information also confirms
renewal is off. When renewal details cannot be read, the page says so and links
to Apple; it does not guess billing dates or promise no charge. The status is
in-memory only and follows the same verified access snapshot as engine policy.
If renewal status lags behind a strictly newer, verified and unexpired current
entitlement in the same subscription group, access follows that newer purchase
while renewal details remain unknown. Matching or newer status still controls
expiry and revocation; an old status never supplies renewal promises for a new
purchase.

The page offers Apple's native code redemption, Restore Purchases, subscription
management, privacy and Apple's standard EULA. Redemption completion alone never
grants access. Upgrade and restore preserve drafts and require the person to
return and explicitly export, send or apply settings. Unavailable products leave
Free usable; unverified and pending transactions do not unlock Pro.

## Existing-user thank-you (issue #283)

A verified app transaction with an original iOS build below 23 (the first
2.2 Pro build; 2.1 shipped as 22) qualifies for a 30-day gift. This uses the
original build, not the marketing version or update date. New downloads of
build 23 or later do not qualify. Apple reports `1.0` in sandbox, so sandbox
installs qualify for testing; sandbox results do not prove production eligibility.

The clock starts on the first foreground opening that can verify eligibility
and save the grant. Background-only launches never start it. A separate,
device-only Keychain item stores the fixed start/end timestamps and whether
the welcome message was dismissed; expired records remain to prevent restarting
the gift on later launches. Unavailable verification/storage can retry later;
corrupt records never grant access or get overwritten. No health data or account
identity is stored in this record. This is local to each device; it is not a
server-enforced, account-wide promotion, and a new device has its own grant.
Keychain persistence normally survives reinstall on the same device, but is
not a cross-device restore guarantee. Device erasure can remove this record.

The gift requires no purchase, payment method or subscription and cannot charge
or renew. The welcome message and plan screen show that fact and the plan screen
shows its end date. Verified paid access takes priority. An existing paid
subscription continues under its own billing terms; the gift does not cancel,
refund or extend it. After expiry, foreground/export/request/background checks
use the existing Free policy, keeping saved selections and uploaded data.

Gift recipients can purchase Monthly, Yearly or Lifetime directly from the plan
page without ending their gift. A purchase starts paid access immediately; the
gift does not delay subscription billing. This also keeps purchases testable in
sandbox, where the original app build qualifies for the gift.

Release acceptance still needs a physical-device check of an actual pre-Pro
App Store download versus a fresh download, first foreground activation,
offline relaunch, deadline expiry, and paid-subscription priority. Document the
gift in App Review notes; no App Store Connect subscription offer is needed.

### Retiring the gift

This is temporary launch-transition code. Track its retirement in
[issue #290](https://github.com/PulsHealth/pulshealth/issues/290). Review it
**within 90 days of the first public App Store release of 2.2**. When that
release is verified, record the actual release date and review date in the
issue. A source merge or TestFlight upload does not start this clock. The
review is a maintenance checkpoint, not an automatic access cutoff.

There is currently **no global activation deadline**: a pre-Pro user can open
the update much later and still start 30 days. Therefore, do not delete the
feature just because 30 days have passed since launch.

Retire it in stages:

1. Decide and document when new gifts stop being issued. Account for users
   upgrading from older app builds that can still create gift records.
2. Continue honoring every already-started gift through its fixed expiry.
   Keep any compatibility reader/migration needed for late upgrades; do not
   shorten an active gift or change paid subscription access.
3. Once that transition is safe, remove gift-only activation and eligibility
   (`EarlyUserProGift`), `SubscriptionStore` fallback/expiry tasks, welcome and
   plan UI in `RootView`, `ProView` and `SettingsView`, and gift-specific tests.
   Preserve saved selections, uploaded data and ordinary StoreKit purchase,
   renewal, restore and offer-code behavior.
4. Update this guide, the app README, privacy/security documentation, App
   Review notes and the maintenance reference in `docs/roadmap.md` together.
   Retain any required redeemed marker or expiry migration; deleting the
   Keychain record or reusing its identifier must not restart the promotion.

No eligibility, duration or cutoff behavior changes are authorized by this
cleanup reminder. Those belong in the later retirement change.
