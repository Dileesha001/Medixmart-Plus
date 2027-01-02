import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medixmart_app/config/app_theme.dart';
import 'package:medixmart_app/main.dart';
import 'package:medixmart_app/models/alert_model.dart';
import 'package:medixmart_app/models/category_model.dart';
import 'package:medixmart_app/models/medicine_model.dart';
import 'package:medixmart_app/models/paginated_response.dart';
import 'package:medixmart_app/models/sale_model.dart';
import 'package:medixmart_app/models/supplier_model.dart';
import 'package:medixmart_app/models/user_model.dart';
import 'package:medixmart_app/providers/alert_provider.dart';
import 'package:medixmart_app/providers/auth_provider.dart';
import 'package:medixmart_app/providers/dashboard_provider.dart';
import 'package:medixmart_app/providers/medicine_provider.dart';
import 'package:medixmart_app/providers/pos_provider.dart';
import 'package:medixmart_app/providers/supplier_provider.dart';
import 'package:medixmart_app/screens/credit/outstanding_credit_screen.dart';
import 'package:medixmart_app/screens/customers/customer_picker_dialog.dart';
import 'package:medixmart_app/screens/dashboard/admin_dashboard_screen.dart';
import 'package:medixmart_app/services/alert_service.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/auth_service.dart';
import 'package:medixmart_app/services/customer_service.dart';
import 'package:medixmart_app/services/medicine_service.dart';
import 'package:medixmart_app/services/sale_service.dart';
import 'package:medixmart_app/services/supplier_service.dart';
import 'package:medixmart_app/widgets/data_table_row.dart';
import 'package:provider/provider.dart';

class _StubMedicineService extends MedicineService {
  _StubMedicineService() : super(ApiClient());

  @override
  Future<List<CategoryModel>> fetchCategories() async => const [
        CategoryModel(id: 1, name: 'Analgesics'),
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
  }) async =>
      const PaginatedResponse(
        items: [
          MedicineModel(
            id: 1,
            categoryId: 1,
            categoryName: 'Analgesics',
            name: 'Shell Catalog Panadol',
            sellingPrice: 25,
          ),
        ],
        pagination: PaginationMeta(
          page: 1,
          limit: 20,
          totalRecords: 1,
          totalPages: 1,
          hasNextPage: false,
          hasPrevPage: false,
        ),
      );
}

class _StubSupplierService extends SupplierService {
  _StubSupplierService() : super(ApiClient());

  @override
  Future<PaginatedResponse<SupplierModel>> fetchSuppliers({
    String? search,
    String isActive = 'true',
    int page = 1,
    int limit = 20,
    String sortBy = 'name',
    String sortOrder = 'asc',
  }) async =>
      const PaginatedResponse(
        items: [
          SupplierModel(
            id: 1,
            name: 'Shell Hemas Distributors',
            contactPerson: 'Dr. Nimal Perera',
            phone: '+94 11 269 1234',
            email: 'orders@hemaspharma.lk',
            address: 'Colombo 02',
            isActive: true,
          ),
        ],
        pagination: PaginationMeta(
          page: 1,
          limit: 20,
          totalRecords: 1,
          totalPages: 1,
          hasNextPage: false,
          hasPrevPage: false,
        ),
      );
}

Widget _buildDashboardTestApp({
  AuthProvider? authProvider,
  MedicineProvider? medicineProvider,
  SupplierProvider? supplierProvider,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => authProvider ?? AuthProvider()),
      ChangeNotifierProvider(create: (_) => DashboardProvider()),
      ChangeNotifierProvider(
        create: (_) =>
            medicineProvider ??
            MedicineProvider(service: _StubMedicineService()),
      ),
      ChangeNotifierProvider(
        create: (_) =>
            supplierProvider ??
            SupplierProvider(service: _StubSupplierService()),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: const AdminDashboardScreen(),
    ),
  );
}

void main() {
  testWidgets(
      'AdminDashboardScreen renders Figma 46:355 desktop layout at 1440x900',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildDashboardTestApp());
    await tester.pumpAndSettle();

    // Permanent sidebar visible, no hamburger menu button
    expect(find.byKey(const Key('dashboard_menu_button')), findsNothing);
    expect(find.text('Medixmart Plus'), findsOneWidget);
    expect(find.text('ADMIN'), findsOneWidget);
    expect(find.text('Ravindu Bandara'), findsOneWidget);
    expect(find.text('Administrator'), findsOneWidget);
    expect(find.byKey(const Key('sidebar_logout_button')), findsOneWidget);

    // KPI Cards
    expect(find.text("Today's Sales"), findsOneWidget);
    expect(find.text('Rs. 48,750.00'), findsOneWidget);
    expect(find.text('08 Items'), findsOneWidget);
    expect(find.text('12 Batches'), findsOneWidget);
    expect(find.text('Rs. 19,400.00'), findsOneWidget);

    // 7-Day Sales & Alerts
    expect(find.text('Last 7 Days Sales'), findsOneWidget);
    expect(find.text('Rs. 284,600.00 total'), findsOneWidget);
    expect(find.text('Recent Alerts'), findsOneWidget);
    expect(find.text('View all (20)'), findsOneWidget);

    // Inventory Watchlist
    expect(find.text('Inventory Watchlist'), findsOneWidget);
    expect(find.text('Amoxicillin 250mg Cap'), findsNWidgets(2));
    expect(find.text('Paracetamol BP 500mg'), findsOneWidget);
    expect(find.text('Metformin HCl 500mg'), findsOneWidget);
  });

  testWidgets(
      'AdminDashboardScreen adapts cleanly at tablet 862x692 with drawer navigation',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(862, 692);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildDashboardTestApp());
    await tester.pumpAndSettle();

    // Compact shell uses drawer menu button
    expect(find.byKey(const Key('dashboard_menu_button')), findsOneWidget);
    expect(find.text("Today's Sales"), findsOneWidget);
    expect(find.text('Last 7 Days Sales'), findsOneWidget);
    expect(find.text('Recent Alerts'), findsOneWidget);
    expect(find.text('Inventory Watchlist'), findsOneWidget);

    // Opening drawer reveals sidebar navigation and logout action
    await tester.tap(find.byKey(const Key('dashboard_menu_button')));
    await tester.pumpAndSettle();

    expect(find.text('Medixmart Plus'), findsOneWidget);
    expect(find.text('Ravindu Bandara'), findsOneWidget);
    expect(find.byKey(const Key('sidebar_logout_button')), findsOneWidget);
  });

  testWidgets(
      'AdminDashboardScreen adapts cleanly at mobile 390x844 with zero overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildDashboardTestApp());
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard_menu_button')), findsOneWidget);
    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('New Sale'), findsOneWidget);
    expect(find.text("Today's Sales"), findsOneWidget);
    expect(find.text('Last 7 Days Sales'), findsOneWidget);
    expect(find.text('Recent Alerts'), findsOneWidget);
    expect(find.text('Inventory Watchlist'), findsOneWidget);
  });

  testWidgets(
      'AdminDashboardScreen hides Watchlist Add Medicine button when signed in as pharmacist',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authProvider = AuthProvider(
      initialStatus: AuthStatus.authenticated,
      initialUser: const UserModel(
        id: 2,
        username: 'pharma',
        role: 'pharmacist',
        fullName: 'Saman Silva',
      ),
      initialToken: 'jwt',
    );

    await tester.pumpWidget(
      _buildDashboardTestApp(authProvider: authProvider),
    );
    await tester.pumpAndSettle();

    expect(find.text('PHARMACIST'), findsOneWidget);
    expect(find.text('Add Medicine'), findsNothing);
    expect(find.text('Receive Batch'), findsOneWidget);
  });

  testWidgets(
      'Clicking Medicines in sidebar switches main content to MedicinesScreen inside persistent shell',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authProvider = AuthProvider(
      initialStatus: AuthStatus.authenticated,
      initialUser: const UserModel(
        id: 1,
        username: 'admin',
        role: 'admin',
        fullName: 'Ravindu Bandara',
      ),
      initialToken: 'jwt',
    );

    await tester.pumpWidget(
      _buildDashboardTestApp(authProvider: authProvider),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Medicines'));
    await tester.pumpAndSettle();

    expect(find.text('Shell Catalog Panadol'), findsOneWidget);
    // Sidebar remains mounted on desktop
    expect(find.text('Medixmart Plus'), findsOneWidget);
    expect(find.byKey(const Key('medicines_add_button')), findsOneWidget);
  });

  testWidgets(
      'Sidebar opens Receive Batches and Suppliers inside the dashboard shell',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authProvider = AuthProvider(
      initialStatus: AuthStatus.authenticated,
      initialUser: const UserModel(
        id: 1,
        username: 'admin',
        role: 'admin',
        fullName: 'Ravindu Bandara',
      ),
      initialToken: 'jwt',
    );

    await tester.pumpWidget(
      _buildDashboardTestApp(authProvider: authProvider),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Receive Batches'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('batch_number')), findsOneWidget);
    expect(find.text('Save stock'), findsOneWidget);
    await tester.tap(find.text('Suppliers'));
    await tester.pumpAndSettle();

    expect(find.text('Shell Hemas Distributors'), findsOneWidget);
    // Sidebar remains mounted on desktop
    expect(find.text('Medixmart Plus'), findsOneWidget);
    expect(find.byKey(const Key('suppliers_add_button')), findsOneWidget);
  });

  // ===========================================================================
  // Phase 2B Live Dashboard UI, States, Refresh Lifecycle & Integration Tests
  // ===========================================================================

  group('Live Dashboard UI, States & Refresh Lifecycle', () {
    final fixedNow = DateTime(2026, 12, 5, 17, 15);
    const adminUser = UserModel(
      id: 1,
      username: 'admin',
      role: 'admin',
      fullName: 'Ravindu Bandara',
    );

    AuthProvider createAuthenticatedAdmin() {
      return AuthProvider(
        initialStatus: AuthStatus.authenticated,
        initialUser: adminUser,
        initialToken: 'jwt-admin',
      );
    }

    Widget buildLiveDashboardApp({
      required AuthProvider authProvider,
      required DashboardProvider dashboardProvider,
      AlertProvider? alertProvider,
      MedicineProvider? medicineProvider,
      PosProvider? posProvider,
    }) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
          ChangeNotifierProvider<DashboardProvider>.value(
            value: dashboardProvider,
          ),
          if (alertProvider != null)
            ChangeNotifierProvider<AlertProvider>.value(value: alertProvider),
          ChangeNotifierProvider<MedicineProvider>(
            create: (_) =>
                medicineProvider ??
                MedicineProvider(service: _StubMedicineService()),
          ),
          ChangeNotifierProvider<SupplierProvider>(
            create: (_) => SupplierProvider(service: _StubSupplierService()),
          ),
          if (posProvider != null)
            ChangeNotifierProvider<PosProvider>.value(value: posProvider),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const AdminDashboardScreen(),
        ),
      );
    }

    testWidgets(
        'renders live desktop (1440x900) & mobile (390x844) layout with dynamic date, freshness pill, live KPIs, chart, alerts, watchlist, and zero overflow',
        (WidgetTester tester) async {
      final saleService = _LiveFakeSaleService(
        sevenDaySales: [
          SaleSummaryModel(
            id: 1,
            invoiceNumber: 'INV-20261205-001',
            userId: 1,
            cashierName: 'admin',
            subtotal: 2500,
            discountAmount: 0,
            totalAmount: 2500,
            paymentType: SalePaymentType.cash,
            paidAmount: 2500,
            creditAmount: 0,
            paymentStatus: SalePaymentStatus.paid,
            createdAt: DateTime(2026, 12, 5, 10, 0),
          ),
          SaleSummaryModel(
            id: 2,
            invoiceNumber: 'INV-20261205-002',
            userId: 1,
            cashierName: 'admin',
            customerId: 11,
            customerName: 'Kamal Perera',
            subtotal: 1650,
            discountAmount: 0,
            totalAmount: 1650,
            paymentType: SalePaymentType.credit,
            paidAmount: 0,
            creditAmount: 1650,
            paymentStatus: SalePaymentStatus.unpaid,
            createdAt: DateTime(2026, 12, 5, 14, 30),
          ),
          SaleSummaryModel(
            id: 3,
            invoiceNumber: 'INV-20261203-003',
            userId: 1,
            cashierName: 'admin',
            customerId: 12,
            customerName: 'Nimal Fernando',
            subtotal: 4800,
            discountAmount: 0,
            totalAmount: 4800,
            paymentType: SalePaymentType.split,
            paidAmount: 4600,
            creditAmount: 200,
            paymentStatus: SalePaymentStatus.partial,
            createdAt: DateTime(2026, 12, 3, 11, 0),
          ),
        ],
      );
      final medicineService = _LiveFakeMedicineService(
        medicines: [
          MedicineModel(
            id: 10,
            categoryId: 1,
            categoryName: 'Analgesics',
            name: 'Live Paracetamol 500mg',
            sellingPrice: 125,
            reorderLevel: 10,
            availableStock: 90,
            earliestBatchNumber: 'B-2026-201',
            earliestExpiryDate: DateTime(2028, 1, 1),
          ),
          MedicineModel(
            id: 11,
            categoryId: 2,
            categoryName: 'Antibiotics',
            name: 'Live Amoxicillin 250mg',
            sellingPrice: 450,
            reorderLevel: 15,
            availableStock: 4,
            earliestBatchNumber: 'B-2026-088',
            earliestExpiryDate: DateTime(2027, 10, 1),
          ),
          MedicineModel(
            id: 12,
            categoryId: 3,
            categoryName: 'Antihistamines',
            name: 'Live Cetirizine 10mg',
            sellingPrice: 95,
            reorderLevel: 10,
            isExpiredHold: true,
            availableStock: 12,
            earliestBatchNumber: 'B-2025-014',
            earliestExpiryDate: DateTime(2026, 9, 1),
          ),
        ],
      );
      final alertService = _LiveFakeAlertService(
        summary: const AlertSummary(
          totalActive: 3,
          dangerCount: 1,
          warningCount: 2,
          infoCount: 0,
          expiredCount: 1,
          expiringSoonCount: 1,
          lowStockCount: 1,
        ),
        alerts: [
          AlertModel(
            id: 501,
            alertType: AlertType.expired,
            rawAlertType: 'expired',
            severity: AlertSeverity.danger,
            title: 'Live Cetirizine 10mg Expired',
            message: 'Batch #B-2025-014 expired in 2026-09.',
            referenceTable: 'batches',
            referenceId: 40,
            isResolved: false,
            createdAt: DateTime(2026, 12, 5, 9, 0),
          ),
          AlertModel(
            id: 502,
            alertType: AlertType.lowStock,
            rawAlertType: 'low_stock',
            severity: AlertSeverity.warning,
            title: 'Live Amoxicillin 250mg Low Stock',
            message: '04 Packs left · Reorder at 15',
            referenceTable: 'medicines',
            referenceId: 11,
            isResolved: false,
            createdAt: DateTime(2026, 12, 5, 11, 0),
          ),
        ],
      );

      final authProvider = createAuthenticatedAdmin();
      final dashboardProvider = DashboardProvider(
        saleService: saleService,
        medicineService: medicineService,
        clock: () => fixedNow,
        autoRefreshInterval: const Duration(seconds: 60),
      );
      final alertProvider = AlertProvider(service: alertService);

      // 1. Desktop (1440x900)
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        buildLiveDashboardApp(
          authProvider: authProvider,
          dashboardProvider: dashboardProvider,
          alertProvider: alertProvider,
        ),
      );
      await tester.pumpAndSettle();

      // Dynamic date & Freshness Pill (no static Wed, 18 Nov 2026)
      expect(find.text('Sat, 05 Dec 2026'), findsOneWidget);
      expect(find.text('Wed, 18 Nov 2026'), findsNothing);
      expect(find.byKey(const Key('dashboard_freshness_pill')), findsOneWidget);
      expect(find.text('Updated 17:15'), findsOneWidget);
      expect(find.byKey(const Key('dashboard_refresh_button')), findsOneWidget);

      // Live KPI values (including live unsettled credit bills)
      expect(find.text('Rs. 4,150.00'), findsOneWidget);
      expect(find.text('2 bills completed today'), findsOneWidget);
      expect(find.text('01 Item'), findsOneWidget);
      expect(find.text('01 Batch'), findsOneWidget);
      expect(find.text('1 expired · Eligible for return'), findsOneWidget);
      expect(find.text('Rs. 1,850.00'), findsOneWidget);
      expect(find.text('2 unsettled credit bills'), findsOneWidget);
      // Never flashes static mock numbers
      expect(find.text('Rs. 48,750.00'), findsNothing);
      expect(find.text('Rs. 284,600.00 total'), findsNothing);

      // Live 7-day sales chart
      expect(find.text('Rs. 8,950.00 total'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);

      // Live alerts & sidebar badge
      expect(find.text('View all (3)'), findsOneWidget);
      expect(find.text('Live Cetirizine 10mg Expired'), findsOneWidget);
      expect(find.text('Live Amoxicillin 250mg Low Stock'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);

      // Live Watchlist rows present, desktop has NO horizontal scroll hint
      expect(find.text('Live Cetirizine 10mg'), findsOneWidget);
      expect(find.text('Live Amoxicillin 250mg'), findsOneWidget);
      expect(find.text('Live Paracetamol 500mg'), findsOneWidget);
      expect(
        find.byKey(const Key('dashboard_watchlist_scroll_hint')),
        findsNothing,
      );

      // 2. Mobile (390x844) with zero overflow, secondary date/pill row & mobile watchlist cards
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('dashboard_menu_button')), findsOneWidget);
      expect(find.byKey(const Key('dashboard_refresh_button')), findsOneWidget);
      expect(find.byKey(const Key('dashboard_freshness_pill')), findsOneWidget);
      expect(find.text('Sat, 05 Dec 2026'), findsOneWidget);
      expect(find.text('Updated 17:15'), findsOneWidget);
      expect(find.text('Rs. 4,150.00'), findsOneWidget);
      expect(
        find.byKey(const Key('dashboard_watchlist_mobile_list')),
        findsOneWidget,
      );
      expect(find.byType(InventoryWatchlistMobileCard), findsNWidgets(3));
      expect(
        find.byKey(const Key('dashboard_watchlist_scroll_hint')),
        findsNothing,
      );

      // 3. Tablet (800x900) keeps horizontal-scroll table with scroll hint
      tester.view.physicalSize = const Size(800, 900);
      await tester.pumpAndSettle();

      expect(find.byType(InventoryWatchlistRow), findsNWidgets(3));
      expect(
        find.byKey(const Key('dashboard_watchlist_scroll_hint')),
        findsOneWidget,
      );
      expect(
        find.text('Scroll horizontally to view all columns'),
        findsOneWidget,
      );

      // Unmount cleanly so auto-refresh timer stops with zero pending timers
      await tester.pumpWidget(const SizedBox.shrink());
      expect(dashboardProvider.isAutoRefreshActive, isFalse);
      dashboardProvider.dispose();
      alertProvider.dispose();
      authProvider.dispose();
    });

    testWidgets(
        'renders initial loading, empty 7-day sales (with Start New Sale CTA), zero alerts, empty watchlist search + Clear Search, and per-section error + Retry recovery',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final initialSalesCompleter =
          Completer<PaginatedResponse<SaleSummaryModel>>();
      final initialMedicinesCompleter =
          Completer<PaginatedResponse<MedicineModel>>();

      var useCompleters = true;
      var failSales = false;
      var failMedicines = false;
      var failAlerts = false;
      var currentSales = <SaleSummaryModel>[];
      var currentMedicines = <MedicineModel>[
        MedicineModel(
          id: 20,
          categoryId: 1,
          categoryName: 'Analgesics',
          name: 'Panadol Advance 500mg',
          sellingPrice: 120,
          availableStock: 50,
          earliestBatchNumber: 'B-2026-111',
          earliestExpiryDate: DateTime(2028, 3, 1),
        ),
      ];

      final saleService = _LiveFakeSaleService(
        onFetchSales: (_) async {
          if (useCompleters) return initialSalesCompleter.future;
          if (failSales) {
            throw const ApiException(
              code: 'SALES_UNAVAILABLE',
              message: 'Sales service temporarily offline.',
              statusCode: 503,
            );
          }
          return PaginatedResponse(
            items: currentSales,
            pagination: PaginationMeta(
              page: 1,
              limit: 100,
              totalRecords: currentSales.length,
              totalPages: 1,
              hasNextPage: false,
              hasPrevPage: false,
            ),
          );
        },
      );
      final medicineService = _LiveFakeMedicineService(
        onFetchMedicines: () async {
          if (useCompleters) return initialMedicinesCompleter.future;
          if (failMedicines) {
            throw const ApiException(
              code: 'CATALOG_UNAVAILABLE',
              message: 'Inventory catalog failed to load.',
              statusCode: 503,
            );
          }
          return PaginatedResponse(
            items: currentMedicines,
            pagination: PaginationMeta(
              page: 1,
              limit: 50,
              totalRecords: currentMedicines.length,
              totalPages: 1,
              hasNextPage: false,
              hasPrevPage: false,
            ),
          );
        },
      );
      final alertService = _LiveFakeAlertService(
        summary: const AlertSummary(
          totalActive: 0,
          dangerCount: 0,
          warningCount: 0,
          infoCount: 0,
          expiredCount: 0,
          expiringSoonCount: 0,
          lowStockCount: 0,
        ),
        alerts: const [],
        onFetch: () {
          if (failAlerts) {
            throw const ApiException(
              code: 'ALERTS_UNAVAILABLE',
              message: 'Alert engine unreachable.',
              statusCode: 503,
            );
          }
        },
      );

      final authProvider = createAuthenticatedAdmin();
      final dashboardProvider = DashboardProvider(
        saleService: saleService,
        medicineService: medicineService,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      final alertProvider = AlertProvider(service: alertService);
      final posProvider = PosProvider(
        saleService: saleService,
        medicineService: medicineService,
      );

      await tester.pumpWidget(
        buildLiveDashboardApp(
          authProvider: authProvider,
          dashboardProvider: dashboardProvider,
          alertProvider: alertProvider,
          posProvider: posProvider,
        ),
      );
      await tester.pump();

      // 1. Initial loading view shown; static mock numbers NEVER flashed
      expect(find.byKey(const Key('dashboard_initial_loading')), findsOneWidget);
      expect(find.text('Loading dashboard metrics...'), findsOneWidget);
      expect(find.text('Rs. 48,750.00'), findsNothing);
      expect(find.text('Rs. 284,600.00 total'), findsNothing);

      // Resolve initial fetch with empty 7-day sales & 0 alerts
      useCompleters = false;
      initialSalesCompleter.complete(
        const PaginatedResponse(
          items: [],
          pagination: PaginationMeta.empty(limit: 100),
        ),
      );
      initialMedicinesCompleter.complete(
        PaginatedResponse(
          items: currentMedicines,
          pagination: const PaginationMeta(
            page: 1,
            limit: 50,
            totalRecords: 1,
            totalPages: 1,
            hasNextPage: false,
            hasPrevPage: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 2. Empty 7-day sales state keeps Rs. 0.00 total & shows Start New Sale CTA
      expect(find.text('Rs. 0.00 total'), findsOneWidget);
      expect(
        find.byKey(const Key('dashboard_sales_empty_state')),
        findsOneWidget,
      );
      expect(find.text('No sales in the last 7 days'), findsOneWidget);
      expect(find.text('Start New Sale'), findsOneWidget);

      // Zero active alerts state shows View all (0) + check circle + copy
      expect(find.text('View all (0)'), findsOneWidget);
      expect(
        find.byKey(const Key('dashboard_alerts_empty_state')),
        findsOneWidget,
      );
      expect(find.text('No active alerts right now.'), findsOneWidget);

      // 3. Empty watchlist search + Clear Search restores rows
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('dashboard_search_bar')),
          matching: find.byType(TextField),
        ),
        'NoSuchMedicineXYZ',
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('dashboard_watchlist_empty_search')),
        findsOneWidget,
      );
      expect(find.text('No medicines match your search'), findsOneWidget);
      expect(find.text('Clear Search'), findsOneWidget);

      await tester.ensureVisible(find.text('Clear Search'));
      await tester.tap(find.text('Clear Search'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('dashboard_watchlist_empty_search')),
        findsNothing,
      );
      expect(find.text('Panadol Advance 500mg'), findsOneWidget);

      // Tapping Start New Sale opens POS Checkout
      await tester.ensureVisible(find.text('Start New Sale'));
      await tester.tap(find.text('Start New Sale'));
      await tester.pumpAndSettle();
      expect(dashboardProvider.selectedNavId, 'checkout');
      expect(posProvider.activeTab, PosWorkspaceTab.checkout);

      // 4. Per-section API errors & Retry recovery on a fresh provider instance
      failSales = true;
      failAlerts = true;
      failMedicines = false;

      final retryDashboard = DashboardProvider(
        saleService: saleService,
        medicineService: medicineService,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      final retryAlerts = AlertProvider(service: alertService);

      await tester.pumpWidget(
        buildLiveDashboardApp(
          authProvider: authProvider,
          dashboardProvider: retryDashboard,
          alertProvider: retryAlerts,
          posProvider: posProvider,
        ),
      );
      await tester.pumpAndSettle();

      // Sales & Alerts fail independently while Watchlist still renders
      expect(
        find.byKey(const Key('dashboard_sales_error_state')),
        findsOneWidget,
      );
      expect(find.text('Unable to load sales data'), findsOneWidget);
      expect(
        find.text('Sales service temporarily offline.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('dashboard_alerts_error_state')),
        findsOneWidget,
      );
      expect(find.text('Unable to load alerts'), findsOneWidget);
      expect(find.text('Panadol Advance 500mg'), findsOneWidget);

      // Recover Sales & Alerts via Retry buttons
      failSales = false;
      failAlerts = false;
      currentSales = [
        SaleSummaryModel(
          id: 9,
          invoiceNumber: 'INV-20261205-009',
          userId: 1,
          subtotal: 3200,
          discountAmount: 0,
          totalAmount: 3200,
          paymentType: SalePaymentType.cash,
          paidAmount: 3200,
          creditAmount: 0,
          paymentStatus: SalePaymentStatus.paid,
          createdAt: DateTime(2026, 12, 5, 16, 0),
        ),
      ];

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('dashboard_sales_error_state')),
          matching: find.text('Retry'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('dashboard_sales_error_state')),
        findsNothing,
      );
      expect(find.text('Rs. 3,200.00 total'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('dashboard_alerts_error_state')),
          matching: find.text('Retry'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('dashboard_alerts_error_state')),
        findsNothing,
      );
      expect(find.text('No active alerts right now.'), findsOneWidget);

      // 5. Watchlist error + Retry recovery
      failMedicines = true;
      final watchlistErrDashboard = DashboardProvider(
        saleService: saleService,
        medicineService: medicineService,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      await tester.pumpWidget(
        buildLiveDashboardApp(
          authProvider: authProvider,
          dashboardProvider: watchlistErrDashboard,
          alertProvider: retryAlerts,
          posProvider: posProvider,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('dashboard_watchlist_error_state')),
        findsOneWidget,
      );
      expect(find.text('Unable to load watchlist'), findsOneWidget);
      expect(find.text('Inventory catalog failed to load.'), findsOneWidget);

      failMedicines = false;
      await tester.ensureVisible(
        find.descendant(
          of: find.byKey(const Key('dashboard_watchlist_error_state')),
          matching: find.text('Retry'),
        ),
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('dashboard_watchlist_error_state')),
          matching: find.text('Retry'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('dashboard_watchlist_error_state')),
        findsNothing,
      );
      expect(find.text('Panadol Advance 500mg'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      dashboardProvider.dispose();
      retryDashboard.dispose();
      watchlistErrDashboard.dispose();
      alertProvider.dispose();
      retryAlerts.dispose();
      posProvider.dispose();
      authProvider.dispose();
    });

    testWidgets(
        'manual Refresh reloads live data while disabling button & showing 2px progress bar, and auto-refresh timer stops cleanly on tab switch and dispose',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var now = DateTime(2026, 12, 5, 17, 15);
      var todayAmount = 1000.0;
      Completer<PaginatedResponse<SaleSummaryModel>>? pendingRefreshCompleter;

      final saleService = _LiveFakeSaleService(
        onFetchSales: (paymentStatus) async {
          final completer = pendingRefreshCompleter;
          if (completer != null && paymentStatus == null) {
            return completer.future;
          }
          if (paymentStatus != null) {
            return const PaginatedResponse(
              items: [],
              pagination: PaginationMeta.empty(limit: 100),
            );
          }
          return PaginatedResponse(
            items: [
              SaleSummaryModel(
                id: 1,
                invoiceNumber: 'INV-1',
                userId: 1,
                subtotal: todayAmount,
                discountAmount: 0,
                totalAmount: todayAmount,
                paymentType: SalePaymentType.cash,
                paidAmount: todayAmount,
                creditAmount: 0,
                paymentStatus: SalePaymentStatus.paid,
                createdAt: DateTime(2026, 12, 5, 12, 0),
              ),
            ],
            pagination: const PaginationMeta(
              page: 1,
              limit: 100,
              totalRecords: 1,
              totalPages: 1,
              hasNextPage: false,
              hasPrevPage: false,
            ),
          );
        },
      );
      final medicineService = _LiveFakeMedicineService(medicines: const []);
      final alertService = _LiveFakeAlertService(
        summary: const AlertSummary(
          totalActive: 0,
          dangerCount: 0,
          warningCount: 0,
          infoCount: 0,
          expiredCount: 0,
          expiringSoonCount: 0,
          lowStockCount: 0,
        ),
        alerts: const [],
      );

      final authProvider = createAuthenticatedAdmin();
      final dashboardProvider = DashboardProvider(
        saleService: saleService,
        medicineService: medicineService,
        clock: () => now,
        autoRefreshInterval: const Duration(seconds: 30),
      );
      final alertProvider = AlertProvider(service: alertService);

      await tester.pumpWidget(
        buildLiveDashboardApp(
          authProvider: authProvider,
          dashboardProvider: dashboardProvider,
          alertProvider: alertProvider,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rs. 1,000.00'), findsOneWidget);
      expect(find.text('Updated 17:15'), findsOneWidget);
      expect(dashboardProvider.isAutoRefreshActive, isTrue);

      final initialAlertFetches = alertService.summaryFetchCount;

      // Trigger manual refresh with an in-flight completer
      now = DateTime(2026, 12, 5, 17, 20);
      todayAmount = 2750.0;
      pendingRefreshCompleter =
          Completer<PaginatedResponse<SaleSummaryModel>>();

      await tester.tap(find.byKey(const Key('dashboard_refresh_button')));
      await tester.pump();

      // While in flight: button disabled, progress bar visible, pill reads Refreshing...
      final refreshBtn = tester.widget<IconButton>(
        find.byKey(const Key('dashboard_refresh_button')),
      );
      expect(refreshBtn.onPressed, isNull);
      expect(
        find.byKey(const Key('dashboard_refresh_progress')),
        findsOneWidget,
      );
      expect(find.text('Refreshing...'), findsOneWidget);

      // Complete refresh
      pendingRefreshCompleter.complete(
        PaginatedResponse(
          items: [
            SaleSummaryModel(
              id: 2,
              invoiceNumber: 'INV-2',
              userId: 1,
              subtotal: todayAmount,
              discountAmount: 0,
              totalAmount: todayAmount,
              paymentType: SalePaymentType.cash,
              paidAmount: todayAmount,
              creditAmount: 0,
              paymentStatus: SalePaymentStatus.paid,
              createdAt: DateTime(2026, 12, 5, 17, 18),
            ),
          ],
          pagination: const PaginationMeta(
            page: 1,
            limit: 100,
            totalRecords: 1,
            totalPages: 1,
            hasNextPage: false,
            hasPrevPage: false,
          ),
        ),
      );
      pendingRefreshCompleter = null;
      await tester.pumpAndSettle();

      expect(find.text('Rs. 2,750.00'), findsOneWidget);
      expect(find.text('Updated 17:20'), findsOneWidget);
      expect(
        find.byKey(const Key('dashboard_refresh_progress')),
        findsNothing,
      );
      expect(alertService.summaryFetchCount, greaterThan(initialAlertFetches));

      // Auto-refresh tick fires after 30s and updates Dashboard & Alerts
      now = DateTime(2026, 12, 5, 17, 21);
      todayAmount = 3100.0;
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(find.text('Rs. 3,100.00'), findsOneWidget);
      expect(find.text('Updated 17:21'), findsOneWidget);

      // Navigating away from Dashboard stops auto-refresh timer immediately
      await tester.tap(find.text('Medicines'));
      await tester.pumpAndSettle();
      expect(dashboardProvider.selectedNavId, 'medicines');
      expect(dashboardProvider.isAutoRefreshActive, isFalse);

      // Returning to Dashboard resumes auto-refresh timer
      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();
      expect(dashboardProvider.selectedNavId, 'dashboard');
      expect(dashboardProvider.isAutoRefreshActive, isTrue);

      // Disposing widget stops auto-refresh cleanly (zero pending timers on teardown)
      await tester.pumpWidget(const SizedBox.shrink());
      expect(dashboardProvider.isAutoRefreshActive, isFalse);

      dashboardProvider.dispose();
      alertProvider.dispose();
      authProvider.dispose();
    });

    testWidgets(
        'all 4 KPI drill-downs and Watchlist row tap navigate with exact target filters',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final saleService = _LiveFakeSaleService(
        sevenDaySales: [
          SaleSummaryModel(
            id: 10,
            invoiceNumber: 'INV-20261205-010',
            userId: 1,
            customerId: 5,
            customerName: 'Saman Silva',
            subtotal: 1200,
            discountAmount: 0,
            totalAmount: 1200,
            paymentType: SalePaymentType.credit,
            paidAmount: 0,
            creditAmount: 1200,
            paymentStatus: SalePaymentStatus.unpaid,
            createdAt: DateTime(2026, 12, 5, 15, 0),
          ),
        ],
      );
      final medicineService = _LiveFakeMedicineService(
        medicines: [
          MedicineModel(
            id: 42,
            categoryId: 1,
            categoryName: 'Analgesics',
            name: 'Watchlist Panadol 500mg',
            sellingPrice: 120,
            availableStock: 25,
            earliestBatchNumber: 'B-2026-42',
            earliestExpiryDate: DateTime(2028, 1, 1),
          ),
        ],
      );
      final alertService = _LiveFakeAlertService(
        summary: const AlertSummary(
          totalActive: 2,
          dangerCount: 0,
          warningCount: 2,
          infoCount: 0,
          expiredCount: 0,
          expiringSoonCount: 1,
          lowStockCount: 1,
        ),
        alerts: const [],
      );

      final authProvider = createAuthenticatedAdmin();
      final dashboardProvider = DashboardProvider(
        saleService: saleService,
        medicineService: medicineService,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      final alertProvider = AlertProvider(service: alertService);
      final posProvider = PosProvider(
        saleService: saleService,
        medicineService: medicineService,
      );

      await tester.pumpWidget(
        buildLiveDashboardApp(
          authProvider: authProvider,
          dashboardProvider: dashboardProvider,
          alertProvider: alertProvider,
          posProvider: posProvider,
        ),
      );
      await tester.pumpAndSettle();

      // 1. Today's Sales KPI -> POS History filtered to today
      await tester.tap(find.byKey(const Key('dashboard_kpi_todaySales')));
      await tester.pumpAndSettle();
      expect(dashboardProvider.selectedNavId, 'checkout');
      expect(posProvider.activeTab, PosWorkspaceTab.history);
      expect(posProvider.dateFrom, DateTime(2026, 12, 5));
      expect(posProvider.dateTo, DateTime(2026, 12, 5));

      // 2. Outstanding Credit KPI -> POS History filtered to unpaid
      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dashboard_kpi_creditDue')));
      await tester.pumpAndSettle();
      expect(dashboardProvider.selectedNavId, 'checkout');
      expect(posProvider.activeTab, PosWorkspaceTab.history);
      expect(posProvider.paymentStatusFilter, SalePaymentStatus.unpaid);

      // 3. Low Stock KPI -> Alerts filtered to lowStock
      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dashboard_kpi_lowStock')));
      await tester.pumpAndSettle();
      expect(dashboardProvider.selectedNavId, 'alerts');
      expect(alertProvider.typeFilter, AlertType.lowStock);

      // 4. Expiring <= 7M KPI -> Alerts filtered to expiryWarning
      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dashboard_kpi_expiring7M')));
      await tester.pumpAndSettle();
      expect(dashboardProvider.selectedNavId, 'alerts');
      expect(alertProvider.typeFilter, AlertType.expiryWarning);

      // 5. Watchlist row tap -> Medicines screen + opens Medicine Detail dialog
      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('dashboard_watchlist_row_42')),
      );
      await tester.tap(find.byKey(const Key('dashboard_watchlist_row_42')));
      await tester.pumpAndSettle();
      expect(dashboardProvider.selectedNavId, 'medicines');
      expect(find.text('Shell Catalog Panadol'), findsOneWidget);
      expect(find.byKey(const Key('medicine_detail_dialog')), findsOneWidget);
      expect(find.text('Watchlist Panadol 500mg'), findsWidgets);

      // Receive Batch from Medicine Detail switches to Receive Batches with medicine pre-selected
      await tester.tap(find.byKey(const Key('medicine_detail_receive_batch')));
      await tester.pumpAndSettle();
      expect(dashboardProvider.selectedNavId, 'receive_batches');
      expect(find.text('Watchlist Panadol 500mg'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      dashboardProvider.dispose();
      alertProvider.dispose();
      posProvider.dispose();
      authProvider.dispose();
    });

    testWidgets(
        'post-sale refresh end-to-end via MedixmartApp updates live Dashboard metrics and Alerts badge automatically after PosProvider.completeSale',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final nowIso = DateTime.now().toUtc().toIso8601String();
      final salesStore = <Map<String, dynamic>>[
        {
          'id': 1,
          'invoice_number': 'INV-INIT-001',
          'user_id': 1,
          'cashier_name': 'Ravindu Bandara',
          'subtotal': 1000.0,
          'discount_amount': 0.0,
          'total_amount': 1000.0,
          'payment_type': 'cash',
          'paid_amount': 1000.0,
          'credit_amount': 0.0,
          'payment_status': 'paid',
          'created_at': nowIso,
        },
      ];
      var activeAlertsCount = 1;

      final storage = _InMemoryTestTokenStorage({
        AuthProvider.tokenStorageKey: 'admin-jwt',
      });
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

          if (request.method == 'GET' && path == '/api/alerts/summary') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'total_active': activeAlertsCount,
                  'danger_count': 0,
                  'warning_count': activeAlertsCount,
                  'info_count': 0,
                  'expired_count': 0,
                  'expiring_soon_count': 0,
                  'low_stock_count': activeAlertsCount,
                },
              }),
              200,
            );
          }

          if (request.method == 'GET' && path == '/api/alerts') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': [
                  {
                    'id': 1,
                    'alert_type': 'low_stock',
                    'severity': 'warning',
                    'title': 'Amoxicillin Low Stock',
                    'message': '03 Packs left · Reorder at 10',
                    'reference_table': 'medicines',
                    'reference_id': 1,
                    'is_resolved': false,
                    'created_at': nowIso,
                  },
                ],
                'meta': {
                  'page': 1,
                  'limit': 3,
                  'totalRecords': activeAlertsCount,
                  'totalPages': 1,
                  'hasNextPage': false,
                  'hasPrevPage': false,
                },
              }),
              200,
            );
          }

          if (request.method == 'GET' && path == '/api/categories') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': [
                  {'id': 1, 'name': 'Analgesics'},
                ],
              }),
              200,
            );
          }

          if (request.method == 'GET' && path == '/api/medicines') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': [
                  {
                    'id': 1,
                    'category_id': 1,
                    'category_name': 'Analgesics',
                    'name': 'Live Checkout Panadol',
                    'selling_price': 500.0,
                    'reorder_level': 10,
                    'is_active': true,
                    'available_stock': 20,
                  },
                ],
                'meta': {
                  'page': 1,
                  'limit': 50,
                  'totalRecords': 1,
                  'totalPages': 1,
                  'hasNextPage': false,
                  'hasPrevPage': false,
                },
              }),
              200,
            );
          }

          if (request.method == 'GET' && path == '/api/customers/outstanding-credit') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': const [],
                'meta': {'total': 0},
              }),
              200,
            );
          }

          if (request.method == 'GET' && path == '/api/reports/sales') {
            final totalCents = salesStore.fold<int>(
              0,
              (sum, s) => sum + ((s['total_amount'] as num) * 100).round(),
            );
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'from': request.url.queryParameters['from'],
                  'to': request.url.queryParameters['to'],
                  'rows': salesStore,
                  'totals': {
                    'transactions': salesStore.length,
                    'total_amount': (totalCents / 100).toStringAsFixed(2),
                    'paid_amount': (totalCents / 100).toStringAsFixed(2),
                    'credit_amount': '0.00',
                  },
                },
              }),
              200,
            );
          }

          if (request.method == 'GET' && path == '/api/reports/stock') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'rows': [
                    {
                      'id': 1,
                      'name': 'Live Checkout Panadol',
                      'category': 'Analgesics',
                      'reorder_level': 10,
                      'total_stock': 20,
                      'sellable_stock': 20,
                      'low_stock': false,
                    },
                  ],
                  'totals': {
                    'medicines': 1,
                    'total_stock': 20,
                    'sellable_stock': 20,
                    'low_stock': activeAlertsCount,
                  },
                },
              }),
              200,
            );
          }

          if (request.method == 'GET' && path == '/api/sales') {
            final status = request.url.queryParameters['payment_status'];
            final filtered = status == null
                ? salesStore
                : salesStore
                    .where((s) => s['payment_status'] == status)
                    .toList();
            return http.Response(
              jsonEncode({
                'success': true,
                'data': filtered,
                'meta': {
                  'page': 1,
                  'limit': 100,
                  'totalRecords': filtered.length,
                  'totalPages': 1,
                  'hasNextPage': false,
                  'hasPrevPage': false,
                },
              }),
              200,
            );
          }

          if (request.method == 'POST' && path == '/api/sales') {
            final created = <String, dynamic>{
              'id': 2,
              'invoice_number': 'INV-NEW-002',
              'user_id': 1,
              'cashier_name': 'Ravindu Bandara',
              'subtotal': 500.0,
              'discount_amount': 0.0,
              'total_amount': 500.0,
              'payment_type': 'cash',
              'paid_amount': 500.0,
              'credit_amount': 0.0,
              'payment_status': 'paid',
              'created_at': DateTime.now().toUtc().toIso8601String(),
            };
            salesStore.add(created);
            activeAlertsCount = 2;
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'sale': created,
                  'items': [
                    {
                      'id': 11,
                      'medicine_id': 1,
                      'medicine_name': 'Live Checkout Panadol',
                      'batch_id': 1,
                      'batch_number': 'B-2026-01',
                      'quantity': 1,
                      'unit_price': 500.0,
                      'subtotal': 500.0,
                    },
                  ],
                },
              }),
              201,
            );
          }

          if (request.method == 'GET' && path == '/api/sales/2') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'sale': salesStore.last,
                  'items': [
                    {
                      'id': 11,
                      'medicine_id': 1,
                      'medicine_name': 'Live Checkout Panadol',
                      'batch_id': 1,
                      'batch_number': 'B-2026-01',
                      'quantity': 1,
                      'unit_price': 500.0,
                      'subtotal': 500.0,
                    },
                  ],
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

      // Initial Dashboard shows Rs. 1,000.00 (1 bill) and alert count 1
      expect(find.text('Rs. 1,000.00'), findsOneWidget);
      expect(find.text('1 bill completed today'), findsOneWidget);
      expect(find.text('View all (1)'), findsOneWidget);

      // Navigate to POS Checkout via sidebar and complete a Rs. 500.00 cash sale
      await tester.tap(find.text('Checkout'));
      await tester.pumpAndSettle();

      final posElement = tester.element(find.text('POS Checkout').first);
      final posProvider = Provider.of<PosProvider>(posElement, listen: false);
      final dashboardProvider =
          Provider.of<DashboardProvider>(posElement, listen: false);
      expect(dashboardProvider.isAutoRefreshActive, isFalse);

      posProvider.addMedicine(posProvider.catalogMedicines.first);
      await posProvider.completeSale();
      await tester.pumpAndSettle();

      // Alert preview refreshed immediately (badge updated to 2) & dashboard marked dirty
      expect(find.text('2'), findsOneWidget);
      expect(dashboardProvider.isDirty, isTrue);

      // Returning to Dashboard automatically refreshes live totals without manual Refresh
      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();

      expect(find.text('Rs. 1,500.00'), findsOneWidget);
      expect(find.text('2 bills completed today'), findsOneWidget);
      expect(find.text('View all (2)'), findsOneWidget);

      // Sign out cleanly cancels timers and resets providers
      await tester.tap(find.byKey(const Key('sidebar_logout_button')));
      await tester.pumpAndSettle();
      expect(find.text('Staff Sign In'), findsOneWidget);
      expect(dashboardProvider.isAutoRefreshActive, isFalse);
    });

    testWidgets(
        'partial-only credit KPI drills down to partial filter, returning from Medicines/Alerts refreshes live snapshot, and retrying failed initial sales keeps dash header without Rs. 0.00 flash',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 1. Partial-only Outstanding Credit KPI drills down to SalePaymentStatus.partial
      var medicineFetchCount = 0;
      var failSalesOnce = false;
      Completer<PaginatedResponse<SaleSummaryModel>>? retrySalesCompleter;

      final partialOnlySales = [
        SaleSummaryModel(
          id: 71,
          invoiceNumber: 'INV-20261205-071',
          userId: 1,
          customerId: 9,
          customerName: 'Nimal Perera',
          subtotal: 2000,
          discountAmount: 0,
          totalAmount: 2000,
          paymentType: SalePaymentType.split,
          paidAmount: 1200,
          creditAmount: 800,
          paymentStatus: SalePaymentStatus.partial,
          createdAt: DateTime(2026, 12, 5, 13, 0),
        ),
      ];

      final saleService = _LiveFakeSaleService(
        onFetchSales: (paymentStatus) async {
          final completer = retrySalesCompleter;
          if (completer != null) {
            return completer.future;
          }
          if (failSalesOnce) {
            throw const ApiException(
              code: 'SALES_DOWN',
              message: 'Sales API offline.',
              statusCode: 503,
            );
          }
          final filtered = paymentStatus == null
              ? partialOnlySales
              : partialOnlySales
                  .where((s) => s.paymentStatus == paymentStatus)
                  .toList(growable: false);
          return PaginatedResponse(
            items: filtered,
            pagination: PaginationMeta(
              page: 1,
              limit: 100,
              totalRecords: filtered.length,
              totalPages: 1,
              hasNextPage: false,
              hasPrevPage: false,
            ),
          );
        },
      );

      final medicineService = _LiveFakeMedicineService(
        onFetchMedicines: () async {
          medicineFetchCount++;
          return const PaginatedResponse(
            items: [
              MedicineModel(
                id: 55,
                categoryId: 2,
                categoryName: 'Antibiotics',
                name: 'Azithromycin 500mg',
                sellingPrice: 380,
                reorderLevel: 10,
              ),
            ],
            pagination: PaginationMeta(
              page: 1,
              limit: 50,
              totalRecords: 1,
              totalPages: 1,
              hasNextPage: false,
              hasPrevPage: false,
            ),
          );
        },
      );

      // Alert snapshot loaded via DashboardProvider.alertService (full 50-limit path)
      // includes an alert for medicine #55 even when AlertProvider preview is empty.
      final dashboardAlertService = _LiveFakeAlertService(
        summary: const AlertSummary(
          totalActive: 1,
          dangerCount: 0,
          warningCount: 1,
          infoCount: 0,
          expiredCount: 0,
          expiringSoonCount: 0,
          lowStockCount: 1,
        ),
        alerts: [
          AlertModel(
            id: 901,
            alertType: AlertType.lowStock,
            rawAlertType: 'low_stock',
            severity: AlertSeverity.warning,
            title: 'Azithromycin 500mg Low Stock',
            message: 'Azithromycin 500mg has 4 sellable unit(s) remaining.',
            referenceTable: 'medicines',
            referenceId: 55,
            isResolved: false,
            createdAt: DateTime(2026, 12, 5, 12, 0),
          ),
        ],
      );

      final emptyPreviewAlertService = _LiveFakeAlertService(
        summary: const AlertSummary(
          totalActive: 1,
          dangerCount: 0,
          warningCount: 1,
          infoCount: 0,
          expiredCount: 0,
          expiringSoonCount: 0,
          lowStockCount: 1,
        ),
        alerts: const [],
      );

      final authProvider = createAuthenticatedAdmin();
      final dashboardProvider = DashboardProvider(
        saleService: saleService,
        medicineService: medicineService,
        alertService: dashboardAlertService,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      final alertProvider = AlertProvider(service: emptyPreviewAlertService);
      final posProvider = PosProvider(
        saleService: saleService,
        medicineService: medicineService,
      );

      await tester.pumpWidget(
        buildLiveDashboardApp(
          authProvider: authProvider,
          dashboardProvider: dashboardProvider,
          alertProvider: alertProvider,
          posProvider: posProvider,
        ),
      );
      await tester.pumpAndSettle();

      // Uses DashboardProvider's own alert snapshot when hasLoadedAlertSnapshot == true
      expect(dashboardProvider.hasLoadedAlertSnapshot, isTrue);
      expect(find.text('04 Units'), findsOneWidget);

      // Tapping partial-only Outstanding Credit KPI opens POS History filtered to partial
      expect(find.text('Rs. 800.00'), findsOneWidget);
      await tester.tap(find.byKey(const Key('dashboard_kpi_creditDue')));
      await tester.pumpAndSettle();
      expect(dashboardProvider.selectedNavId, 'checkout');
      expect(posProvider.activeTab, PosWorkspaceTab.history);
      expect(posProvider.paymentStatusFilter, SalePaymentStatus.partial);

      // Returning from Medicines marks dashboard dirty and silently refreshes live watchlist
      await tester.tap(find.text('Medicines'));
      await tester.pumpAndSettle();
      final countBeforeReturn = medicineFetchCount;

      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();
      expect(medicineFetchCount, greaterThan(countBeforeReturn));

      // Returning from Alerts also marks dashboard dirty and refreshes live snapshot
      await tester.tap(find.text('Alerts'));
      await tester.pumpAndSettle();
      final countBeforeAlertsReturn = medicineFetchCount;

      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();
      expect(medicineFetchCount, greaterThan(countBeforeAlertsReturn));

      // 2. Retrying failed initial sales keeps '—' header (never flashes 'Rs. 0.00 total')
      failSalesOnce = true;
      final retryHeaderDashboard = DashboardProvider(
        saleService: saleService,
        medicineService: medicineService,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );

      await tester.pumpWidget(
        buildLiveDashboardApp(
          authProvider: authProvider,
          dashboardProvider: retryHeaderDashboard,
          alertProvider: alertProvider,
          posProvider: posProvider,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('dashboard_sales_error_state')),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_7day_total'))).data,
        '—',
      );

      // Start retry in flight -> header stays '—' and never flashes 'Rs. 0.00 total'
      failSalesOnce = false;
      retrySalesCompleter = Completer<PaginatedResponse<SaleSummaryModel>>();
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('dashboard_sales_error_state')),
          matching: find.text('Retry'),
        ),
      );
      await tester.pump();

      expect(
        tester.widget<Text>(find.byKey(const Key('dashboard_7day_total'))).data,
        '—',
      );
      expect(find.text('Rs. 0.00 total'), findsNothing);

      retrySalesCompleter.complete(
        PaginatedResponse(
          items: partialOnlySales,
          pagination: const PaginationMeta(
            page: 1,
            limit: 100,
            totalRecords: 1,
            totalPages: 1,
            hasNextPage: false,
            hasPrevPage: false,
          ),
        ),
      );
      retrySalesCompleter = null;
      await tester.pumpAndSettle();

      expect(find.text('Rs. 2,000.00 total'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      dashboardProvider.dispose();
      retryHeaderDashboard.dispose();
      alertProvider.dispose();
      posProvider.dispose();
      authProvider.dispose();
    });

    testWidgets(
        'pull-to-refresh on live Dashboard triggers fresh sales, watchlist, and alert loads',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var salesFetches = 0;
      var medicineFetches = 0;
      final alertService = _LiveFakeAlertService(
        summary: const AlertSummary(
          totalActive: 1,
          dangerCount: 0,
          warningCount: 1,
          infoCount: 0,
          lowStockCount: 1,
          expiringSoonCount: 0,
          expiredCount: 0,
        ),
        alerts: const [],
      );
      final saleService = _LiveFakeSaleService(
        onFetchSales: (_) async {
          salesFetches++;
          return const PaginatedResponse(
            items: [],
            pagination: PaginationMeta(
              page: 1,
              limit: 100,
              totalRecords: 0,
              totalPages: 1,
              hasNextPage: false,
              hasPrevPage: false,
            ),
          );
        },
      );
      final medicineService = _LiveFakeMedicineService(
        onFetchMedicines: () async {
          medicineFetches++;
          return const PaginatedResponse(
            items: [
              MedicineModel(
                id: 42,
                categoryId: 1,
                categoryName: 'Analgesics',
                name: 'Mobile Pull Panadol',
                sellingPrice: 120,
                availableStock: 25,
              ),
            ],
            pagination: PaginationMeta(
              page: 1,
              limit: 50,
              totalRecords: 1,
              totalPages: 1,
              hasNextPage: false,
              hasPrevPage: false,
            ),
          );
        },
      );

      final authProvider = AuthProvider(
        authService: const _NoOpAuthService(),
        tokenStorage: _InMemoryTestTokenStorage({
          'medixmart_jwt_token': 'test.jwt.token',
        }),
        initialStatus: AuthStatus.authenticated,
        initialUser: const UserModel(id: 1, username: 'admin', role: 'admin'),
        initialToken: 'test.jwt.token',
      );

      final dashboardProvider = DashboardProvider(
        saleService: saleService,
        medicineService: medicineService,
        alertService: alertService,
        autoRefreshInterval: null,
      );
      final alertProvider = AlertProvider(service: alertService);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
            ChangeNotifierProvider<DashboardProvider>.value(
              value: dashboardProvider,
            ),
            ChangeNotifierProvider<AlertProvider>.value(value: alertProvider),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const AdminDashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final initialSales = salesFetches;
      final initialMedicines = medicineFetches;
      final initialAlerts = alertService.summaryFetchCount;

      expect(
        find.byKey(const Key('dashboard_refresh_indicator')),
        findsOneWidget,
      );

      await tester.fling(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();

      expect(salesFetches, greaterThan(initialSales));
      expect(medicineFetches, greaterThan(initialMedicines));
      expect(alertService.summaryFetchCount, greaterThan(initialAlerts));

      await tester.pumpWidget(const SizedBox.shrink());
      dashboardProvider.dispose();
      alertProvider.dispose();
      authProvider.dispose();
    });

    testWidgets(
        'Watchlist drilldown preserves updated stock, status, and FEFO data after catalog was already cached earlier',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var currentMedicines = <MedicineModel>[
        MedicineModel(
          id: 501,
          categoryId: 1,
          categoryName: 'Analgesics',
          name: 'Paracetamol 500mg',
          genericName: 'Acetaminophen',
          brand: 'Panadol',
          dosageForm: 'Tablet',
          strength: '500mg',
          sellingPrice: 120.0,
          costPrice: 80.0,
          reorderLevel: 10,
          availableStock: 15,
          earliestBatchNumber: 'B-OLD-01',
          earliestExpiryDate: DateTime(2028, 6, 15),
        ),
      ];

      final medicineService = _LiveFakeMedicineService(
        onFetchMedicines: () async => PaginatedResponse(
          items: currentMedicines,
          pagination: PaginationMeta(
            page: 1,
            limit: 50,
            totalRecords: currentMedicines.length,
            totalPages: 1,
            hasNextPage: false,
            hasPrevPage: false,
          ),
        ),
      );
      final saleService = _LiveFakeSaleService(
        onFetchSales: (_) async => const PaginatedResponse(
          items: [],
          pagination: PaginationMeta.empty(limit: 100),
        ),
      );
      final alertService = _LiveFakeAlertService(
        summary: const AlertSummary(
          totalActive: 0,
          dangerCount: 0,
          warningCount: 0,
          infoCount: 0,
          expiredCount: 0,
          expiringSoonCount: 0,
          lowStockCount: 0,
        ),
        alerts: const [],
      );

      final authProvider = createAuthenticatedAdmin();
      final dashboardProvider = DashboardProvider(
        saleService: saleService,
        medicineService: medicineService,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      final medicineProvider = MedicineProvider(service: medicineService);
      final alertProvider = AlertProvider(service: alertService);

      await tester.pumpWidget(
        buildLiveDashboardApp(
          authProvider: authProvider,
          dashboardProvider: dashboardProvider,
          alertProvider: alertProvider,
          medicineProvider: medicineProvider,
        ),
      );
      await tester.pumpAndSettle();

      // 1. Visit Medicines first so MedicineProvider caches 15 Units + B-OLD-01
      await tester.tap(find.text('Medicines'));
      await tester.pumpAndSettle();
      expect(medicineProvider.hasLoadedOnce, isTrue);
      expect(find.text('15 Units'), findsOneWidget);
      expect(find.text('B-OLD-01 · Exp 2028-06'), findsOneWidget);

      // 2. Stock depletes to 0 units with updated FEFO batch (and omitted
      // category_name to verify category enrichment without replacing stock)
      currentMedicines = <MedicineModel>[
        MedicineModel(
          id: 501,
          categoryId: 1,
          categoryName: null,
          name: 'Paracetamol 500mg',
          genericName: 'Acetaminophen',
          brand: 'Panadol',
          dosageForm: 'Tablet',
          strength: '500mg',
          sellingPrice: 120.0,
          costPrice: 80.0,
          reorderLevel: 10,
          availableStock: 0,
          earliestBatchNumber: 'B-DEP-02',
          earliestExpiryDate: DateTime(2027, 2, 10),
        ),
      ];

      // 3. Return to Dashboard -> refreshes Watchlist -> tap updated row
      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();
      expect(find.text('00 Units'), findsOneWidget);

      await tester.ensureVisible(find.text('Paracetamol 500mg').first);
      await tester.tap(find.text('Paracetamol 500mg').first);
      await tester.pumpAndSettle();

      // 4. Medicine Detail renders fresh stock, status, FEFO, and enriched category
      final detailDialog = find.byKey(const Key('medicine_detail_dialog'));
      expect(detailDialog, findsOneWidget);
      expect(
        find.descendant(of: detailDialog, matching: find.text('00 Units')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailDialog, matching: find.text('15 Units')),
        findsNothing,
      );
      expect(
        find.descendant(of: detailDialog, matching: find.text('Out of Stock')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailDialog, matching: find.text('B-DEP-02')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailDialog, matching: find.text('2027-02-10')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailDialog, matching: find.text('B-OLD-01')),
        findsNothing,
      );
      expect(
        find.descendant(of: detailDialog, matching: find.text('Analgesics')),
        findsOneWidget,
      );

      // Closing the modal also reflects the updated row in the catalog behind it
      await tester.tap(find.byKey(const Key('medicine_detail_close')));
      await tester.pumpAndSettle();
      expect(find.text('00 Units'), findsOneWidget);
      expect(find.text('Out of Stock'), findsOneWidget);
      expect(find.text('15 Units'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      dashboardProvider.dispose();
      alertProvider.dispose();
      authProvider.dispose();
    });

    testWidgets(
        'live Dashboard customer credit KPI shows real ledger total, surfaces inline credit error + Retry, drills down to OutstandingCreditScreen, and auto-refreshes after repayment',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var failCredit = true;
      var balance = 12500.0;
      final customerService = _LiveFakeCustomerService(
        onOutstandingCredit: (_) async {
          if (failCredit) {
            throw const ApiException(
              code: 'CREDIT_DOWN',
              message: 'Customer credit ledger unreachable.',
              statusCode: 503,
            );
          }
          if (balance <= 0) {
            return const CreditReport([], 0.0);
          }
          return CreditReport(
            [
              CreditCustomer(
                10,
                'Kamal Perera',
                '0771234567',
                balance,
                '2026-12-01T10:00:00.000Z',
              ),
            ],
            balance,
          );
        },
        onRecordPayment: (id, amount, method) async {
          balance -= double.parse(amount);
        },
      );
      final saleService = _LiveFakeSaleService(
        sevenDaySales: [
          SaleSummaryModel(
            id: 1,
            invoiceNumber: 'INV-1',
            userId: 1,
            subtotal: 2000,
            discountAmount: 0,
            totalAmount: 2000,
            paymentType: SalePaymentType.cash,
            paidAmount: 2000,
            creditAmount: 0,
            paymentStatus: SalePaymentStatus.paid,
            createdAt: DateTime(2026, 12, 5, 11, 0),
          ),
        ],
      );
      final medicineService = _LiveFakeMedicineService(medicines: const []);
      final alertService = _LiveFakeAlertService(
        summary: const AlertSummary.empty(),
        alerts: const [],
      );

      final authProvider = createAuthenticatedAdmin();
      final dashboardProvider = DashboardProvider(
        saleService: saleService,
        medicineService: medicineService,
        customerService: customerService,
        clock: () => fixedNow,
        autoRefreshInterval: const Duration(seconds: 60),
      );
      final alertProvider = AlertProvider(service: alertService);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
            ChangeNotifierProvider<DashboardProvider>.value(
              value: dashboardProvider,
            ),
            ChangeNotifierProvider<AlertProvider>.value(value: alertProvider),
            Provider<CustomerService>.value(value: customerService),
            ChangeNotifierProvider<MedicineProvider>(
              create: (_) => MedicineProvider(service: _StubMedicineService()),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const AdminDashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Credit failure surfaces inline banner without blocking sales KPI
      expect(find.text('Rs. 2,000.00'), findsOneWidget);
      expect(
        find.byKey(const Key('dashboard_credit_error_banner')),
        findsOneWidget,
      );
      expect(find.text('Customer credit ledger unreachable.'), findsOneWidget);
      expect(find.text('Unable to load credit'), findsOneWidget);

      // Retry clears banner and populates live customer credit KPI
      failCredit = false;
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('dashboard_credit_error_banner')),
          matching: find.text('Retry'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('dashboard_credit_error_banner')),
        findsNothing,
      );
      expect(find.text('Rs. 12,500.00'), findsOneWidget);
      expect(find.text('1 customer with balance due'), findsOneWidget);

      // Tapping Outstanding Credit KPI opens OutstandingCreditScreen directly
      await tester.tap(find.byKey(const Key('dashboard_kpi_creditDue')));
      await tester.pumpAndSettle();

      expect(find.byType(OutstandingCreditScreen), findsOneWidget);
      expect(find.text('Total: Rs. 12500.00'), findsOneWidget);
      expect(dashboardProvider.isAutoRefreshActive, isFalse);

      // Record Rs. 2,500 payment & return -> Dashboard immediately reflects Rs. 10,000.00
      await tester.tap(find.text('Record payment'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '2500');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Total: Rs. 10000.00'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.byType(OutstandingCreditScreen), findsNothing);
      expect(find.text('Rs. 10,000.00'), findsOneWidget);
      expect(dashboardProvider.isAutoRefreshActive, isTrue);

      // Navigating to Customers tab and returning to Dashboard also marks dirty & refreshes
      balance = 4000.0;
      await tester.tap(find.text('Customers'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dashboard'));
      await tester.pumpAndSettle();
      expect(find.text('Rs. 4,000.00'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      dashboardProvider.dispose();
      alertProvider.dispose();
      authProvider.dispose();
    });

    testWidgets(
        'MedixmartApp wires shared ApiClient into CustomersScreen and showCustomerPicker so 401 revokes session',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var revokeCustomers = false;
      var customerListCalls = 0;

      final storage = _InMemoryTestTokenStorage({
        AuthProvider.tokenStorageKey: 'admin-jwt',
      });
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
          if (path == '/api/customers') {
            customerListCalls++;
            if (revokeCustomers) {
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
                'data': [
                  {
                    'id': 1,
                    'name': 'Shared Client Customer',
                    'phone': '0771112233',
                    'date_of_birth': null,
                    'credit_limit': '5000.00',
                    'current_balance': '300.00',
                  },
                ],
                'meta': {'hasNextPage': false},
              }),
              200,
            );
          }
          if (path == '/api/customers/outstanding-credit') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': [
                  {
                    'id': 1,
                    'name': 'Shared Client Customer',
                    'phone': '0771112233',
                    'current_balance': '300.00',
                    'last_payment_date': null,
                  },
                ],
                'meta': {'total': 300},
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
          if (path == '/api/alerts' ||
              path == '/api/medicines' ||
              path == '/api/sales') {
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
          if (path == '/api/reports/sales') {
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
          if (path == '/api/categories') {
            return http.Response(
              jsonEncode({'success': true, 'data': const []}),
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

      // Dashboard loads live customer credit total via shared CustomerService
      expect(find.text('Rs. 300.00'), findsOneWidget);

      // Opening Customers tab loads through shared ApiClient (not detached instance)
      await tester.tap(find.text('Customers'));
      await tester.pumpAndSettle();
      expect(find.text('Shared Client Customer'), findsOneWidget);
      expect(customerListCalls, 1);

      // showCustomerPicker also resolves shared CustomerService from Provider
      final ctx = tester.element(find.text('Shared Client Customer'));
      final pickerFuture = showCustomerPicker(ctx);
      await tester.pumpAndSettle();
      expect(customerListCalls, 2);
      expect(find.text('Select registered customer'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await pickerFuture, isNull);

      // 401 on customer list triggers shared ApiClient.onSessionRevoked -> LoginScreen
      revokeCustomers = true;
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();
      expect(find.text('Staff Sign In'), findsOneWidget);
    });
  });
}

class _LiveFakeCustomerService extends CustomerService {
  final Future<CreditReport> Function(String search)? onOutstandingCredit;
  final Future<void> Function(int id, String amount, String method)?
      onRecordPayment;

  _LiveFakeCustomerService({
    this.onOutstandingCredit,
    this.onRecordPayment,
  }) : super(ApiClient());

  @override
  Future<List<Customer>> list({String search = ''}) async => const [];

  @override
  Future<CreditReport> outstandingCredit({String search = ''}) async {
    if (onOutstandingCredit != null) return onOutstandingCredit!(search);
    return const CreditReport([], 0.0);
  }

  @override
  Future<void> recordPayment(int id, String amount, String method) async {
    if (onRecordPayment != null) {
      await onRecordPayment!(id, amount, method);
    }
  }
}

class _LiveFakeSaleService extends SaleService {
  final List<SaleSummaryModel> sevenDaySales;
  final Future<PaginatedResponse<SaleSummaryModel>> Function(
    SalePaymentStatus? paymentStatus,
  )? onFetchSales;

  _LiveFakeSaleService({
    this.sevenDaySales = const [],
    this.onFetchSales,
  }) : super(ApiClient());

  @override
  Future<PaginatedResponse<SaleSummaryModel>> fetchSales({
    int page = 1,
    int limit = 20,
    int? customerId,
    SalePaymentType? paymentType,
    SalePaymentStatus? paymentStatus,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) async {
    if (onFetchSales != null) {
      return onFetchSales!(paymentStatus);
    }
    final filtered = paymentStatus == null
        ? sevenDaySales
        : sevenDaySales
            .where((s) => s.paymentStatus == paymentStatus)
            .toList(growable: false);
    return PaginatedResponse(
      items: filtered,
      pagination: PaginationMeta(
        page: 1,
        limit: limit,
        totalRecords: filtered.length,
        totalPages: 1,
        hasNextPage: false,
        hasPrevPage: false,
      ),
    );
  }
}

class _LiveFakeMedicineService extends MedicineService {
  final List<MedicineModel> medicines;
  final Future<PaginatedResponse<MedicineModel>> Function()? onFetchMedicines;

  _LiveFakeMedicineService({
    this.medicines = const [],
    this.onFetchMedicines,
  }) : super(ApiClient());

  @override
  Future<List<CategoryModel>> fetchCategories() async => const [
        CategoryModel(id: 1, name: 'Analgesics'),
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
    if (onFetchMedicines != null) {
      return onFetchMedicines!();
    }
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

class _LiveFakeAlertService extends AlertService {
  final AlertSummary summary;
  final List<AlertModel> alerts;
  final void Function()? onFetch;
  int summaryFetchCount = 0;

  _LiveFakeAlertService({
    required this.summary,
    required this.alerts,
    this.onFetch,
  }) : super(ApiClient());

  @override
  Future<AlertSummary> fetchSummary() async {
    summaryFetchCount++;
    onFetch?.call();
    return summary;
  }

  @override
  Future<PaginatedResponse<AlertModel>> fetchAlerts({
    bool? isResolved,
    AlertType? alertType,
    AlertSeverity? severity,
    int page = 1,
    int limit = 20,
  }) async {
    onFetch?.call();
    final filtered = alertType == null
        ? alerts
        : alerts.where((a) => a.alertType == alertType).toList(growable: false);
    return PaginatedResponse(
      items: filtered,
      pagination: PaginationMeta(
        page: 1,
        limit: limit,
        totalRecords: filtered.length,
        totalPages: 1,
        hasNextPage: false,
        hasPrevPage: false,
      ),
    );
  }
}

class _InMemoryTestTokenStorage implements TokenStorage {
  final Map<String, String> _store;

  _InMemoryTestTokenStorage([Map<String, String>? initial])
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
