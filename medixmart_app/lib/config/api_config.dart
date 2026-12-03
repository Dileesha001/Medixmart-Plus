import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// Multi-platform backend API host resolver for Medixmart Plus.
///
/// Resolves the default local pharmacy host URL across Flutter Web, Windows
/// desktop, and Android emulator, while allowing runtime LAN IP overrides for
/// physical Android devices on the pharmacy Wi-Fi network.
class ApiConfig {
  static const int defaultPort = 3000;

  /// Optional host IP or full URL override (e.g. `192.168.1.100` or
  /// `http://192.168.1.100:3000`).
  static String customHost = '';

  /// Platform default API base URL used when [customHost] is empty.
  static String get defaultBaseUrl {
    if (kIsWeb) {
      return 'http://localhost:$defaultPort/api';
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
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

  /// Validates a user-entered [rawHost] string before saving or probing.
  ///
  /// Returns `null` if valid (blank input is allowed and falls back to
  /// [defaultBaseUrl]). Returns a user-friendly validation message otherwise.
  static String? validateHostInput(String rawHost) {
    final trimmed = rawHost.trim();
    if (trimmed.isEmpty) {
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

    final candidate =
        trimmed.startsWith('http://') || trimmed.startsWith('https://')
            ? trimmed
            : 'http://$trimmed';

    final uri = Uri.tryParse(candidate);
    if (uri == null || uri.host.isEmpty) {
      return 'Enter a valid LAN IP or URL (e.g. 192.168.1.100 or 192.168.1.100:3000).';
    }

    if (uri.hasPort && (uri.port < 1 || uri.port > 65535)) {
      return 'Port number must be between 1 and 65535.';
    }

    return null;
  }

  static const Duration connectTimeout = Duration(seconds: 5);
  static const Duration receiveTimeout = Duration(seconds: 10);
}
