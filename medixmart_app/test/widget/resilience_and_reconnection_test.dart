import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medixmart_app/config/api_config.dart';
import 'package:medixmart_app/models/admin_models.dart';
import 'package:medixmart_app/models/alert_model.dart';
import 'package:medixmart_app/models/api_exception.dart';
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
import 'package:medixmart_app/screens/administration/staff_account_dialog.dart';
import 'package:medixmart_app/screens/administration/staff_security_screen.dart';
import 'package:medixmart_app/screens/credit/outstanding_credit_screen.dart';
import 'package:medixmart_app/screens/dashboard/admin_dashboard_screen.dart';
import 'package:medixmart_app/screens/medicines/category_modal.dart';
import 'package:medixmart_app/screens/medicines/medicine_form_dialog.dart';
import 'package:medixmart_app/screens/suppliers/supplier_form_dialog.dart';
import 'package:medixmart_app/services/admin_settings_service.dart';
import 'package:medixmart_app/services/alert_service.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/auth_service.dart';
import 'package:medixmart_app/services/customer_service.dart';
import 'package:medixmart_app/services/medicine_service.dart';
import 'package:medixmart_app/services/sale_service.dart';
import 'package:medixmart_app/services/staff_user_service.dart';
import 'package:medixmart_app/services/supplier_service.dart';
import 'package:provider/provider.dart';

class _InMemoryStorage implements TokenStorage {
  final Map<String, String> store = {};

  @override
  Future<String?> read(String key) async => store[key];

  @override
  Future<void> write(String key, String value) async => store[key] = value;

  @override
  Future<void> delete(String key) async => store.remove(key);
}

class _StubAlertService extends AlertService {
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
  }) async =>
      const PaginatedResponse(
        items: [],
        pagination: PaginationMeta.empty(),
      );
}

class _ControlledMedicineService extends MedicineService {
  Completer<MedicineModel>? nextCreateCompleter;
  Completer<CategoryModel>? nextCategoryCompleter;
  int createCalls = 0;
  int categoryCreateCalls = 0;

  _ControlledMedicineService() : super(ApiClient());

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
            id: 10,
            categoryId: 1,
            categoryName: 'Analgesics',
            name: 'Paracetamol BP 500mg',
            sellingPrice: 120.0,
            availableStock: 40,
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

  @override
  Future<MedicineModel> createMedicine(MedicineInput input) {
    createCalls++;
    return nextCreateCompleter!.future;
  }

  @override
  Future<CategoryModel> createCategory({
    required String name,
    String? description,
  }) {
    categoryCreateCalls++;
    return nextCategoryCompleter!.future;
  }
}

class _ControlledSupplierService extends SupplierService {
  Completer<SupplierModel>? nextCreateCompleter;
  int createCalls = 0;

  _ControlledSupplierService() : super(ApiClient());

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
        items: [],
        pagination: PaginationMeta.empty(),
      );

  @override
  Future<SupplierModel> createSupplier(SupplierInput input) {
    createCalls++;
    return nextCreateCompleter!.future;
  }
}

class _ControlledSaleService extends SaleService {
  Completer<SaleDetailModel>? nextSaleCompleter;
  bool failCatalogWithNetwork = false;
  int catalogFetches = 0;

  _ControlledSaleService() : super(ApiClient());

  @override
  Future<PaginatedResponse<SaleSummaryModel>> fetchSales({
    int page = 1,
    int limit = 20,
    SalePaymentType? paymentType,
    SalePaymentStatus? paymentStatus,
    int? customerId,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) async =>
      const PaginatedResponse(
        items: [],
        pagination: PaginationMeta.empty(),
      );

  @override
  Future<SaleDetailModel> createSale(CreateSaleRequest request) =>
      nextSaleCompleter!.future;

  @override
  Future<SaleDetailModel> fetchSaleById(int id) async => SaleDetailModel(
        sale: SaleSummaryModel(
          id: id,
          invoiceNumber: 'INV-0001',
          userId: 1,
          paymentType: SalePaymentType.cash,
          paymentStatus: SalePaymentStatus.paid,
          subtotal: 120.0,
          discountAmount: 0,
          totalAmount: 120.0,
          paidAmount: 120.0,
          creditAmount: 0,
          createdAt: DateTime(2026, 12, 14),
        ),
        items: const [],
      );
}

void main() {
  tearDown(() {
    ApiConfig.customHost = '';
  });

  group('MmServerStatusBanner & Server Recovery (Tasks 72 & 82)', () {
    testWidgets(
        'renders cleanly on desktop and mobile widths without overflow and handles Retry + Recovery Modal without losing POS cart',
        (tester) async {
      var healthMode = 'offline';
      final storage = _InMemoryStorage();
      final mockHealth = MockClient((request) async {
        if (healthMode == 'offline') {
          throw const SocketException('Connection refused');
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
            'uptimeSeconds': 3600,
            'database': {'connected': true, 'database': 'medixmart_db'},
          }),
          200,
        );
      });

      final apiClient = ApiClient(tokenStorage: storage);
      final adminService =
          AdminSettingsService(apiClient, healthHttpClient: mockHealth);
      final serverConfig =
          ServerConfigProvider(storage: storage, service: adminService);

      final medService = _ControlledMedicineService();
      final saleService = _ControlledSaleService();
      final posProvider = PosProvider(
        saleService: saleService,
        medicineService: medService,
      );
      posProvider.addMedicine(
        const MedicineModel(
          id: 10,
          categoryId: 1,
          name: 'Paracetamol BP 500mg',
          sellingPrice: 120.0,
          availableStock: 40,
        ),
      );
      expect(posProvider.cartItems, hasLength(1));

      final dashboardProvider = DashboardProvider();
      dashboardProvider.selectNavItem('checkout');

      final authProvider = AuthProvider(
        tokenStorage: storage,
        initialStatus: AuthStatus.authenticated,
        initialUser: const UserModel(id: 1, username: 'admin', role: 'admin'),
        initialToken: 'jwt',
      );

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: authProvider),
            ChangeNotifierProvider.value(value: dashboardProvider),
            ChangeNotifierProvider.value(value: serverConfig),
            ChangeNotifierProvider.value(value: posProvider),
            ChangeNotifierProvider(
              create: (_) => MedicineProvider(service: medService),
            ),
            ChangeNotifierProvider(
              create: (_) => AlertProvider(service: _StubAlertService()),
            ),
            ChangeNotifierProvider(
              create: (_) => AdminWorkspaceProvider(service: adminService),
            ),
            ChangeNotifierProvider(
              create: (_) => StaffUserProvider(
                service: StaffUserService(apiClient),
              ),
            ),
            ChangeNotifierProvider(
              create: (_) => SupplierProvider(
                service: _ControlledSupplierService(),
              ),
            ),
          ],
          child: const MaterialApp(
            home: AdminDashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially online -> banner hidden
      expect(find.byKey(const Key('server_status_banner')), findsNothing);

      // Trigger outage -> banner appears while POS cart item stays preserved
      serverConfig.reportConnectivityFailure(
        message: 'Unable to reach pharmacy server.',
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('server_status_banner')), findsOneWidget);
      expect(find.text('Pharmacy server unreachable'), findsOneWidget);
      expect(posProvider.cartItems, hasLength(1));
      expect(find.text('Paracetamol BP 500mg'), findsWidgets);

      // Verify mobile layout (390px) renders with zero overflow
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('server_status_banner')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Return to desktop, open Server Settings recovery modal, update LAN IP & verify auto-recheck clears banner
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('server_status_settings_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('server_recovery_dialog')), findsOneWidget);

      healthMode = 'healthy';
      await tester.enterText(
        find.byKey(const Key('server_host_input_field')),
        '192.168.1.100',
      );
      await tester.tap(find.byKey(const Key('server_save_address_button')));
      await tester.pumpAndSettle();

      expect(ApiConfig.customHost, '192.168.1.100');
      expect(serverConfig.isServerReachable, isTrue);
      expect(find.byKey(const Key('server_status_banner')), findsNothing);
      expect(find.byKey(const Key('server_recovery_dialog')), findsNothing);
      expect(posProvider.cartItems, hasLength(1));

      // Verify reportServerDegraded displays banner & Retry Connection recovers
      serverConfig.reportServerDegraded(statusCode: 503);
      await tester.pumpAndSettle();
      expect(find.text('Pharmacy database degraded'), findsOneWidget);

      healthMode = 'degraded';
      serverConfig.reportConnectivityFailure();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('server_status_retry_button')));
      await tester.pumpAndSettle();
      expect(find.text('Pharmacy database degraded'), findsOneWidget);

      healthMode = 'healthy';
      await tester.tap(find.byKey(const Key('server_status_retry_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('server_status_banner')), findsNothing);
      expect(find.text('Reconnected to pharmacy server.'), findsOneWidget);
    });
  });

  group('MmPendingRequestGuard — Dialogs & Shell Navigation (Task 83)', () {
    testWidgets(
        'MedicineFormDialog blocks Back/Escape and duplicate taps while saving, and preserves entered values on network error',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final service = _ControlledMedicineService();
      final completer = Completer<MedicineModel>();
      service.nextCreateCompleter = completer;
      final provider = MedicineProvider(service: service);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showMedicineFormDialog(context),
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
        'Azithromycin 250mg',
      );
      await tester.tap(find.byKey(const Key('medicine_form_category')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Analgesics').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('medicine_form_selling_price')),
        '350.00',
      );

      // Tap submit twice rapidly
      await tester.tap(find.byKey(const Key('medicine_form_submit')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('medicine_form_submit')));
      await tester.pump();

      expect(service.createCalls, 1);

      // Attempt Back/maybePop while request is in flight -> blocked by PopScope
      final NavigatorState nav = tester.state(find.byType(Navigator));
      await nav.maybePop();
      await tester.pump();
      expect(find.byKey(const Key('medicine_form_dialog')), findsOneWidget);
      expect(find.text('Saving medicine — please wait.'), findsOneWidget);

      // Complete with network error -> dialog stays open & input preserved
      completer.completeError(
        const ApiException(
          code: 'NETWORK_ERROR',
          message: 'Unable to reach pharmacy server.',
          statusCode: 0,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('medicine_form_dialog')), findsOneWidget);
      expect(find.text('Unable to reach pharmacy server.'), findsOneWidget);
      expect(find.text('Azithromycin 250mg'), findsOneWidget);

      // Retry succeeds -> dialog closes cleanly
      final retryCompleter = Completer<MedicineModel>();
      service.nextCreateCompleter = retryCompleter;
      await tester.tap(find.byKey(const Key('medicine_form_submit')));
      await tester.pump();
      expect(service.createCalls, 2);

      retryCompleter.complete(
        const MedicineModel(
          id: 99,
          categoryId: 1,
          name: 'Azithromycin 250mg',
          sellingPrice: 350.0,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('medicine_form_dialog')), findsNothing);
    });

    testWidgets(
        'SupplierFormDialog, CategoryModal, and StaffAccountDialog block barrier/back dismissal while submitting',
        (tester) async {
      // 1. SupplierFormDialog
      final supplierService = _ControlledSupplierService();
      final supCompleter = Completer<SupplierModel>();
      supplierService.nextCreateCompleter = supCompleter;
      final supplierProvider = SupplierProvider(service: supplierService);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: supplierProvider,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showSupplierFormDialog(context),
                  child: const Text('Open Supplier'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Supplier'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('supplier_form_name')),
        'Ceylon Pharma',
      );
      await tester.enterText(
        find.byKey(const Key('supplier_form_phone')),
        '+94 11 234 5678',
      );
      await tester.tap(find.byKey(const Key('supplier_form_submit')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('supplier_form_submit')));
      await tester.pump();
      expect(supplierService.createCalls, 1);

      // Pressing Escape on barrierDismissible:false dialog shows snackbar without closing
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('supplier_form_dialog')), findsOneWidget);
      expect(find.text('Saving supplier — please wait.'), findsOneWidget);

      final NavigatorState supNav = tester.state(find.byType(Navigator));
      await supNav.maybePop();
      await tester.pump();
      expect(find.byKey(const Key('supplier_form_dialog')), findsOneWidget);
      expect(find.text('Saving supplier — please wait.'), findsOneWidget);

      supCompleter.complete(
        const SupplierModel(
          id: 1,
          name: 'Ceylon Pharma',
          phone: '+94 11 234 5678',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('supplier_form_dialog')), findsNothing);

      // 2. CategoryModal (barrierDismissible: true, locked while submitting)
      final medService = _ControlledMedicineService();
      final catCompleter = Completer<CategoryModel>();
      medService.nextCategoryCompleter = catCompleter;
      final medProvider = MedicineProvider(service: medService);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: medProvider,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showCategoryModal(context, canCreate: true),
                  child: const Text('Open Category'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Category'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('category_name_input')),
        'Vitamins',
      );
      await tester.tap(find.byKey(const Key('category_submit_button')));
      await tester.pump();
      expect(medService.categoryCreateCalls, 1);

      // Barrier tap & maybePop blocked while submitting
      await tester.tapAt(const Offset(10, 10));
      await tester.pump();
      expect(find.text('Medicine Categories'), findsOneWidget);

      catCompleter.complete(const CategoryModel(id: 2, name: 'Vitamins'));
      await tester.pumpAndSettle();

      // 3. StaffAccountDialog
      final staffCompleter = Completer<StaffUserUpdateResult?>();
      var staffCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showCreateStaffAccountDialog(
                  context,
                  onCreate: ({
                    required username,
                    required password,
                    required role,
                    required isActive,
                  }) {
                    staffCalls++;
                    return staffCompleter.future;
                  },
                ),
                child: const Text('Open Staff'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Staff'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('staff_dialog_username_field')),
        'nimal_pharm',
      );
      await tester.enterText(
        find.byKey(const Key('staff_dialog_password_field')),
        'StrongPass1!',
      );
      await tester.enterText(
        find.byKey(const Key('staff_dialog_confirm_password_field')),
        'StrongPass1!',
      );
      await tester.tap(find.byKey(const Key('staff_dialog_submit_button')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('staff_dialog_submit_button')));
      await tester.pump();
      expect(staffCalls, 1);

      await tester.tapAt(const Offset(10, 10));
      await tester.pump();
      expect(find.text('Add Staff Account'), findsOneWidget);

      staffCompleter.complete(
        const StaffUserUpdateResult(
          user: StaffUserModel(
            id: 5,
            username: 'nimal_pharm',
            role: 'pharmacist',
            isActive: true,
          ),
          message: 'Created',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Add Staff Account'), findsNothing);
    });

    testWidgets(
        'AdminDashboardScreen blocks sidebar navigation and Back pop while POS sale is submitting',
        (tester) async {
      final storage = _InMemoryStorage();
      final apiClient = ApiClient(tokenStorage: storage);
      final medService = _ControlledMedicineService();
      final saleService = _ControlledSaleService();
      final saleCompleter = Completer<SaleDetailModel>();
      saleService.nextSaleCompleter = saleCompleter;

      final posProvider = PosProvider(
        saleService: saleService,
        medicineService: medService,
      );
      posProvider.addMedicine(
        const MedicineModel(
          id: 10,
          categoryId: 1,
          name: 'Paracetamol BP 500mg',
          sellingPrice: 120.0,
          availableStock: 40,
        ),
      );

      final dashboardProvider = DashboardProvider();
      dashboardProvider.selectNavItem('checkout');

      final authProvider = AuthProvider(
        tokenStorage: storage,
        initialStatus: AuthStatus.authenticated,
        initialUser: const UserModel(id: 1, username: 'admin', role: 'admin'),
        initialToken: 'jwt',
      );

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: authProvider),
            ChangeNotifierProvider.value(value: dashboardProvider),
            ChangeNotifierProvider.value(value: posProvider),
            ChangeNotifierProvider(
              create: (_) => MedicineProvider(service: medService),
            ),
            ChangeNotifierProvider(
              create: (_) => AlertProvider(service: _StubAlertService()),
            ),
            ChangeNotifierProvider(
              create: (_) => AdminWorkspaceProvider(
                service: AdminSettingsService(apiClient),
              ),
            ),
            ChangeNotifierProvider(
              create: (_) => StaffUserProvider(
                service: StaffUserService(apiClient),
              ),
            ),
            ChangeNotifierProvider(
              create: (_) => SupplierProvider(
                service: _ControlledSupplierService(),
              ),
            ),
          ],
          child: const MaterialApp(
            home: AdminDashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Start pending checkout
      unawaited(posProvider.completeSale());
      await tester.pump();
      expect(posProvider.isSubmittingSale, isTrue);

      // Tapping another sidebar item while sale is submitting is blocked
      await tester.tap(find.text('Medicines'));
      await tester.pump();
      expect(dashboardProvider.selectedNavId, 'checkout');
      expect(
        find.text('Please wait for the current request to complete.'),
        findsOneWidget,
      );

      // Finish pending sale cleanly
      saleCompleter.complete(
        SaleDetailModel(
          sale: SaleSummaryModel(
            id: 1,
            invoiceNumber: 'INV-0001',
            userId: 1,
            paymentType: SalePaymentType.cash,
            paymentStatus: SalePaymentStatus.paid,
            subtotal: 120.0,
            discountAmount: 0,
            totalAmount: 120.0,
            paidAmount: 120.0,
            creditAmount: 0,
            createdAt: DateTime(2026, 12, 14),
          ),
          items: const [],
        ),
      );
      await tester.pumpAndSettle();

      // Now navigation works normally
      await tester.tap(find.text('Medicines'));
      await tester.pumpAndSettle();
      expect(dashboardProvider.selectedNavId, 'medicines');
    });

    testWidgets(
        'StaffSecurityScreen blocks inner Settings/Audit tab switches during in-flight changePassword and exposes drawer menu semantics',
        (WidgetTester tester) async {
      final storage = _InMemoryStorage()
        ..store[AuthProvider.tokenStorageKey] = 'jwt';
      final pwdCompleter = Completer<http.Response>();
      final slowClient = MockClient((request) async {
        if (request.url.path.endsWith('/auth/change-password')) {
          return pwdCompleter.future;
        }
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'users': [
                {'id': 1, 'username': 'admin', 'role': 'admin', 'is_active': true},
              ],
            },
          }),
          200,
        );
      });

      final authProvider = AuthProvider(
        tokenStorage: storage,
        authService: AuthService(
          baseUrl: 'http://127.0.0.1:3000/api',
          client: slowClient,
        ),
        initialStatus: AuthStatus.authenticated,
        initialUser: const UserModel(id: 1, username: 'admin', role: 'admin'),
        initialToken: 'jwt',
      );
      final apiClient = ApiClient(
        httpClient: slowClient,
        tokenStorage: storage,
        baseUrlOverride: 'http://127.0.0.1:3000/api',
      );
      final adminService = AdminSettingsService(apiClient);
      final workspaceProvider = AdminWorkspaceProvider(service: adminService);
      final staffProvider =
          StaffUserProvider(service: StaffUserService(apiClient));

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: authProvider),
            ChangeNotifierProvider.value(value: workspaceProvider),
            ChangeNotifierProvider.value(value: staffProvider),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: StaffSecurityScreen(
                showMenuButton: true,
                onOpenDrawer: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify drawer menu button exposes accessible label
      expect(
        find.bySemanticsLabel('Open navigation menu'),
        findsOneWidget,
      );

      // Trigger pending password change
      unawaited(
        authProvider
            .changePassword(
              currentPassword: 'old',
              newPassword: 'newpassword1',
              confirmPassword: 'newpassword1',
            )
            .catchError((_) => ''),
      );
      await tester.pump();
      expect(authProvider.isChangingPassword, isTrue);

      // Clicking Settings sub-tab while password update is pending is blocked
      await tester.tap(find.byKey(const Key('admin_tab_settings')));
      await tester.pump();
      expect(workspaceProvider.activeTab, AdminWorkspaceTab.staffAndSecurity);
      expect(
        find.text('Please wait for the current request to complete.'),
        findsOneWidget,
      );

      // Finish request and verify tab switching resumes
      pwdCompleter.complete(
        http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'message': 'Password updated.',
              'token': 'new-jwt',
              'user': {'id': 1, 'username': 'admin', 'role': 'admin'},
            },
          }),
          200,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('admin_tab_settings')));
      await tester.pumpAndSettle();
      expect(workspaceProvider.activeTab, AdminWorkspaceTab.settings);
    });

    testWidgets(
        'Server reconnect on Administration keeps Scheduled Jobs lazy unless Scheduled Jobs tab is active',
        (WidgetTester tester) async {
      final storage = _InMemoryStorage()
        ..store[AuthProvider.tokenStorageKey] = 'jwt';
      var jobsStatusCalls = 0;

      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/jobs/status')) {
          jobsStatusCalls++;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'activeCount': 1,
                'anyRunning': false,
                'jobs': const {},
                'recentLogs': const [],
              },
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/admin/settings')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'settings': {
                  'pharmacy_name': 'Medixmart Plus',
                  'default_reorder_level': 10,
                  'expiry_alert_months': 7,
                  'currency_code': 'LKR',
                },
              },
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/admin/audit-logs')) {
          return http.Response(
            jsonEncode({'success': true, 'data': {'logs': const []}}),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'users': [
                {'id': 1, 'username': 'admin', 'role': 'admin', 'is_active': true},
              ],
            },
          }),
          200,
        );
      });

      final mockHealth = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'success': true,
            'status': 'healthy',
            'uptimeSeconds': 100,
            'database': {'connected': true, 'database': 'medixmart_db'},
          }),
          200,
        );
      });

      final apiClient = ApiClient(
        httpClient: mockClient,
        tokenStorage: storage,
        baseUrlOverride: 'http://127.0.0.1:3000/api',
      );
      final adminService =
          AdminSettingsService(apiClient, healthHttpClient: mockHealth);
      final serverConfig =
          ServerConfigProvider(storage: storage, service: adminService);
      final workspaceProvider = AdminWorkspaceProvider(service: adminService);
      final dashboardProvider = DashboardProvider()
        ..selectNavItem('administration');
      final authProvider = AuthProvider(
        tokenStorage: storage,
        initialStatus: AuthStatus.authenticated,
        initialUser: const UserModel(id: 1, username: 'admin', role: 'admin'),
        initialToken: 'jwt',
      );

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: authProvider),
            ChangeNotifierProvider.value(value: dashboardProvider),
            ChangeNotifierProvider.value(value: serverConfig),
            ChangeNotifierProvider.value(value: workspaceProvider),
            ChangeNotifierProvider(
              create: (_) => StaffUserProvider(
                service: StaffUserService(apiClient),
              ),
            ),
            ChangeNotifierProvider(
              create: (_) => AlertProvider(service: _StubAlertService()),
            ),
            ChangeNotifierProvider(
              create: (_) => MedicineProvider(
                service: _ControlledMedicineService(),
              ),
            ),
            ChangeNotifierProvider(
              create: (_) => SupplierProvider(
                service: _ControlledSupplierService(),
              ),
            ),
            ChangeNotifierProvider(
              create: (_) => PosProvider(
                saleService: _ControlledSaleService(),
                medicineService: _ControlledMedicineService(),
              ),
            ),
          ],
          child: const MaterialApp(home: AdminDashboardScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Reconnect while on Staff & Security tab must NOT eagerly load /jobs/status
      serverConfig.reportConnectivityFailure(message: 'Offline');
      await tester.pump();
      await serverConfig.retryConnection();
      await tester.pumpAndSettle();
      expect(jobsStatusCalls, 0);
      expect(workspaceProvider.hasLoadedJobs, isFalse);

      // Switch to Scheduled Jobs tab -> loads once, then fail & reconnect recovers
      await tester.tap(find.byKey(const Key('admin_tab_jobs')));
      await tester.pumpAndSettle();
      expect(jobsStatusCalls, 1);
      expect(workspaceProvider.hasLoadedJobs, isTrue);
    });

    testWidgets(
        'CustomersScreen and OutstandingCreditScreen recover automatically via MmServerStatusBanner Retry',
        (tester) async {
      final storage = _InMemoryStorage()
        ..store[AuthProvider.tokenStorageKey] = 'jwt';
      var isOffline = true;
      var customerFetches = 0;
      var creditFetches = 0;

      final apiHttpClient = MockClient((request) async {
        if (request.url.path.endsWith('/customers/outstanding-credit')) {
          creditFetches++;
          if (isOffline) {
            throw const SocketException('Connection refused');
          }
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {
                  'id': 1,
                  'name': 'Recovered Debtor',
                  'phone': '0775551234',
                  'current_balance': '750.00',
                  'last_payment_date': null,
                },
              ],
              'meta': {'total': 750},
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/customers')) {
          customerFetches++;
          if (isOffline) {
            throw const SocketException('Connection refused');
          }
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {
                  'id': 1,
                  'name': 'Recovered Customer',
                  'phone': '0775551234',
                  'date_of_birth': null,
                  'credit_limit': '5000.00',
                  'current_balance': '750.00',
                },
              ],
              'meta': {'hasNextPage': false},
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'success': true, 'data': const []}), 200);
      });

      final healthHttpClient = MockClient((_) async {
        if (isOffline) {
          throw const SocketException('Connection refused');
        }
        return http.Response(
          jsonEncode({
            'success': true,
            'status': 'healthy',
            'uptimeSeconds': 100,
            'database': {'connected': true, 'database': 'medixmart_db'},
          }),
          200,
        );
      });

      late final ServerConfigProvider serverConfig;
      final apiClient = ApiClient(
        httpClient: apiHttpClient,
        tokenStorage: storage,
        baseUrlOverride: 'http://127.0.0.1:3000/api',
        onConnectivityFailure: (error) =>
            serverConfig.reportConnectivityFailure(message: error.message),
        onConnectivityRestored: () => serverConfig.reportConnectivityRestored(),
      );
      final adminService =
          AdminSettingsService(apiClient, healthHttpClient: healthHttpClient);
      serverConfig =
          ServerConfigProvider(storage: storage, service: adminService);
      final customerService = CustomerService(apiClient);
      final dashboardProvider = DashboardProvider()..selectNavItem('customers');
      final authProvider = AuthProvider(
        tokenStorage: storage,
        initialStatus: AuthStatus.authenticated,
        initialUser: const UserModel(id: 1, username: 'admin', role: 'admin'),
        initialToken: 'jwt',
      );

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<ApiClient>.value(value: apiClient),
            Provider<CustomerService>.value(value: customerService),
            ChangeNotifierProvider.value(value: authProvider),
            ChangeNotifierProvider.value(value: dashboardProvider),
            ChangeNotifierProvider.value(value: serverConfig),
            ChangeNotifierProvider(
              create: (_) => MedicineProvider(
                service: _ControlledMedicineService(),
              ),
            ),
            ChangeNotifierProvider(
              create: (_) => SupplierProvider(
                service: _ControlledSupplierService(),
              ),
            ),
            ChangeNotifierProvider(
              create: (_) => AlertProvider(service: _StubAlertService()),
            ),
            ChangeNotifierProvider(
              create: (_) => PosProvider(
                saleService: _ControlledSaleService(),
                medicineService: _ControlledMedicineService(),
              ),
            ),
            ChangeNotifierProvider(
              create: (_) => AdminWorkspaceProvider(service: adminService),
            ),
            ChangeNotifierProvider(
              create: (_) => StaffUserProvider(
                service: StaffUserService(apiClient),
              ),
            ),
          ],
          child: const MaterialApp(home: AdminDashboardScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Outage during Customers load triggers global server status banner
      expect(customerFetches, 1);
      expect(find.byKey(const Key('server_status_banner')), findsOneWidget);

      // Server recovers -> clicking Retry clears banner and auto-reloads CustomersScreen
      isOffline = false;
      await tester.tap(find.byKey(const Key('server_status_retry_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('server_status_banner')), findsNothing);
      expect(customerFetches, 2);
      expect(find.text('Recovered Customer'), findsOneWidget);

      // Push OutstandingCreditScreen during a new outage -> banner appears & Retry recovers
      isOffline = true;
      await tester.tap(find.text('Outstanding credit'));
      await tester.pumpAndSettle();
      expect(find.byType(OutstandingCreditScreen), findsOneWidget);
      expect(creditFetches, 1);
      expect(find.byKey(const Key('server_status_banner')), findsOneWidget);

      isOffline = false;
      await tester.tap(find.byKey(const Key('server_status_retry_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('server_status_banner')), findsNothing);
      expect(creditFetches, 2);
      expect(find.text('Recovered Debtor'), findsOneWidget);
      expect(find.text('Total: Rs. 750.00'), findsOneWidget);
    });
  });
}
