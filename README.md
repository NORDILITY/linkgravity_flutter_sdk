# LinkGravity Flutter SDK

[![Pub Version](https://img.shields.io/pub/v/linkgravity_flutter_sdk)](https://pub.dev/packages/linkgravity_flutter_sdk)
[![License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A Flutter SDK for deferred deep linking, link management, and attribution. Works with any navigation system including [FlutterFlow](https://www.flutterflow.io/).

FlutterFlow: see https://docs.linkgravity.io/guides/flutterflow

## Installation

```yaml
dependencies:
  linkgravity_flutter_sdk: ^0.6.1
```

```bash
flutter pub get
```

## Quick Start

### Prerequisite

Your app needs to be created in Google Play Console and or the apple app store (they do not have to be released yet), to get keys for the respective OS to verify the links.
iOS see [setup universal links](https://docs.flutter.dev/cookbook/navigation/set-up-universal-links)
Android see [setup app links](https://docs.flutter.dev/cookbook/navigation/set-up-app-links).

For Android you do not need to have the App in Console, you can test with this workaround: go to the app settings of your App -> open by default -> add link -> choose the link gravity link schema.

### 1. Initialize 

```dart
import 'package:linkgravity_flutter_sdk/linkgravity.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await LinkGravityClient.initialize(
    baseUrl: 'https://api.linkgravity.io',
    iosApiKey: 'your-ios-api-key',
    androidApiKey: 'your-android-api-key',
  );

  runApp(const MyApp());
}
```

get the `baseUrl` and platform-specific API keys from your [LinkGravity](https://linkgravity.io/) project. You can also use a single universal `apiKey` instead of platform-specific keys (if you target only one mobile OS).

### 2. Handle Deep Links

The SDK resolves short codes automatically and delivers the final route through a callback.

```dart
// In main() after initialize(), or your root widget
LinkGravityClient.instance.handleDeepLinks(
  onNavigate: (target) {
    if (target.startsWith('http')) {
      // A link without an in-app route arrives as its web destination.
      // launchUrl comes from the url_launcher package.
      launchUrl(Uri.parse(target), mode: LaunchMode.externalApplication);
    } else {
      // target is the resolved route, e.g. "/product/123?ref=campaign"
      router.go(target);
    }
  },
);
```

If the short code is unknown or the device is offline, `onNavigate` receives the raw path instead (e.g. `/summer`), so your router needs a fallback for unknown routes.

### 3. Deferred Deep Linking

Deferred deep linking works **automatically on first app launch** — no extra code required. The SDK:

- **Android**: Uses the Google Play Install Referrer for installs from Google Play (exact, up to 90 days), with best-effort matching for other installs.
- **iOS**: Best-effort matching. A match is made within 24 hours when the network address matches, or within 30 minutes when it doesn't (iCloud Private Relay, VPN, Wi-Fi ↔ mobile data).

The matched deep link flows through the same `handleDeepLinks` callback you set up above.

## Create & Manage Links

```dart
// Create a link
final link = await LinkGravityClient.instance.createLink(
  LinkParams(
    longUrl: 'https://example.com/product/123',
    title: 'Amazing Product',
    deepLinkConfig: DeepLinkConfig(
      deepLinkPath: '/product/123',
    ),
  ),
);
print('Short URL: ${link.shortUrl}');

// Other operations
// Links are managed from the LinkGravity dashboard. The SDK creates them; it does not
// list, edit or delete them — see the note in the API reference below.
```

## Track Events

```dart
// Custom events
await LinkGravityClient.instance.trackEvent('product_viewed', {
  'productId': '123',
  'category': 'electronics',
});

// Conversions — an event that carries money
await LinkGravityClient.instance.trackConversion(
  type: 'purchase',
  revenue: 29.99,
  currency: 'EUR',       // required when there is revenue; never guessed
  // Pass the store's order id for anything with revenue. Mobile networks drop, SDKs
  // retry, and without this the same purchase is counted once per retry.
  transactionId: order.id,
);

// Conversions without money are fine — no revenue, no currency, nothing invented.
await LinkGravityClient.instance.trackConversion(type: 'signup');
```

Events are batched and sent automatically. If the device is offline, events are queued and sent when connectivity returns.

Attribution is handled for you: batches carry this device's id, so the backend ties events and conversions to the link that brought the user in. There is nothing to pass and no way to override it — the same as Branch and AppsFlyer.

## Platform Setup

Deep links require platform-specific configuration:


**Android configuration**

1. Navigate to android/app/src/main/AndroidManifest.xml file.

2. Add the following metadata tag and intent filter inside the <activity> tag with .MainActivity.

Replace `{your_project_subdomain}` with your LinkGravity subdomain.

The package name is the `applicationId` in `build.gradle.kts` (Kotlin DSL) or `build.gradle` (Groovy).

```xml
<meta-data android:name="flutter_deeplinking_enabled" android:value="false" />

<intent-filter android:autoVerify="true">
    <action android:name="android.intent.action.VIEW" />
    <category android:name="android.intent.category.DEFAULT" />
    <category android:name="android.intent.category.BROWSABLE" />
    <data android:scheme="https" android:host="{your_project_subdomain}.linkg.io" />
</intent-filter>
```

The metadata tag turns off Flutter's own deep linking (on by default since Flutter 3.27). The SDK receives links through `app_links`, and with Flutter's handling also on, your router gets `/<shortCode>` and navigates before the SDK has resolved it.

To test deep links in Android emulator without having sha256 fingerprint of you apk, configure your app in the emulator to accept external links.

**iOS configuration**

1. Open the ios/Runner/Runner.entitlements XML file in your preferred editor.

2. Add an associated domain inside the <dict> tag.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.developer.associated-domains</key>
  <array>
    <string>applinks:{your_project_subdomain}.linkg.io</string>
  </array>
</dict>
</plist>
```

3. In `ios/Runner/Info.plist`, turn off Flutter's own deep linking inside the top-level `<dict>`:

```xml
<key>FlutterDeepLinkingEnabled</key>
<false/>
```

The SDK receives links through `app_links`. With Flutter's handling also on (the default since Flutter 3.27), your router gets `/<shortCode>` and navigates before the SDK has resolved it.

### Custom URL scheme (in-app browsers)

In-app browsers (Instagram, Facebook, etc.) often don't open Universal Links or App Links. LinkGravity then falls back to the custom URL scheme set in the LinkGravity app panel. That scheme must also be registered in your app.

**iOS** (`ios/Runner/Info.plist`):

```xml
<key>CFBundleURLTypes</key>
<array>
  <dict>
    <key>CFBundleURLSchemes</key>
    <array>
      <string>yourscheme</string>
    </array>
  </dict>
</array>
```

**Android** (`AndroidManifest.xml`, a separate intent filter inside the same `<activity>`, without `autoVerify`):

```xml
<intent-filter>
    <action android:name="android.intent.action.VIEW" />
    <category android:name="android.intent.category.DEFAULT" />
    <category android:name="android.intent.category.BROWSABLE" />
    <data android:scheme="yourscheme" />
</intent-filter>
```

### iOS privacy

The plugin ships a privacy manifest (`PrivacyInfo.xcprivacy`) that Xcode merges into your app's privacy report. By default it declares two collected data types, both **not linked** to the user's identity and **not used for tracking**:

- **Device ID**: for app functionality (deferred deep link matching) and analytics.
- **Product interaction**: the events the SDK sends, for analytics.

Some optional APIs collect more. If your app calls them, declare that data in your own App Store Connect privacy disclosures:

- `setUserId`: your user id is sent with every event, so that data becomes linked to the user.
- `trackConversion` with `revenue`: purchase history.
- `requestTrackingAuthorization` / `getIDFA`: the advertising identifier, which counts as tracking. Your app also needs an `NSUserTrackingUsageDescription` in `Info.plist`.

## Configuration

```dart
await LinkGravityClient.initialize(
  baseUrl: 'https://api.linkgravity.io',
  iosApiKey: 'your-ios-api-key',
  androidApiKey: 'your-android-api-key',
  config: LinkGravityConfig(
    enableDeepLinking: true,          // Deep link handling (default: true)
    enableAnalytics: true,            // Event tracking (default: true)
    enableOfflineQueue: true,         // Queue events when offline (default: true)
    logLevel: LogLevel.info,          // none | error | warning | info | debug | verbose
    batchSize: 20,                    // Events per batch (1-100)
    batchTimeout: Duration(seconds: 30),
    requestTimeout: Duration(seconds: 30),
    linkHosts: ['{your_project_subdomain}.linkg.io'], // Hosts treated as LinkGravity links (default: all http(s) links)
    globalMetadata: {'appFlavor': 'prod'}, // Added to every tracked event (default: none)
    debugSimulateFirstLaunch: false,  // Re-run the deferred link lookup on every launch (default: false)
  ),
);
```

- **`linkHosts`**: when the list is empty, every incoming http(s) link is sent to `/resolve`. If your app also opens links on other domains, list your LinkGravity host(s) here. Links on any other host are then passed straight to `onNavigate` for your router to handle.
- **`debugSimulateFirstLaunch`**: lets you test deferred deep links without installing from the store. Every app start then behaves like a first launch. **Never ship this enabled**: each launch queries the backend and counts against your API limits.

## API Reference

### Link Management

| Method | Description |
|--------|-------------|
| `createLink(LinkParams)` | Create a short link |

Reading, editing and deleting links is deliberately not part of the SDK. The key an app
ships with is a **public** key, extractable from the binary, so it can create links but
must not be able to enumerate, rewrite or delete a project's existing ones. Use the
dashboard for that.

### Deep Linking

| Method | Description |
|--------|-------------|
| `handleDeepLinks({onNavigate})` | Unified callback for regular and deferred deep links |
| `onDeepLink` | Stream of raw links delivered by the OS |
| `initialDeepLink` | Raw link string that launched the app (cold start) |
| `resolveShortCode(String, {platform, source, cid, fingerprint})` | Resolve a short code to its target route. `handleDeepLinks` already calls this for you |

### Analytics & Attribution

| Method | Description |
|--------|-------------|
| `trackEvent(String, Map?)` | Track a custom event |
| `trackConversion({type, revenue, currency, transactionId, metadata})` | Track a conversion. `currency` is required whenever `revenue` is set (including `0`); `transactionId` makes retries idempotent. Returns `true` when queued |
| `flushEvents()` | Flush pending event batch |
| `getAttribution()` | Get attribution data for this device |
| `setUserId(String)` | Associate events with a user |
| `clearUserId()` | Clear user association |
| `currentUTM` | Active UTM parameters cached for this session |
| `setUTM(UTMParams?)` | Override (or clear with `null`) UTM attribution |
| `getInstallReferrerUTM()` | Get UTM from Android Install Referrer |

## Troubleshooting

**Deep links not opening the app?**
Verify your App Links (Android) or Universal Links (iOS) configuration. Test with `adb shell am start -a android.intent.action.VIEW -d "https://{your_project_subdomain}.linkg.io/test"` on Android.

**Deferred deep link not found after install?**
On Android, the app must be installed from the Play Store (not sideloaded) for the Install Referrer to work. On iOS, fingerprint matching can be affected by VPNs or shared networks.

**Events not appearing?**
Check that `enableAnalytics: true` (default) is set. Events are batched — call `flushEvents()` to send immediately, or wait for the batch timeout.

## Contributing

Contributions are welcome! Please:

1. Fork the repository
2. Create a feature branch (`git checkout -b feature/my-feature`)
3. Commit your changes (`git commit -m 'Add my feature'`)
4. Push to the branch (`git push origin feature/my-feature`)
5. Open a Pull Request

Run tests before submitting:

```bash
flutter test
flutter analyze
```

### Release

1. Update `pubspec.yaml`, `ios/linkgravity_flutter_sdk.podspec`, `CHANGELOG.md`, and the install line in this `README.md`.
2. Run `flutter test && flutter analyze` and `dart pub publish --dry-run`.
3. Run `dart pub publish`.

## License

MIT License — see [LICENSE](LICENSE) for details.
