import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medixmart_app/config/app_theme.dart';
import 'package:medixmart_app/main.dart';
import 'package:medixmart_app/models/admin_models.dart';
import 'package:medixmart_app/models/alert_model.dart';
import 'package:medixmart_app/models/category_model.dart';
import 'package:medixmart_app/models/medicine_model.dart';
import 'package:medixmart_app/models/paginated_response.dart';
import 'package:medixmart_app/models/user_model.dart';
import 'package:medixmart_app/providers/alert_provider.dart';
import 'package:medixmart_app/providers/auth_provider.dart';
import 'package:medixmart_app/providers/dashboard_provider.dart';
import 'package:medixmart_app/providers/medicine_provider.dart';
import 'package:medixmart_app/providers/server_config_provider.dart';
import 'package:medixmart_app/screens/dashboard/admin_dashboard_screen.dart';
import 'package:medixmart_app/screens/reports/reports_screen.dart';
import 'package:medixmart_app/services/admin_settings_service.dart';
import 'package:medixmart_app/services/alert_service.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/auth_service.dart';
import 'package:medixmart_app/services/medicine_service.dart';
import 'package:medixmart_app/services/report_service.dart';
import 'package:medixmart_app/utils/keyboard_shortcuts.dart';
import 'package:medixmart_app/widgets/mm_pending_request_guard.dart';
import 'package:provider/provider.dart';

class _InMemoryStorage implements TokenStorage {
  final Map<String, String> _store;

  _InMemoryStorage([Map<String, String>? initial])
      : _store = Map<String, String>.from(initial ?? const {});

  @override
  Future<void> delete(String key) async => _store.remove(key);

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async => _store[key] = value;
}

class _NoOpAuthService extends AuthService {
  const _NoOpAuthService();

  @override
  Future<void> logout(String token) async {}
}

class _FakeReportService extends ReportService {
  _FakeReportService() : super(ApiClient());

  int salesCalls = 0;
  int stockCalls = 0;
  Future<ReportData> Function(DateTime from, DateTime to)? onSales;
  Future<ReportData> Function()? onStock;

  @override
  Future<ReportData> sales(DateTime from, DateTime to) async {
    salesCalls++;
    if (onSales != null) return onSales!(from, to);
    return const ReportData(
      rows: [],
      totals: {
        'transactions': 0,
        'total_amount': '0.00',
        'paid_amount': '0.00',
        'credit_amount': '0.00',
      },
    );
  }

  @override
  Future<ReportData> stock() async {
    stockCalls++;
    if (onStock != null) return onStock!();
    return const ReportData(
      rows: [],
      totals: {
        'medicines': 0,
        'total_stock': 0,
        'sellable_stock': 0,
        'low_stock': 0,
      },
    );
  }
}

class _FakeMedicineService extends MedicineService {
  final List<MedicineModel> medicines;

  _FakeMedicineService({this.medicines = const []}) : super(ApiClient());

  @override
  Future<List<CategoryModel>> fetchCategories() async => const [
        CategoryModel(id: 1, name: 'Analgesics'),
        CategoryModel(id: 2, name: 'Antibiotics'),
      ];

  @override
  Future<PaginatedResponse<MedicineModel>> fetchMedicines({
    String? search,
    int? categoryId,
    String isActive = 'true',
    int page = 1,
    int limit = 20,
    String sortBy = 'name',
    String sortOrder = 'asc',
  }) async {
    return PaginatedResponse(
      items: medicines,
      pagination: PaginationMeta(
        page: 1,
        limit: limit,
        totalRecords: medicines.length,
        totalPages: 1,
        hasNextPage: false,
        hasPrevPage: false,
      ),
    );
  }
}

class _FakeAlertService extends AlertService {
  _FakeAlertService() : super(ApiClient());

  @override
  Future<AlertSummary> fetchSummary() async => const AlertSummary.empty();

  @override
  Future<PaginatedResponse<AlertModel>> fetchAlerts({
    bool? isResolved,
    AlertType? alertType,
    AlertSeverity? severity,
    int page = 1,
    int limit = 20,
  }) async =>
      const PaginatedResponse(items: [], pagination: PaginationMeta.empty());
}

class _FakeAdminSettingsService extends AdminSettingsService {
  bool failHealth = false;

  _FakeAdminSettingsService() : super(ApiClient());

  @override
  Future<ServerHealthModel> checkServerHealth({String? candidateHost}) async {
    if (failHealth) {
      return ServerHealthModel(
        probeStatus: ServerProbeStatus.unreachable,
        statusCode: 0,
        resolvedBaseUrl: 'http://127.0.0.1:3000/api',
        databaseConnected: false,
        checkedAt: DateTime.utc(2026, 12, 5, 11, 45),
        message: 'Server unreachable.',
      );
    }
    return ServerHealthModel(
      probeStatus: ServerProbeStatus.healthy,
      statusCode: 200,
      resolvedBaseUrl: 'http://127.0.0.1:3000/api',
      databaseConnected: true,
      checkedAt: DateTime.utc(2026, 12, 5, 11, 45),
      message: 'Healthy',
    );
  }
}

AuthProvider _adminAuth() {
  const user = UserModel(id: 1, username: 'ravindu_admin', role: 'admin');
  return AuthProvider(
    authService: const _NoOpAuthService(),
    tokenStorage: _InMemoryStorage({AuthProvider.tokenStorageKey: 'admin-jwt'}),
    initialStatus: AuthStatus.authenticated,
    initialUser: user,
    initialToken: 'admin-jwt',
  );
}

void main() {
  group('Dashboard Reports API & Shell Integration', () {
    // 2026-12-05T11:45:00Z == 2026-12-05 17:15 Asia/Colombo
    final fixedUtcNow = DateTime.utc(2026, 12, 5, 11, 45);

    testWidgets(
      'Dashboard renders authoritative sales & stock from ReportService, surfaces stock error + Retry, and drills down via Full report',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var failStock = true;
        final reportService = _FakeReportService()
          ..onSales = (from, to) async {
            return const ReportData(
              rows: [
                {
                  'id': 1,
                  'invoice_number': 'INV-001',
                  'created_at': '2026-12-05T07:00:00.000Z',
                  'payment_type': 'cash',
                  'payment_status': 'paid',
                  'total_amount': '4250.50',
                  'paid_amount': '4250.50',
                  'credit_amount': '0.00',
                },
              ],
              totals: {
                'transactions': 1,
                'total_amount': '4250.50',
                'paid_amount': '4250.50',
                'credit_amount': '0.00',
              },
            );
          }
          ..onStock = () async {
            if (failStock) {
              throw const ApiException(
                code: 'STOCK_REPORT_DOWN',
                message: 'Stock report endpoint failed.',
                statusCode: 503,
              );
            }
            return const ReportData(
              rows: [
                {
                  'id': 10,
                  'name': 'Amoxicillin 500mg',
                  'category': 'Antibiotics',
                  'reorder_level': 10,
                  'total_stock': 6,
                  'sellable_stock': 6,
                  'low_stock': true,
                },
              ],
              totals: {
                'medicines': 1,
                'total_stock': 6,
                'sellable_stock': 6,
                'low_stock': 1,
              },
            );
          };

        final medicineService = _FakeMedicineService(
          medicines: const [
            MedicineModel(
              id: 10,
              categoryId: 2,
              categoryName: 'Antibiotics',
              name: 'Amoxicillin 500mg',
              sellingPrice: 320,
              reorderLevel: 10,
            ),
          ],
        );
        final alertProvider = AlertProvider(service: _FakeAlertService());
        final authProvider = _adminAuth();
        final dashboardProvider = DashboardProvider(
          reportService: reportService,
          medicineService: medicineService,
          clock: () => fixedUtcNow,
          autoRefreshInterval: null,
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<DashboardProvider>.value(
                value: dashboardProvider,
              ),
              ChangeNotifierProvider<AlertProvider>.value(value: alertProvider),
              ChangeNotifierProvider<MedicineProvider>(
                create: (_) => MedicineProvider(service: medicineService),
              ),
              Provider<ReportService>.value(value: reportService),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const AdminDashboardScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Sales from /api/reports/sales rendered cleanly even while stock report failed
        expect(find.text('Rs. 4,250.50'), findsOneWidget);
        expect(find.text('Rs. 4,250.50 total'), findsOneWidget);
        expect(
          find.byKey(const Key('dashboard_stock_error_banner')),
          findsOneWidget,
        );
        expect(find.text('Stock report endpoint failed.'), findsOneWidget);

        // Retry resolves stock error, updates Low Stock KPI to 01 Item, and shows 06 Units in Watchlist
        failStock = false;
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('dashboard_stock_error_banner')),
            matching: find.text('Retry'),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('dashboard_stock_error_banner')),
          findsNothing,
        );
        expect(find.text('01 Item'), findsOneWidget);
        expect(find.text('06 Units'), findsOneWidget);

        // Tapping 'Full report' drills down to ReportsScreen using the shared ReportService
        final salesCallsBeforeDrilldown = reportService.salesCalls;
        await tester.tap(find.byKey(const Key('dashboard_view_sales_report')));
        await tester.pumpAndSettle();

        expect(dashboardProvider.selectedNavId, 'reports');
        expect(find.byType(ReportsScreen), findsOneWidget);
        expect(reportService.salesCalls, salesCallsBeforeDrilldown + 1);

        await tester.pumpWidget(const SizedBox.shrink());
        dashboardProvider.dispose();
        alertProvider.dispose();
        authProvider.dispose();
      },
    );

    testWidgets(
      'MedixmartApp wires shared ReportService into ReportsScreen so 401 revokes session cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var revokeReports = false;
        final storage = _InMemoryStorage({
          AuthProvider.tokenStorageKey: 'admin-jwt',
        });
        const adminUser = UserModel(
          id: 1,
          username: 'ravindu_admin',
          role: 'admin',
        );
        final authProvider = AuthProvider(
          authService: const _NoOpAuthService(),
          tokenStorage: storage,
          initialStatus: AuthStatus.authenticated,
          initialUser: adminUser,
          initialToken: 'admin-jwt',
        );

        final apiClient = ApiClient(
          httpClient: MockClient((request) async {
            final path = request.url.path;
            if (path == '/api/reports/sales') {
              if (revokeReports) {
                return http.Response(
                  jsonEncode({
                    'success': false,
                    'error': {
                      'code': 'AUTH_SESSION_REVOKED',
                      'message': 'Session expired. Please sign in again.',
                    },
                  }),
                  401,
                );
              }
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'from': request.url.queryParameters['from'],
                    'to': request.url.queryParameters['to'],
                    'rows': const [],
                    'totals': {
                      'transactions': 0,
                      'total_amount': '0.00',
                      'paid_amount': '0.00',
                      'credit_amount': '0.00',
                    },
                  },
                }),
                200,
              );
            }
            if (path == '/api/reports/stock') {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'rows': const [],
                    'totals': {
                      'medicines': 0,
                      'total_stock': 0,
                      'sellable_stock': 0,
                      'low_stock': 0,
                    },
                  },
                }),
                200,
              );
            }
            if (path == '/api/customers/outstanding-credit') {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': const [],
                  'meta': {'total': 0},
                }),
                200,
              );
            }
            if (path == '/api/alerts/summary') {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'total_active': 0,
                    'danger_count': 0,
                    'warning_count': 0,
                    'info_count': 0,
                    'expired_count': 0,
                    'expiring_soon_count': 0,
                    'low_stock_count': 0,
                  },
                }),
                200,
              );
            }
            if (path == '/api/alerts' || path == '/api/medicines') {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': const [],
                  'meta': {
                    'page': 1,
                    'limit': 50,
                    'totalRecords': 0,
                    'totalPages': 1,
                    'hasNextPage': false,
                    'hasPrevPage': false,
                  },
                }),
                200,
              );
            }
            return http.Response('Not found: $path', 404);
          }),
          tokenStorage: storage,
          baseUrlOverride: 'http://127.0.0.1:3000/api',
        );

        await tester.pumpWidget(
          MedixmartApp(
            authProvider: authProvider,
            apiClient: apiClient,
          ),
        );
        await tester.pumpAndSettle();

        // Navigate to Reports via Full report button
        await tester.tap(find.byKey(const Key('dashboard_view_sales_report')));
        await tester.pumpAndSettle();
        expect(find.byType(ReportsScreen), findsOneWidget);

        // 401 on refresh revokes session via shared ApiClient -> LoginScreen
        revokeReports = true;
        await tester.tap(find.byTooltip('Refresh report'));
        await tester.pumpAndSettle();
        expect(find.text('Staff Sign In'), findsOneWidget);
      },
    );

    testWidgets(
      'MmServerStatusBanner reconnection reloads ReportsScreen while preserving Stock selection',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final reportService = _FakeReportService();
        final adminSettingsService = _FakeAdminSettingsService();
        final serverConfig = ServerConfigProvider(
          storage: _InMemoryStorage(),
          service: adminSettingsService,
        );
        final authProvider = _adminAuth();
        final dashboardProvider = DashboardProvider()..selectNavItem('reports');

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<DashboardProvider>.value(
                value: dashboardProvider,
              ),
              ChangeNotifierProvider<ServerConfigProvider>.value(
                value: serverConfig,
              ),
              Provider<ReportService>.value(value: reportService),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const AdminDashboardScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(reportService.salesCalls, 1);

        // Switch to Stock tab
        await tester.tap(find.text('Stock'));
        await tester.pumpAndSettle();
        expect(reportService.stockCalls, 1);

        // Simulate disconnect -> banner appears -> Retry reconnects and reloads Stock report
        serverConfig.reportConnectivityFailure(message: 'Connection lost.');
        await tester.pumpAndSettle();
        expect(find.text('Pharmacy server unreachable'), findsOneWidget);

        await tester.tap(find.byKey(const Key('server_status_retry_button')));
        await tester.pumpAndSettle();

        expect(reportService.stockCalls, 2);
        expect(reportService.salesCalls, 1);

        await tester.pumpWidget(const SizedBox.shrink());
        dashboardProvider.dispose();
        serverConfig.dispose();
        authProvider.dispose();
      },
    );

    testWidgets(
      'ReportsScreen in-flight export sets MmShortcutController pending mutation and unlocks after completion',
      (tester) async {
        final controller = MmShortcutController();
        addTearDown(controller.dispose);
        final exportCompleter = Completer<String>();
        final reportService = _FakeReportService();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: MmShortcutScope(
              controller: controller,
              child: ValueListenableBuilder<bool>(
                valueListenable: controller.pendingMutationListenable,
                builder: (context, isPending, child) => MmPendingRequestGuard(
                  isPending: isPending,
                  child: child!,
                ),
                child: Scaffold(
                  body: ReportsScreen(
                    service: reportService,
                    fileSaver: (Uint8List bytes, String name, String mime) =>
                        exportCompleter.future,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(controller.hasPendingMutation, isFalse);

        // Start export -> pending mutation becomes true
        await tester.tap(find.text('Download CSV'));
        await tester.pump();
        expect(controller.hasPendingMutation, isTrue);
        expect(controller.pendingMutationListenable.value, isTrue);

        // Finish export -> pending mutation resets to false
        exportCompleter.complete('sales.csv');
        await tester.pumpAndSettle();
        expect(controller.hasPendingMutation, isFalse);
        expect(controller.pendingMutationListenable.value, isFalse);
      },
    );

    testWidgets(
      'zero overflow on mobile 390x844 at 1.3x text scale with Full report link in 7-day sales header',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final authProvider = _adminAuth();
        final dashboardProvider = DashboardProvider();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<DashboardProvider>.value(
                value: dashboardProvider,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.3),
                ),
                child: child!,
              ),
              home: const AdminDashboardScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('dashboard_view_sales_report')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        dashboardProvider.dispose();
        authProvider.dispose();
      },
    );
  });
}
