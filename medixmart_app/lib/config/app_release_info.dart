import 'package:flutter/foundation.dart' show kReleaseMode;

/// Compile-time release identity metadata populated by Windows and Android
/// release packaging scripts via `--dart-define`.
///
/// Defaults match `pubspec.yaml` (`1.0.0+1`) when built without explicit
/// `--dart-define` flags (for example during local `flutter run` or tests).
abstract final class AppReleaseInfo {
  static const String appName = 'Medixmart Plus';

  static const String version = String.fromEnvironment(
    'MEDIXMART_APP_VERSION',
    defaultValue: '1.0.0',
  );

  static const String buildNumber = String.fromEnvironment(
    'MEDIXMART_BUILD_NUMBER',
    defaultValue: '1',
  );

  static const String buildChannel = String.fromEnvironment(
    'MEDIXMART_BUILD_CHANNEL',
    defaultValue: '',
  );

  /// Active release channel (`release` for release builds, `dev` otherwise, or
  /// a custom channel supplied via `--dart-define=MEDIXMART_BUILD_CHANNEL`).
  static String get resolvedChannel {
    final trimmed = buildChannel.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return kReleaseMode ? 'release' : 'dev';
  }

  /// Short version label (`v1.0.0 (Build 1)`).
  static String get displayVersion =>
      formatVersion(version: version, buildNumber: buildNumber);

  /// Full display version including channel suffix for non-release builds
  /// (`v1.0.0 (Build 1)` on release builds, `v1.0.0 (Build 1) · dev` on dev).
  static String get formattedDisplayVersion => formatVersion(
        version: version,
        buildNumber: buildNumber,
        channel: resolvedChannel,
      );

  /// Formats version, build number, and optional channel consistently across
  /// the UI and unit tests.
  static String formatVersion({
    required String version,
    required String buildNumber,
    String? channel,
  }) {
    final normalizedVersion = version.trim().isEmpty ? '1.0.0' : version.trim();
    final normalizedBuild =
        buildNumber.trim().isEmpty ? '1' : buildNumber.trim();
    final base = 'v$normalizedVersion (Build $normalizedBuild)';
    final normalizedChannel = channel?.trim() ?? '';
    if (normalizedChannel.isEmpty ||
        normalizedChannel.toLowerCase() == 'release') {
      return base;
    }
    return '$base · $normalizedChannel';
  }
}
