import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/config/app_theme.dart';
import 'package:medixmart_app/models/admin_models.dart';
import 'package:medixmart_app/models/alert_model.dart';
import 'package:medixmart_app/models/category_model.dart';
import 'package:medixmart_app/models/medicine_model.dart';
import 'package:medixmart_app/models/paginated_response.dart';
import 'package:medixmart_app/models/sale_model.dart';
import 'package:medixmart_app/models/staff_user_model.dart';
import 'package:medixmart_app/models/supplier_model.dart';
import 'package:medixmart_app/models/user_model.dart';
import 'package:medixmart_app/providers/admin_workspace_provider.dart';
import 'package:medixmart_app/providers/alert_provider.dart';
import 'package:medixmart_app/providers/auth_provider.dart';
import 'package:medixmart_app/providers/dashboard_provider.dart';
import 'package:medixmart_app/providers/medicine_provider.dart';
import 'package:medixmart_app/providers/pos_provider.dart';
import 'package:medixmart_app/providers/server_config_provider.dart';
import 'package:medixmart_app/providers/staff_user_provider.dart';
import 'package:medixmart_app/providers/supplier_provider.dart';
import 'package:medixmart_app/screens/auth/login_screen.dart';
import 'package:medixmart_app/screens/dashboard/admin_dashboard_screen.dart';
import 'package:medixmart_app/screens/medicines/medicine_form_dialog.dart';
import 'package:medixmart_app/services/admin_settings_service.dart';
import 'package:medixmart_app/services/alert_service.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/auth_service.dart';
import 'package:medixmart_app/services/customer_service.dart';
import 'package:medixmart_app/services/medicine_service.dart';
import 'package:medixmart_app/services/report_service.dart';
import 'package:medixmart_app/services/sale_service.dart';
import 'package:medixmart_app/services/staff_user_service.dart';
import 'package:medixmart_app/services/supplier_service.dart';
import 'package:medixmart_app/utils/keyboard_shortcuts.dart';
import 'package:medixmart_app/widgets/mm_button.dart';
import 'package:medixmart_app/widgets/mm_date_picker_field.dart';
import 'package:medixmart_app/widgets/mm_shortcut_widgets.dart';
import 'package:medixmart_app/widgets/pos_search_bar.dart';
import 'package:provider/provider.dart';

class _InMemoryStorage implements TokenStorage {
  final Map<String, String> _store = {};

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async => _store[key] = value;

  @override
  Future<void> delete(String key) async => _store.remove(key);
}

class _StubAuthService extends AuthService {
  int loginCalls = 0;
  final UserModel userToReturn;

  _StubAuthService({
    UserModel? user,
  }) : userToReturn = user ??
            const UserModel(
              id: 1,
              username: 'ravindu',
              role: 'admin',
            );

  @override
  Future<AuthResponse> login(String username, String password) async {
    loginCalls++;
    return AuthResponse(
      token: 'jwt-token',
      user: userToReturn,
      expiresIn: '8h',
    );
  }

  @override
  Future<void> logout(String token) async {}
}

class _StubMedicineService extends MedicineService {
  int fetchCount = 0;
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
  }) async {
    fetchCount++;
    return const PaginatedResponse(
      items: [
        MedicineModel(
          id: 1,
          categoryId: 1,
          categoryName: 'Analgesics',
          name: 'Paracetamol 500mg',
          sellingPrice: 120,
          availableStock: 50,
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

  @override
  Future<MedicineModel> createMedicine(MedicineInput input) async {
    return MedicineModel(
      id: 99,
      categoryId: input.categoryId,
      categoryName: 'Analgesics',
      name: input.name,
      sellingPrice: input.sellingPrice,
      reorderLevel: input.reorderLevel,
    );
  }
}

class _StubSupplierService extends SupplierService {
  int fetchCount = 0;
  _StubSupplierService() : super(ApiClient());

  @override
  Future<PaginatedResponse<SupplierModel>> fetchSuppliers({
    String? search,
    String isActive = 'true',
    int page = 1,
    int limit = 20,
    String sortBy = 'name',
    String sortOrder = 'asc',
  }) async {
    fetchCount++;
    return const PaginatedResponse(
      items: [
        SupplierModel(
          id: 1,
          name: 'Hemas Pharmaceuticals',
          contactPerson: 'Nimal Perera',
          phone: '+94 11 269 1234',
          email: 'orders@hemas.lk',
          address: 'Colombo',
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
}

class _StubAlertService extends AlertService {
  int fetchCount = 0;
  _StubAlertService() : super(ApiClient());

  @override
  Future<AlertSummary> fetchSummary() async => const AlertSummary.empty();

  @override
  Future<PaginatedResponse<AlertModel>> fetchAlerts({
    bool isResolved = false,
    AlertType? alertType,
    AlertSeverity? severity,
    int page = 1,
    int limit = 20,
  }) async {
    fetchCount++;
    return const PaginatedResponse(
      items: [],
      pagination: PaginationMeta.empty(),
    );
  }
}

class _StubCustomerService extends CustomerService {
  int listCalls = 0;
  _StubCustomerService() : super(ApiClient());

  @override
  Future<List<Customer>> list({String search = ''}) async {
    listCalls++;
    return const [
      Customer(
        id: 1,
        name: 'Kamal Perera',
        phone: '0771234567',
        dateOfBirth: null,
        creditLimit: 5000,
        balance: 250,
      ),
    ];
  }

  @override
  Future<CreditReport> outstandingCredit({String search = ''}) async =>
      const CreditReport([], 0);
}

class _StubReportService extends ReportService {
  int salesCalls = 0;
  int stockCalls = 0;
  _StubReportService() : super(ApiClient());

  @override
  Future<ReportData> sales(DateTime from, DateTime to) async {
    salesCalls++;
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

SaleDetailModel _sampleSaleDetail(SalePaymentType paymentType) {
  return SaleDetailModel(
    sale: SaleSummaryModel(
      id: 101,
      invoiceNumber: 'INV-2026-0101',
      userId: 1,
      cashierName: 'ravindu',
      subtotal: 120,
      discountAmount: 0,
      totalAmount: 120,
      paymentType: paymentType,
      paidAmount: 120,
      creditAmount: 0,
      paymentStatus: SalePaymentStatus.paid,
      createdAt: DateTime(2026, 12, 26, 16, 0),
    ),
    items: const [],
  );
}

class _StubStaffUserService extends StaffUserService {
  _StubStaffUserService() : super(ApiClient());

  @override
  Future<List<StaffUserModel>> fetchUsers() async => const [
        StaffUserModel(
          id: 1,
          username: 'ravindu',
          role: 'admin',
          isActive: true,
        ),
      ];
}

class _StubAdminSettingsService extends AdminSettingsService {
  _StubAdminSettingsService() : super(ApiClient());

  @override
  Future<PharmacySettingsModel> fetchSettings() async =>
      const PharmacySettingsModel(
        pharmacyName: 'MedixMart Pharmacy',
        defaultReorderLevel: 15,
        expiryAlertMonths: 7,
        currencyCode: 'LKR',
      );

  @override
  Future<List<AdminAuditLogModel>> fetchAuditLogs({int limit = 25}) async =>
      const [];
}

class _ControlledSaleService extends SaleService {
  Completer<SaleDetailModel>? pendingSale;
  int createSaleCalls = 0;

  _ControlledSaleService() : super(ApiClient());

  @override
  Future<SaleDetailModel> createSale(CreateSaleRequest request) async {
    createSaleCalls++;
    if (pendingSale != null) {
      return pendingSale!.future;
    }
    return _sampleSaleDetail(request.paymentType);
  }

  @override
  Future<SaleDetailModel> fetchSaleById(int saleId) async {
    return _sampleSaleDetail(SalePaymentType.cash);
  }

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
    return const PaginatedResponse(
      items: [],
      pagination: PaginationMeta.empty(),
    );
  }
}

class _ControlledBatchApiClient extends Fake implements ApiClient {
  Completer<Map<String, dynamic>>? pendingBatchPost;
  int batchPostCalls = 0;
  Map<String, dynamic>? lastBatchBody;

  @override
  Future<Map<String, dynamic>> post(
    String endpoint, {
    Object? body,
    Map<String, dynamic>? queryParameters,
    bool requiresAuth = true,
  }) async {
    expect(endpoint, '/batches');
    batchPostCalls++;
    lastBatchBody = body as Map<String, dynamic>?;
    if (pendingBatchPost != null) {
      return pendingBatchPost!.future;
    }
    return {
      'data': {'id': 77},
    };
  }
}

AuthProvider _authenticatedProvider({required String role}) {
  final storage = _InMemoryStorage();
  final user = UserModel(
    id: role == 'admin' ? 1 : 2,
    username: role == 'admin' ? 'ravindu' : 'kasun',
    role: role,
  );
  return AuthProvider(
    authService: _StubAuthService(user: user),
    tokenStorage: storage,
    initialStatus: AuthStatus.authenticated,
    initialUser: user,
    initialToken: 'jwt-token',
  );
}

Widget _buildShellApp({
  Key? key,
  AuthProvider? authProvider,
  bool includeAuthProvider = true,
  DashboardProvider? dashboardProvider,
  MedicineProvider? medicineProvider,
  SupplierProvider? supplierProvider,
  AlertProvider? alertProvider,
  PosProvider? posProvider,
  CustomerService? customerService,
  ReportService? reportService,
  ApiClient? apiClient,
  double textScale = 1.0,
}) {
  final medService = _StubMedicineService();
  final supService = _StubSupplierService();
  final alertService = _StubAlertService();
  final saleService = _ControlledSaleService();
  final staffService = _StubStaffUserService();
  final adminSettingsService = _StubAdminSettingsService();
  final resolvedCustomerService = customerService ?? _StubCustomerService();
  final resolvedReportService = reportService ?? _StubReportService();
  final storage = _InMemoryStorage();

  return MultiProvider(
    key: key,
    providers: [
      if (apiClient != null) Provider<ApiClient>.value(value: apiClient),
      Provider<CustomerService>.value(value: resolvedCustomerService),
      Provider<ReportService>.value(value: resolvedReportService),
      if (includeAuthProvider && authProvider != null)
        ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
      ChangeNotifierProvider<DashboardProvider>(
        create: (_) => dashboardProvider ?? DashboardProvider(),
      ),
      ChangeNotifierProvider<MedicineProvider>(
        create: (_) =>
            medicineProvider ?? MedicineProvider(service: medService),
      ),
      ChangeNotifierProvider<SupplierProvider>(
        create: (_) =>
            supplierProvider ?? SupplierProvider(service: supService),
      ),
      ChangeNotifierProvider<AlertProvider>(
        create: (_) => alertProvider ?? AlertProvider(service: alertService),
      ),
      ChangeNotifierProvider<PosProvider>(
        create: (_) =>
            posProvider ??
            PosProvider(saleService: saleService, medicineService: medService),
      ),
      ChangeNotifierProvider<StaffUserProvider>(
        create: (_) => StaffUserProvider(service: staffService),
      ),
      ChangeNotifierProvider<AdminWorkspaceProvider>(
        create: (_) => AdminWorkspaceProvider(service: adminSettingsService),
      ),
      ChangeNotifierProvider<ServerConfigProvider>(
        create: (_) => ServerConfigProvider(
          storage: storage,
          service: adminSettingsService,
        ),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: const AdminDashboardScreen(),
    ),
  );
}

void main() {
  group('Keyboard Shortcuts Overlay & RBAC', () {
    testWidgets(
      'F1 opens Admin overlay with 19 shortcuts, Admin label, live filtering, two-stage Esc, and F1 close',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = _authenticatedProvider(role: 'admin');
        await tester.pumpWidget(_buildShellApp(authProvider: auth));
        await tester.pumpAndSettle();

        // Desktop sidebar shows Keyboard Shortcuts trigger
        expect(
          find.byKey(const Key('sidebar_shortcuts_trigger')),
          findsOneWidget,
        );

        // Press F1 to open overlay
        await tester.sendKeyEvent(LogicalKeyboardKey.f1);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('shortcuts_overlay_dialog')),
          findsOneWidget,
        );
        expect(find.text('19 shortcuts'), findsOneWidget);
        expect(find.text('Admin'), findsOneWidget);
        expect(
          find.byKey(const Key('shortcut_row_nav_reports')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('shortcuts_pharmacist_badge')),
          findsNothing,
        );

        // Regression check: keycap badges inside the Wrap footer stay compact
        // instead of stretching horizontally across the modal width.
        final overlayKeycaps = find.descendant(
          of: find.byKey(const Key('shortcuts_overlay_dialog')),
          matching: find.byType(MmKeycapBadge),
        );
        for (final element in overlayKeycaps.evaluate()) {
          final size = element.size!;
          expect(
            size.width,
            lessThan(90),
            reason: 'MmKeycapBadge should remain compact inside Wrap/Row.',
          );
        }

        // Live filter: "search" narrows to 3 of 19 matches under MATCHING SHORTCUTS
        await tester.enterText(
          find.byKey(const Key('shortcuts_filter_input')),
          'search',
        );
        await tester.pumpAndSettle();

        expect(find.text('3 of 19 matches'), findsOneWidget);
        expect(find.text('MATCHING SHORTCUTS'), findsOneWidget);
        expect(find.text('Clear Filter'), findsOneWidget);
        expect(find.text('Done'), findsOneWidget);

        // First Esc clears filter without closing modal
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('shortcuts_overlay_dialog')),
          findsOneWidget,
        );
        expect(find.text('19 shortcuts'), findsOneWidget);

        // Second Esc closes modal
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('shortcuts_overlay_dialog')), findsNothing);

        // Open via sidebar trigger, then toggle closed via F1
        await tester.tap(find.byKey(const Key('sidebar_shortcuts_trigger')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('shortcuts_overlay_dialog')),
          findsOneWidget,
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.f1);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('shortcuts_overlay_dialog')), findsNothing);
      },
    );

    testWidgets(
      'F1-only toggle: Shift+/ (?) does NOT open overlay',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = _authenticatedProvider(role: 'admin');
        await tester.pumpWidget(_buildShellApp(authProvider: auth));
        await tester.pumpAndSettle();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.slash);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('shortcuts_overlay_dialog')), findsNothing);
      },
    );

    testWidgets(
      'Pharmacist overlay hides Alt+9 Admin, allows Alt+7 Customers & Alt+8 Reports, shows Pharmacist View badge & RBAC banner, and disables Alt+9 navigation',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = _authenticatedProvider(role: 'pharmacist');
        final dashboard = DashboardProvider();
        await tester.pumpWidget(
          _buildShellApp(authProvider: auth, dashboardProvider: dashboard),
        );
        await tester.pumpAndSettle();

        // Alt+9 must not navigate Pharmacist to administration
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit9);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(dashboard.selectedNavId, 'dashboard');

        // Alt+7 navigates Pharmacist to Customers
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit7);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(dashboard.selectedNavId, 'customers');

        // Alt+8 navigates Pharmacist to Reports
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit8);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(dashboard.selectedNavId, 'reports');

        // F1 shows Pharmacist View with 18 shortcuts & RBAC banner
        await tester.sendKeyEvent(LogicalKeyboardKey.f1);
        await tester.pumpAndSettle();

        expect(find.text('Pharmacist View'), findsOneWidget);
        expect(find.text('18 shortcuts'), findsOneWidget);
        expect(
          find.byKey(const Key('shortcut_row_nav_customers')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('shortcut_row_nav_reports')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('shortcut_row_nav_admin')), findsNothing);
        expect(
          find.text(MmShortcutCatalog.pharmacistRbacNotice),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('shortcuts_filter_input')),
          'search',
        );
        await tester.pumpAndSettle();
        expect(find.text('3 of 18 matches'), findsOneWidget);
      },
    );

    testWidgets(
      'missing AuthProvider, null user, and unknown role get neither Admin F1 hint nor Alt+9 navigation',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final cases = <({
          String label,
          bool includeAuth,
          AuthProvider? auth,
        })>[
          (label: 'missing AuthProvider', includeAuth: false, auth: null),
          (
            label: 'null user',
            includeAuth: true,
            auth: AuthProvider(
              authService: _StubAuthService(),
              tokenStorage: _InMemoryStorage(),
              initialStatus: AuthStatus.unauthenticated,
            ),
          ),
          (
            label: 'unknown role',
            includeAuth: true,
            auth: _authenticatedProvider(role: 'guest'),
          ),
        ];

        for (final testCase in cases) {
          final dashboard = DashboardProvider();
          await tester.pumpWidget(
            _buildShellApp(
              key: UniqueKey(),
              includeAuthProvider: testCase.includeAuth,
              authProvider: testCase.auth,
              dashboardProvider: dashboard,
            ),
          );
          await tester.pumpAndSettle();

          // Alt+9 must stay blocked for non-admin sessions
          await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.digit9);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
          await tester.pumpAndSettle();
          expect(
            dashboard.selectedNavId,
            'dashboard',
            reason: 'Alt+9 must not navigate for ${testCase.label}',
          );

          // F1 overlay must omit Admin-only shortcut
          await tester.sendKeyEvent(LogicalKeyboardKey.f1);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('shortcut_row_nav_admin')),
            findsNothing,
            reason: 'Alt+9 Admin hint must be hidden for ${testCase.label}',
          );
          expect(
            find.text('18 shortcuts'),
            findsOneWidget,
            reason: 'Only 18 non-admin shortcuts for ${testCase.label}',
          );

          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        }
      },
    );
  });

  group('Global Desktop Shortcuts & Safety Guards', () {
    testWidgets(
      'Ctrl+K and / focus active search, Alt+1..9 and Alt+H switch views, and Customers & Reports support F5 refresh',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = _authenticatedProvider(role: 'admin');
        final dashboard = DashboardProvider();
        final medService = _StubMedicineService();
        final saleService = _ControlledSaleService();
        final customerService = _StubCustomerService();
        final reportService = _StubReportService();
        final posProvider = PosProvider(
          saleService: saleService,
          medicineService: medService,
        );

        await tester.pumpWidget(
          _buildShellApp(
            authProvider: auth,
            dashboardProvider: dashboard,
            medicineProvider: MedicineProvider(service: medService),
            posProvider: posProvider,
            customerService: customerService,
            reportService: reportService,
          ),
        );
        await tester.pumpAndSettle();

        // Ctrl+K focuses Dashboard search
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        final dashSearchField = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(const Key('dashboard_search_bar')),
            matching: find.byType(TextField),
          ),
        );
        expect(dashSearchField.focusNode?.hasFocus, isTrue);

        // Esc unfocuses empty search bar
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(dashSearchField.focusNode?.hasFocus, isFalse);

        // '/' outside text field focuses Dashboard search without leaking '/'
        await tester.sendKeyEvent(LogicalKeyboardKey.slash);
        await tester.pumpAndSettle();
        expect(dashSearchField.focusNode?.hasFocus, isTrue);
        expect(dashSearchField.controller?.text, isEmpty);

        // Alt+2 navigates to POS Checkout
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(dashboard.selectedNavId, 'checkout');
        expect(posProvider.activeTab, PosWorkspaceTab.checkout);

        // Alt+H toggles POS Sales History
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(posProvider.activeTab, PosWorkspaceTab.history);

        // Alt+3 -> Medicines, Alt+4 -> Suppliers, Alt+7 -> Customers, Alt+8 -> Reports, Alt+9 -> Administration (Admin)
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(dashboard.selectedNavId, 'medicines');

        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(dashboard.selectedNavId, 'suppliers');

        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit7);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(dashboard.selectedNavId, 'customers');
        expect(customerService.listCalls, 1);

        // Ctrl+K focuses customer search & F5 reloads CustomersScreen
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        final customerSearchField =
            tester.widget<TextField>(find.byType(TextField).first);
        expect(customerSearchField.focusNode?.hasFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.f5);
        await tester.pumpAndSettle();
        expect(customerService.listCalls, 2);

        // Alt+8 -> Reports, switch to Stock, and F5 reloads Stock in-place
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit8);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(dashboard.selectedNavId, 'reports');
        expect(reportService.salesCalls, 1);

        await tester.tap(find.text('Stock'));
        await tester.pumpAndSettle();
        expect(reportService.stockCalls, 1);

        await tester.sendKeyEvent(LogicalKeyboardKey.f5);
        await tester.pumpAndSettle();
        expect(reportService.stockCalls, 2);
        expect(reportService.salesCalls, 1);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit9);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(dashboard.selectedNavId, 'administration');
      },
    );

    testWidgets(
      'Alt navigation is blocked while a POS sale submitted via Ctrl+Enter is pending',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = _authenticatedProvider(role: 'admin');
        final dashboard = DashboardProvider()..selectNavItem('checkout');
        final medService = _StubMedicineService();
        final saleService = _ControlledSaleService()
          ..pendingSale = Completer<SaleDetailModel>();
        final posProvider = PosProvider(
          saleService: saleService,
          medicineService: medService,
        );
        posProvider.addMedicine(
          const MedicineModel(
            id: 1,
            categoryId: 1,
            name: 'Paracetamol 500mg',
            sellingPrice: 120,
            availableStock: 50,
          ),
        );

        await tester.pumpWidget(
          _buildShellApp(
            authProvider: auth,
            dashboardProvider: dashboard,
            medicineProvider: MedicineProvider(service: medService),
            posProvider: posProvider,
          ),
        );
        await tester.pumpAndSettle();

        // Trigger pending checkout via Ctrl+Enter
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(posProvider.isSubmittingSale, isTrue);

        // Alt+1 should be blocked
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pump();
        expect(dashboard.selectedNavId, 'checkout');
        expect(
          find.text('Please wait for the current request to complete.'),
          findsOneWidget,
        );

        // Complete the sale to leave clean state
        saleService.pendingSale!.complete(
          _sampleSaleDetail(SalePaymentType.cash),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(posProvider.isSubmittingSale, isFalse);
      },
    );

    testWidgets(
      'Receive Stock pending save blocks Alt+2 navigation and F5 refresh until delayed failure allows retry',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = _authenticatedProvider(role: 'admin');
        final dashboard = DashboardProvider()..selectNavItem('receive_batches');
        final medService = _StubMedicineService();
        final supService = _StubSupplierService();
        final batchApi = _ControlledBatchApiClient()
          ..pendingBatchPost = Completer<Map<String, dynamic>>();

        await tester.pumpWidget(
          _buildShellApp(
            authProvider: auth,
            dashboardProvider: dashboard,
            medicineProvider: MedicineProvider(service: medService),
            supplierProvider: SupplierProvider(service: supService),
            apiClient: batchApi,
          ),
        );
        await tester.pumpAndSettle();

        Future<void> tapFinder(Finder target) async {
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        // Fill valid batch receipt form
        await tapFinder(find.byKey(const Key('supplier_selector_trigger')));
        await tapFinder(find.byKey(const Key('supplier_picker_item_1')));
        await tapFinder(find.byKey(const Key('medicine_selector_trigger')));
        await tapFinder(find.byKey(const Key('medicine_picker_item_1')));
        await tester.enterText(find.byKey(const Key('batch_number')), 'B-900');
        await tester.enterText(find.byKey(const Key('quantity')), '25');
        await tester.enterText(
          find.byKey(const Key('purchase_price')),
          '80.00',
        );
        await tester.enterText(
          find.byKey(const Key('selling_price')),
          '120.00',
        );
        final tomorrow =
            DateUtils.addDaysToDate(DateUtils.dateOnly(DateTime.now()), 1);
        final expiryPicker = tester
            .widgetList<MmDatePickerField>(find.byType(MmDatePickerField))
            .singleWhere((w) => w.label == 'Expiry date');
        expiryPicker.onChanged!(tomorrow);
        await tester.pumpAndSettle();

        final medFetchesBeforeSave = medService.fetchCount;
        final supFetchesBeforeSave = supService.fetchCount;

        // Start in-flight batch save
        await tester.ensureVisible(find.text('Save stock'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save stock'));
        await tester.pump();
        expect(batchApi.batchPostCalls, 1);

        // Alt+2 navigation must be blocked while Receive Stock save is pending
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pump();
        expect(dashboard.selectedNavId, 'receive_batches');
        expect(
          find.text('Please wait for the current request to complete.'),
          findsOneWidget,
        );

        // F5 refresh must also be blocked while Receive Stock save is pending
        await tester.sendKeyEvent(LogicalKeyboardKey.f5);
        await tester.pump();
        expect(medService.fetchCount, medFetchesBeforeSave);
        expect(supService.fetchCount, supFetchesBeforeSave);

        // Delayed failure completes — form and error remain visible for retry
        batchApi.pendingBatchPost!.completeError(
          const ApiException(
            code: 'BATCH_CONFLICT',
            message: 'Batch B-900 already exists.',
            statusCode: 409,
          ),
        );
        await tester.pumpAndSettle();

        expect(dashboard.selectedNavId, 'receive_batches');
        expect(find.text('Batch B-900 already exists.'), findsOneWidget);
        final batchField = tester.widget<TextField>(
          find.byKey(const Key('batch_number')),
        );
        expect(batchField.controller?.text, 'B-900');

        // Retry succeeds cleanly and clears form
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        batchApi.pendingBatchPost = null;
        await tapFinder(find.text('Save stock'));
        expect(batchApi.batchPostCalls, 2);
        expect(find.text('Stock saved. Batch ID #77'), findsOneWidget);
        expect(batchField.controller?.text, isEmpty);

        // Navigation is unlocked again once saving has finished
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
        expect(dashboard.selectedNavId, 'checkout');
      },
    );

    testWidgets(
      'narrow POS layout blocks Ctrl+Enter on Catalog and submits exactly once on visible Cart',
      (tester) async {
        tester.view.physicalSize = const Size(600, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = _authenticatedProvider(role: 'admin');
        final dashboard = DashboardProvider()..selectNavItem('checkout');
        final medService = _StubMedicineService();
        final saleService = _ControlledSaleService();
        final posProvider = PosProvider(
          saleService: saleService,
          medicineService: medService,
        );
        posProvider.addMedicine(
          const MedicineModel(
            id: 1,
            categoryId: 1,
            name: 'Paracetamol 500mg',
            sellingPrice: 120,
            availableStock: 50,
          ),
        );
        posProvider.setMobileTab(PosMobileTab.catalog);

        await tester.pumpWidget(
          _buildShellApp(
            authProvider: auth,
            dashboardProvider: dashboard,
            medicineProvider: MedicineProvider(service: medService),
            posProvider: posProvider,
          ),
        );
        await tester.pumpAndSettle();

        expect(posProvider.activeTab, PosWorkspaceTab.checkout);
        expect(posProvider.mobileTab, PosMobileTab.catalog);

        // Ctrl+Enter from narrow Catalog must submit ZERO sales
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(saleService.createSaleCalls, 0);

        // Switch to visible Cart tab -> Ctrl+Enter submits exactly once
        posProvider.setMobileTab(PosMobileTab.cart);
        await tester.pumpAndSettle();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(saleService.createSaleCalls, 1);
      },
    );

    testWidgets(
      'narrow POS Ctrl+K and / focus visible catalog search for typing and decline when Cart has no search bar',
      (tester) async {
        tester.view.physicalSize = const Size(600, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = _authenticatedProvider(role: 'admin');
        final dashboard = DashboardProvider()..selectNavItem('checkout');
        final medService = _StubMedicineService();
        final saleService = _ControlledSaleService();
        final posProvider = PosProvider(
          saleService: saleService,
          medicineService: medService,
          searchDebounceDuration: Duration.zero,
        );

        await tester.pumpWidget(
          _buildShellApp(
            authProvider: auth,
            dashboardProvider: dashboard,
            medicineProvider: MedicineProvider(service: medService),
            posProvider: posProvider,
          ),
        );
        await tester.pumpAndSettle();

        final mobileSearchFieldFinder = find.descendant(
          of: find.byKey(const Key('pos_mobile_search_bar')),
          matching: find.byType(TextField),
        );
        expect(mobileSearchFieldFinder, findsOneWidget);

        // Ctrl+K focuses pos_mobile_search_bar so typing goes straight into it
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        final mobileSearchField =
            tester.widget<TextField>(mobileSearchFieldFinder);
        expect(mobileSearchField.focusNode?.hasFocus, isTrue);

        tester.testTextInput.enterText('para');
        await tester.pumpAndSettle();
        expect(mobileSearchField.controller?.text, 'para');
        expect(posProvider.catalogSearchQuery, 'para');

        // Clear and unfocus search via Esc twice
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(mobileSearchField.focusNode?.hasFocus, isFalse);
        expect(mobileSearchField.controller?.text, isEmpty);

        // '/' focuses pos_mobile_search_bar cleanly for typing
        await tester.sendKeyEvent(LogicalKeyboardKey.slash);
        await tester.pumpAndSettle();
        expect(mobileSearchField.focusNode?.hasFocus, isTrue);
        expect(mobileSearchField.controller?.text, isEmpty);

        tester.testTextInput.enterText('amox');
        await tester.pumpAndSettle();
        expect(mobileSearchField.controller?.text, 'amox');
        expect(posProvider.catalogSearchQuery, 'amox');

        // Switch to narrow Cart tab where no search bar is mounted -> shortcuts decline
        posProvider.setMobileTab(PosMobileTab.cart);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos_mobile_search_bar')), findsNothing);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        final ctrlKHandled = await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(ctrlKHandled, isFalse);

        final slashHandled = await tester.sendKeyEvent(LogicalKeyboardKey.slash);
        await tester.pumpAndSettle();
        expect(slashHandled, isFalse);
      },
    );

    testWidgets(
      'Ctrl+Enter submits LoginScreen and MedicineFormDialog cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final stubAuth = _StubAuthService();
        final storage = _InMemoryStorage();
        final authProvider = AuthProvider(
          authService: stubAuth,
          tokenStorage: storage,
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
              ChangeNotifierProvider<ServerConfigProvider>(
                create: (_) => ServerConfigProvider(
                  storage: storage,
                  service: _StubAdminSettingsService(),
                ),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const LoginScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('login_username_field')),
          'ravindu',
        );
        await tester.enterText(
          find.byKey(const Key('login_password_field')),
          'password123',
        );
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        expect(stubAuth.loginCalls, 1);

        // MedicineFormDialog Ctrl+Enter test
        final medService = _StubMedicineService();
        final medProvider = MedicineProvider(service: medService);
        await medProvider.ensureLoaded();
        MedicineModel? saved;

        await tester.pumpWidget(
          ChangeNotifierProvider<MedicineProvider>.value(
            value: medProvider,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: Builder(
                builder: (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () async {
                      saved = await showMedicineFormDialog(context);
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('medicine_form_name')),
          'Amoxicillin 500mg',
        );
        await tester.tap(find.byKey(const Key('medicine_form_category')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Analgesics').last);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('medicine_form_selling_price')),
          '250.00',
        );
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        expect(saved, isNotNull);
        expect(saved!.name, 'Amoxicillin 500mg');
      },
    );
  });

  group('Desktop Chrome Breakpoint, Focus Rings & Text-Scale Audit', () {
    testWidgets(
      'mobile viewport (< 1024px) hides sidebar shortcuts trigger and Ctrl+K hints',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = _authenticatedProvider(role: 'admin');
        await tester.pumpWidget(_buildShellApp(authProvider: auth));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('sidebar_shortcuts_trigger')),
          findsNothing,
        );
        expect(find.text('Ctrl'), findsNothing);

        // Open mobile drawer — still no desktop shortcuts trigger
        await tester.tap(find.byKey(const Key('dashboard_menu_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('sidebar_shortcuts_trigger')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Tab traversal activates Elevation/Focus-Brand focus rings on MmButton and PosSearchBar',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Column(
                children: [
                  const PosSearchBar(
                    fieldKey: Key('test_search_field'),
                    showShortcutHint: true,
                    width: 400,
                  ),
                  const SizedBox(height: 16),
                  MmButton(
                    key: const Key('test_focus_button'),
                    label: 'Complete Sale',
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ),
        );

        // Idle PosSearchBar displays Ctrl + K hint
        expect(find.text('Ctrl'), findsOneWidget);
        expect(find.text('K'), findsOneWidget);

        // Tab focuses PosSearchBar -> displays Esc chip
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(find.text('Esc'), findsOneWidget);

        // Tab moves to MmButton -> focus ring decoration active
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        final ring = tester.widget<MmFocusRingDecoration>(
          find.descendant(
            of: find.byKey(const Key('test_focus_button')),
            matching: find.byType(MmFocusRingDecoration),
          ),
        );
        expect(ring.showFocusRing, isTrue);
      },
    );

    testWidgets(
      'zero RenderFlex overflow at 1.5x text scale across Dashboard, POS, Medicines, Suppliers, and Shortcuts Overlay',
      (tester) async {
        final sizes = [
          const Size(1024, 768),
          const Size(1280, 720),
          const Size(1440, 900),
        ];

        for (final size in sizes) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          final auth = _authenticatedProvider(role: 'admin');
          final dashboard = DashboardProvider();
          await tester.pumpWidget(
            _buildShellApp(
              key: UniqueKey(),
              authProvider: auth,
              dashboardProvider: dashboard,
              textScale: 1.5,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'Dashboard @ $size');

          // Open Shortcuts Overlay at 1.5x scale
          await tester.sendKeyEvent(LogicalKeyboardKey.f1);
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Shortcuts Overlay @ $size',
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();

          for (final nav in ['checkout', 'medicines', 'suppliers']) {
            dashboard.selectNavItem(nav);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: '$nav @ $size');
          }
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );
  });
}
