import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../models/analytics_event.dart';
import '../models/utm_params.dart';
import 'api_service.dart';
import 'storage_service.dart';
import 'install_referrer_service.dart';
import '../utils/logger.dart';

/// Service for tracking analytics events with batching and offline support
///
/// Automatically attaches UTM parameters to all tracked events for attribution.
class AnalyticsService {
  final ApiService _api;
  final StorageService _storage;
  final InstallReferrerService? _installReferrer;

  /// Queue of events waiting to be sent
  final List<AnalyticsEvent> _eventQueue = [];

  /// Timer for batch flushing
  Timer? _batchTimer;

  /// Batch configuration
  int batchSize;
  Duration batchTimeout;

  /// Whether analytics is enabled
  bool enabled;

  /// Whether offline queueing is enabled
  bool offlineQueueEnabled;

  /// Current session ID
  String? _sessionId;

  /// Current user ID
  String? _userId;

  /// Current device fingerprint
  String? _fingerprint;

  /// 'ios' or 'android', attached to every event.
  ///
  /// The backend reads `properties.platform` to build the platform breakdown. Only the
  /// SDK's own events used to set it, so every event an app tracked itself was filed as
  /// Unknown — the breakdown existed and described nothing.
  String? _platform;

  /// Cached UTM parameters from install (for auto-attachment to events)
  UTMParams? _cachedUTM;

  /// Connectivity checker
  final Connectivity _connectivity = Connectivity();

  /// Whether we're currently online
  bool _isOnline = true;

  /// Subscription to connectivity changes
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  AnalyticsService({
    required ApiService api,
    required StorageService storage,
    InstallReferrerService? installReferrer,
    this.batchSize = 20,
    this.batchTimeout = const Duration(seconds: 30),
    this.enabled = true,
    this.offlineQueueEnabled = true,
  })  : _api = api,
        _storage = storage,
        _installReferrer = installReferrer;

  /// Initialize analytics service
  Future<void> initialize() async {
    LinkGravityLogger.info('Initializing analytics service...');

    // Load cached IDs
    _userId = await _storage.getUserId();
    _fingerprint = await _storage.getFingerprint();

    // Load cached UTM parameters from install (for attribution)
    await _loadCachedUTM();

    // Create new session
    await _startNewSession();

    // Setup connectivity monitoring
    _setupConnectivityMonitoring();

    // Retry failed events from previous sessions
    await _retryFailedEvents();

    LinkGravityLogger.info('Analytics service initialized');
  }

  /// Reload cached install UTM parameters from storage (e.g. after first-launch
  /// Play Install Referrer lookup writes them).
  Future<void> reloadCachedUTM() => _loadCachedUTM();

  /// Load cached UTM parameters from install
  ///
  /// These UTM parameters are automatically attached to all tracked events
  /// for attribution to the original marketing campaign.
  Future<void> _loadCachedUTM() async {
    if (_installReferrer != null) {
      _cachedUTM = await _installReferrer!.getCachedInstallUTM();
      if (_cachedUTM != null && _cachedUTM!.isNotEmpty) {
        LinkGravityLogger.info('Loaded install UTM for attribution: $_cachedUTM');
      }
    }
  }

  /// Start a new session
  Future<void> _startNewSession() async {
    _sessionId = const Uuid().v4();
    await _storage.saveSessionId(_sessionId!);
    LinkGravityLogger.debug('New session started: $_sessionId');
  }

  /// Setup connectivity monitoring
  void _setupConnectivityMonitoring() {
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen(
      (List<ConnectivityResult> results) {
        final wasOffline = !_isOnline;
        _isOnline = results.isNotEmpty &&
            results.any((result) => result != ConnectivityResult.none);

        LinkGravityLogger.debug(
            'Connectivity changed: ${_isOnline ? "online" : "offline"}');

        // If we just came online, retry failed events
        if (wasOffline && _isOnline) {
          LinkGravityLogger.info('Connection restored, retrying failed events');
          _retryFailedEvents();
        }
      },
    );

    // Check initial connectivity
    _connectivity.checkConnectivity().then((results) {
      _isOnline = results.isNotEmpty &&
          results.any((result) => result != ConnectivityResult.none);
      LinkGravityLogger.debug(
          'Initial connectivity: ${_isOnline ? "online" : "offline"}');
    });
  }

  /// Track an analytics event
  ///
  /// Automatically attaches UTM parameters from install for attribution.
  /// UTM parameters are added to event properties under the 'utm' key.
  ///
  /// Example:
  /// ```dart
  /// await analytics.trackEvent('purchase', {'amount': 99.99});
  /// // Event will include: {'amount': 99.99, 'utm': {'source': 'facebook', ...}}
  /// ```
  Future<void> trackEvent(
    String eventName, [
    Map<String, dynamic>? properties,
    double? revenue,
    String? currency,
    String? transactionId,
  ]) async {
    if (!enabled) {
      LinkGravityLogger.debug(
          'Analytics disabled, event not tracked: $eventName');
      return;
    }

    // Merge user properties with auto-attached UTM parameters
    final eventData = <String, dynamic>{
      if (_platform != null) 'platform': _platform,
      // After the caller's own properties, so an explicit platform still wins.
      ...?properties,
      // Auto-attach UTM parameters if available (for attribution)
      if (_cachedUTM != null && _cachedUTM!.isNotEmpty)
        'utm': _cachedUTM!.toJson(),
    };

    final event = AnalyticsEvent(
      id: const Uuid().v4(),
      name: eventName,
      data: eventData,
      timestamp: DateTime.now(),
      userId: _userId,
      sessionId: _sessionId,
      fingerprint: _fingerprint,
      revenue: revenue,
      currency: currency,
      transactionId: transactionId,
    );

    _eventQueue.add(event);
    LinkGravityLogger.debug(
        'Event tracked: $eventName (queue size: ${_eventQueue.length})');

    // Money does not wait for the batch to fill or the 30s timer.
    //
    // Through the queue, not around it. A purchase on its own request can overtake the
    // add_to_cart still sitting in the batch, and out-of-order events corrupt funnel
    // analysis in a way that is very hard to see afterwards. Writing it to the queue first
    // also means it survives the app being killed before the network call.
    if (revenue != null) {
      unawaited(flush());
      return;
    }

    // Deliberately not awaited. This used to `await flush()`, so one call in every
    // batchSize blocked on an HTTP round trip — and `trackEvent` is routinely called from
    // an onPressed handler, where that shows up as a frozen tap on a bad connection.
    //
    // Safe because flush() copies and clears _eventQueue before its first await, so a
    // concurrent trackEvent cannot re-send this batch. Delivery failures were already
    // invisible to the caller (flush swallows them into the offline queue), so nothing is
    // lost by not waiting. dispose() still awaits a final flush.
    if (_eventQueue.length >= batchSize) {
      unawaited(flush());
    } else {
      _scheduleBatchFlush();
    }
  }

  /// Set the device platform, attached to every subsequent event.
  set platform(String? value) => _platform = value;

  /// Set user ID for attribution
  Future<void> setUserId(String? userId) async {
    _userId = userId;
    if (userId != null) {
      await _storage.saveUserId(userId);
      LinkGravityLogger.info('User ID set: $userId');
    } else {
      await _storage.clearUserId();
      LinkGravityLogger.info('User ID cleared');
    }
  }

  /// Set device fingerprint
  void setFingerprint(String fingerprint) {
    _fingerprint = fingerprint;
    LinkGravityLogger.debug('Fingerprint set');
  }

  /// Manually flush event queue
  Future<void> flush() async {
    _batchTimer?.cancel();

    if (_eventQueue.isEmpty) {
      LinkGravityLogger.debug('Event queue is empty, nothing to flush');
      return;
    }

    final events = List<AnalyticsEvent>.from(_eventQueue);
    _eventQueue.clear();

    LinkGravityLogger.info('Flushing ${events.length} events...');

    final attribution = await _batchAttribution();

    final List<AnalyticsEvent> unsent;
    if (_isOnline) {
      unsent = await _sendByUser(
        events,
        deviceId: attribution.deviceId,
        linkId: attribution.linkId,
      );
    } else {
      LinkGravityLogger.error(
          'Failed to send events batch', Exception('No internet connection'));
      unsent = events;
    }

    if (unsent.isEmpty) {
      await _storage.saveLastEventSync();
      LinkGravityLogger.info('Successfully sent ${events.length} events');
      return;
    }

    // Store failed events for retry if offline queue is enabled
    if (offlineQueueEnabled) {
      await _storage.saveFailedEvents(unsent);
      LinkGravityLogger.info('Saved ${unsent.length} events to offline queue');
    } else {
      LinkGravityLogger.warning(
          'Offline queue disabled, ${unsent.length} events lost');
    }
  }

  /// Sends [events] as one POST per run of consecutive events that share a `userId`,
  /// and returns the events that were not sent (empty when everything went out).
  ///
  /// The backend reads `userId` once per batch, and `sendBatch` used to take it from
  /// the first event. A batch that began before `setUserId` therefore carried no user
  /// at all, so a purchase made right after login arrived anonymous. Splitting at each
  /// change keeps pre-login events anonymous, post-login events attributed, and
  /// post-logout events anonymous again. Order is preserved.
  ///
  /// Sending stops at the first failed run: the runs before it were delivered and must
  /// not be queued again, or a retry would count them twice.
  Future<List<AnalyticsEvent>> _sendByUser(
    List<AnalyticsEvent> events, {
    String? deviceId,
    String? linkId,
  }) async {
    var start = 0;
    while (start < events.length) {
      final userId = events[start].userId;
      var end = start + 1;
      while (end < events.length && events[end].userId == userId) {
        end++;
      }
      try {
        await _api.sendBatch(
          events.sublist(start, end),
          deviceId: deviceId,
          linkId: linkId,
        );
      } catch (e) {
        LinkGravityLogger.error('Failed to send events batch', e);
        return events.sublist(start);
      }
      start = end;
    }
    return const [];
  }

  /// Schedule automatic batch flush
  void _scheduleBatchFlush() {
    _batchTimer?.cancel();
    _batchTimer = Timer(batchTimeout, () {
      LinkGravityLogger.debug('Batch timeout reached, flushing events');
      flush();
    });
  }

  /// Device and link for a batch — one lookup, since every event in it came from the
  /// same device.
  ///
  /// The backend can recover both from `deviceId` alone, but sending the stored link
  /// keeps last-touch correct when the app has opened a newer link than the one it was
  /// installed from.
  Future<({String? deviceId, String? linkId})> _batchAttribution() async {
    try {
      return (
        deviceId: await _storage.getDeviceId(),
        linkId: (await _storage.getAttribution())?.linkId,
      );
    } catch (e) {
      LinkGravityLogger.debug('No stored attribution for this batch: $e');
      return (deviceId: null, linkId: null);
    }
  }

  /// Drain the offline queue. Normally called from `initialize()` and on reconnect;
  /// exposed so the retry path can be tested without a connectivity plugin.
  @visibleForTesting
  Future<void> retryFailedEventsForTest() => _retryFailedEvents();

  /// Retry failed events from storage
  Future<void> _retryFailedEvents() async {
    if (!offlineQueueEnabled) return;

    final failed = await _storage.getFailedEvents();
    if (failed.isEmpty) return;

    LinkGravityLogger.info('Retrying ${failed.length} failed events...');

    try {
      if (_isOnline) {
        // Same attribution as a live batch. Without this, every event that ever went
        // through the offline queue arrived unattributed — the exact failure this
        // release exists to fix, surviving in the one path that is hardest to notice.
        final attribution = await _batchAttribution();
        final unsent = await _sendByUser(
          failed,
          deviceId: attribution.deviceId,
          linkId: attribution.linkId,
        );
        if (unsent.length == failed.length) {
          // Nothing went out; the queue is unchanged.
          return;
        }
        // Some runs were delivered: keep only the rest, so they aren't sent twice.
        await _storage.clearFailedEvents();
        if (unsent.isNotEmpty) {
          await _storage.saveFailedEvents(unsent);
        }
        LinkGravityLogger.info(
            'Sent ${failed.length - unsent.length} of ${failed.length} failed events');
      } else {
        LinkGravityLogger.debug('Still offline, failed events remain queued');
      }
    } catch (e) {
      LinkGravityLogger.error('Failed to retry events', e);
      // Events remain in storage for next retry
    }
  }

  /// Get failed events count
  Future<int> getFailedEventsCount() async {
    return await _storage.getFailedEventsCount();
  }

  /// Clear all failed events
  Future<void> clearFailedEvents() async {
    await _storage.clearFailedEvents();
    LinkGravityLogger.info('Cleared all failed events');
  }

  /// Get current session ID
  String? get sessionId => _sessionId;

  /// Get current user ID
  String? get userId => _userId;

  /// Get cached UTM parameters
  ///
  /// Returns the UTM parameters that are being auto-attached to all events.
  UTMParams? get cachedUTM => _cachedUTM;

  /// Manually set UTM parameters for attribution
  ///
  /// This overrides the automatically loaded install UTM.
  /// Use this if you want to attribute events to a different campaign
  /// than the original install source.
  ///
  /// Pass null to clear UTM attribution.
  ///
  /// Example:
  /// ```dart
  /// // Set custom UTM for this session
  /// analytics.setUTM(UTMParams(
  ///   source: 'email',
  ///   campaign: 'reactivation-2024',
  /// ));
  ///
  /// // Clear UTM attribution
  /// analytics.setUTM(null);
  /// ```
  void setUTM(UTMParams? utm) {
    _cachedUTM = utm;
    if (utm != null && utm.isNotEmpty) {
      LinkGravityLogger.info('UTM attribution set: $utm');
    } else {
      LinkGravityLogger.info('UTM attribution cleared');
    }
  }

  /// Dispose resources
  Future<void> dispose() async {
    _batchTimer?.cancel();
    _connectivitySubscription?.cancel();

    // Flush remaining events
    if (_eventQueue.isNotEmpty) {
      await flush();
    }

    LinkGravityLogger.debug('AnalyticsService disposed');
  }
}
