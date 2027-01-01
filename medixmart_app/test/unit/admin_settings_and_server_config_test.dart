import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medixmart_app/config/api_config.dart';
import 'package:medixmart_app/config/app_release_info.dart';
import 'package:medixmart_app/models/admin_models.dart';
import 'package:medixmart_app/models/alert_model.dart';
import 'package:medixmart_app/models/api_exception.dart';
import 'package:medixmart_app/providers/admin_workspace_provider.dart';
import 'package:medixmart_app/providers/auth_provider.dart';
import 'package:medixmart_app/providers/server_config_provider.dart';
import 'package:medixmart_app/services/admin_settings_service.dart';
import 'package:medixmart_app/services/alert_service.dart';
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
    ApiConfig.resetDebugOverrides();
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

    test(
        'resolveDefaultBaseUrl applies valid compile-time host and falls back safely',
        () {
      expect(
        ApiConfig.resolveDefaultBaseUrl(configuredHost: ''),
        ApiConfig.platformDefaultBaseUrl,
      );
      expect(
        ApiConfig.resolveDefaultBaseUrl(configuredHost: '192.168.1.100'),
        'http://192.168.1.100:3000/api',
      );
      expect(
        ApiConfig.resolveDefaultBaseUrl(configuredHost: '192.168.1.100:4000/'),
        'http://192.168.1.100:4000/api',
      );
      expect(
        ApiConfig.resolveDefaultBaseUrl(
          configuredHost: 'https://pharmacy.local:8443/api/',
        ),
        'https://pharmacy.local:8443/api',
      );
      // Invalid build-time host falls back cleanly to platform default
      expect(
        ApiConfig.resolveDefaultBaseUrl(configuredHost: 'ftp://invalid host'),
        ApiConfig.platformDefaultBaseUrl,
      );
    });

    test(
        'enforces Android release cleartext scoping and blocks emulator defaults',
        () async {
      // Development Android preserves emulator fallback (10.0.2.2)
      expect(
        ApiConfig.resolveDefaultBaseUrl(
          configuredHost: '',
          isRelease: false,
          platform: TargetPlatform.android,
        ),
        'http://10.0.2.2:3000/api',
      );

      // Production Android without baked-in host never falls back to 10.0.2.2
      ApiConfig.debugIsReleaseModeOverride = true;
      ApiConfig.debugTargetPlatformOverride = TargetPlatform.android;
      ApiConfig.debugConfiguredDefaultHostOverride = '';
      ApiConfig.debugApprovedCleartextHostOverride = '';

      expect(ApiConfig.defaultBaseUrl, isEmpty);
      expect(ApiConfig.hasPlatformDefault, isFalse);
      expect(ApiConfig.needsServerSetup, isTrue);

      // HTTPS-only production Android rejects ALL HTTP, emulator, and full 127.0.0.0/8 loopback hosts
      expect(
        ApiConfig.validateHostInput('https://pharmacy.medixmart.lk'),
        isNull,
      );
      // DNS names starting with '127.' must NOT be mistaken for 127.0.0.0/8 IPv4 loopback
      expect(ApiConfig.isEmulatorOrLoopbackHost('127.example.org'), isFalse);
      expect(
        ApiConfig.validateHostInput('https://127.example.org'),
        isNull,
      );
      expect(
        ApiConfig.isEndpointPermitted(
          Uri.parse('https://127.example.org/api/auth/login'),
        ),
        isTrue,
      );

      expect(ApiConfig.isEmulatorOrLoopbackHost('127.0.0.1'), isTrue);
      expect(ApiConfig.isEmulatorOrLoopbackHost('127.0.0.2'), isTrue);
      expect(ApiConfig.isEmulatorOrLoopbackHost('127.255.255.254'), isTrue);
      expect(ApiConfig.validateHostInput('10.0.2.2:3000'), isNotNull);
      expect(ApiConfig.validateHostInput('127.0.0.1:3000'), isNotNull);
      expect(ApiConfig.validateHostInput('127.0.0.2:3000'), isNotNull);
      expect(
        ApiConfig.validateHostInput('https://127.255.255.254'),
        isNotNull,
      );
      expect(
        ApiConfig.isEndpointPermitted(
          Uri.parse('https://127.255.255.254/api/auth/login'),
        ),
        isFalse,
      );
      expect(
        ApiConfig.isEndpointPermitted(
          Uri.parse('http://127.0.0.2:3000/api/auth/login'),
        ),
        isFalse,
      );
      expect(ApiConfig.validateHostInput('http://192.168.1.99:3000'), isNotNull);
      expect(ApiConfig.validateHostInput('http://example.com'), isNotNull);

      // Development Android still permits loopback/emulator addresses
      expect(
        ApiConfig.validateHostInput(
          '127.0.0.2:3000',
          isRelease: false,
          platform: TargetPlatform.android,
        ),
        isNull,
      );
      expect(
        ApiConfig.isEndpointPermitted(
          Uri.parse('https://pharmacy.medixmart.lk/api/auth/login'),
        ),
        isTrue,
      );
      expect(
        ApiConfig.isEndpointPermitted(
          Uri.parse('http://example.com/api/auth/login'),
        ),
        isFalse,
      );

      // ApiClient blocks requests when unconfigured instead of hitting 10.0.2.2
      final unconfiguredClient = ApiClient(
        tokenStorage: _InMemoryStorage(),
        httpClient: MockClient((_) async => throw StateError('must not send')),
      );
      await expectLater(
        () => unconfiguredClient.get('/health', requiresAuth: false),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'SERVER_NOT_CONFIGURED'),
        ),
      );

      // Scoped LAN HTTP production Android permits ONLY the approved pharmacy host + HTTPS
      ApiConfig.debugConfiguredDefaultHostOverride = '192.168.1.100:3000';
      ApiConfig.debugApprovedCleartextHostOverride = '192.168.1.100';

      expect(ApiConfig.defaultBaseUrl, 'http://192.168.1.100:3000/api');
      expect(ApiConfig.needsServerSetup, isFalse);
      expect(ApiConfig.validateHostInput('192.168.1.100:3000'), isNull);
      expect(
        ApiConfig.validateHostInput('http://192.168.1.100:3000'),
        isNull,
      );
      expect(
        ApiConfig.validateHostInput('https://backup.medixmart.lk'),
        isNull,
      );
      expect(
        ApiConfig.validateHostInput('http://192.168.1.99:3000'),
        contains('192.168.1.100'),
      );
      expect(
        ApiConfig.validateHostInput('http://unrelated.example.com'),
        contains('192.168.1.100'),
      );

      // Outbound ApiClient & health probe reject unrelated HTTP destination
      final restrictedClient = ApiClient(
        tokenStorage: _InMemoryStorage(),
        baseUrlOverride: 'http://unrelated.example.com/api',
        httpClient: MockClient((_) async => throw StateError('must not send')),
      );
      await expectLater(
        () => restrictedClient.get('/medicines', requiresAuth: false),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'UNAPPROVED_CLEARTEXT_HOST'),
        ),
      );

      final healthService = AdminSettingsService(
        ApiClient(tokenStorage: _InMemoryStorage()),
        healthHttpClient:
            MockClient((_) async => throw StateError('must not send')),
      );
      final blockedProbe = await healthService.checkServerHealth(
        candidateHost: 'http://unrelated.example.com:3000',
      );
      expect(blockedProbe.probeStatus, ServerProbeStatus.unreachable);
      expect(blockedProbe.message, contains('192.168.1.100'));

      // Stored tampered unapproved HTTP host is ignored on startup restore
      final tamperedStorage = _InMemoryStorage({
        ServerConfigProvider.storageKey: 'http://unrelated.example.com:3000',
      });
      final provider = ServerConfigProvider(
        storage: tamperedStorage,
        service: healthService,
      );
      await provider.loadSavedHost();
      expect(provider.customHost, isEmpty);
      expect(provider.effectiveBaseUrl, 'http://192.168.1.100:3000/api');
    });
  });

  group('AppReleaseInfo formatting', () {
    test('formats release, dev, custom, and fallback version labels cleanly',
        () {
      expect(
        AppReleaseInfo.formatVersion(
          version: '1.0.0',
          buildNumber: '1',
          channel: 'release',
        ),
        'v1.0.0 (Build 1)',
      );
      expect(
        AppReleaseInfo.formatVersion(
          version: '1.2.3',
          buildNumber: '14',
          channel: 'dev',
        ),
        'v1.2.3 (Build 14) · dev',
      );
      expect(
        AppReleaseInfo.formatVersion(
          version: '1.2.3',
          buildNumber: '14',
          channel: 'smoke',
        ),
        'v1.2.3 (Build 14) · smoke',
      );
      expect(
        AppReleaseInfo.formatVersion(
          version: ' ',
          buildNumber: '',
        ),
        'v1.0.0 (Build 1)',
      );
      expect(AppReleaseInfo.appName, 'Medixmart Plus');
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

    test(
        'saveSettings invalidates delayed settings reads and clears loading/refreshing flags',
        () async {
      final storage = _InMemoryStorage({
        AuthProvider.tokenStorageKey: 'admin-jwt-token',
      });

      final delayedRefreshStarted = Completer<void>();
      final delayedRefreshCompleter = Completer<http.Response>();
      var getCount = 0;

      final mockClient = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/admin/settings') {
          getCount++;
          if (getCount == 1) {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'settings': {
                    'id': 1,
                    'pharmacy_name': 'Old',
                    'default_reorder_level': 10,
                    'expiry_alert_months': 7,
                    'currency_code': 'LKR',
                  },
                },
              }),
              200,
            );
          }
          if (!delayedRefreshStarted.isCompleted) {
            delayedRefreshStarted.complete();
          }
          return delayedRefreshCompleter.future;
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
                },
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
      final provider = AdminWorkspaceProvider(
        service: AdminSettingsService(apiClient),
      );

      // 1. Load initial settings ("Old")
      await provider.ensureSettingsLoaded();
      expect(provider.settings?.pharmacyName, 'Old');

      // 2. Start a delayed refreshSettings() that stays in flight
      final refreshFuture = provider.refreshSettings();
      await delayedRefreshStarted.future;
      expect(provider.isRefreshingSettings, isTrue);

      // 3. Complete saveSettings() with "New" before the refresh resolves
      final saveRes = await provider.saveSettings(
        provider.settings!.copyWith(pharmacyName: 'New'),
      );
      expect(saveRes?.settings.pharmacyName, 'New');
      expect(provider.settings?.pharmacyName, 'New');
      expect(provider.isSavingSettings, isFalse);
      expect(provider.isLoadingSettings, isFalse);
      expect(provider.isRefreshingSettings, isFalse);

      // 4. Resolve the original delayed fetch with "Old"
      delayedRefreshCompleter.complete(
        http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'settings': {
                'id': 1,
                'pharmacy_name': 'Old',
                'default_reorder_level': 10,
                'expiry_alert_months': 7,
                'currency_code': 'LKR',
              },
            },
          }),
          200,
        ),
      );
      await refreshFuture;

      // Saved value survives and both spinner flags remain cleared
      expect(provider.settings?.pharmacyName, 'New');
      expect(provider.isLoadingSettings, isFalse);
      expect(provider.isRefreshingSettings, isFalse);
      expect(provider.settingsError, isNull);
    });

    test(
        'saveSettings clears initial isLoadingSettings when an uncompleted initial fetch resolves late, and blocks concurrent refreshes while saving',
        () async {
      final storage = _InMemoryStorage({
        AuthProvider.tokenStorageKey: 'admin-jwt-token',
      });

      final initialFetchStarted = Completer<void>();
      final delayedInitialFetch = Completer<http.Response>();
      final delayedSave = Completer<http.Response>();
      var getCount = 0;

      final mockClient = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/admin/settings') {
          getCount++;
          if (!initialFetchStarted.isCompleted) {
            initialFetchStarted.complete();
          }
          return delayedInitialFetch.future;
        }
        if (request.method == 'PUT' &&
            request.url.path == '/api/admin/settings') {
          return delayedSave.future;
        }
        return http.Response('{}', 404);
      });

      final apiClient = ApiClient(
        httpClient: mockClient,
        tokenStorage: storage,
        baseUrlOverride: 'http://127.0.0.1:3000/api',
      );
      final provider = AdminWorkspaceProvider(
        service: AdminSettingsService(apiClient),
      );

      // Start a delayed initial load
      final initialFuture = provider.ensureSettingsLoaded();
      await initialFetchStarted.future;
      expect(provider.isLoadingSettings, isTrue);
      expect(getCount, 1);

      // Start saveSettings() while initial load is pending
      final saveFuture = provider.saveSettings(
        const PharmacySettingsModel(
          pharmacyName: 'New',
          defaultReorderLevel: 12,
          expiryAlertMonths: 7,
          currencyCode: 'LKR',
        ),
      );
      expect(provider.isSavingSettings, isTrue);

      // Guard: refreshSettings() and ensureSettingsLoaded() must be no-ops while saving
      await provider.refreshSettings();
      await provider.ensureSettingsLoaded();
      expect(getCount, 1);

      // Complete saveSettings()
      delayedSave.complete(
        http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'message': 'Pharmacy settings updated successfully.',
              'settings': {
                'id': 1,
                'pharmacy_name': 'New',
                'default_reorder_level': 12,
                'expiry_alert_months': 7,
                'currency_code': 'LKR',
              },
            },
          }),
          200,
        ),
      );
      await saveFuture;

      expect(provider.settings?.pharmacyName, 'New');
      expect(provider.isSavingSettings, isFalse);
      expect(provider.isLoadingSettings, isFalse);
      expect(provider.isRefreshingSettings, isFalse);

      // Even if the discarded initial fetch later fails with 500, state stays clean
      delayedInitialFetch.complete(
        http.Response(
          jsonEncode({
            'success': false,
            'error': {'code': 'INTERNAL_ERROR', 'message': 'Stale failure'},
          }),
          500,
        ),
      );
      await initialFuture;

      expect(provider.settings?.pharmacyName, 'New');
      expect(provider.isLoadingSettings, isFalse);
      expect(provider.isRefreshingSettings, isFalse);
      expect(provider.settingsError, isNull);
    });
  });

  group('Scheduled Jobs observability & manual maintenance sweeps', () {
    test('parses LowStockScanResult and JobsObservabilityReportModel envelopes accurately', () {
      final lowStock = LowStockScanResult.fromJson({
        'message': 'Low-stock check completed.',
        'stats': {
          'medicines_checked': 142,
          'low_stock_alerts_created': 3,
          'low_stock_alerts_resolved': 1,
        },
      });
      expect(lowStock.message, 'Low-stock check completed.');
      expect(lowStock.medicinesChecked, 142);
      expect(lowStock.alertsCreated, 3);
      expect(lowStock.alertsResolved, 1);
      expect(lowStock.totalChanges, 4);

      final emptyLowStock = LowStockScanResult.fromJson(const {});
      expect(emptyLowStock.medicinesChecked, 0);
      expect(emptyLowStock.totalChanges, 0);

      final report = JobsObservabilityReportModel.fromJson({
        'activeCount': 2,
        'anyRunning': true,
        'jobs': {
          'expiryJob': {
            'isScheduled': true,
            'isRunning': false,
            'cronExpression': '0 6 * * *',
            'timezone': 'Asia/Colombo',
            'expiryWindowMonths': 7,
            'lastRunTime': '2026-12-05T06:00:00.000Z',
            'lastRunStatus': 'success',
            'lastRunStats': {
              'expired_alerts_created': 1,
              'warning_alerts_created': 4,
              'alerts_auto_resolved': 2,
            },
          },
          'birthdayJob': {
            'isScheduled': true,
            'isRunning': true,
            'cronExpression': '0 8 * * *',
            'timezone': 'Asia/Colombo',
            'lastRunStatus': 'running',
          },
          'inventorySync_job': {
            'isScheduled': false,
            'isRunning': false,
            'lastRunStatus': 'idle',
          },
        },
        'recentLogs': [
          {
            'id': 42,
            'job_name': 'expiryJob',
            'trigger_source': 'cron',
            'status': 'success',
            'summary': {
              'expired_alerts_created': 1,
              'warning_alerts_created': 4,
              'alerts_auto_resolved': 2,
            },
            'error_message': null,
            'duration_ms': 124,
            'started_at': '2026-12-05T06:00:00.000Z',
            'completed_at': '2026-12-05T06:00:00.124Z',
          },
          {
            'id': 41,
            'job_name': 'expiryJob',
            'trigger_source': 'startup_catchup',
            'status': 'failed',
            'summary': {},
            'error_message': 'Database timeout',
            'duration_ms': 501,
            'started_at': '2026-12-04T08:00:00.000Z',
          },
          {
            'id': 40,
            'job_name': 'birthdayJob',
            'trigger_source': 'manual',
            'status': 'skipped',
            'summary': {'reason': 'already_ran_today'},
            'duration_ms': 4,
            'started_at': '2026-12-03T08:00:00.000Z',
          },
        ],
      });

      expect(report.activeCount, 2);
      expect(report.anyRunning, isTrue);
      expect(report.runningJobCount, 1);
      expect(report.jobs.length, 3);
      expect(report.jobs[0].displayTitle, 'Daily Expiry Check');
      expect(
        report.jobs[0].desktopScheduleLine,
        'expiryJob · 0 6 * * * · Asia/Colombo',
      );
      expect(report.jobs[0].statusBadgeLabel, 'Scheduled · Idle');
      expect(
        report.jobs[0].formattedStatsSummary,
        '1 expired · 4 return-window warnings · 2 auto-resolved',
      );

      expect(report.jobs[1].displayTitle, 'Birthday Greetings Job');
      expect(report.jobs[1].statusBadgeLabel, 'Running');
      expect(report.jobs[2].displayTitle, 'Inventory Sync Job');
      expect(report.jobs[2].statusBadgeLabel, 'Stopped');

      expect(report.succeededLogCount, 1);
      expect(report.failedLogCount, 1);
      expect(report.skippedLogCount, 1);
      expect(
        report.distinctJobNames,
        ['birthdayJob', 'expiryJob', 'inventorySync_job'],
      );

      expect(report.recentLogs[0].triggerLabel, 'Scheduled Cron');
      expect(report.recentLogs[0].formattedDuration, '124 ms');
      expect(
        report.recentLogs[0].summaryOrError,
        'expired: 1 · return_warnings: 4 · auto_resolved: 2',
      );
      expect(report.recentLogs[1].triggerLabel, 'Startup Catch-Up');
      expect(report.recentLogs[1].summaryOrError, 'Database timeout');
      expect(report.recentLogs[2].triggerLabel, 'Manual');
      expect(report.recentLogs[2].statusLabel, 'Skipped');
    });

    test(
        'AdminWorkspaceProvider loads jobs status, filters logs, triggers manual sweeps with concurrency lock, and resets cleanly',
        () async {
      final storage = _InMemoryStorage({
        AuthProvider.tokenStorageKey: 'admin-jwt-token',
      });
      final requestedPaths = <String>[];
      Completer<http.Response>? expiryGate;
      var failNextJobsStatus = false;

      final mockClient = MockClient((request) async {
        requestedPaths.add('${request.method} ${request.url.path}');
        if (request.method == 'GET' && request.url.path == '/api/jobs/status') {
          if (failNextJobsStatus) {
            failNextJobsStatus = false;
            return http.Response(
              jsonEncode({
                'success': false,
                'error': {
                  'code': 'INTERNAL_ERROR',
                  'message': 'Job registry unreachable.',
                },
              }),
              503,
            );
          }
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'activeCount': 1,
                'anyRunning': false,
                'jobs': {
                  'expiryJob': {
                    'isScheduled': true,
                    'isRunning': false,
                    'cronExpression': '0 6 * * *',
                    'timezone': 'Asia/Colombo',
                    'expiryWindowMonths': 7,
                    'lastRunTime': '2026-12-05T06:00:00.000Z',
                    'lastRunStatus': 'success',
                    'lastRunStats': {
                      'expired_alerts_created': 1,
                      'warning_alerts_created': 2,
                      'alerts_auto_resolved': 0,
                    },
                  },
                },
                'recentLogs': [
                  {
                    'id': 10,
                    'job_name': 'expiryJob',
                    'trigger_source': 'cron',
                    'status': 'success',
                    'summary': {
                      'expired_alerts_created': 1,
                      'warning_alerts_created': 2,
                      'alerts_auto_resolved': 0,
                    },
                    'duration_ms': 110,
                    'started_at': '2026-12-05T06:00:00.000Z',
                  },
                  {
                    'id': 9,
                    'job_name': 'birthdayJob',
                    'trigger_source': 'startup_catchup',
                    'status': 'failed',
                    'error_message': 'SMTP connection refused',
                    'duration_ms': 320,
                    'started_at': '2026-12-04T08:00:00.000Z',
                  },
                ],
              },
            }),
            200,
          );
        }

        if (request.method == 'POST' &&
            request.url.path == '/api/alerts/generate-expiry') {
          if (expiryGate != null) {
            return expiryGate.future;
          }
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'message': 'Expiry check complete.',
                'stats': {
                  'expired_alerts_created': 2,
                  'warning_alerts_created': 3,
                  'alerts_auto_resolved': 1,
                },
              },
            }),
            200,
          );
        }

        if (request.method == 'POST' &&
            request.url.path == '/api/alerts/generate-low-stock') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'message': 'Low-stock check completed.',
                'stats': {
                  'medicines_checked': 142,
                  'low_stock_alerts_created': 4,
                  'low_stock_alerts_resolved': 2,
                },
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
      var alertSyncCallbacks = 0;
      final provider = AdminWorkspaceProvider(
        service: AdminSettingsService(apiClient),
        alertService: AlertService(apiClient),
        onAlertEngineCompleted: () => alertSyncCallbacks++,
        clock: () => DateTime(2026, 12, 5, 14, 15),
      );

      // Error handling on initial load
      failNextJobsStatus = true;
      await provider.ensureJobsStatusLoaded();
      expect(provider.hasLoadedJobs, isFalse);
      expect(provider.jobsError, 'Job registry unreachable.');

      // Retry succeeds
      await provider.refreshJobsStatus();
      expect(provider.hasLoadedJobs, isTrue);
      expect(provider.jobsError, isNull);
      expect(provider.jobsReport?.activeCount, 1);
      expect(provider.availableJobNames, ['birthdayJob', 'expiryJob']);

      // Client-side filtering (status, job name, search, clear)
      provider.setJobStatusFilter('failed');
      expect(provider.filteredJobLogs.map((l) => l.id), [9]);
      expect(provider.hasActiveJobFilters, isTrue);

      provider.setJobStatusFilter('ALL');
      provider.setSelectedJobNameFilter('expiryJob');
      expect(provider.filteredJobLogs.map((l) => l.id), [10]);

      provider.setSelectedJobNameFilter('ALL');
      provider.setJobSearchQuery('smtp');
      expect(provider.filteredJobLogs.map((l) => l.id), [9]);

      provider.clearJobFilters();
      expect(provider.hasActiveJobFilters, isFalse);
      expect(provider.filteredJobLogs.length, 2);

      // Manual Expiry Check with concurrency lock preventing overlapping scans & refreshes
      expiryGate = Completer<http.Response>();
      final expiryFuture = provider.runManualExpiryCheck();
      expect(provider.isRunningExpiryCheck, isTrue);
      expect(provider.isRunningJobAction, isTrue);

      final pathCountBeforeBlockedRefresh = requestedPaths.length;
      await provider.refreshJobsStatus();
      expect(requestedPaths.length, pathCountBeforeBlockedRefresh);

      await expectLater(
        () => provider.runManualLowStockScan(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'JOB_ACTION_IN_PROGRESS'),
        ),
      );

      expiryGate.complete(
        http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'message': 'Expiry check complete.',
              'stats': {
                'expired_alerts_created': 2,
                'warning_alerts_created': 3,
                'alerts_auto_resolved': 1,
              },
            },
          }),
          200,
        ),
      );
      final expiryRes = await expiryFuture;
      expect(expiryRes.expiredAlertsCreated, 2);
      expect(provider.isRunningExpiryCheck, isFalse);
      expect(alertSyncCallbacks, 1);
      expect(
        provider.lastManualExpiryRun?.desktopSummary,
        '2 expired · 3 return-window warnings · 1 auto-resolved',
      );

      // Manual Low-Stock Scan
      final lowStockRes = await provider.runManualLowStockScan();
      expect(lowStockRes.medicinesChecked, 142);
      expect(lowStockRes.alertsCreated, 4);
      expect(alertSyncCallbacks, 2);
      expect(provider.lastManualLowStockRun?.medicinesChecked, 142);
      expect(
        provider.lastManualLowStockRun?.desktopSummary,
        '142 medicines checked · 4 alerts created · 2 auto-resolved',
      );
      expect(
        requestedPaths,
        containsAll([
          'GET /api/jobs/status',
          'POST /api/alerts/generate-expiry',
          'POST /api/alerts/generate-low-stock',
        ]),
      );

      // Reset clears all jobs state
      provider.reset();
      expect(provider.jobsReport, isNull);
      expect(provider.hasLoadedJobs, isFalse);
      expect(provider.lastManualExpiryRun, isNull);
      expect(provider.lastManualLowStockRun, isNull);
      expect(provider.hasActiveJobFilters, isFalse);

      // Provider without alertService rejects manual sweeps cleanly
      final readOnlyProvider = AdminWorkspaceProvider(
        service: AdminSettingsService(apiClient),
      );
      expect(readOnlyProvider.canTriggerManualSweeps, isFalse);
      await expectLater(
        () => readOnlyProvider.runManualExpiryCheck(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'SERVICE_UNAVAILABLE'),
        ),
      );
    });

    test(
        'JobsObservabilityReportModel derives latestRunTime and latestRunStatusLabel from one canonical execution across live jobs and unsorted logs',
        () {
      // 1. Newer live expiryJob success (08:00) + older failed log (06:00) -> 08:00 & Completed
      final liveNewerSuccess = JobsObservabilityReportModel(
        activeCount: 1,
        anyRunning: false,
        jobs: [
          RegisteredJobStatusModel(
            name: 'expiryJob',
            isScheduled: true,
            lastRunTime: DateTime.utc(2026, 12, 5, 8, 0),
            lastRunStatus: 'success',
          ),
        ],
        recentLogs: [
          JobExecutionLogModel(
            id: 10,
            jobName: 'expiryJob',
            triggerSource: 'cron',
            status: 'failed',
            errorMessage: 'Transient DB failure',
            startedAt: DateTime.utc(2026, 12, 5, 6, 0),
            completedAt: DateTime.utc(2026, 12, 5, 6, 0, 1),
          ),
        ],
      );
      expect(liveNewerSuccess.latestRunTime, DateTime.utc(2026, 12, 5, 8, 0));
      expect(liveNewerSuccess.latestRunStatusLabel, 'Completed');

      // 2. Newer live birthdayJob failure (08:00, no log written) + older expiryJob success log (06:00) -> 08:00 & Failed
      final liveNewerFailure = JobsObservabilityReportModel(
        activeCount: 2,
        anyRunning: false,
        jobs: [
          RegisteredJobStatusModel(
            name: 'expiryJob',
            isScheduled: true,
            lastRunTime: DateTime.utc(2026, 12, 5, 6, 0),
            lastRunStatus: 'success',
          ),
          RegisteredJobStatusModel(
            name: 'birthdayJob',
            isScheduled: true,
            lastRunTime: DateTime.utc(2026, 12, 5, 8, 0),
            lastRunStatus: 'failed',
          ),
        ],
        recentLogs: [
          JobExecutionLogModel(
            id: 11,
            jobName: 'expiryJob',
            triggerSource: 'cron',
            status: 'success',
            startedAt: DateTime.utc(2026, 12, 5, 6, 0),
            completedAt: DateTime.utc(2026, 12, 5, 6, 0, 1),
          ),
        ],
      );
      expect(liveNewerFailure.latestRunTime, DateTime.utc(2026, 12, 5, 8, 0));
      expect(liveNewerFailure.latestRunStatusLabel, 'Failed');

      // 3. Unsorted recentLogs (ascending) -> selects newest timestamped log for global & per-job lookup
      final unsortedLogs = JobsObservabilityReportModel(
        activeCount: 1,
        anyRunning: false,
        jobs: const [],
        recentLogs: [
          JobExecutionLogModel(
            id: 1,
            jobName: 'expiryJob',
            triggerSource: 'cron',
            status: 'failed',
            startedAt: DateTime.utc(2026, 12, 4, 6, 0),
            completedAt: DateTime.utc(2026, 12, 4, 6, 0, 1),
          ),
          JobExecutionLogModel(
            id: 2,
            jobName: 'expiryJob',
            triggerSource: 'cron',
            status: 'success',
            startedAt: DateTime.utc(2026, 12, 5, 6, 0),
            completedAt: DateTime.utc(2026, 12, 5, 6, 0, 1),
          ),
        ],
      );
      expect(unsortedLogs.latestRunTime, DateTime.utc(2026, 12, 5, 6, 0, 1));
      expect(unsortedLogs.latestRunStatusLabel, 'Completed');
      expect(unsortedLogs.latestLogForJob('expiryJob')?.id, 2);

      // 4. Running state retains precedence even when older logs exist
      final runningReport = JobsObservabilityReportModel(
        activeCount: 1,
        anyRunning: true,
        jobs: [
          RegisteredJobStatusModel(
            name: 'expiryJob',
            isScheduled: true,
            isRunning: true,
            lastRunTime: DateTime.utc(2026, 12, 5, 6, 0),
            lastRunStatus: 'running',
          ),
        ],
        recentLogs: [
          JobExecutionLogModel(
            id: 12,
            jobName: 'expiryJob',
            triggerSource: 'cron',
            status: 'failed',
            startedAt: DateTime.utc(2026, 12, 4, 6, 0),
          ),
        ],
      );
      expect(runningReport.latestRunStatusLabel, 'Running');
    });

    test(
        'AdminWorkspaceProvider clears lastManualExpiryRun when newer server telemetry arrives and releases lock on manual sweep failure',
        () async {
      final storage = _InMemoryStorage({
        AuthProvider.tokenStorageKey: 'admin-jwt-token',
      });
      var serverExpiryTimeIso = '2026-12-05T06:00:00.000Z';
      var failLowStock = false;

      final mockClient = MockClient((request) async {
        if (request.method == 'GET' && request.url.path == '/api/jobs/status') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'activeCount': 1,
                'anyRunning': false,
                'jobs': {
                  'expiryJob': {
                    'isScheduled': true,
                    'isRunning': false,
                    'cronExpression': '0 6 * * *',
                    'timezone': 'Asia/Colombo',
                    'expiryWindowMonths': 7,
                    'lastRunTime': serverExpiryTimeIso,
                    'lastRunStatus': 'success',
                    'lastRunStats': {
                      'expired_alerts_created': 0,
                      'warning_alerts_created': 1,
                      'alerts_auto_resolved': 0,
                    },
                  },
                },
                'recentLogs': const [],
              },
            }),
            200,
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/api/alerts/generate-expiry') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'message': 'Expiry check complete.',
                'stats': {
                  'expired_alerts_created': 2,
                  'warning_alerts_created': 3,
                  'alerts_auto_resolved': 1,
                },
              },
            }),
            200,
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/api/alerts/generate-low-stock') {
          if (failLowStock) {
            return http.Response(
              jsonEncode({
                'success': false,
                'error': {
                  'code': 'INTERNAL_ERROR',
                  'message': 'Low-stock scan failed on server.',
                },
              }),
              500,
            );
          }
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'message': 'Low-stock check completed.',
                'stats': {
                  'medicines_checked': 10,
                  'low_stock_alerts_created': 1,
                  'low_stock_alerts_resolved': 0,
                },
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
      final provider = AdminWorkspaceProvider(
        service: AdminSettingsService(apiClient),
        alertService: AlertService(apiClient),
        clock: () => DateTime.utc(2026, 12, 5, 10, 0),
      );

      await provider.runManualExpiryCheck();
      expect(provider.lastManualExpiryRun, isNotNull);

      // Server now reports a newer scheduled run at 12:00 UTC -> manual snapshot cleared
      serverExpiryTimeIso = '2026-12-05T12:00:00.000Z';
      await provider.refreshJobsStatus();
      expect(provider.lastManualExpiryRun, isNull);

      // Failed manual sweep rethrows and releases concurrency lock
      failLowStock = true;
      await expectLater(
        () => provider.runManualLowStockScan(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.message, 'message', 'Low-stock scan failed on server.'),
        ),
      );
      expect(provider.isRunningLowStockScan, isFalse);
      expect(provider.isRunningJobAction, isFalse);
    });
  });
}
