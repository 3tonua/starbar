# Starbar

App Store reviews, downloads, proceeds and analytics in the Mac menu bar.

Starbar is a native macOS 14+ menu bar app. A developer can spot new reviews and
see how first-time downloads and estimated proceeds changed, without opening
App Store Connect.

<p align="center"><img src="docs/images/popover-light.png" width="400" alt="Starbar demo popover on the Analytics tab, with invented Harbor Notes and Tide Clock numbers"></p>

## Install

Download `Starbar-<version>.dmg` from [Releases](https://github.com/3tonua/starbar/releases/latest),
open it and drag Starbar to Applications. The app is signed and notarized by Apple.
Requires macOS 14 or later, Apple silicon or Intel.

On first launch Starbar offers an offline demo or a disconnected menu bar session.
After that it lives in the menu bar only (no Dock icon). Connect App Store Connect
later in Settings if you want live reviews, sales and analytics.

## Updates

Starbar checks for updates at launch and once a day in the background and downloads
them quietly. When one is ready, the popover and Settings show **Starbar X is
available** with an **Update** button that installs it and relaunches the app.
Use **Check Now** in Settings to look immediately. Turn off **Check for updates
automatically** to check only on request. Updates are signed and come from this
repository's GitHub releases. Demo mode stays offline and does not check.

To try the demo without installing a release, build from source and launch with
`--demo`.

## What it shows

- A menu bar star with the unread review count. The count is hidden at zero.
- First-time downloads in the menu bar by default, next to the unread count.
  You can switch that number to proceeds or a metric from Analytics.
- A compact popover with **Analytics** and **Reviews** tabs. The selected tab is
  kept when the popover closes.
- All Apps or one app, with 7-day and 30-day sales periods.
- First-time downloads and estimated proceeds versus the preceding equal period.
- A daily chart for the selected metric. Missing days are not drawn as zero.
- Recent reviews with stars, app name, date, territory and reply status.
- Unread and Unanswered filters. Expanding a review marks it as read locally.
- Demo scenarios for empty, delayed, offline and reviews-only data.
- Optional local notifications for new reviews, with a low-rating filter.
- Analytics in the same popover: impressions, product page views, conversion,
  downloads, redownloads, updates and taps. Filter by app, period, territory
  and source, and break the selected metric down by date, territory or source.

<p align="center"><img src="docs/images/popover-reviews-light.png" width="400" alt="Starbar demo popover on the Reviews tab, with invented reviews"></p>

The demo uses two invented apps, Harbor Notes and Tide Clock, and 60 days of
synthetic data. It does not contact Apple, read Keychain items or schedule
notifications.

## Connect App Store Connect

1. In [App Store Connect](https://appstoreconnect.apple.com/) open **Users and Access → Integrations → App Store Connect API**.
2. Create a team API key. Copy the Key ID and Issuer ID, and download the `.p8` file.
3. In Starbar open **Settings**, choose the `.p8` key, and enter the Key ID and Issuer ID.
4. Add the Vendor Number only if you want daily sales reports. It is on the
   Payments and Financial Reports page in App Store Connect.

Customer Support can read reviews. Sales reports need Sales, Finance, Admin or
Account Holder access. Individual keys cannot download sales reports. Analytics
report files can be read with Sales and Reports, Finance or Admin access. Creating
the first Analytics Report Request needs an Admin key.

Starbar stores the key in Keychain and never asks for an Apple ID password.
Disconnect in Settings clears the Keychain item and the local account snapshot.

## Analytics reports

The App Store Connect website dashboard is not available through the API. Apple
publishes Analytics Reports only after an Admin creates an ONGOING request.

If Analytics has no files yet, open the Analytics tab and click
**Request analytics reports**. You do not need to request again for new days.
Apple usually publishes the first files in 1–2 days, then adds daily reports
automatically. This is not live website data: a day’s numbers are complete two
days after that day. If reports go unused for a long time, Apple may stop
generation and Starbar will ask you to request again.

Starbar does not create snapshot requests.

## Privacy

Starbar talks only to `api.appstoreconnect.apple.com` over HTTPS, plus the
short-lived download URLs Apple returns for report files. It creates a
short-lived ES256 JWT in memory and stores the private key in Keychain.
It never replies to reviews, never writes to App Store Connect except the
explicit Analytics Report Request, and has no hosted backend or telemetry.

Demo mode stays offline. It uses invented apps and never reads credentials.

## Live data

- Reviews: `GET /v1/apps/{id}/customerReviews`, newest first, with pagination.
- Sales: daily `SALES` / `SUMMARY` report, version `1_0`, gzip TSV decoded by
  column name.
- First-time downloads use product types `1`, `1F`, `1T`, `1E`, `1EP`, `1EU`,
  `F1`, `1-B` and `F1-B`. Updates use `7`, `7F`, `7T` and `F7`. Redownloads use
  `3` and `3F`. In-app purchases map to the parent app SKU. Restored purchases
  (`IA3`) are ignored.
- Estimated proceeds equal `Units × Developer Proceeds`. Refunds use negative
  units. Unlike currencies stay separate.
- Reporting days follow Pacific Time. A missing report is not treated as zero.
  Reimporting a day replaces that day's values.
- Reviews refresh every 10 minutes while the app is running. Sales days already
  imported are reused, and the latest days are fetched again.
- Analytics uses the standard App Store Discovery and Engagement and App Store
  Downloads reports.
- Conversion rate is first-time downloads divided by product page views.
  Privacy-threshold gaps stay missing and are not shown as zero.

## Uninstall

Quit Starbar from the popover, move it from Applications to the Trash, and delete
its settings and local data:

- `~/Library/Preferences/com.3tonua.starbar.plist`
- `~/Library/Application Support/Starbar`
- the Starbar item in Keychain, if you connected an account

Demo mode uses `com.3tonua.starbar.demo` and `Starbar-Demo` instead.

## Building

Requires Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
swift test --package-path Packages/StarboardKit
xcodegen generate
xcodebuild -project Starbar.xcodeproj -scheme Starbar -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath "$PWD/.build/DerivedData" build
open .build/DerivedData/Build/Products/Debug/Starbar.app --args --demo
```

`--demo` starts a repeatable offline session with a visible Demo label. Refresh
adds one invented review and does not duplicate it on later refreshes.

Useful debug flags:

```sh
open .build/DerivedData/Build/Products/Debug/Starbar.app --args --demo --show-popover
.build/DerivedData/Build/Products/Debug/Starbar.app/Contents/MacOS/Starbar \
  --render-preview /tmp/starbar-preview
```

Releases: `scripts/release.sh` builds a universal app signed with Developer ID,
notarizes it, packages a DMG, a zip and `appcast.xml` into `dist/` and drafts a
GitHub release. Use `scripts/release.sh --no-upload` to stop after the local
artifacts. One-time setup, including the Starbar Sparkle signing key, is
described at the top of the script. Debug builds stay ad hoc signed.

## Architecture

- `App/` owns the status item, popover, settings, Keychain, notifications and
  persistence wiring.
- `Packages/StarboardKit/` owns typed models, queries, aggregation, JWT, report
  parsing and demo data. It has no AppKit or SwiftUI dependency.
- Generated `Starbar.xcodeproj` stays out of Git. Debug builds use local ad hoc
  signing.

See the [product brief](docs/MVP.md) and [AGENTS.md](AGENTS.md).

## Current limits

- Subscriptions, TestFlight and App Review status are not included.
- Live Analytics Reports stay empty until an Admin requests them and Apple
  publishes the first files. The connected key must be Admin to create that
  request.
- Starbar does not infer a store rating from text reviews.
- There is no hosted backend, telemetry or Homebrew formula.

Starbar is a separate project from [Leftoken](https://github.com/3tonua/leftoken).

[MIT License](LICENSE)
