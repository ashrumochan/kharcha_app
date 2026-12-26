# Kharcha — private expense tracker for India

Kharcha is a native SwiftUI personal expense tracker built for Indian bank, UPI, card and wallet alerts. It is **local-first and privacy-first**: parsing, categorisation, budgets and reports run entirely on your iPhone. There is no server, no account and no bank connection.

## Important iOS privacy limitation

iOS does **not** allow third-party apps to open the Messages inbox or read SMS, iMessage, email or other apps’ notifications. Kharcha itself never reads your inbox — there is no SMS permission on iPhone. You add transactions through channels you control:

1. **Automatic logging with Shortcuts (recommended on iPhone)** — create a Shortcuts Message automation with “Message Contains” set to bank words such as `debited` / `spent` / `Rs` / `₹`. The trigger hands only matching message text to Kharcha’s **Log transaction alert** App Intent, which parses it and saves the transaction automatically, skipping duplicates. Full steps are in Settings → Automatic logging. This is the only supported way to log bank SMS automatically on iOS; it sees only new messages arriving after it is switched on.
2. **Manual entry** — amount, date/time, merchant, account/payment method, category, notes, debit/income/refund.
3. **Paste an alert** — Kharcha extracts amount, direction, merchant, date/time and payment method, shows a confidence label for each field, and lets you correct everything before saving.
4. **Share Sheet** — share text (or a link) to Kharcha from Messages, Notes, Mail, etc. The extension hands the text to the app through the App Group, and the main app opens the review screen on next foreground. Sharing multiple messages (or a forwarded block of several alerts) opens the Bulk import review screen instead.
5. **Bulk paste / missed messages** — in Add → **Bulk**, paste several missed alerts (one per line or separated by blank lines), or share selected messages from Messages. Kharcha splits them, skips OTPs, promotions and duplicates, and shows eligible transactions together for one-tap logging.
6. **Shortcuts / deep link** — `kharcha://import?text=<alert text>` opens the same review flow, useful for a user-built Shortcut or automation.

Email inboxes cannot be read by third-party iOS apps either. For email alerts, use **Share → Kharcha** from the Mail app (or wire the same Shortcut action to an Email trigger if your iOS version passes the email body).

## Features

- **Dashboard** — month switcher, total spend with previous-month comparison, daily spending chart, budget alerts, top categories with drill-down, recurring bill summary, recent transactions.
- **Transactions** — day-grouped timeline with per-day totals, search, and filters for category, type (debit/income/refund), merchant, payment method, amount range and date range. Detail screen edits all fields and deletes transactions.
- **Add** — manual form, paste-and-review flow with sample alerts, and a Bulk mode for catching up on several missed alerts at once. Category suggestions are automatic until you override them, and overrides are remembered per merchant.
- **Bulk import** — multi-item Share Sheet shares and combined forwarded message blocks are split into individual alerts. Eligible completed transactions are shown together with checkboxes; duplicates and non-transaction messages are listed with reasons and skipped safely.
- **Alert parser** — handles common Indian formats: `₹`/`Rs.`/`INR`, Indian digit grouping (`1,00,000`), “debited by Rs. 500”, “UPI payment of ₹250 to …”, card payments on credit cards (treated as debit), refunds/reversals, VPA handles, bank account/card/wallet payment methods, numeric and named dates, 12h/24h times, and ignores balances/limits/cashback. Every field carries detected/assumed/missing confidence.
- **Categorisation engine** — weighted keyword rules for 13 categories, merchant brand normalisation (Swiggy, BESCOM, DMart, MakeMyTrip, …), remembered merchant corrections taking priority, credits → Income.
- **Reports** — month switcher, six-month spend trend, category donut chart and breakdown, category drill-down to matching transactions.
- **Budgets** — monthly per-category limits stored in SwiftData, progress bars, alert at 80% (“Nearing limit”) and when over (“Over budget”). Income, transfers and refunds are handled correctly.
- **Recurring bills** — conservative detection of weekly/monthly/yearly debits in Bills, Subscriptions and Other. Requires two or more matching intervals (three for weekly), ignores stale or wildly varying charges, shows average/last amount and next expected date.
- **CSV export & bank CSV import** — export includes timestamps, original alerts and source information. Import accepts Kharcha exports and many Indian bank statements, previews every row and lets you exclude rows before saving. Identical alerts are skipped and possible duplicates are marked for review.
- **Automatic logging App Intent** — `LogAlertIntent` (“Log transaction alert”) is exposed to Shortcuts/App Shortcuts. It auto-saves only messages where an amount and debit/credit/refund direction are clearly detected, ignores OTPs, promotions, balance alerts and declined/failed payments, skips duplicates, and tags entries with source “Shortcut automation”.
- **Duplicate protection** — manual review warns about matching amounts, merchants and types. Automatic logging skips matching alerts when their timestamps or transaction references support a duplicate match. CSV import marks possible duplicates for review.
- **Optional app lock** — Face ID / Touch ID / passcode lock using LocalAuthentication, with a lock overlay and re-lock after 30 seconds in the background.
- **Local storage** — all data stays on device in SwiftData. CloudKit sync code exists (`iCloud.com.ashrumochan.kharcha.app`) but is disabled by default so the app builds with a free Personal Team; it can be re-enabled for a paid Apple Developer team (see Signing below).
- **Design** — calm teal palette with adaptive light/dark colours, accessible charts with per-mark labels, VoiceOver-friendly rows, native tab bar (Dashboard / Transactions / Add / Reports / Settings), app icon and accent colour assets.
- **Sample data** — seeded once on first local launch across the current and previous months, including recurring subscriptions and bills. Can be removed in Settings without affecting your own entries; deleting everything never resurrects samples.

## Project layout

```
KharchaCore (local Swift package)
  Sources/KharchaCore/
    Models.swift            SwiftData @Model classes + value types
    AlertParser.swift       Rule-based alert parser with confidence
    AlertAutoLogger.swift   Strict auto-logging policy for automation/bulk imports
    AlertBatchImporter.swift Splitter + batch preparation for shared/pasted alerts
    CategoryEngine.swift    Weighted keyword categoriser + merchant rules
    MerchantNormalizer.swift Merchant keys, casing, VPA stripping
    Insights.swift          Monthly summary, daily/category/monthly totals
    BudgetEngine.swift      Budget progress and alerts
    RecurringDetector.swift Recurring charge detection
    CSVCodec.swift          CSV export/importer and bank statement parsing
    KharchaStore.swift      ModelContainer factory + one-time seeding
    SampleData.swift        Date-relative demo ledger
  Tests/KharchaCoreTests/   135 unit tests

Kharcha/                    iOS app target (SwiftUI)
  KharchaApp.swift          App entry, container injection
  PersistenceController.swift CloudKit/local container selection + fallback
  AppLockController.swift   Face ID / passcode lock state
  RootView.swift            Tabs, onboarding, lock overlay, URL + Share Sheet intake
  ImportRouter.swift        Pending import routing
  Theme.swift               Colours, category palette, money formatting
  Features/                 Dashboard, Transactions, Add, ReviewDraft,
                            BulkImportView, TransactionDetail, Reports, Budgets,
                            Recurring, Settings, Onboarding, TransactionRow
  Assets.xcassets/          AccentColor + AppIcon (1024×1024)

Shared/SharedImportStore.swift   App Group hand-off for Share Extension
KharchaShare/                    Share Extension target (UIViewController)
project.yml                      XcodeGen specification
Kharcha.xcodeproj                Generated project (re-run xcodegen after edits)
```

## Setup

Requirements: Xcode 16+ (iOS 17 SDK or newer), Swift 5.9+, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) if you want to regenerate the project.

```sh
brew install xcodegen
xcodegen generate
open Kharcha.xcodeproj
```

Select the **Kharcha** scheme and run on an iPhone or simulator.

### Signing, App Group and iCloud

The project uses these identifiers by default:

- App bundle ID: `com.ashrumochan.kharcha.app`
- Share Extension bundle ID: `com.ashrumochan.kharcha.app.share`
- App Group: `group.com.ashrumochan.kharcha`
- URL scheme: `kharcha`

**Free Personal Team (default):** The project is local-only and declares only the App Group entitlement (supported by free Apple accounts), so it can be signed with a Personal Team in Xcode. `DEVELOPMENT_TEAM` is preset to `XMB25KXSUZ` in `project.yml`; replace it with your own team ID if different. If you change any identifier, update it consistently in `project.yml`, `Shared/SharedImportStore.swift` and the generated entitlements, then re-run `xcodegen generate`.

**Enabling iCloud sync (requires paid Apple Developer Program):** Personal teams do not support the iCloud capability. With a paid team, add `com.apple.developer.icloud-services` (`CloudKit`) and `com.apple.developer.icloud-container-identifiers` (`iCloud.com.ashrumochan.kharcha.app`) back to the `Kharcha` target entitlements in `project.yml`, set `AppCapabilities.iCloudSync = true` in `Kharcha/PersistenceController.swift`, run `xcodegen generate`, and enable iCloud/CloudKit for the App ID in the developer portal. The CloudKit container is `iCloud.com.ashrumochan.kharcha.app`.

### Shortcuts setup (automatic logging)

1. Open Shortcuts → create a new shortcut.
2. Add the Kharcha action **Log transaction alert**.
3. Set **Alert text** to the message passed by the trigger (Shortcut Input / Message).
4. Create a **Message** automation with **Message Contains** `debited` (add separate automations for `spent`, `credited`, `Rs`, `INR`, `₹` as needed).
5. Enable **Run Immediately** (and **Allow Running When Locked** on iOS 27).

Matching bank alerts are then parsed and saved automatically. The same intent can also be run manually from Shortcuts or Siri. For a review-first flow, a Shortcut can instead open:

```
kharcha://import?text=<URL-encoded alert text>
```

### Bulk logging missed messages

For messages the automatic automation missed:

- In **Messages**, touch and hold a message bubble → **More** → select several messages → **Forward/Share** to Kharcha. If your iOS version only puts the selected messages into a draft, copy the combined text and use Add → **Bulk**.
- Or open Kharcha → **Add** → **Bulk**, paste multiple alerts (one per line or separated by a blank line), tap **Review bulk alerts**, untick anything unwanted, and tap **Log N**.

## Tests and validation

```sh
swift test
```

The package test suite covers the parser, automatic logging, categorisation, insights, budgets, recurring detection, duplicate detection, CSV round trips and store seeding. Run `swift test` for the package and build the Kharcha scheme in Xcode for the app and Share Extension. Debug builds also support `--ui-review dashboard`, `transactions`, `add`, `reports` or `settings` launch arguments for in-memory sample screens.

## Known scope notes

- Kharcha does not connect to banks, send notifications, or read SMS/iMessage/notifications.
- CSV import maps columns heuristically and suggests categories; always review the preview and adjust transactions afterwards.
- Recurring detection is an estimate and never initiates or schedules payments.
- Sample data is demo data only; remove it from Settings → Data on this iPhone before real use if you prefer an empty ledger.
