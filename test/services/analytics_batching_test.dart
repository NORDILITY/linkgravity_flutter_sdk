// A batch carries one userId, so a flush that spans a login or logout must be split.
// Before this, the whole batch took the userId of its first event: a purchase made
// right after login went out anonymous whenever an earlier event was still queued.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:linkgravity_flutter_sdk/src/services/analytics_service.dart';
import 'package:linkgravity_flutter_sdk/src/services/api_service.dart';
import 'package:linkgravity_flutter_sdk/src/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late StorageService storage;
  late List<Map<String, dynamic>> bodies;

  AnalyticsService service({int? failOnCall}) {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      if (calls == failOnCall) {
        return http.Response(jsonEncode({'error': 'boom'}), 500);
      }
      bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
      return http.Response(jsonEncode({'success': true}), 200);
    });
    return AnalyticsService(
      api: ApiService(
        baseUrl: 'https://api.example.test',
        apiKey: 'pk_live_batching_test',
        client: client,
      ),
      storage: storage,
    );
  }

  /// null -> userA -> userB -> null, two events each.
  Future<void> trackAcrossLogins(AnalyticsService analytics) async {
    await analytics.trackEvent('anon_1');
    await analytics.trackEvent('anon_2');
    await analytics.setUserId('userA');
    await analytics.trackEvent('a_1');
    await analytics.trackEvent('a_2');
    await analytics.setUserId('userB');
    await analytics.trackEvent('b_1');
    await analytics.trackEvent('b_2');
    await analytics.setUserId(null);
    await analytics.trackEvent('anon_3');
    await analytics.trackEvent('anon_4');
  }

  List<String> types(Map<String, dynamic> body) => (body['events'] as List)
      .map((e) => (e as Map<String, dynamic>)['type'] as String)
      .toList();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    storage = StorageService();
    bodies = [];
  });

  test('splits a flush wherever userId changes, in order', () async {
    final analytics = service();
    await trackAcrossLogins(analytics);
    await analytics.flush();

    expect(bodies.map((b) => b['userId']).toList(),
        [null, 'userA', 'userB', null]);
    expect(bodies.map(types).toList(), [
      ['anon_1', 'anon_2'],
      ['a_1', 'a_2'],
      ['b_1', 'b_2'],
      ['anon_3', 'anon_4'],
    ]);
  });

  test('a failed run queues only itself and what follows, not what was sent',
      () async {
    final analytics = service(failOnCall: 3); // the userB run fails
    await trackAcrossLogins(analytics);
    await analytics.flush();

    expect(bodies.map((b) => b['userId']).toList(), [null, 'userA']);
    final queued = await storage.getFailedEvents();
    expect(queued.map((e) => e.name).toList(), ['b_1', 'b_2', 'anon_3', 'anon_4']);
    expect(queued.map((e) => e.userId).toList(),
        ['userB', 'userB', null, null]);
  });

  test('retrying the offline queue splits by userId as well', () async {
    final failing = service(failOnCall: 1);
    await trackAcrossLogins(failing);
    await failing.flush(); // first run fails: everything goes to the queue
    expect(bodies, isEmpty);
    expect(await storage.getFailedEventsCount(), 8);

    final analytics = service();
    await analytics.retryFailedEventsForTest();

    expect(bodies.map((b) => b['userId']).toList(),
        [null, 'userA', 'userB', null]);
    expect(await storage.getFailedEventsCount(), 0);
  });
}
