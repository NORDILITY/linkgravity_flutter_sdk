// Pins the body of POST /api/v1/sdk/links. The deprecated fields are set on
// purpose, to prove they are not sent.
// ignore_for_file: deprecated_member_use_from_same_package

import 'package:flutter_test/flutter_test.dart';
import 'package:linkgravity_flutter_sdk/linkgravity.dart';

void main() {
  test('toJson sends exactly the fields the backend stores', () {
    final params = LinkParams(
      longUrl: 'https://example.com/p/1',
      shortCode: 'promo',
      title: 'Product',
      startsAt: DateTime.utc(2026, 1, 1),
      expiresAt: DateTime.utc(2026, 2, 1),
      metadata: {'k': 'v'},
      tags: ['a', 'b'],
      campaignId: 'c1',
      deepLinkConfig: DeepLinkConfig(
        deepLinkPath: '/product/1',
        fallbackUrl: 'https://example.com/fallback',
        iosAppStoreUrl: 'https://apps.apple.com/app/id1',
        androidPlayStoreUrl: 'https://play.google.com/store/apps/details?id=x',
        customScheme: 'myapp',
        params: {'ref': 'x'},
      ),
      utmParams: const {
        'source': 's',
        'medium': 'm',
        'campaign': 'c',
        'term': 't',
        'content': 'co',
      },
    );

    expect(params.toJson(), {
      'destination': 'https://example.com/p/1',
      'shortCode': 'promo',
      'title': 'Product',
      'startsAt': '2026-01-01T00:00:00.000Z',
      'expiresAt': '2026-02-01T00:00:00.000Z',
      'path': '/product/1',
      'fallbackUrl': 'https://example.com/fallback',
      'source': 's',
      'medium': 'm',
      'campaign': 'c',
      'term': 't',
      'content': 'co',
    });
  });
}
