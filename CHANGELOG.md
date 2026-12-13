# Changelog

All notable changes to the LinkGravity Flutter SDK will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.6.1] - 2026-12-06

### Fixed
- **Deferred links without an in-app route now reach `onNavigate` as their full web URL.** The SDK used to strip the host, so your router received `/sale`, a route your app doesn't have, and a link to a site's root was dropped entirely. `onNavigate` now receives e.g. `https://example.com/sale`. **Check your `onNavigate`:** if it passes every target straight to your router, open targets starting with `http` in the browser instead (see the Quick Start). The internal `lgr_cid` parameter is still removed.
- **Events tracked after `setUserId` now carry the user.** A batch carries one `userId`, and the SDK took it from the batch's first event, so a purchase made right after login went out anonymous whenever an earlier event was still queued. Batches are now split wherever the user changes: events before login stay anonymous, events after it carry the user, events after `clearUserId` are anonymous again. If one part of a split batch fails, only the parts not yet delivered go to the offline queue, so nothing is counted twice.
- **Links opened through a custom URL scheme no longer leak a `url` parameter into your routes.** When an in-app browser falls back to the URL scheme, the redirect server opens `<scheme>://<shortCode>?url=<route>`, and the SDK forwarded that `url` onto the resolved route, so your router received e.g. `/product/123?url=%2Fproduct%2F123`. It is now stripped for custom-scheme links only. An https link or a deferred route keeps a `url` parameter of your own.
- **`currentUTM` is now populated on first launch after a deferred install.** It stayed empty until the next launch. The UTM of the deferred match is applied before the first events are tracked, cached Play Install Referrer UTMs are loaded right after the first-launch check, and both are stored on the `AttributionData` that `getAttribution()` returns.
- **`trackConversion` refuses half of the revenue/currency pair.** The backend stores both or neither, so `revenue: 0` without a currency, a currency without revenue, or a blank currency was sent and then rejected with a 400. Such a call now returns `false` and logs why. `trackConversion` also includes `config.globalMetadata`, like `trackEvent` always did; your own `metadata` wins on a key clash.
- **Android release builds can reach the network.** Flutter's app template grants `android.permission.INTERNET` only in debug and profile builds; the plugin now declares it, so release builds get it too.
- **iOS:** the podspec still carried the plugin template's placeholders (version `0.0.1`, `example.com`, "Your Company"), and the privacy manifest was never included in the build. Both are fixed. The manifest declares what the SDK collects by default: a device ID and product interaction, neither linked to the user nor used for tracking (see "iOS privacy" in the README).

### Deprecated
- `LinkParams.metadata`, `tags` and `campaignId`, and `DeepLinkConfig.iosAppStoreUrl`, `androidPlayStoreUrl`, `customScheme` and `params`. They were accepted and then silently dropped: none of them was ever sent, and the backend has no field for them. Store URLs and the URL scheme are set once per app in the LinkGravity dashboard. Passing them now shows a deprecation warning instead of suggesting the value was stored. They will be removed in 0.7.0.

### Removed
- **Breaking:** `lib/flutterflow/` (`actions.dart` and its README). It is a removal in a patch release because the SDK has no production users yet; if you imported `package:linkgravity_flutter_sdk/flutterflow/actions.dart`, use the custom actions in the [FlutterFlow guide](https://docs.linkgravity.io/guides/flutterflow) instead. The folder had drifted from the SDK: its actions took a single API key, none of them called `handleDeepLinks`, and its README pointed at a file that doesn't exist.

### Documentation
- The install line said `^0.5.0`, which was never published, so copying it made `flutter pub get` fail. It now says `^0.6.1`.
- The Quick Start shows how to handle a web URL in `onNavigate`. The API reference lists `currentUTM` and `trackConversion(metadata:)`.
- New "iOS privacy" section: what the SDK declares, and what you declare yourself when you call `setUserId`, track revenue or use IDFA.
- **The platform setup now works as written.** The Android snippet promised a metadata tag it didn't contain. Without `flutter_deeplinking_enabled` = false (Android) and `FlutterDeepLinkingEnabled` = false (iOS), Flutter 3.27+ hands `/<shortCode>` to your router before the SDK has resolved it. The Android intent filter is now a single https line with its host; http doesn't take part in App Links verification.
- New section on registering the custom URL scheme, which in-app browsers fall back to.
- `handleDeepLinks` documents that an unknown short code or an offline device delivers the raw path (e.g. `/summer`), so your router needs an unknown-route fallback.
- Removed the "100% deterministic" and "~85-90% accuracy" claims, which nothing measured. The README now states what the matching actually does: the Install Referrer for Google Play installs (90 days), otherwise best-effort matching within 24 hours, or 30 minutes when the network address differs.
- The example app matches the README's native setup and uses the `linkg.io` host.
- The API docs' quick start no longer shows code that doesn't compile (`deepLink.path` on what is a `String`). It also listened to the raw `onDeepLink` stream, which skips short-code resolution; it now uses `handleDeepLinks`, like the README.

## [0.6.0] - 2026-11-09

### Removed
- **Breaking:** Removed `enableAutoResolution` from the `LinkGravityConfig` constructor and `copyWith`. Remove the argument from both call sites. `handleDeepLinks` still resolves eligible short links automatically.
- **Breaking:** Removed `trackLifecycleEvents` from the `LinkGravityConfig` constructor and `copyWith`. Remove the argument from both call sites. The SDK never used it to track lifecycle events.
- The published package no longer includes `web/` (a standalone JavaScript SDK the plugin never used), `CLAUDE.md` or `devtools_options.yaml`.

### Documentation
- README documents `linkHosts`, `globalMetadata` and `debugSimulateFirstLaunch`, lists every `LogLevel` value and shows the full `resolveShortCode` signature.

## [0.5.0] - 2026-09-19

### Fixed
- **Analytics events now reach the dashboard.** Batches carry `deviceId` and `linkId`, so the backend can attribute them and scope them to a project. Without that the events were stored and then filtered out by every dashboard query — the Events chart read zero no matter how many events an app sent, and nothing reported an error.
- `trackEvent` no longer blocks the caller. Every `batchSize`-th call awaited an HTTP round trip, which freezes the UI when it happens inside an `onPressed` handler on a bad connection. The flush is fired without awaiting; the queue is cleared before the first suspension, so no batch is sent twice.
- **The platform breakdown now describes something.** Only the SDK's own events set `platform`, so every event an app tracked itself was filed as Unknown. It is attached to all of them now; an explicit `platform` in your properties still wins.
- Events retried from the offline queue carry attribution. They were re-sent without a device id, so anything that had once hit a bad connection arrived unattributed.
- `setUserId` is no longer discarded. The value was attached to every event and then dropped when the batch was serialised, so identity stitching had nothing to work with.

### Added
- `trackConversion(transactionId: ...)`. **Pass it for anything with revenue.** Mobile networks make retries routine, and without a deduplication key one purchase is recorded once per retry. Repeats now collapse onto the first write. Also exposed on the FlutterFlow action.
- `trackConversion` sends `deviceId`, so a conversion is attributed from the device's install when no `linkId` is given.
- Conversions inherit the offline queue. **They never had one**: a conversion that hit a network error was logged and discarded, while a failed `screen_view` was written to disk and resent. The path carrying money had the weaker guarantee. It now goes through the same queue — and flushes immediately rather than waiting for the batch, so it does not sit there for 30 seconds either.

### Changed
- **Breaking:** event batches post to `POST /api/v1/sdk/events` instead of `POST /api/v1/events`. Requires a backend from 19 Sep 2026 or later.
- **Breaking:** `trackConversion` is now a thin wrapper over `trackEvent` — same method, same arguments, one transport underneath. It returns `true` when the event is **queued**, not when it is delivered; delivery failures go to the offline queue and are retried, which is the behaviour you want and was not what `false` used to mean.
- **Breaking:** `currency` no longer defaults to `'USD'`. It is required whenever `revenue > 0`, and `trackConversion` refuses the call rather than guessing. An app selling in euros that never set it filed every sale as dollars, permanently, with nothing to indicate it. The FlutterFlow action takes `required String currency`, since its `revenue` was already required.
- A conversion with no revenue — a signup, a tutorial completion — stores no revenue and no currency, rather than `0.00 USD`. Zero is a measurement; absent is a category, and the two should not look alike in your reports.

### Removed
- **Breaking:** `POST /api/v1/events` no longer accepts events. It answers `410 Gone` naming the new path. There is no compatibility window: a pre-0.5.0 build sends no `deviceId`, `linkId` or revenue, so it could only have produced unattributed rows that look like working data. Rebuild on 0.5.0.
- **Breaking:** `POST /api/v1/sdk/conversions` is gone, and with it `ApiService.trackConversion`. A purchase is an event that carries money — see below.
- **Breaking:** `trackConversion(linkId: ...)`. It was accepted and then silently ignored, which is worse than not offering it. Attribution is resolved for you — from the deep link the session came through, or from the device's install — the same way Branch and AppsFlyer do it. Also removed from the FlutterFlow action.

### Removed
- **Breaking:** `trackConversion(eventId: ...)`. The backend dropped the field — no SDK path could fill it: the id it referred to is generated server-side and never returned to the client.
- `ApiService.trackEvent` — unreachable from any public method, and aimed at a path that is becoming session-only. Same cleanup 0.4.0 applied to its siblings.

## [0.4.0] - 2026-09-14

### Removed
- **Breaking:** `getLink`, `getLinks`, `updateLink`, `deleteLink`. They called `/api/v1/links*`, which is authenticated by session JWT, so an API key could never pass — all four returned 401 in every released version. Link management stays in the dashboard: the key an app ships with is a public key, extractable from the binary.
- `ApiService.createLink`, `trackSdkEvent`, `trackClick` — unreachable from any public method. `trackClick` targeted a route that has never existed; `trackSdkEvent` duplicated `POST /api/v1/events`, which is what event tracking already uses.

### Fixed
- `createLink` now reaches the backend. It posted to `/api/sdk/links`; the SDK router is mounted at `/api/v1/sdk`, so every call 404'd. Link creation has never succeeded in a released version.
- `createLink`'s request body now matches the API: `destination` (was `longUrl`), flat `path`/`fallbackUrl` (was a nested `deepLinkConfig`), and UTM values as their own fields (was a `utmParams` map). `LinkParams(longUrl:)` and `DeepLinkConfig` are unchanged — only the JSON differs.
- `createLink` no longer throws while parsing a successful response. `LinkGravity.fromJson` required `longUrl`; the API returns `destination`.
- `LinkParams.validate()` accepted `https://example.com/p` but rejected `https://example.com` — it checked `hasAbsolutePath`, which is about the path, not the URL. It also threw on malformed input instead of returning false.
- `getAttribution()` returned `null` in every version: the only writer to the cache it reads was a network call to a route that does not exist. The deferred-match flow now persists what it receives, so `getAttribution()` returns it. `null` now means an organic install, or that the match has not run yet.
- README: the Android intent-filter and the iOS associated-domains entitlement both named `{…}.links.linkgravity.io`. Links are served from `linkg.io`, and that host serves neither `assetlinks.json` nor the AASA — App Links and Universal Links verification failed silently and every link opened the browser. Also a corrupted Flutter docs URL and a dashboard link pointing at the development environment.

### Added
- `test/services/api_contract_test.dart` — pins every endpoint path and the create request body against the backend. Nothing asserted either before, which is why none of the above was caught.
## [0.3.0] - 2026-06-04

### Added
- Click attribution for links that bypass the redirect server. When the OS opens the app directly via an iOS Universal Link or Android App Link, the SDK now tags the `/resolve` call with a `source` (`ios_universal_link` / `android_app_link`) so the backend can count the click that never reached the redirect server.
- `LinkGravityConfig.linkHosts` — an optional allow-list of LinkGravity short-link hosts. When set, incoming `http(s)` links whose host is not in the list are passed straight to `onNavigate` (the host app's router) instead of being resolved. Defaults to empty, which preserves the previous "resolve every link" behavior.
- `LinkGravityConfig.platformOverride` — test/diagnostic seam to force `ios` / `android` attribution behavior; defaults to the real platform.
- `resolveShortCode` (client and `ApiService`) now accept `source`, `cid`, and `fingerprint` parameters, forwarded to `/api/v1/sdk/resolve` as `source`, `cid`, and `fp`.

### Changed
- `processDeepLink` now selects a single click-attribution path to avoid double counting:
  - Deferred deep link matches send neither `source` nor `cid` (the click was already counted on the original web click before install).
  - Links carrying a redirect-server `lgr_cid` marker send it as `cid` so the backend correlates to the existing click instead of creating a new one; the `lgr_cid` parameter is stripped before navigation so it never leaks into the host app's route.
  - Plain `http(s)` Universal/App Links send `source` so the backend counts the bypassed click.
- A device fingerprint is now generated only on the click-counting path (used by the backend's short dedup window), avoiding an unnecessary device-info lookup on other flows.

## [0.2.0] - 2026-05-04

### Added
- Initial beta release of LinkGravity Flutter SDK
- Link management API (create, get, list, update, delete links)
- Deep link handling for Universal Links on iOS and App Links on Android
- Short-code resolution and unified deep link processing for cold start and warm start flows
- Deferred deep linking with Android Play Install Referrer matching and fingerprint fallback, plus iOS fingerprint matching
- Analytics event tracking with batching, manual flushing, offline queueing, and automatic retry
- Attribution APIs for app-to-app attribution, UTM handling, cached install attribution, and user association
- Conversion tracking APIs
- iOS attribution support with ATT / IDFA access and SKAdNetwork conversion updates
- FlutterFlow integration helpers and custom actions
- Comprehensive documentation and README
- Example app demonstrating the SDK features
