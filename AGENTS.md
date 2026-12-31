# Working on Starbar

Read [the product brief](docs/MVP.md) before changing the app. This repository
is the home of Starbar, a macOS menu bar app. Keep it independent from other apps.

## Project conventions

- Swift 6, strict concurrency, macOS 14+, bundle ID `com.3tonua.starbar`.
  Use XcodeGen with a root `project.yml` and a shared `Starbar` scheme.
  Keep generated projects out of Git. Use local ad hoc signing for Debug.
- `App/` owns the NSStatusItem, SwiftUI popover, settings, notifications,
  persistence wiring and lifecycle. Keep UI state on the main actor.
- `Packages/StarboardKit/` is a local Swift package. It owns typed models,
  queries, aggregation, parsing and data providers. Keep it free of AppKit
  and SwiftUI. Inject clock, storage, transport and credentials where needed.
- The app should be a client of the same read-only operations a future MCP
  adapter could use. No MCP implementation, SDK, server, CLI or IPC in v1.
- Prefer Apple frameworks and small testable components. Keep UI strings
  localizable. Use English for public docs, identifiers and commit messages.

## Safety and privacy

- Public repository. Use invented examples in tests, screenshots and docs.
  Never commit private keys, tokens, real IDs, reviews, reports or account data.
  Never print request headers, signed URLs, response bodies or credentials.
- Demo and test runs must work offline without reading any credentials,
  contacting Apple, scheduling notifications, checking for updates or writing
  to a live profile.
- Live access uses only user-selected App Store Connect credentials. Store secrets
  in Keychain, keep short-lived tokens in memory, and provide a disconnect action
  that clears account data. Never inspect unrelated apps or developer credentials.
- No writes to App Store Connect except an explicit user action that creates an
  ONGOING Analytics Report Request. No review replies, telemetry or hosted backend.
  Keep Debug builds ad hoc signed. Release signing, notarization, Sparkle
  signing and GitHub drafts belong in `scripts/release.sh`, not in the everyday
  Debug flow. Homebrew stays out until a published release exists.

## Validation once the scaffold exists

Run from the repository root with Xcode and XcodeGen installed.

```sh
swift test --package-path Packages/StarboardKit
xcodegen generate
xcodebuild -project Starbar.xcodeproj -scheme Starbar -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath "$PWD/.build/DerivedData" build
git diff --check
```

Release artifacts, when asked:

```sh
scripts/release.sh --no-upload
```

Run the demo and inspect the menu bar, popover and settings in light and dark
appearances. Check keyboard access and VoiceOver labels. Document the launch
command in README as soon as it works. Distinguish automated tests, demo
observations and live verification in the PR. Review the staged diff explicitly.
