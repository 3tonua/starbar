# Starbar

App Store reviews, downloads and proceeds in the Mac menu bar.

Starbar is a native macOS 14+ menu bar app. A developer can spot new reviews and
see how first-time downloads and estimated proceeds changed, without opening
App Store Connect.

**Development status** · Version 0.2.0 reads live reviews and daily Sales and
Trends reports after you connect a user-selected App Store Connect API key. The
offline demo still works without credentials.

## What you can try now

- A menu bar star with the unread review count. The count is hidden at zero.
- An optional menu bar metric: first-time downloads, or proceeds if you opt in.
- A compact popover for All Apps or one app, with 7-day and 30-day periods.
- First-time downloads and estimated proceeds versus the preceding equal period.
- A daily chart for the selected metric. Missing days are not drawn as zero.
- Recent reviews with stars, app name, date, territory and reply status.
- Unread and Unanswered filters. Expanding a review marks it as read locally.
- Demo scenarios for empty, delayed, offline and reviews-only data.
- Live connection with a `.p8` key, Key ID and Issuer ID. Vendor Number is only
  needed for sales reports.
- Optional local notifications for new reviews, with a low-rating filter.

The demo uses two invented apps, Harbor Notes and Tide Clock, and 60 days of
synthetic data. It does not contact Apple, read Keychain items or schedule
notifications.

## Build and run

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

To use live data, launch without `--demo`, open Settings, choose your `.p8` key
and enter the Key ID and Issuer ID. Add the Vendor Number only if you want daily
sales reports. Disconnect clears Keychain items and the local account snapshot.

Useful debug flags:

```sh
open .build/DerivedData/Build/Products/Debug/Starbar.app --args --demo --show-popover
.build/DerivedData/Build/Products/Debug/Starbar.app/Contents/MacOS/Starbar \
  --render-preview /tmp/starbar-preview
```

On first launch without `--demo`, Starbar offers the demo or a disconnected
menu bar session. Connect an account later in Settings.

## Live data

Starbar talks only to `api.appstoreconnect.apple.com` over HTTPS. It creates a
short-lived ES256 JWT in memory and stores the private key in Keychain.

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

Customer Support can read reviews. Sales reports need Sales, Finance, Admin or
Account Holder access. Individual keys cannot download sales reports.

## Architecture

- `App/` owns the status item, popover, settings, Keychain, notifications and
  persistence wiring.
- `Packages/StarboardKit/` owns typed models, queries, aggregation, JWT, report
  parsing and demo data. It has no AppKit or SwiftUI dependency.
- Generated `Starbar.xcodeproj` stays out of Git. Debug builds use local ad hoc
  signing.

See the [product brief](docs/MVP.md) and [AGENTS.md](AGENTS.md).

## Current limits

- Live App Store Connect access is implemented, but this repository has not
  been verified against a real Apple account. That check stays opt-in.
- Starbar never replies to reviews or writes to App Store Connect.
- Subscriptions, analytics, TestFlight and App Review status are not included.
- Starbar does not infer a store rating from text reviews.
- There is no hosted backend, telemetry, notarization or Homebrew formula.

Starbar is a separate project from [Leftoken](https://github.com/3tonua/leftoken).

[MIT License](LICENSE)
