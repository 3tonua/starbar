# Starbar

App Store reviews, downloads and proceeds in the Mac menu bar.

Starbar is a native macOS 14+ menu bar app. A developer can spot new reviews and
see how first-time downloads and estimated proceeds changed, without opening
App Store Connect.

**Development status** · Milestone 1 is a working offline demo. Live App Store
Connect access is not implemented yet.

## What you can try now

- A menu bar star with the unread review count. The count is hidden at zero.
- An optional menu bar metric: first-time downloads, or proceeds if you opt in.
- A compact popover for All Apps or one app, with 7-day and 30-day periods.
- First-time downloads and estimated proceeds versus the preceding equal period.
- A daily chart for the selected metric. Missing days are not drawn as zero.
- Recent reviews with stars, app name, date, territory and reply status.
- Unread and Unanswered filters. Expanding a review marks it as read locally.
- Demo scenarios for empty, delayed, offline and reviews-only data.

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

Useful debug flags:

```sh
open .build/DerivedData/Build/Products/Debug/Starbar.app --args --demo --show-popover
.build/DerivedData/Build/Products/Debug/Starbar.app/Contents/MacOS/Starbar \
  --render-preview /tmp/starbar-preview
```

On first launch without `--demo`, Starbar offers the demo or a disconnected
menu bar session. Live account connection is reserved for the next milestone.

## Architecture

- `App/` owns the status item, popover, settings and persistence wiring.
- `Packages/StarboardKit/` owns typed models, queries, aggregation and demo data.
  It has no AppKit or SwiftUI dependency.
- Generated `Starbar.xcodeproj` stays out of Git. Debug builds use local ad hoc
  signing.

See the [product brief](docs/MVP.md) and [AGENTS.md](AGENTS.md).

## Current limits

- No App Store Connect login, JWT, Keychain storage or live review sync yet.
- No Sales and Trends import yet. Demo proceeds are invented and stay split by
  currency.
- No notifications, reply posting or hosted backend.
- Starbar does not infer a store rating from text reviews.

Starbar is a separate project from [Leftoken](https://github.com/3tonua/leftoken).

[MIT License](LICENSE)
