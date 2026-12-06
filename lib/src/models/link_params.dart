// The deprecated fields below still round-trip through this file's own
// toJson/fromJson until they are removed in 0.7.0.
// ignore_for_file: deprecated_member_use_from_same_package

/// Configuration for deep linking behavior
class DeepLinkConfig {
  /// Ignored. Never sent to the backend, which has no per-link store URL.
  ///
  /// Store URLs are set once per app in the LinkGravity dashboard.
  @Deprecated(
      'Ignored: store URLs are set once per app in the LinkGravity dashboard. '
      'Will be removed in 0.7.0.')
  final String? iosAppStoreUrl;

  /// Ignored. Never sent to the backend, which has no per-link store URL.
  ///
  /// Store URLs are set once per app in the LinkGravity dashboard.
  @Deprecated(
      'Ignored: store URLs are set once per app in the LinkGravity dashboard. '
      'Will be removed in 0.7.0.')
  final String? androidPlayStoreUrl;

  /// Fallback URL if app is not installed
  final String? fallbackUrl;

  /// Deep link path (e.g., "/product/123")
  final String? deepLinkPath;

  /// Ignored. Never sent to the backend, which has no field for per-link
  /// deep link parameters.
  @Deprecated('Ignored: the backend has no field for per-link deep link '
      'parameters. Will be removed in 0.7.0.')
  final Map<String, String>? params;

  /// Ignored. Never sent to the backend, which has no per-link URL scheme.
  ///
  /// The custom URL scheme is set once per app in the LinkGravity dashboard
  /// (and registered in the app, see the README).
  @Deprecated(
      'Ignored: the URL scheme is set once per app in the LinkGravity '
      'dashboard. Will be removed in 0.7.0.')
  final String? customScheme;

  DeepLinkConfig({
    @Deprecated(
        'Ignored: store URLs are set once per app in the LinkGravity dashboard. '
        'Will be removed in 0.7.0.')
    this.iosAppStoreUrl,
    @Deprecated(
        'Ignored: store URLs are set once per app in the LinkGravity dashboard. '
        'Will be removed in 0.7.0.')
    this.androidPlayStoreUrl,
    this.fallbackUrl,
    this.deepLinkPath,
    @Deprecated('Ignored: the backend has no field for per-link deep link '
        'parameters. Will be removed in 0.7.0.')
    this.params,
    @Deprecated(
        'Ignored: the URL scheme is set once per app in the LinkGravity '
        'dashboard. Will be removed in 0.7.0.')
    this.customScheme,
  });

  Map<String, dynamic> toJson() {
    return {
      if (iosAppStoreUrl != null) 'iosAppStoreUrl': iosAppStoreUrl,
      if (androidPlayStoreUrl != null)
        'androidPlayStoreUrl': androidPlayStoreUrl,
      if (fallbackUrl != null) 'fallbackUrl': fallbackUrl,
      if (deepLinkPath != null) 'deepLinkPath': deepLinkPath,
      if (params != null) 'params': params,
      if (customScheme != null) 'customScheme': customScheme,
    };
  }

  factory DeepLinkConfig.fromJson(Map<String, dynamic> json) {
    return DeepLinkConfig(
      iosAppStoreUrl: json['iosAppStoreUrl'] as String?,
      androidPlayStoreUrl: json['androidPlayStoreUrl'] as String?,
      fallbackUrl: json['fallbackUrl'] as String?,
      deepLinkPath: json['deepLinkPath'] as String?,
      params: json['params'] != null
          ? Map<String, String>.from(json['params'] as Map)
          : null,
      customScheme: json['customScheme'] as String?,
    );
  }
}

/// Parameters for creating a new LinkGravity link
class LinkParams {
  /// Original long URL to be shortened
  final String longUrl;

  /// Optional custom short code (must be unique)
  final String? shortCode;

  /// Optional title/description
  final String? title;

  /// When the link becomes active
  final DateTime? startsAt;

  /// When the link expires
  final DateTime? expiresAt;

  /// Ignored. Never sent to the backend, which has no field for link metadata.
  @Deprecated('Ignored: the backend has no field for link metadata. '
      'Will be removed in 0.7.0.')
  final Map<String, dynamic>? metadata;

  /// Deep linking configuration
  final DeepLinkConfig? deepLinkConfig;

  /// Ignored. Never sent to the backend, which has no field for link tags.
  @Deprecated('Ignored: the backend has no field for link tags. '
      'Will be removed in 0.7.0.')
  final List<String>? tags;

  /// Ignored. Never sent to the backend, which has no campaign id on links.
  @Deprecated('Ignored: the backend has no campaign id on links. '
      'Will be removed in 0.7.0.')
  final String? campaignId;

  /// UTM parameters
  final Map<String, String>? utmParams;

  LinkParams({
    required this.longUrl,
    this.shortCode,
    this.title,
    this.startsAt,
    this.expiresAt,
    @Deprecated('Ignored: the backend has no field for link metadata. '
        'Will be removed in 0.7.0.')
    this.metadata,
    this.deepLinkConfig,
    @Deprecated('Ignored: the backend has no field for link tags. '
        'Will be removed in 0.7.0.')
    this.tags,
    @Deprecated('Ignored: the backend has no campaign id on links. '
        'Will be removed in 0.7.0.')
    this.campaignId,
    this.utmParams,
  });

  /// Validate parameters
  bool validate() {
    if (longUrl.isEmpty) return false;

    // `hasAbsolutePath` asks whether the *path* starts with "/", which is false for a bare
    // domain — so https://example.com was rejected as invalid while https://example.com/p
    // passed. What matters is that this is an absolute http(s) URL with a host, which is
    // also what the backend accepts. The old check additionally force-unwrapped
    // `tryParse`, so genuinely malformed input threw instead of returning false.
    final uri = Uri.tryParse(longUrl);
    if (uri == null) return false;
    if (uri.scheme != 'http' && uri.scheme != 'https') return false;
    if (uri.host.isEmpty) return false;

    // Validate custom short code format if provided
    if (shortCode != null) {
      final shortCodeRegex = RegExp(r'^[a-zA-Z0-9_-]{3,20}$');
      if (!shortCodeRegex.hasMatch(shortCode!)) return false;
    }

    // Validate dates
    if (startsAt != null && expiresAt != null) {
      if (startsAt!.isAfter(expiresAt!)) return false;
    }

    return true;
  }

  /// Serialise for `POST /api/v1/sdk/links`.
  ///
  /// The field names here are the backend's, not this class's: it requires `destination`
  /// and flat deep-link paths, while the public API keeps `longUrl` and a nested
  /// [DeepLinkConfig]. They disagreed on every field, so a create request that reached the
  /// route at all was rejected as invalid.
  ///
  /// `projectId` is deliberately absent — the backend resolves it from the API key, which
  /// is the only party that knows which project the key belongs to.
  ///
  /// `metadata`, `tags` and `campaignId` are not sent: no field on the backend stores
  /// them. They were being dropped silently before (Zod strips unknown keys); omitting
  /// them makes that visible rather than implying they persist.
  Map<String, dynamic> toJson() {
    final cfg = deepLinkConfig;
    final utm = utmParams;

    return {
      'destination': longUrl,
      if (shortCode != null) 'shortCode': shortCode,
      if (title != null) 'title': title,
      if (startsAt != null) 'startsAt': startsAt!.toIso8601String(),
      if (expiresAt != null) 'expiresAt': expiresAt!.toIso8601String(),
      if (cfg?.deepLinkPath != null) 'path': cfg!.deepLinkPath,
      if (cfg?.fallbackUrl != null) 'fallbackUrl': cfg!.fallbackUrl,
      if (utm?['source'] != null) 'source': utm!['source'],
      if (utm?['medium'] != null) 'medium': utm!['medium'],
      if (utm?['campaign'] != null) 'campaign': utm!['campaign'],
      if (utm?['term'] != null) 'term': utm!['term'],
      if (utm?['content'] != null) 'content': utm!['content'],
    };
  }

  factory LinkParams.fromJson(Map<String, dynamic> json) {
    return LinkParams(
      longUrl: json['longUrl'] as String,
      shortCode: json['shortCode'] as String?,
      title: json['title'] as String?,
      startsAt: json['startsAt'] != null
          ? DateTime.parse(json['startsAt'] as String)
          : null,
      expiresAt: json['expiresAt'] != null
          ? DateTime.parse(json['expiresAt'] as String)
          : null,
      metadata: json['metadata'] as Map<String, dynamic>?,
      deepLinkConfig: json['deepLinkConfig'] != null
          ? DeepLinkConfig.fromJson(
              json['deepLinkConfig'] as Map<String, dynamic>)
          : null,
      tags:
          json['tags'] != null ? List<String>.from(json['tags'] as List) : null,
      campaignId: json['campaignId'] as String?,
      utmParams: json['utmParams'] != null
          ? Map<String, String>.from(json['utmParams'] as Map)
          : null,
    );
  }

  @override
  String toString() {
    return 'LinkParams(longUrl: $longUrl, shortCode: $shortCode, title: $title)';
  }
}
