# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**LinkGravity Flutter SDK** - A Flutter plugin for deferred deep linking, link generation, and app-to-app attribution. The SDK is designed to be fully compatible with FlutterFlow while maintaining standard Flutter best practices.

**Key Capabilities:**
- **Deferred Deep Linking**: Android (exact via Play Install Referrer for Google Play installs, best-effort otherwise), iOS (best-effort fingerprint matching). No accuracy figures: nothing measures them, so don't put percentages in docs
- **Link Creation**: Create LinkGravity short links (`createLink`). Retrieval and
  mutation were removed in 0.4.0 — those routes are session-authenticated, so the public
  key an app ships with could never pass
- **Deep Link Handling**: Universal Links (iOS) and App Links (Android)
- **Analytics & Attribution**: Event tracking, conversion tracking, and offline queue
- **FlutterFlow Integration**: Documented custom actions at https://docs.linkgravity.io/guides/flutterflow (no code under `lib/flutterflow/`)

## Development Commands

### Testing
```bash
# Run all tests
flutter test

# Run specific test file
flutter test test/services/deferred_deep_link_service_test.dart

# Run tests with coverage
flutter test --coverage
```

### Linting and Analysis
```bash
# Run static analysis
flutter analyze

# Check for linting issues
dart analyze
```

### Building
```bash
# Get dependencies
flutter pub get

# Run code generation (for mockito, if needed)
flutter pub run build_runner build
```

### Example App
```bash
cd example
flutter pub get
flutter run
```

## Architecture

### Core Components

**LinkGravityClient** ([lib/src/linkgravity_client.dart](lib/src/linkgravity_client.dart))
- Singleton main client that orchestrates all SDK functionality
- Manages initialization, service lifecycle, and the `handleDeepLinks(onNavigate:)` callback
- Provides public API for link management, event tracking, and deep linking

**Config** ([lib/src/linkgravity_config.dart](lib/src/linkgravity_config.dart))
- `LinkGravityConfig` - feature flags (analytics, deep linking) and `LogLevel`

**Service Layer** ([lib/src/services/](lib/src/services/))
- `api_service.dart` - HTTP client wrapper with authentication (uses `Authorization: Bearer` header)
- `deferred_deep_link_service.dart` - Orchestrates deferred deep link matching (referrer-first on Android, fingerprint fallback)
- `install_referrer_service.dart` - Android Play Install Referrer integration via platform channel
- `deep_link_service.dart` - Handles incoming Universal/App Links via `app_links` package
- `fingerprint_service.dart` - Device fingerprinting for probabilistic matching (iOS and Android fallback)
- `analytics_service.dart` - Event batching, offline queue, and retry logic
- `storage_service.dart` - Persistent storage via `shared_preferences`
- `skadnetwork_service.dart` - iOS SKAdNetwork conversion value updates (via platform channel)
- `idfa_service.dart` - iOS App Tracking Transparency (ATT) authorization and IDFA access (via platform channel)

**Model Layer** ([lib/src/models/](lib/src/models/))
- `link.dart`, `link_params.dart` - Link create/update payloads and responses
- `analytics_event.dart` - Tracked event types and payloads
- `attribution.dart` - Attribution metadata
- `utm_params.dart` - UTM parameter parsing/serialization
- `deep_link_match.dart` - Probabilistic match result (confidence/score)
- `deferred_link_response.dart` - Wraps deferred link results with match method metadata

**Utilities** ([lib/src/utils/](lib/src/utils/))
- `logger.dart` - `LinkGravityLogger`, `LogLevel`, `LogObserver`
- `validators.dart` - Input validation helpers

### Platform Integration

**Android Native** ([android/src/main/kotlin/](android/src/main/kotlin/))
- `LinkGravityFlutterSdkPlugin.kt` - Flutter plugin registration
- `InstallReferrerHandler.kt` - Play Install Referrer API integration (exact matching for Google Play installs)
- Requires `com.android.installreferrer:installreferrer:2.2` dependency

**iOS Native** ([ios/Classes/](ios/Classes/))
- `LinkGravityFlutterSdkPlugin.swift` - Flutter plugin registration and method-channel router for SKAdNetwork + ATT calls
- `SKAdNetworkService.swift` - SKAdNetwork conversion value handling (iOS 14+, postback API on iOS 16.1+)
- `ATTService.swift` - App Tracking Transparency authorization and IDFA retrieval (iOS 14+)
- Fingerprint matching is handled in the Dart layer (no iOS native code involved)

### Deferred Deep Linking Strategy

The SDK automatically selects the best matching method:

1. **Android**: Try Play Install Referrer first (deterministic), fall back to fingerprint if unavailable
2. **iOS**: Always use fingerprint matching (probabilistic)

The `DeferredDeepLinkService` includes retry logic with exponential backoff (3 attempts max: 2s, 4s intervals) and does NOT retry on 404/400 errors.

## FlutterFlow Specifics

The FlutterFlow custom actions live in the docs, not in this package:
https://docs.linkgravity.io/guides/flutterflow. They call the SDK's public API directly.
`lib/flutterflow/` was removed in 0.6.1; don't add FlutterFlow-specific code back under
`lib/`. Every file there is a public library that apps can import, so it has to be kept
working and compatible.

## Important Implementation Details

### Authentication
The SDK uses `Authorization: Bearer <apiKey>` header format (not `X-API-Key`).

### Analytics Ingest (0.5.0)
Event batches go to `POST /api/v1/sdk/events`, **not** `/api/v1/events` (`410 Gone`). A batch must carry `deviceId` (and
`linkId` when known): the backend scopes events by project and attributes them from these,
and a batch without them lands unattributed and invisible to the dashboard, with no error
on either side. That was the state of every release before 0.5.0.

`trackConversion` is a wrapper over `trackEvent`: a purchase is an event carrying `revenue`,
`currency` and `transactionId`. There is no conversions endpoint. Give it a `transactionId`
whenever revenue is involved — retries are routine on mobile and the backend deduplicates on
that key, so without it the same purchase counts once per retry.

`currency` is never defaulted and never guessed. It is required when `revenue > 0`, and the
call is refused otherwise; a non-monetary conversion stores neither field. The backend
rejects half the pair, at the schema and at a database constraint.

`AnalyticsService.trackEvent` queues; it does not send. Delivery happens in `flush()`,
which never surfaces failures to the caller (they go to the offline queue), so a silent
zero in the dashboard is indistinguishable from an app that never fired an event. The
flush at `batchSize` is deliberately not awaited — see the comment there before changing it.

### API Response Parsing
Backend wraps deferred link responses in `{ success: bool, match: {...} }` on iOS and `{ success: bool, deepLinkData: {...}, linkId, ... }` on Android. `DeferredLinkResponse.fromJson` handles both formats (and a flat fallback) for backward compatibility.

### Deep Link Navigation
Apps register a single navigation callback via `LinkGravityClient.instance.handleDeepLinks(onNavigate: (path) => ...)`. The SDK resolves shortCodes through `/api/v1/sdk/resolve/<shortCode>` and calls `onNavigate` with the resolved route (plus any incoming query params). Pre-resolved deferred links skip `/resolve` and are passed straight through.

### Dart Version Compatibility
- Dart SDK: `>=3.0.0 <4.0.0`
- Compatible with Dart 3.8.1 (used by FlutterFlow)
- Flutter: `>=3.10.0`

### Package Structure
This is a Flutter plugin package with:
- Platform channels for Android (Play Install Referrer) and iOS (SKAdNetwork + ATT)
- Public API exposed through [lib/linkgravity.dart](lib/linkgravity.dart)

## Key Documentation Files

- [README.md](README.md) - Main SDK documentation and API reference
- [CHANGELOG.md](CHANGELOG.md) - Version history and breaking changes
- [FlutterFlow guide](https://docs.linkgravity.io/guides/flutterflow) - FlutterFlow custom actions (external docs)

## Common Patterns

### Adding a New Service Method
1. Add method to the appropriate service in `lib/src/services/`
2. Expose through LinkGravityClient in [lib/src/linkgravity_client.dart](lib/src/linkgravity_client.dart)
3. Export in [lib/linkgravity.dart](lib/linkgravity.dart) if public API
4. Add unit tests in [test/services/](test/services/)

### Adding a New Model
1. Create model file in [lib/src/models/](lib/src/models/)
2. Include `fromJson()`, `toJson()`, and `copyWith()` methods
3. Export in [lib/linkgravity.dart](lib/linkgravity.dart) if public API
4. Add unit tests in [test/models/](test/models/)

### Working with Platform Channels
- Android: Modify [android/src/main/kotlin/](android/src/main/kotlin/) Kotlin files
- iOS: Modify [ios/Classes/](ios/Classes/) Swift files (e.g. add a new method case in `LinkGravityFlutterSdkPlugin.swift`)
- Dart interface: [lib/linkgravity_flutter_sdk_platform_interface.dart](lib/linkgravity_flutter_sdk_platform_interface.dart)
- Method channel: [lib/linkgravity_flutter_sdk_method_channel.dart](lib/linkgravity_flutter_sdk_method_channel.dart)

### Release Checklist
- Keep `pubspec.yaml` and `ios/linkgravity_flutter_sdk.podspec` versions in sync.
- Run `flutter test`, `flutter analyze`, and `dart pub publish --dry-run` before publishing.
- After `dart pub publish`, update the `^x.y.z` install lines in `linkgravity/docs-site/content/docs/` (checked by `npm run check-sdk-version`).