import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medixmart_app/config/api_config.dart';
import 'package:medixmart_app/models/admin_models.dart';
import 'package:medixmart_app/providers/admin_workspace_provider.dart';
import 'package:medixmart_app/providers/auth_provider.dart';
import 'package:medixmart_app/providers/server_config_provider.dart';
import 'package:medixmart_app/services/admin_settings_service.dart';
import 'package:medixmart_app/services/api_client.dart';

class _InMemoryStorage implements TokenStorage {
  final Map<String, String> store;

  _InMemoryStorage([Map<String, String>? initial])
      : store = Map<String, String>.from(initial ?? const {});

  @override
  Future<String?> read(String key) async => store[key];

  @override
  Future<void> write(String key, String value) async => store[key] = value;

  @override
  Future<void> delete(String key) async => store.remove(key);
}

void main() {
  tearDown(() {
    ApiConfig.customHost = '';
  });

  group('ApiConfig host validation & resolution', () {
    test('normalizes bare IP, host:port, and full URLs cleanly', () {
      expect(ApiConfig.resolveBaseUrl(''), ApiConfig.defaultBaseUrl);
      expect(
        ApiConfig.resolveBaseUrl('192.168.1.100'),
        'http://192.168.1.100:3000/api',
      );
      expect(
        ApiConfig.resolveBaseUrl('192.168.1.100:4000/'),
        'http://192.168.1.100:4000/api',
      );
      expect(
        ApiConfig.resolveBaseUrl('http://192.168.1.100:3000/api/'),
        'http://192.168.1.100:3000/api',
      );
      expect(
        ApiConfig.resolveBaseUrl('https://pharmacy.local:8443'),
        'https://pharmacy.local:8443/api',
      );
    });

    test('rejects invalid schemes, spaces, and out-of-range ports', () {
      expect(ApiConfig.validateHostInput(''), isNull);
      expect(ApiConfig.validateHostInput('192.168.1.100'), isNull);
      expect(ApiConfig.validateHostInput('http://192.168.1.100:3000'), isNull);
      expect(ApiConfig.validateHostInput('192.168.1.100 3000'), isNotNull);
      expect(ApiConfig.validateHostInput('ftp://192.168.1.100'), isNotNull);
      expect(ApiConfig.validateHostInput('http://'), isNotNull);
      expect(ApiConfig.validateHostInput('192.168.1.100:99999'), isNotNull);
    });
  });

  group('ServerConfigProvider & health probing', () {
    test('persists custom host, restores it, and resets to default cleanly',
        () async {
      final storage = _InMemoryStorage();
      final mockHealth = MockClient((request) async {
        expect(request.url.toString(), 'http://192.168.1.100:3000/api/health');
        return http.Response(
          jsonEncode({
            'success': true,
            'status': 'healthy',
            'uptimeSeconds': 15120,
            'environment': 'development',
            'database': {
              'connected': true,
              'database': 'medixmart_db',
            },
          }),
          200,
        );
      });

      final service = AdminSettingsService(
        ApiClient(tokenStorage: storage),
        healthHttpClient: mockHealth,
      );
      final provider = ServerConfigProvider(storage: storage, service: service);

      // Probe candidate host without mutating global config
      final health =
          await provider.testConnection(candidateHost: '192.168.1.100');
      expect(health?.isHealthy, isTrue);
      expect(health?.databaseName, 'medixmart_db');
      expect(health?.formattedUptime, '4h 12m');
      expect(ApiConfig.customHost, isEmpty);

      // Save persists to TokenStorage and updates ApiConfig.customHost
      final saved = await provider.applyCustomHost('192.168.1.100');
      expect(saved, isTrue);
      expect(ApiConfig.customHost, '192.168.1.100');
      expect(
        await storage.read(ServerConfigProvider.storageKey),
        '192.168.1.100',
      );

      // Simulate cold app restart
      ApiConfig.customHost = '';
      final restartedProvider =
          ServerConfigProvider(storage: storage, service: service);
      await restartedProvider.loadSavedHost();
      expect(restartedProvider.customHost, '192.168.1.100');
      expect(ApiConfig.customHost, '192.168.1.100');

      // Reset recovery clears persisted override
      await restartedProvider.resetToDefault();
      expect(restartedProvider.hasCustomHost, isFalse);
      expect(ApiConfig.customHost, isEmpty);
      expect(await storage.read(ServerConfigProvider.storageKey), isNull);
    });

    test('handles 503 degraded database and SocketException unreachable states',
        () async {
      final storage = _InMemoryStorage();
      var mode = 'degraded';
      final mockHealth = MockClient((request) async {
        if (mode == 'degraded') {
          return http.Response(
            jsonEncode({
              'success': true,
              'status': 'degraded',
              'database': {'connected': false, 'error': 'DB down'},
            }),
            503,
          );
        }
        throw const SocketException('Connection refused');
      });

      final service = AdminSettingsService(
        ApiClient(tokenStorage: storage),
        healthHttpClient: mockHealth,
      );
      final provider = ServerConfigProvider(storage: storage, service: service);

      final degraded =
          await provider.testConnection(candidateHost: '192.168.1.50');
      expect(degraded?.isDegraded, isTrue);
      expect(degraded?.statusBadgeLabel, '503');

      mode = 'offline';
      final offline =
          await provider.testConnection(candidateHost: '192.168.1.99');
      expect(offline?.isUnreachable, isTrue);
      expect(offline?.statusBadgeLabel, 'Offline');
    });

    test(
        'tracks active reachability transitions, guards overlapping retryConnection, and isolates unsaved candidate probes',
        () async {
      final storage = _InMemoryStorage();
      var healthMode = 'offline';
      var probeCalls = 0;
      Completer<http.Response>? pendingProbe;

      final mockHealth = MockClient((request) async {
        probeCalls++;
        if (pendingProbe != null) {
          return pendingProbe.future;
        }
        if (healthMode == 'offline') {
          throw const SocketException('Server down');
        }
        if (healthMode == 'degraded') {
          return http.Response(
            jsonEncode({
              'success': true,
              'status': 'degraded',
              'database': {'connected': false},
            }),
            503,
          );
        }
        return http.Response(
          jsonEncode({
            'success': true,
            'status': 'healthy',
            'database': {'connected': true, 'database': 'medixmart_db'},
          }),
          200,
        );
      });

      final service = AdminSettingsService(
        ApiClient(tokenStorage: storage),
        healthHttpClient: mockHealth,
      );
      final provider = ServerConfigProvider(storage: storage, service: service);

      expect(provider.reachability, ServerReachability.online);
      expect(provider.isServerReachable, isTrue);
      expect(provider.hasConnectivityIssue, isFalse);

      // Report failure -> transitions to unreachable
      provider.reportConnectivityFailure(message: 'Connection refused');
      expect(provider.reachability, ServerReachability.unreachable);
      expect(provider.hasConnectivityIssue, isTrue);
      expect(provider.unreachableMessage, 'Connection refused');
      expect(provider.unreachableSince, isNotNull);

      // Probing an unsaved different host must NOT clear active unreachable state
      healthMode = 'healthy';
      final candidateHealth =
          await provider.testConnection(candidateHost: '192.168.1.250');
      expect(candidateHealth?.isHealthy, isTrue);
      expect(provider.reachability, ServerReachability.unreachable);

      // retryConnection against active host -> 503 updates to degraded
      healthMode = 'degraded';
      final degraded = await provider.retryConnection();
      expect(degraded?.isDegraded, isTrue);
      expect(provider.reachability, ServerReachability.degraded);

      // Overlapping retryConnection calls are ignored while probing
      pendingProbe = Completer<http.Response>();
      final callsBefore = probeCalls;
      final firstFuture = provider.retryConnection();
      final secondResult = await provider.retryConnection();
      expect(secondResult, isNull);
      await Future<void>.delayed(Duration.zero);
      expect(probeCalls, callsBefore + 1);

      pendingProbe.complete(
        http.Response(
          jsonEncode({
            'success': true,
            'status': 'healthy',
            'database': {'connected': true, 'database': 'medixmart_db'},
          }),
          200,
        ),
      );
      final recovered = await firstFuture;
      expect(recovered?.isHealthy, isTrue);
      expect(provider.reachability, ServerReachability.online);
      expect(provider.hasConnectivityIssue, isFalse);
      expect(provider.unreachableMessage, isNull);

      // Direct reportConnectivityRestored clears outage state
      provider.reportConnectivityFailure();
      expect(provider.hasConnectivityIssue, isTrue);
      provider.reportConnectivityRestored();
      expect(provider.reachability, ServerReachability.online);
      expect(provider.hasConnectivityIssue, isFalse);

      // Direct reportServerDegraded switches to degraded and clears on restore
      provider.reportServerDegraded(statusCode: 503);
      expect(provider.reachability, ServerReachability.degraded);
      expect(provider.hasConnectivityIssue, isTrue);
      expect(provider.unreachableMessage, contains('503'));
      provider.reportConnectivityRestored();
      expect(provider.reachability, ServerReachability.online);
      expect(provider.hasConnectivityIssue, isFalse);
    });
  });

  group('AdminSettingsService & AdminWorkspaceProvider', () {
    test('loads & saves settings, fetches & filters audit logs, and resets',
        () async {
      final storage = _InMemoryStorage({
        AuthProvider.tokenStorageKey: 'admin-jwt',
      });

      final requestedPaths = <String>[];
      final mockClient = MockClient((request) async {
        requestedPaths.add('${request.method} ${request.url.path}?${request.url.query}');
        if (request.method == 'GET' &&
            request.url.path == '/api/admin/settings') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'settings': {
                  'id': 1,
                  'pharmacy_name': 'Medixmart Plus Pharmacy',
                  'pharmacy_address': 'Colombo, Sri Lanka',
                  'pharmacy_phone': '+94 11 234 5678',
                  'pharmacy_email': 'admin@medixmart.lk',
                  'license_number': 'NMRA-PH-2026-001',
                  'default_reorder_level': 10,
                  'expiry_alert_months': 7,
                  'currency_code': 'LKR',
                  'updated_by': 1,
                  'updated_at': '2026-12-01T09:15:00.000Z',
                },
              },
            }),
            200,
          );
        }
        if (request.method == 'PUT' &&
            request.url.path == '/api/admin/settings') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'message': 'Pharmacy settings updated successfully.',
                'settings': {
                  'id': 1,
                  ...body,
                  'updated_by': 1,
                  'updated_at': '2026-12-02T12:00:00.000Z',
                },
              },
            }),
            200,
          );
        }
        if (request.method == 'GET' &&
            request.url.path == '/api/admin/audit-logs') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'logs': [
                  {
                    'id': 12,
                    'actor_user_id': 1,
                    'actor_username': 'admin',
                    'action': 'SETTINGS_UPDATED',
                    'target_type': 'pharmacy_settings',
                    'target_id': 1,
                    'details': {'expiry_alert_months': 8},
                    'ip_address': '127.0.0.1',
                    'created_at': '2026-12-02T12:00:00.000Z',
                  },
                  {
                    'id': 11,
                    'actor_user_id': 2,
                    'actor_username': 'dileesha_admin',
                    'action': 'USER_CREATED',
                    'target_type': 'users',
                    'target_id': 5,
                    'details': {'username': 'ruwan_pharm', 'role': 'pharmacist'},
                    'ip_address': '192.168.1.100',
                    'created_at': '2026-12-02T11:00:00.000Z',
                  },
                ],
              },
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final apiClient = ApiClient(
        httpClient: mockClient,
        tokenStorage: storage,
        baseUrlOverride: 'http://127.0.0.1:3000/api',
      );
      final service = AdminSettingsService(apiClient);
      final provider = AdminWorkspaceProvider(service: service);

      await provider.ensureSettingsLoaded();
      expect(provider.settings?.pharmacyName, 'Medixmart Plus Pharmacy');
      expect(provider.settings?.expiryAlertMonths, 7);

      final updated = provider.settings!.copyWith(expiryAlertMonths: 8);
      final saveRes = await provider.saveSettings(updated);
      expect(saveRes?.settings.expiryAlertMonths, 8);
      expect(provider.settings?.expiryAlertMonths, 8);

      await provider.ensureAuditLogsLoaded();
      expect(provider.auditLogs, hasLength(2));

      provider.setActionFilter('USER_CREATED');
      expect(provider.filteredAuditLogs.map((l) => l.id), [11]);

      provider.setActionFilter('ALL');
      provider.setAuditSearchQuery('ruwan');
      expect(provider.filteredAuditLogs.map((l) => l.id), [11]);

      await provider.setAuditLimit(50);
      expect(requestedPaths.last, 'GET /api/admin/audit-logs?limit=50');

      provider.reset();
      expect(provider.settings, isNull);
      expect(provider.auditLogs, isEmpty);
      expect(provider.activeTab, AdminWorkspaceTab.staffAndSecurity);
    });
  });
}
