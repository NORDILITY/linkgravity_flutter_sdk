// Behavioral contract tests for the snippets and claims documented on
// `docs.linkgravity.io` (`guides/deep-linking`, `guides/events-and-conversions`,
// `guides/firebase-dynamic-links`, `guides/flutterflow`).
//
// `docs-site` runs `flutter analyze` against the published package to catch
// signature/compile drift; this suite catches *behavioral* drift inside the SDK
// repo on every PR before publishing.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:linkgravity_flutter_sdk/linkgravity.dart';
import 'package:linkgravity_flutter_sdk/src/services/analytics_service.dart';
import 'package:linkgravity_flutter_sdk/src/services/api_service.dart';
import 'package:linkgravity_flutter_sdk/src/services/deep_link_service.dart';
import 'package:linkgravity_flutter_sdk/src/services/fingerprint_service.dart';
import 'package:linkgravity_flutter_sdk/src/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LinkGravityClient.resetForTesting();
  });

  tearDown(() {
    LinkGravityClient.resetForTesting();
  });

  test('EventType exposes the exact 8 reserved names documented in events-and-conversions', () {
    expect(
      {
        EventType.appInstalled,
        EventType.appOpened,
        EventType.deepLinkOpened,
        EventType.deferredLinkOpened,
        EventType.linkClicked,
        EventType.linkCreated,
        EventType.screenViewed,
        EventType.customEvent,
      },
      {
        'app_installed',
        'app_opened',
        'deep_link_opened',
        'deferred_link_opened',
        'link_clicked',
        'link_created',
        'screen_viewed',
        'custom_event',
      },
    );
  });

  test('docs snippets: createLink, trackEvent, trackConversion, setUserId, currentUTM, setUTM', () async {
    final sentBatches = <Map<String, dynamic>>[];
    Map<String, dynamic>? createBody;

    final mockHttp = MockClient((request) async {
      if (request.url.path == '/api/v1/sdk/links') {
        createBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'link': {
              'id': 'lnk_1',
              'shortCode': 'k9x2m7p',
              'shortUrl': 'https://acme-shop.linkg.io/k9x2m7p',
              'destination': 'https://example.com/product/123',
              'createdAt': '2026-12-06T00:00:00Z',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path == '/api/v1/sdk/events') {
        sentBatches.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(jsonEncode({'success': true}), 200);
      }
      if (request.url.path == '/api/v1/sdk/resolve/summer') {
        return http.Response(
          jsonEncode({
            'success': true,
            'shortCode': 'summer',
            'route': '/product/123',
            'destination': 'https://example.com/product/123',
            'utm': {'source': 'email', 'medium': 'newsletter', 'campaign': 'summer-sale'},
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'success': false}), 404);
    });

    final api = ApiService(
      baseUrl: 'https://api.linkgravity.io',
      apiKey: 'pk_test',
      client: mockHttp,
    );
    final storage = StorageService();
    final deepLink = DeepLinkService();
    final client = LinkGravityClient.forTesting(
      baseUrl: 'https://api.linkgravity.io',
      apiKey: 'pk_test',
      config: LinkGravityConfig(
        linkHosts: const ['acme-shop.linkg.io', 'linkg.io'],
        globalMetadata: const {'env': 'test'},
      ),
      api: api,
      deepLink: deepLink,
      fingerprint: FingerprintService(),
      storage: storage,
      analytics: AnalyticsService(api: api, storage: storage),
    );

    // 1. Deep linking: forwards query params and strips lgr_cid + populates currentUTM
    final navigated = Completer<String>();
    client.handleDeepLinks(
      onNavigate: (target) {
        if (!navigated.isCompleted) navigated.complete(target);
      },
    );
    await client.processDeepLink(
      'https://acme-shop.linkg.io/summer?promo=SAVE20&lgr_cid=ck_99',
    );
    expect(await navigated.future, '/product/123?promo=SAVE20');
    expect(client.currentUTM?.source, 'email');
    expect(client.currentUTM?.campaign, 'summer-sale');

    // 2. Override and clear currentUTM
    client.setUTM(
      const UTMParams(
        source: 'in_app_promo',
        medium: 'banner',
        campaign: 'autumn_launch',
      ),
    );
    expect(client.currentUTM?.source, 'in_app_promo');
    client.setUTM(null);
    expect(client.currentUTM, isNull);

    // 3. createLink (firebase-dynamic-links.mdx snippet)
    final link = await client.createLink(
      LinkParams(
        longUrl: 'https://example.com/product/123',
        title: 'Product 123 share',
        deepLinkConfig: DeepLinkConfig(deepLinkPath: '/product/123'),
        utmParams: const {'source': 'app_share', 'medium': 'referral'},
      ),
    );
    expect(link.shortUrl, 'https://acme-shop.linkg.io/k9x2m7p');
    expect(createBody?['destination'], 'https://example.com/product/123');
    expect(createBody?['path'], '/product/123');
    expect(createBody?['source'], 'app_share');

    // 4. setUserId, trackEvent, trackConversion (revenue flushes immediately), clearUserId
    await client.setUserId('user_42');
    await client.trackEvent('product_viewed', {'product_id': '123', 'category': 'summer'});
    final ok = await client.trackConversion(
      type: 'purchase',
      revenue: 29.99,
      currency: 'EUR',
      transactionId: 'ord-42',
      metadata: const {'plan': 'annual'},
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(ok, isTrue);
    expect(sentBatches, isNotEmpty);
    expect(sentBatches.last['userId'], 'user_42');

    final events = sentBatches
        .expand((b) => (b['events'] as List).cast<Map<String, dynamic>>())
        .toList();
    final purchase = events.firstWhere((e) => e['type'] == 'purchase');
    expect(purchase['revenue'], 29.99);
    expect(purchase['currency'], 'EUR');
    expect(purchase['transactionId'], 'ord-42');
    expect((purchase['properties'] as Map)['env'], 'test');
    expect((purchase['properties'] as Map)['plan'], 'annual');

    await client.clearUserId();
    await client.flushEvents();
    deepLink.dispose();
  });
}
