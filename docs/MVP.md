# Starbar product brief

A developer should be able to answer two questions in one click. Which reviews
need my attention? How did downloads and proceeds change over the last week?

## 1. A working Mac app with local demo data

Start with a real menu bar app (`LSUIElement`), a transient popover and a
separate settings window. Closing settings leaves the menu item running.
Provide an obvious Quit action. On first launch offer demo mode. Support
`--demo` for repeatable offline launches with a clearly visible Demo label.

- Default to a template star and unread count. Hide the count at zero.
  Show first-time downloads in the menu bar by default. Allow proceeds or a
  selected Analytics metric instead. Keep it short enough for a laptop with a
  notch. Keep financial figures opt-in.
- Start the popover with an All Apps / single app selector and Analytics or
  Reviews tabs. Keep the selected tab after the popover closes.
- On Analytics, show a 7d / 30d sales switch, first-time downloads, estimated
  proceeds, comparison with the preceding equal period and a compact daily
  chart. A click on a metric changes the chart. Show dates and units. Then
  show Analytics Reports with 7d / 30d / 90d filters.
- On Reviews, show recent reviews with app, stars, title, body, territory, date
  and reply status. Allow expanding a row, marking as read and filtering to
  unread or unanswered. Reading locally and replying in the store are separate
  states.
- Include refresh, data-through date, last successful sync, settings, and a
  route to App Store Connect. Avoid dead controls in the demo.
- Provide at least two fictional apps, 60 days of consistent data, several
  reviews, and deterministic scenarios for empty, delayed, offline and
  permission-limited data. A demo refresh can simulate one new review.
- Respect system text sizes, light and dark appearances, keyboard navigation,
  reduced motion and VoiceOver. Never use color as the only change indicator.

**Acceptance** · A clean checkout builds without credentials. Switching app,
period and metric changes all relevant values consistently. Unread state survives
reopening the popover. Missing data is distinguishable from a measured zero.
The demo uses no network and cannot touch a real user's data.

## 2. Connect Apple and read reviews

Use a user-initiated setup flow for a team API key. Verify current Apple role
requirements for each capability. Explain missing access per section. A user
with access only to reviews must still have a useful app. Ask for the vendor
number only for sales reports. Do not require an Apple ID password.

Discover apps, follow pagination and fetch reviews newest first. Backfill without
sending a notification for every historical review. Deduplicate by account,
app and review ID. Track edits separately. Keep local unread state independent
of Apple's response status. Offer opt-in notifications for new reviews, with
an optional low-rating filter. Opening a notification selects the app and review.

Refresh while running, by default every 10 minutes for reviews, and on manual
request. Coalesce concurrent refreshes, respect Retry-After, back off on failures
and preserve the last successful snapshot with a visible stale state. Never
forward credentials to another host. Keep secrets out of errors and diagnostics.

**Acceptance** · Fixture tests cover pagination, repeated and edited reviews,
silent first sync, token expiry, 403, 429, offline recovery and disconnect.
A real account test is a separate, opt-in validation step.

## 3. Basic sales analytics

Use Sales and Trends daily reports. Document the report version and product
type mapping. Decode compressed TSV by column name and validate the schema.
Map in-app purchases to the parent app. Reimporting a day must be idempotent.

- Count first-time app units separately from updates, redownloads and purchases.
  Label the measure accurately, including the treatment of refunds.
- Compute estimated developer proceeds using Decimal and the documented
  per-unit amounts, quantities and refund signs. Group by proceeds currency.
  Never add unlike currencies or present an unconverted sum as USD.
- Use Apple's reporting days. Compare matching complete periods, handle a zero
  baseline without dividing by zero and identify gaps in partial totals.
  A missing report is not proof of zero sales. Display report dates independently
  of sync timestamps. Refresh reports on a daily schedule with bounded retries.
- Never infer the store's average rating from reviews that contain text.
  Do not offer a portfolio rating without a reliable denominator and territory.

**Acceptance** · Synthetic fixtures cover multi-app totals, different currencies,
refunds, duplicate imports, empty and incomplete periods, daylight saving changes,
and late data. Show failures for each source independently.

## 4. Follow-up features

Add active subscriptions and trials from subscription reports. Treat active
subscriptions as a snapshot, not a sum of daily counts. Then explore impressions,
product page views, conversion and acquisition sources using Analytics Reports.
Handle privacy thresholds, revisions and delayed data. Report creation is allowed
only as an explicit user action that creates an ONGOING Analytics Report Request.
Keep TestFlight and
App Review status for a later iteration.

## Future adapter

StarboardKit exposes typed operations for listing apps, querying reviews and
retrieving dated metric series. Take an explicit account, app selection, date
range and currency where relevant. Return values, source, coverage and freshness,
without UI or authentication objects. A future Starboard MCP adapter can use
these operations. The Mac app works independently. Do not build MCP now.

## Apple references

- [App Store Connect API keys](https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api)
- [Customer reviews](https://developer.apple.com/documentation/appstoreconnectapi/customer-reviews)
- [Sales and finance](https://developer.apple.com/documentation/appstoreconnectapi/sales-and-finance)
- [Sales report availability](https://developer.apple.com/help/app-store-connect/reference/reporting/sales-and-trends-reports-availability/)
- [Units and proceeds](https://developer.apple.com/help/app-store-connect/measure-app-performance/view-units-proceeds-sales-and-pre-orders/)
- [Discovery and engagement](https://developer.apple.com/documentation/analytics-reports/app-store-discovery-and-engagement)
