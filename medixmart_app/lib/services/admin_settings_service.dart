import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../models/admin_models.dart';
import '../models/api_exception.dart';
import 'api_client.dart';

/// REST service for Pharmacy Settings (`/api/admin/settings`), read-only
/// Administrative Audit Logs (`/api/admin/audit-logs`), and public Server
/// Health probes (`GET /api/health`).
class AdminSettingsService {
  final ApiClient _apiClient;
  final http.Client? _healthHttpClient;

  const AdminSettingsService(
    this._apiClient, {
    http.Client? healthHttpClient,
  }) : _healthHttpClient = healthHttpClient;

  /// `GET /api/admin/settings` (Admin only)
  Future<PharmacySettingsModel> fetchSettings() async {
    final envelope = await _apiClient.get('/admin/settings');
    final data = (envelope['data'] as Map<String, dynamic>?) ?? const {};
    final settingsJson =
        (data['settings'] as Map<String, dynamic>?) ?? data;
    return PharmacySettingsModel.fromJson(settingsJson);
  }

  /// `PUT /api/admin/settings` (Admin only)
  Future<PharmacySettingsUpdateResult> updateSettings(
    PharmacySettingsModel settings,
  ) async {
    final envelope = await _apiClient.put(
      '/admin/settings',
      body: settings.toUpdateJson(),
    );
    return PharmacySettingsUpdateResult.fromJson(
      (envelope['data'] as Map<String, dynamic>?) ?? const {},
    );
  }

  /// `GET /api/admin/audit-logs?limit=<limit>` (Admin only, max 100)
  Future<List<AdminAuditLogModel>> fetchAuditLogs({int limit = 25}) async {
    final clamped = limit.clamp(1, 100);
    final envelope = await _apiClient.get(
      '/admin/audit-logs',
      queryParameters: {'limit': clamped},
    );
    final data = envelope['data'];
    final List<dynamic> rawLogs;
    if (data is Map<String, dynamic> && data['logs'] is List) {
      rawLogs = data['logs'] as List<dynamic>;
    } else if (data is List) {
      rawLogs = data;
    } else {
      rawLogs = const [];
    }

    return rawLogs
        .whereType<Map<String, dynamic>>()
        .map(AdminAuditLogModel.fromJson)
        .toList(growable: false);
  }

  /// `GET /api/jobs/status` (Admin only)
  Future<JobsObservabilityReportModel> fetchJobsStatus() async {
    final envelope = await _apiClient.get('/jobs/status');
    final data = (envelope['data'] as Map<String, dynamic>?) ?? const {};
    return JobsObservabilityReportModel.fromJson(data);
  }

  /// Probes `GET <resolvedBaseUrl>/health` on any candidate host without
  /// requiring authentication or mutating global [ApiConfig.customHost].
  Future<ServerHealthModel> checkServerHealth({String? candidateHost}) async {
    final resolvedBaseUrl = candidateHost != null
        ? ApiConfig.resolveBaseUrl(candidateHost)
        : ApiConfig.baseUrl;
    final stopwatch = Stopwatch()..start();

    if (resolvedBaseUrl.trim().isEmpty) {
      stopwatch.stop();
      return ServerHealthModel(
        probeStatus: ServerProbeStatus.unreachable,
        statusCode: 0,
        resolvedBaseUrl: '',
        databaseConnected: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        checkedAt: DateTime.now(),
        message:
            'Pharmacy server address is not configured. Enter your server address first.',
      );
    }

    final uri = Uri.parse('$resolvedBaseUrl/health');
    try {
      ApiConfig.assertEndpointPermitted(uri);
    } on ApiException catch (e) {
      stopwatch.stop();
      return ServerHealthModel(
        probeStatus: ServerProbeStatus.unreachable,
        statusCode: e.statusCode,
        resolvedBaseUrl: resolvedBaseUrl,
        databaseConnected: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        checkedAt: DateTime.now(),
        message: e.message,
      );
    }

    try {
      const headers = {'Accept': 'application/json'};
      final future = _healthHttpClient != null
          ? _healthHttpClient.get(uri, headers: headers)
          : http.get(uri, headers: headers);
      final response = await future.timeout(ApiConfig.connectTimeout);
      stopwatch.stop();
      final checkedAt = DateTime.now();

      Map<String, dynamic> decoded = const {};
      try {
        final raw = jsonDecode(response.body);
        if (raw is Map<String, dynamic>) {
          decoded = raw;
        }
      } on FormatException {
        return ServerHealthModel(
          probeStatus: ServerProbeStatus.unreachable,
          statusCode: response.statusCode,
          resolvedBaseUrl: resolvedBaseUrl,
          databaseConnected: false,
          latencyMs: stopwatch.elapsedMilliseconds,
          checkedAt: checkedAt,
          message:
              'Unexpected response from $resolvedBaseUrl (HTTP ${response.statusCode}).',
        );
      }

      final dbMap = (decoded['database'] as Map<String, dynamic>?) ?? const {};
      final dbConnected = dbMap['connected'] as bool? ?? false;
      final statusStr = (decoded['status'] as String? ?? '').toLowerCase();
      final uptimeRaw = decoded['uptimeSeconds'];
      final uptime = uptimeRaw is int
          ? uptimeRaw
          : (uptimeRaw is num ? uptimeRaw.toInt() : null);

      if (response.statusCode == 200 && (statusStr == 'healthy' || dbConnected)) {
        return ServerHealthModel(
          probeStatus: ServerProbeStatus.healthy,
          statusCode: response.statusCode,
          resolvedBaseUrl: resolvedBaseUrl,
          databaseConnected: true,
          databaseName: dbMap['database'] as String?,
          environment: decoded['environment'] as String?,
          uptimeSeconds: uptime,
          latencyMs: stopwatch.elapsedMilliseconds,
          checkedAt: checkedAt,
          message: 'Connected · PostgreSQL Healthy',
        );
      }

      if (response.statusCode == 503 || statusStr == 'degraded') {
        return ServerHealthModel(
          probeStatus: ServerProbeStatus.degraded,
          statusCode: response.statusCode,
          resolvedBaseUrl: resolvedBaseUrl,
          databaseConnected: false,
          databaseName: dbMap['database'] as String?,
          environment: decoded['environment'] as String?,
          uptimeSeconds: uptime,
          latencyMs: stopwatch.elapsedMilliseconds,
          checkedAt: checkedAt,
          message:
              'Express API reachable, but PostgreSQL service is offline.',
        );
      }

      return ServerHealthModel(
        probeStatus: ServerProbeStatus.unreachable,
        statusCode: response.statusCode,
        resolvedBaseUrl: resolvedBaseUrl,
        databaseConnected: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        checkedAt: checkedAt,
        message: 'Server returned HTTP ${response.statusCode}.',
      );
    } on TimeoutException {
      stopwatch.stop();
      return ServerHealthModel(
        probeStatus: ServerProbeStatus.unreachable,
        statusCode: 408,
        resolvedBaseUrl: resolvedBaseUrl,
        databaseConnected: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        checkedAt: DateTime.now(),
        message:
            'No response in ${ApiConfig.connectTimeout.inSeconds}s. Verify host IP, Wi-Fi, or Reset to Default.',
      );
    } on SocketException {
      stopwatch.stop();
      return ServerHealthModel(
        probeStatus: ServerProbeStatus.unreachable,
        statusCode: 0,
        resolvedBaseUrl: resolvedBaseUrl,
        databaseConnected: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        checkedAt: DateTime.now(),
        message:
            'Unable to reach server. Verify host IP, port 3000, and local Wi-Fi.',
      );
    } on http.ClientException {
      stopwatch.stop();
      return ServerHealthModel(
        probeStatus: ServerProbeStatus.unreachable,
        statusCode: 0,
        resolvedBaseUrl: resolvedBaseUrl,
        databaseConnected: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        checkedAt: DateTime.now(),
        message:
            'Unable to reach server. Verify host IP, port 3000, and local Wi-Fi.',
      );
    } catch (_) {
      stopwatch.stop();
      return ServerHealthModel(
        probeStatus: ServerProbeStatus.unreachable,
        statusCode: 0,
        resolvedBaseUrl: resolvedBaseUrl,
        databaseConnected: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        checkedAt: DateTime.now(),
        message: 'Connection check failed. Check server address and try again.',
      );
    }
  }
}
