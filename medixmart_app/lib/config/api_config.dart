import 'package:flutter/foundation.dart'
    show
        TargetPlatform,
        defaultTargetPlatform,
        kIsWeb,
        kReleaseMode,
        visibleForTesting;
import '../models/api_exception.dart';

/// Multi-platform backend API host resolver and transport security policy for
/// Medixmart Plus.
///
/// - **Development:** Defaults to `127.0.0.1:3000` (Windows), `10.0.2.2:3000`
///   (Android emulator), or `localhost:3000` (Web).
/// - **Production Android (`kReleaseMode`):** Never falls back to `10.0.2.2`.
///   Uses the build-time `MEDIXMART_API_HOST` when supplied, or triggers
///   first-run server setup on Login when no host is configured. Enforces HTTPS
///   by default and allows cleartext HTTP only for the explicitly approved
///   pharmacy host (`MEDIXMART_APPROVED_HTTP_HOST` or an `http://`
///   `MEDIXMART_API_HOST`).
class ApiConfig {
  static const int defaultPort = 3000;

  static const Set<String> _emulatorAndLoopbackHosts = {
    '10.0.2.2',
    '127.0.0.1',
    'localhost',
    '::1',
    '0.0.0.0',
  };

  /// Optional compile-time default host supplied by release build scripts via
  /// `--dart-define=MEDIXMART_API_HOST=192.168.1.100:3000` or
  /// `--dart-define=MEDIXMART_API_HOST=https://pharmacy.medixmart.lk`.
  static const String configuredDefaultHost = String.fromEnvironment(
    'MEDIXMART_API_HOST',
    defaultValue: '',
  );

  /// Optional compile-time approved cleartext HTTP host supplied by Android
  /// release builds via `--dart-define=MEDIXMART_APPROVED_HTTP_HOST=192.168.1.100`.
  /// Empty for HTTPS-only builds.
  static const String approvedCleartextHost = String.fromEnvironment(
    'MEDIXMART_APPROVED_HTTP_HOST',
    defaultValue: '',
  );

  /// Optional runtime host IP or full URL override persisted in secure storage.
  static String customHost = '';

  @visibleForTesting
  static bool? debugIsReleaseModeOverride;

  @visibleForTesting
  static TargetPlatform? debugTargetPlatformOverride;

  @visibleForTesting
  static String? debugConfiguredDefaultHostOverride;

  @visibleForTesting
  static String? debugApprovedCleartextHostOverride;

  @visibleForTesting
  static void resetDebugOverrides() {
    debugIsReleaseModeOverride = null;
    debugTargetPlatformOverride = null;
    debugConfiguredDefaultHostOverride = null;
    debugApprovedCleartextHostOverride = null;
  }

  static bool get _effectiveIsRelease =>
      debugIsReleaseModeOverride ?? kReleaseMode;

  static TargetPlatform get _effectivePlatform =>
      debugTargetPlatformOverride ?? defaultTargetPlatform;

  static String get _effectiveConfiguredDefaultHost =>
      (debugConfiguredDefaultHostOverride ?? configuredDefaultHost).trim();

  static String get effectiveApprovedCleartextHost {
    final explicit =
        (debugApprovedCleartextHostOverride ?? approvedCleartextHost).trim();
    if (explicit.isNotEmpty) {
      return explicit.toLowerCase();
    }
    return _extractApprovedHttpHost(_effectiveConfiguredDefaultHost);
  }

  static bool _isAndroidRelease({
    required bool isRelease,
    required TargetPlatform platform,
  }) {
    return !kIsWeb && isRelease && platform == TargetPlatform.android;
  }

  static List<int>? _tryParseIpv4Octets(String host) {
    if (!RegExp(r'^[0-9.]+$').hasMatch(host)) return null;
    final parts = host.split('.');
    if (parts.length != 4) return null;
    final octets = <int>[];
    for (final part in parts) {
      if (part.isEmpty || part.length > 3) return null;
      final octet = int.tryParse(part);
      if (octet == null || octet < 0 || octet > 255) return null;
      octets.add(octet);
    }
    return octets;
  }

  static bool isEmulatorOrLoopbackHost(String host) {
    final normalized = host.trim().toLowerCase();
    if (_emulatorAndLoopbackHosts.contains(normalized)) {
      return true;
    }
    final ipv4Octets = _tryParseIpv4Octets(normalized);
    return ipv4Octets != null && ipv4Octets[0] == 127;
  }

  static String _extractApprovedHttpHost(String rawHost) {
    final trimmed = rawHost.trim();
    if (trimmed.isEmpty) return '';
    final candidate =
        trimmed.startsWith('http://') || trimmed.startsWith('https://')
            ? trimmed
            : 'http://$trimmed';
    final uri = Uri.tryParse(candidate);
    if (uri == null || uri.scheme != 'http' || uri.host.isEmpty) {
      return '';
    }
    if (!_isValidHostLiteral(uri.host) || isEmulatorOrLoopbackHost(uri.host)) {
      return '';
    }
    return uri.host.toLowerCase();
  }

  /// Whether a valid compile-time pharmacy server host was baked into this build.
  static bool get hasConfiguredDefaultHost {
    final host = _effectiveConfiguredDefaultHost;
    if (host.isEmpty) return false;
    return validateHostInput(
          host,
          allowEmpty: false,
          approvedCleartextHostOverride: _extractApprovedHttpHost(host),
        ) ==
        null;
  }

  /// Whether this build has an active default API endpoint when [customHost]
  /// is empty. Returns `false` on production Android builds with no baked-in
  /// pharmacy host so the app never silently falls back to `10.0.2.2`.
  static bool get hasPlatformDefault =>
      !_isAndroidRelease(
        isRelease: _effectiveIsRelease,
        platform: _effectivePlatform,
      ) ||
      hasConfiguredDefaultHost;

  /// Whether the user must configure a pharmacy server address before login.
  static bool get needsServerSetup =>
      !hasPlatformDefault && customHost.trim().isEmpty;

  /// Unconfigured platform fallback API base URL (used in development and on
  /// Windows/Web desktop).
  static String get platformDefaultBaseUrl {
    if (kIsWeb) {
      return 'http://localhost:$defaultPort/api';
    }

    if (_effectivePlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:$defaultPort/api';
    }

    return 'http://127.0.0.1:$defaultPort/api';
  }

  /// Default API base URL used when [customHost] is empty. Returns `''` on
  /// production Android builds that have no build-time host configured.
  static String get defaultBaseUrl => resolveDefaultBaseUrl(
        configuredHost: _effectiveConfiguredDefaultHost,
      );

  /// Resolves the default API base URL for a given compile-time
  /// [configuredHost], falling back to [platformDefaultBaseUrl] in development
  /// or `''` on production Android builds when unconfigured.
  static String resolveDefaultBaseUrl({
    String configuredHost = '',
    bool? isRelease,
    TargetPlatform? platform,
    String? approvedCleartextHostOverride,
  }) {
    final effectiveIsRelease = isRelease ?? _effectiveIsRelease;
    final effectivePlatform = platform ?? _effectivePlatform;
    final trimmed = configuredHost.trim();
    if (trimmed.isNotEmpty) {
      final candidateApproved =
          approvedCleartextHostOverride ?? _extractApprovedHttpHost(trimmed);
      final err = validateHostInput(
        trimmed,
        allowEmpty: false,
        isRelease: effectiveIsRelease,
        platform: effectivePlatform,
        approvedCleartextHostOverride: candidateApproved,
      );
      if (err == null) {
        return _normalizeHostToApiUrl(trimmed);
      }
    }

    if (_isAndroidRelease(
      isRelease: effectiveIsRelease,
      platform: effectivePlatform,
    )) {
      return '';
    }

    if (kIsWeb) {
      return 'http://localhost:$defaultPort/api';
    }
    if (effectivePlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:$defaultPort/api';
    }
    return 'http://127.0.0.1:$defaultPort/api';
  }

  /// Active API base URL taking any saved [customHost] override into account.
  static String get baseUrl => resolveBaseUrl(customHost);

  /// Resolves a candidate [rawHost] string into a normalized `/api` base URL
  /// without mutating [customHost].
  static String resolveBaseUrl(String rawHost) {
    final trimmed = rawHost.trim();
    if (trimmed.isEmpty) {
      return defaultBaseUrl;
    }

    return _normalizeHostToApiUrl(trimmed);
  }

  static String _normalizeHostToApiUrl(String trimmed) {
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      var normalized = trimmed;
      while (normalized.endsWith('/')) {
        normalized = normalized.substring(0, normalized.length - 1);
      }
      return normalized.endsWith('/api') ? normalized : '$normalized/api';
    }

    var bare = trimmed;
    while (bare.endsWith('/')) {
      bare = bare.substring(0, bare.length - 1);
    }
    if (bare.endsWith('/api')) {
      bare = bare.substring(0, bare.length - 4);
    }
    final hostWithPort = bare.contains(':') ? bare : '$bare:$defaultPort';
    return 'http://$hostWithPort/api';
  }

  static bool _isValidHostLiteral(String host) {
    if (host.isEmpty || host.length > 253) return false;
    if (RegExp(r'^[0-9.]+$').hasMatch(host)) {
      return _tryParseIpv4Octets(host) != null;
    }

    final dnsPattern = RegExp(
      r'^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$',
    );
    return dnsPattern.hasMatch(host);
  }

  /// Validates a user-entered [rawHost] string before saving or probing.
  ///
  /// Returns `null` if valid. On production Android builds, rejects emulator or
  /// loopback hosts (`10.0.2.2`, `127.0.0.1`, `localhost`) and rejects
  /// cleartext HTTP for any host other than the build-approved pharmacy host.
  static String? validateHostInput(
    String rawHost, {
    bool allowEmpty = true,
    bool? isRelease,
    TargetPlatform? platform,
    String? approvedCleartextHostOverride,
  }) {
    final effectiveIsRelease = isRelease ?? _effectiveIsRelease;
    final effectivePlatform = platform ?? _effectivePlatform;
    final trimmed = rawHost.trim();
    if (trimmed.isEmpty) {
      if (!allowEmpty) {
        return 'Enter the pharmacy server address (e.g. https://pharmacy.medixmart.lk or 192.168.1.100:3000).';
      }
      return null;
    }

    if (RegExp(r'\s').hasMatch(trimmed)) {
      return 'Server address cannot contain spaces.';
    }

    if (trimmed.contains('://') &&
        !trimmed.startsWith('http://') &&
        !trimmed.startsWith('https://')) {
      return 'Only http:// or https:// addresses are supported.';
    }

    if (trimmed.contains('@') ||
        trimmed.contains('?') ||
        trimmed.contains('#')) {
      return 'Enter only the server host, optional port, and /api path.';
    }

    final candidate =
        trimmed.startsWith('http://') || trimmed.startsWith('https://')
            ? trimmed
            : 'http://$trimmed';

    final authoritySection = candidate.replaceFirst(RegExp(r'^https?://'), '');
    final authority = authoritySection.split('/').first;
    if (authority.isEmpty) {
      return 'Enter a valid LAN IP or URL (e.g. 192.168.1.100 or 192.168.1.100:3000).';
    }

    final colonCount = ':'.allMatches(authority).length;
    if (colonCount > 1) {
      return 'Enter a valid host and single optional port (e.g. 192.168.1.100:3000).';
    }
    if (colonCount == 1) {
      final idx = authority.lastIndexOf(':');
      final portStr = authority.substring(idx + 1);
      final parsedPort = int.tryParse(portStr);
      if (portStr.isEmpty ||
          parsedPort == null ||
          parsedPort < 1 ||
          parsedPort > 65535) {
        return 'Port number must be between 1 and 65535.';
      }
    }

    final uri = Uri.tryParse(candidate);
    if (uri == null || uri.host.isEmpty || !_isValidHostLiteral(uri.host)) {
      return 'Enter a valid LAN IP or URL (e.g. 192.168.1.100 or 192.168.1.100:3000).';
    }

    if (uri.hasPort && (uri.port < 1 || uri.port > 65535)) {
      return 'Port number must be between 1 and 65535.';
    }

    if (_isAndroidRelease(
      isRelease: effectiveIsRelease,
      platform: effectivePlatform,
    )) {
      if (isEmulatorOrLoopbackHost(uri.host)) {
        return 'Emulator/loopback addresses (${uri.host}) cannot be used in production Android builds.';
      }
      if (uri.scheme == 'http') {
        final approved = (approvedCleartextHostOverride ??
                effectiveApprovedCleartextHost)
            .trim()
            .toLowerCase();
        if (approved.isEmpty) {
          return 'Production Android builds require HTTPS (https://...). Cleartext HTTP is disabled.';
        }
        if (uri.host.toLowerCase() != approved) {
          return 'Cleartext HTTP is only allowed for the approved pharmacy server ($approved). Use https:// for other hosts.';
        }
      }
    }

    return null;
  }

  /// Checks whether outbound transport to [uri] is allowed under the active
  /// build's security policy.
  static bool isEndpointPermitted(
    Uri uri, {
    bool? isRelease,
    TargetPlatform? platform,
    String? approvedCleartextHostOverride,
  }) {
    try {
      assertEndpointPermitted(
        uri,
        isRelease: isRelease,
        platform: platform,
        approvedCleartextHostOverride: approvedCleartextHostOverride,
      );
      return true;
    } on ApiException {
      return false;
    }
  }

  /// Throws an [ApiException] if [uri] is empty/unconfigured, targets an
  /// emulator/loopback host on production Android, or attempts cleartext HTTP
  /// to an unapproved destination on production Android.
  static void assertEndpointPermitted(
    Uri uri, {
    bool? isRelease,
    TargetPlatform? platform,
    String? approvedCleartextHostOverride,
  }) {
    if (uri.host.isEmpty || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const ApiException(
        code: 'SERVER_NOT_CONFIGURED',
        message:
            'Pharmacy server address is not configured. Set the server address before signing in.',
        statusCode: 0,
      );
    }

    final effectiveIsRelease = isRelease ?? _effectiveIsRelease;
    final effectivePlatform = platform ?? _effectivePlatform;
    if (!_isAndroidRelease(
      isRelease: effectiveIsRelease,
      platform: effectivePlatform,
    )) {
      return;
    }

    if (isEmulatorOrLoopbackHost(uri.host)) {
      throw ApiException(
        code: 'EMULATOR_HOST_BLOCKED',
        message:
            'Production Android builds cannot connect to emulator or loopback address ${uri.host}. Configure the pharmacy server address first.',
        statusCode: 0,
      );
    }

    if (uri.scheme == 'http') {
      final approved = (approvedCleartextHostOverride ??
              effectiveApprovedCleartextHost)
          .trim()
          .toLowerCase();
      if (approved.isEmpty || uri.host.toLowerCase() != approved) {
        throw ApiException(
          code: 'UNAPPROVED_CLEARTEXT_HOST',
          message: approved.isEmpty
              ? 'Blocked insecure HTTP request to ${uri.host}. Production Android builds require HTTPS.'
              : 'Blocked insecure HTTP request to unapproved host ${uri.host}. Only $approved is permitted over HTTP.',
          statusCode: 0,
        );
      }
    }
  }

  static const Duration connectTimeout = Duration(seconds: 5);
  static const Duration receiveTimeout = Duration(seconds: 10);
}
