# Starbar

App Store reviews, downloads and proceeds in the Mac menu bar.

Starbar is a planned native macOS app for developers who want to spot new reviews
and check how their apps are doing without opening App Store Connect.

**Development status** · Project brief and architecture only. No build is available yet.

## What you will see

- A compact menu bar indicator with an unread review count and an optional metric.
- A popover for one app or your whole portfolio, with 7-day and 30-day trends.
- A review inbox with star ratings, territory, date and response status.
- First-time downloads and estimated proceeds, with the reporting period shown
  separately from the last sync time.

Starbar will connect directly to Apple. Credentials stay in the macOS Keychain.
A demo using synthetic data will let you explore the interface without an API key.

## Development

The first milestone is a working demo on macOS 14+ using Swift 6, SwiftUI,
AppKit and XcodeGen. See the [product brief](docs/MVP.md) for the milestones,
data definitions and acceptance tests, and [AGENTS.md](AGENTS.md) for build conventions.

Starbar is a separate project from [Leftoken](https://github.com/3tonua/leftoken).

[MIT License](LICENSE)
