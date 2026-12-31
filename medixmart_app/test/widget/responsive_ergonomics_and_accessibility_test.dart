import 'dart:async';
import 'package:flutter/material.dart';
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
import 'package:medixmart_app/screens/administration/staff_security_screen.dart';
import 'package:medixmart_app/screens/alerts/alerts_screen.dart';
import 'package:medixmart_app/screens/auth/login_screen.dart';
import 'package:medixmart_app/screens/dashboard/admin_dashboard_screen.dart';
import 'package:medixmart_app/screens/medicines/medicine_detail_dialog.dart';
import 'package:medixmart_app/screens/medicines/medicines_screen.dart';
import 'package:medixmart_app/screens/pos/invoice_receipt_dialog.dart';
import 'package:medixmart_app/screens/pos/pos_screen.dart';
import 'package:medixmart_app/screens/suppliers/suppliers_screen.dart';
import 'package:medixmart_app/services/admin_settings_service.dart';
import 'package:medixmart_app/services/alert_service.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/auth_service.dart';
import 'package:medixmart_app/services/medicine_service.dart';
import 'package:medixmart_app/services/sale_service.dart';
import 'package:medixmart_app/services/staff_user_service.dart';
import 'package:medixmart_app/services/supplier_service.dart';
import 'package:medixmart_app/widgets/data_table_row.dart';
import 'package:medixmart_app/widgets/mm_feedback_states.dart';
import 'package:provider/provider.dart';

class _TestViewportCase {
  final String label;
  final Size size;
  final double textScale;

  const _TestViewportCase(this.label, this.size, this.textScale);
}

const List<_TestViewportCase> _kViewportMatrix = [
  _TestViewportCase('mobile_360x640_1.0x', Size(360, 640), 1.0),
  _TestViewportCase('mobile_360x640_1.5x', Size(360, 640), 1.5),
  _TestViewportCase('mobile_390x844_1.0x', Size(390, 844), 1.0),
  _TestViewportCase('mobile_390x844_2.0x', Size(390, 844), 2.0),
  _TestViewportCase('desktop_1024x768_1.0x', Size(1024, 768), 1.0),
  _TestViewportCase('desktop_1024x768_1.5x', Size(1024, 768), 1.5),
  _TestViewportCase('desktop_1366x768_1.0x', Size(1366, 768), 1.0),
  _TestViewportCase('desktop_1366x768_1.5x', Size(1366, 768), 1.5),
];

class _MemoryTokenStorage implements TokenStorage {
  final Map<String, String> _values;

  _MemoryTokenStorage([Map<String, String>? initial])
      : _values = Map<String, String>.from(initial ?? const {});

  @override
  Future<void> delete(String key) async => _values.remove(key);

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;
}

class _NoOpAuthService extends AuthService {
  const _NoOpAuthService();

  @override
  Future<void> logout(String token) async {}
}

class _FakeMedicineService extends MedicineService {
  int fetchCount = 0;

  _FakeMedicineService() : super(ApiClient());

  static final List<MedicineModel> sampleMedicines = [
    MedicineModel(
      id: 42,
      categoryId: 1,
      categoryName: 'Antibiotics',
      name: 'Amoxicillin Trihydrate 500mg Capsule',
      genericName: 'Amoxicillin',
      brand: 'Glaxo',
      dosageForm: 'Capsule',
      strength: '500mg',
      sellingPrice: 450.0,
      reorderLevel: 15,
      availableStock: 4,
      earliestBatchNumber: 'B-2026-088',
      earliestExpiryDate: DateTime(2027, 3, 15),
    ),
    MedicineModel(
      id: 43,
      categoryId: 2,
      categoryName: 'Analgesics',
      name: 'Paracetamol BP 500mg Tablet',
      genericName: 'Paracetamol',
      brand: 'SPC',
      dosageForm: 'Tablet',
      strength: '500mg',
      sellingPrice: 120.0,
      reorderLevel: 20,
      availableStock: 140,
      earliestBatchNumber: 'B-2026-102',
      earliestExpiryDate: DateTime(2027, 8, 20),
    ),
  ];

  @override
  Future<List<CategoryModel>> fetchCategories() async => const [
        CategoryModel(id: 1, name: 'Antibiotics'),
        CategoryModel(id: 2, name: 'Analgesics'),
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
    return PaginatedResponse(
      items: sampleMedicines,
      pagination: PaginationMeta(
        page: page,
        limit: limit,
        totalRecords: sampleMedicines.length,
        totalPages: 1,
        hasNextPage: false,
        hasPrevPage: false,
      ),
    );
  }
}

class _FakeSupplierService extends SupplierService {
  int fetchCount = 0;

  _FakeSupplierService() : super(ApiClient());

  static final List<SupplierModel> sampleSuppliers = [
    const SupplierModel(
      id: 1,
      name: 'Hemas Pharmaceuticals (Pvt) Ltd',
      contactPerson: 'Dr. Nimal Perera',
      phone: '+94 11 269 1234',
      email: 'orders@hemaspharma.lk',
      address: 'No. 75 Braybrooke Place, Colombo 02',
      isActive: true,
    ),
    const SupplierModel(
      id: 2,
      name: 'State Pharmaceuticals Corporation',
      contactPerson: 'S. Jayawardena',
      phone: '+94 11 232 0356',
      email: 'supply@spc.lk',
      address: 'Colombo 01',
      isActive: false,
    ),
  ];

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
    return PaginatedResponse(
      items: sampleSuppliers,
      pagination: PaginationMeta(
        page: page,
        limit: limit,
        totalRecords: sampleSuppliers.length,
        totalPages: 1,
        hasNextPage: false,
        hasPrevPage: false,
      ),
    );
  }
}

class _FakeAlertService extends AlertService {
  int fetchCount = 0;

  _FakeAlertService() : super(ApiClient());

  static final List<AlertModel> sampleAlerts = [
    AlertModel(
      id: 1,
      alertType: AlertType.lowStock,
      rawAlertType: 'low_stock',
      severity: AlertSeverity.warning,
      title: 'Amoxicillin Trihydrate 500mg Capsule — Low Stock',
      message: '4 sellable units remaining (reorder level 15).',
      referenceTable: 'medicines',
      referenceId: 42,
      isResolved: false,
      createdAt: DateTime(2026, 12, 5, 9, 0),
    ),
    AlertModel(
      id: 2,
      alertType: AlertType.expiryWarning,
      rawAlertType: 'expiry_warning',
      severity: AlertSeverity.warning,
      title: 'Losartan Potassium 50mg — Expiring Soon',
      message: 'Batch #B-061 expires on 2027-04-01.',
      referenceTable: 'batches',
      referenceId: 61,
      isResolved: false,
      createdAt: DateTime(2026, 12, 5, 8, 30),
    ),
  ];

  @override
  Future<AlertSummary> fetchSummary() async => const AlertSummary(
        totalActive: 2,
        dangerCount: 0,
        warningCount: 2,
        infoCount: 0,
        lowStockCount: 1,
        expiringSoonCount: 1,
        expiredCount: 0,
      );

  @override
  Future<PaginatedResponse<AlertModel>> fetchAlerts({
    bool? isResolved,
    AlertType? alertType,
    AlertSeverity? severity,
    int page = 1,
    int limit = 20,
  }) async {
    fetchCount++;
    return PaginatedResponse(
      items: sampleAlerts,
      pagination: PaginationMeta(
        page: page,
        limit: limit,
        totalRecords: sampleAlerts.length,
        totalPages: 1,
        hasNextPage: false,
        hasPrevPage: false,
      ),
    );
  }
}

class _FakeSaleService extends SaleService {
  int fetchCount = 0;

  _FakeSaleService() : super(ApiClient());

  static final List<SaleSummaryModel> sampleSales = [
    SaleSummaryModel(
      id: 101,
      invoiceNumber: 'INV-20261205-0001',
      userId: 1,
      cashierName: 'ravindu_admin',
      customerId: 14,
      customerName: 'Kamal Perera',
      subtotal: 4150,
      discountAmount: 0,
      totalAmount: 4150,
      paymentType: SalePaymentType.credit,
      paymentStatus: SalePaymentStatus.unpaid,
      paidAmount: 0,
      creditAmount: 4150,
      createdAt: DateTime(2026, 12, 5, 11, 15),
    ),
  ];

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
    fetchCount++;
    return PaginatedResponse(
      items: sampleSales,
      pagination: PaginationMeta(
        page: page,
        limit: limit,
        totalRecords: sampleSales.length,
        totalPages: 1,
        hasNextPage: false,
        hasPrevPage: false,
      ),
    );
  }
}

class _FakeStaffUserService extends StaffUserService {
  int fetchCount = 0;

  _FakeStaffUserService() : super(ApiClient());

  @override
  Future<List<StaffUserModel>> fetchUsers() async {
    fetchCount++;
    return [
      StaffUserModel(
        id: 1,
        username: 'ravindu_admin',
        role: 'admin',
        isActive: true,
        passwordChangedAt: DateTime(2026, 12, 1, 10, 0),
        createdAt: DateTime(2026, 10, 5, 8, 0),
      ),
      StaffUserModel(
        id: 2,
        username: 'dilshan_pharm',
        role: 'pharmacist',
        isActive: true,
        createdAt: DateTime(2026, 10, 12, 9, 0),
      ),
    ];
  }
}

class _FakeAdminSettingsService extends AdminSettingsService {
  int settingsFetchCount = 0;
  int auditFetchCount = 0;
  Future<PharmacySettingsUpdateResult> Function(PharmacySettingsModel)?
      onUpdateSettings;

  _FakeAdminSettingsService({
    this.onUpdateSettings,
  }) : super(ApiClient());

  @override
  Future<PharmacySettingsModel> fetchSettings() async {
    settingsFetchCount++;
    return const PharmacySettingsModel(
      pharmacyName: 'MedixMart Pharmacy',
      licenseNumber: 'NMRA-2026-00412',
      pharmacyPhone: '+94 11 234 5678',
      pharmacyEmail: 'desk@medixmart.lk',
      pharmacyAddress: 'No. 42 Galle Road, Colombo 03',
      defaultReorderLevel: 15,
      expiryAlertMonths: 7,
      currencyCode: 'LKR',
    );
  }

  @override
  Future<PharmacySettingsUpdateResult> updateSettings(
    PharmacySettingsModel settings,
  ) async {
    if (onUpdateSettings != null) {
      return onUpdateSettings!(settings);
    }
    return PharmacySettingsUpdateResult(
      message: 'Pharmacy settings updated successfully.',
      settings: settings,
    );
  }

  @override
  Future<List<AdminAuditLogModel>> fetchAuditLogs({int limit = 25}) async {
    auditFetchCount++;
    return [
      AdminAuditLogModel(
        id: 1,
        actorUserId: 1,
        actorUsername: 'ravindu_admin',
        action: 'SETTINGS_UPDATED',
        targetType: 'pharmacy_settings',
        targetId: 1,
        details: const {'default_reorder_level': 15},
        ipAddress: '127.0.0.1',
        createdAt: DateTime(2026, 12, 5, 10, 30),
      ),
    ];
  }

  @override
  Future<JobsObservabilityReportModel> fetchJobsStatus() async {
    return JobsObservabilityReportModel(
      activeCount: 2,
      anyRunning: false,
      jobs: [
        RegisteredJobStatusModel(
          name: 'expiryJob',
          isScheduled: true,
          isRunning: false,
          cronExpression: '0 6 * * *',
          timezone: 'Asia/Colombo',
          expiryWindowMonths: 7,
          lastRunTime: DateTime(2026, 12, 5, 6, 0),
          lastRunStatus: 'success',
          lastRunStats: const {
            'expired_alerts_created': 1,
            'warning_alerts_created': 4,
            'alerts_auto_resolved': 2,
          },
        ),
        RegisteredJobStatusModel(
          name: 'birthdayJob',
          isScheduled: true,
          isRunning: false,
          cronExpression: '0 8 * * *',
          timezone: 'Asia/Colombo',
          lastRunTime: DateTime(2026, 12, 5, 8, 0),
          lastRunStatus: 'success',
        ),
      ],
      recentLogs: [
        JobExecutionLogModel(
          id: 21,
          jobName: 'expiryJob',
          triggerSource: 'cron',
          status: 'success',
          summary: const {
            'expired_alerts_created': 1,
            'warning_alerts_created': 4,
            'alerts_auto_resolved': 2,
          },
          durationMs: 124,
          startedAt: DateTime(2026, 12, 5, 6, 0),
          completedAt: DateTime(2026, 12, 5, 6, 0, 0, 124),
        ),
        JobExecutionLogModel(
          id: 20,
          jobName: 'expiryJob',
          triggerSource: 'startup_catchup',
          status: 'failed',
          errorMessage: 'Connection terminated unexpectedly while querying batches',
          durationMs: 410,
          startedAt: DateTime(2026, 12, 4, 8, 12),
          completedAt: DateTime(2026, 12, 4, 8, 12, 0, 410),
        ),
      ],
    );
  }
}

Future<AuthProvider> _createAuthenticatedAdminAuth() async {
  return AuthProvider(
    authService: const _NoOpAuthService(),
    tokenStorage: _MemoryTokenStorage({
      'medixmart_jwt_token': 'test.jwt.token',
    }),
    initialStatus: AuthStatus.authenticated,
    initialUser: const UserModel(
      id: 1,
      username: 'ravindu_admin',
      role: 'admin',
    ),
    initialToken: 'test.jwt.token',
  );
}

Widget _wrapWithMedia({
  required Widget child,
  required double textScale,
  required List<dynamic> providers,
}) {
  return MultiProvider(
    providers: [
      for (final p in providers) p,
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, appChild) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(textScaler: TextScaler.linear(textScale)),
          child: appChild!,
        );
      },
      home: child,
    ),
  );
}

void main() {
  group('Cross-screen responsive & text-scale zero-overflow matrix', () {
    testWidgets(
        'LoginScreen renders without overflow across pharmacy & mobile viewports up to 2.0x text scale',
        (WidgetTester tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1.0;

      for (final c in _kViewportMatrix) {
        tester.view.physicalSize = c.size;
        final auth = AuthProvider(authService: const _NoOpAuthService());
        final serverConfig = ServerConfigProvider(
          storage: _MemoryTokenStorage(),
          service: _FakeAdminSettingsService(),
        );

        await tester.pumpWidget(
          _wrapWithMedia(
            textScale: c.textScale,
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider<ServerConfigProvider>.value(
                value: serverConfig,
              ),
            ],
            child: const LoginScreen(),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'LoginScreen overflowed on ${c.label}',
        );

        // Open server settings panel on narrow/scaled viewports as well
        final toggle = find.byKey(const Key('login_server_toggle_button'));
        if (toggle.evaluate().isNotEmpty) {
          await tester.ensureVisible(toggle);
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'LoginScreen server panel overflowed on ${c.label}',
          );
        }

        await tester.pumpWidget(const SizedBox.shrink());
        auth.dispose();
        serverConfig.dispose();
      }
    });

    testWidgets(
        'Live AdminDashboardScreen, Medicines, Suppliers, Alerts, Admin, POS, and ReceiveStock render overflow-free across all viewport/text-scale pairs',
        (WidgetTester tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1.0;

      for (final c in _kViewportMatrix) {
        tester.view.physicalSize = c.size;

        final auth = await _createAuthenticatedAdminAuth();
        final medService = _FakeMedicineService();
        final supService = _FakeSupplierService();
        final alertService = _FakeAlertService();
        final saleService = _FakeSaleService();
        final staffService = _FakeStaffUserService();
        final adminService = _FakeAdminSettingsService();

        final dashboard = DashboardProvider(
          saleService: saleService,
          medicineService: medService,
          alertService: alertService,
          clock: () => DateTime(2026, 12, 5, 17, 15),
          autoRefreshInterval: null,
        );
        final medicines = MedicineProvider(service: medService);
        final suppliers = SupplierProvider(service: supService);
        final alerts = AlertProvider(service: alertService);
        final staff = StaffUserProvider(service: staffService);
        final adminWs = AdminWorkspaceProvider(
          service: adminService,
          alertService: alertService,
        );
        final serverConfig = ServerConfigProvider(
          storage: _MemoryTokenStorage(),
          service: adminService,
        );
        final pos = PosProvider(
          saleService: saleService,
          medicineService: medService,
        );

        final providers = [
          Provider<ApiClient>.value(value: ApiClient()),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<DashboardProvider>.value(value: dashboard),
          ChangeNotifierProvider<MedicineProvider>.value(value: medicines),
          ChangeNotifierProvider<SupplierProvider>.value(value: suppliers),
          ChangeNotifierProvider<AlertProvider>.value(value: alerts),
          ChangeNotifierProvider<StaffUserProvider>.value(value: staff),
          ChangeNotifierProvider<AdminWorkspaceProvider>.value(value: adminWs),
          ChangeNotifierProvider<ServerConfigProvider>.value(
            value: serverConfig,
          ),
          ChangeNotifierProvider<PosProvider>.value(value: pos),
        ];

        // 1. Live Dashboard
        await tester.pumpWidget(
          _wrapWithMedia(
            textScale: c.textScale,
            providers: providers,
            child: const AdminDashboardScreen(),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Dashboard overflowed on ${c.label}',
        );
        if (c.size.width < 760) {
          expect(find.byType(InventoryWatchlistMobileCard), findsWidgets);
        } else {
          expect(find.byType(InventoryWatchlistRow), findsWidgets);
        }

        // 2. Medicines
        dashboard.selectNavItem('medicines');
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'MedicinesScreen overflowed on ${c.label}',
        );

        // 3. Suppliers
        dashboard.selectNavItem('suppliers');
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'SuppliersScreen overflowed on ${c.label}',
        );

        // 4. Alerts
        dashboard.selectNavItem('alerts');
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'AlertsScreen overflowed on ${c.label}',
        );

        // 5. Administration: Staff, Settings, Audit Logs, Scheduled Jobs
        dashboard.selectNavItem('administration');
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'StaffSecurityScreen (Staff tab) overflowed on ${c.label}',
        );

        adminWs.setActiveTab(AdminWorkspaceTab.settings);
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'PharmacySettingsView overflowed on ${c.label}',
        );

        adminWs.setActiveTab(AdminWorkspaceTab.auditLogs);
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'AuditLogsView overflowed on ${c.label}',
        );

        adminWs.setActiveTab(AdminWorkspaceTab.scheduledJobs);
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'ScheduledJobsView overflowed on ${c.label}',
        );

        // 6. POS Checkout & History
        dashboard.selectNavItem('checkout');
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'PosScreen (Checkout) overflowed on ${c.label}',
        );
        pos.setActiveTab(PosWorkspaceTab.history);
        pos.setMobileTab(PosMobileTab.history);
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'PosScreen (History) overflowed on ${c.label}',
        );

        // 7. Receive Batches
        dashboard.selectNavItem('receive_batches');
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'ReceiveStockScreen overflowed on ${c.label}',
        );

        await tester.pumpWidget(const SizedBox.shrink());
        dashboard.dispose();
        medicines.dispose();
        suppliers.dispose();
        alerts.dispose();
        staff.dispose();
        adminWs.dispose();
        serverConfig.dispose();
        pos.dispose();
        auth.dispose();
      }
    });

    testWidgets(
        'Confirm dialog and InvoiceReceiptDialog render overflow-free at 360x640 with 2.0x text scale',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      late BuildContext capturedContext;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2.0),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                capturedContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      // 1. Confirm dialog
      showMmConfirmDialog(
        capturedContext,
        title: 'Deactivate Medicine',
        message:
            'Deactivating this medicine hides it from active POS search while preserving historical sales.',
        confirmLabel: 'Deactivate Medicine',
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // 2. Invoice receipt dialog
      final detail = SaleDetailModel(
        sale: _FakeSaleService.sampleSales.first,
        items: [
          SaleLineItemModel(
            id: 1,
            medicineId: 42,
            medicineName: 'Amoxicillin Trihydrate 500mg Capsule',
            batchId: 10,
            batchNumber: 'B-2026-088',
            expiryDate: DateTime(2027, 3, 15),
            quantity: 2,
            unitPrice: 450,
            subtotal: 900,
          ),
        ],
      );
      showInvoiceReceiptDialog(capturedContext, detail: detail);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final receiptCloseBtn = find.byKey(const Key('receipt_new_sale_button'));
      await tester.ensureVisible(receiptCloseBtn);
      await tester.tap(receiptCloseBtn);
      await tester.pumpAndSettle();
    });
  });

  group('Pull-to-refresh gestures across touch workspaces', () {
    testWidgets(
        'Medicines, Suppliers, Alerts, Admin, and POS Catalog/History trigger refresh on swipe down; POS Cart omits RefreshIndicator',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = await _createAuthenticatedAdminAuth();
      final medService = _FakeMedicineService();
      final supService = _FakeSupplierService();
      final alertService = _FakeAlertService();
      final saleService = _FakeSaleService();
      final staffService = _FakeStaffUserService();
      final adminService = _FakeAdminSettingsService();

      final medicines = MedicineProvider(service: medService);
      final suppliers = SupplierProvider(service: supService);
      final alerts = AlertProvider(service: alertService);
      final staff = StaffUserProvider(service: staffService);
      final adminWs = AdminWorkspaceProvider(service: adminService);
      final pos = PosProvider(
        saleService: saleService,
        medicineService: medService,
      );

      // Medicines pull-to-refresh
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<MedicineProvider>.value(value: medicines),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(body: MedicinesScreen(showMenuButton: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final medBefore = medService.fetchCount;
      await tester.fling(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(medService.fetchCount, greaterThan(medBefore));

      // Suppliers pull-to-refresh
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<SupplierProvider>.value(value: suppliers),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(body: SuppliersScreen(showMenuButton: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final supBefore = supService.fetchCount;
      await tester.fling(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(supService.fetchCount, greaterThan(supBefore));

      // Alerts pull-to-refresh
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<AlertProvider>.value(value: alerts),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(body: AlertsScreen(showMenuButton: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final alertBefore = alertService.fetchCount;
      await tester.fling(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(alertService.fetchCount, greaterThan(alertBefore));

      // Admin pull-to-refresh
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<StaffUserProvider>.value(value: staff),
            ChangeNotifierProvider<AdminWorkspaceProvider>.value(
              value: adminWs,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(
              body: StaffSecurityScreen(showMenuButton: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final staffBefore = staffService.fetchCount;
      await tester.fling(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(staffService.fetchCount, greaterThan(staffBefore));

      // POS mobile: Catalog refreshes, Cart omits RefreshIndicator, History refreshes
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<PosProvider>.value(value: pos),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(body: PosScreen(showMenuButton: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pos_refresh_indicator')), findsOneWidget);
      final posCatalogBefore = medService.fetchCount;
      await tester.fling(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(medService.fetchCount, greaterThan(posCatalogBefore));

      pos.setMobileTab(PosMobileTab.cart);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pos_refresh_indicator')), findsNothing);

      pos.setMobileTab(PosMobileTab.history);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pos_refresh_indicator')), findsOneWidget);
      final posHistoryBefore = saleService.fetchCount;
      await tester.fling(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(saleService.fetchCount, greaterThan(posHistoryBefore));

      await tester.pumpWidget(const SizedBox.shrink());
      medicines.dispose();
      suppliers.dispose();
      alerts.dispose();
      staff.dispose();
      adminWs.dispose();
      pos.dispose();
      auth.dispose();
    });

    testWidgets(
        'Settings pull-to-refresh and header refresh are guarded while saveSettings is pending',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final saveCompleter = Completer<PharmacySettingsUpdateResult>();
      final auth = await _createAuthenticatedAdminAuth();
      final staffService = _FakeStaffUserService();
      final adminService = _FakeAdminSettingsService(
        onUpdateSettings: (_) => saveCompleter.future,
      );
      final staff = StaffUserProvider(service: staffService);
      final adminWs = AdminWorkspaceProvider(service: adminService)
        ..setActiveTab(AdminWorkspaceTab.settings);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<StaffUserProvider>.value(value: staff),
            ChangeNotifierProvider<AdminWorkspaceProvider>.value(
              value: adminWs,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(
              body: StaffSecurityScreen(showMenuButton: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(adminService.settingsFetchCount, 1);

      // Start an in-flight save
      final saveFuture = adminWs.saveSettings(
        adminWs.settings!.copyWith(pharmacyName: 'New'),
      );
      await tester.pump();
      expect(adminWs.isSavingSettings, isTrue);

      // Swipe down & tap header refresh while saving -> must NOT fetch
      await tester.fling(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('staff_refresh_button')));
      await tester.pump();
      expect(adminService.settingsFetchCount, 1);

      // Complete save -> saved value persists cleanly
      saveCompleter.complete(
        PharmacySettingsUpdateResult(
          message: 'Saved',
          settings: adminWs.settings!.copyWith(pharmacyName: 'New'),
        ),
      );
      await saveFuture;
      await tester.pumpAndSettle();

      expect(adminWs.settings?.pharmacyName, 'New');
      expect(adminWs.isSavingSettings, isFalse);
      expect(adminWs.isLoadingSettings, isFalse);
      expect(adminWs.isRefreshingSettings, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      staff.dispose();
      adminWs.dispose();
      auth.dispose();
    });
  });

  group('Compact mobile 48x48dp touch targets & mobile Watchlist tap navigation',
      () {
    testWidgets(
        'primary compact header menu, refresh, and drawer sign-out buttons meet 48x48dp minimum size',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = await _createAuthenticatedAdminAuth();
      final medService = _FakeMedicineService();
      final supService = _FakeSupplierService();
      final alertService = _FakeAlertService();
      final saleService = _FakeSaleService();
      final staffService = _FakeStaffUserService();
      final adminService = _FakeAdminSettingsService();

      final dashboard = DashboardProvider(
        saleService: saleService,
        medicineService: medService,
        alertService: alertService,
        autoRefreshInterval: null,
      );
      final medicines = MedicineProvider(service: medService);
      final suppliers = SupplierProvider(service: supService);
      final alerts = AlertProvider(service: alertService);
      final staff = StaffUserProvider(service: staffService);
      final adminWs = AdminWorkspaceProvider(service: adminService);
      final pos = PosProvider(
        saleService: saleService,
        medicineService: medService,
      );

      void expectTouchTarget(Finder finder, String name) {
        expect(finder, findsOneWidget, reason: '$name not found');
        final size = tester.getSize(finder);
        expect(
          size.width,
          greaterThanOrEqualTo(48.0),
          reason: '$name width ${size.width} < 48',
        );
        expect(
          size.height,
          greaterThanOrEqualTo(48.0),
          reason: '$name height ${size.height} < 48',
        );
      }

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<ApiClient>.value(value: ApiClient()),
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<DashboardProvider>.value(value: dashboard),
            ChangeNotifierProvider<MedicineProvider>.value(value: medicines),
            ChangeNotifierProvider<SupplierProvider>.value(value: suppliers),
            ChangeNotifierProvider<AlertProvider>.value(value: alerts),
            ChangeNotifierProvider<StaffUserProvider>.value(value: staff),
            ChangeNotifierProvider<AdminWorkspaceProvider>.value(
              value: adminWs,
            ),
            ChangeNotifierProvider<PosProvider>.value(value: pos),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const AdminDashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Dashboard header targets
      expectTouchTarget(
        find.byKey(const Key('dashboard_menu_button')),
        'Dashboard menu button',
      );
      expectTouchTarget(
        find.byKey(const Key('dashboard_refresh_button')),
        'Dashboard refresh button',
      );

      // Drawer sign-out button
      await tester.tap(find.byKey(const Key('dashboard_menu_button')));
      await tester.pumpAndSettle();
      expectTouchTarget(
        find.byKey(const Key('sidebar_logout_button')),
        'Drawer sign-out button',
      );
      Navigator.of(tester.element(find.byType(Drawer))).pop();
      await tester.pumpAndSettle();

      // Mobile Watchlist card tap navigates to Medicines
      final mobileCard = find.byKey(const Key('dashboard_watchlist_row_42'));
      await tester.ensureVisible(mobileCard);
      await tester.tap(mobileCard);
      await tester.pumpAndSettle();
      expect(dashboard.selectedNavId, 'medicines');

      // Medicines compact targets
      expectTouchTarget(
        find.byKey(const Key('dashboard_menu_button')),
        'Medicines menu button',
      );
      expectTouchTarget(
        find.byKey(const Key('medicines_refresh_button')),
        'Medicines refresh button',
      );

      // Suppliers compact targets
      dashboard.selectNavItem('suppliers');
      await tester.pumpAndSettle();
      expectTouchTarget(
        find.byKey(const Key('dashboard_menu_button')),
        'Suppliers menu button',
      );
      expectTouchTarget(
        find.byKey(const Key('suppliers_refresh_button')),
        'Suppliers refresh button',
      );

      // Alerts compact targets
      dashboard.selectNavItem('alerts');
      await tester.pumpAndSettle();
      expectTouchTarget(
        find.byKey(const Key('dashboard_menu_button')),
        'Alerts menu button',
      );
      expectTouchTarget(
        find.byKey(const Key('alerts_refresh_button')),
        'Alerts refresh button',
      );

      // Administration compact targets
      dashboard.selectNavItem('administration');
      await tester.pumpAndSettle();
      expectTouchTarget(
        find.byKey(const Key('dashboard_menu_button')),
        'Admin menu button',
      );
      expectTouchTarget(
        find.byKey(const Key('staff_refresh_button')),
        'Admin refresh button',
      );

      // POS compact target
      dashboard.selectNavItem('checkout');
      await tester.pumpAndSettle();
      expectTouchTarget(
        find.byKey(const Key('pos_menu_button')),
        'POS menu button',
      );

      // Receive Stock compact target
      dashboard.selectNavItem('receive_batches');
      await tester.pumpAndSettle();
      expectTouchTarget(
        find.byKey(const Key('dashboard_menu_button')),
        'Receive Stock menu button',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      dashboard.dispose();
      medicines.dispose();
      suppliers.dispose();
      alerts.dispose();
      staff.dispose();
      adminWs.dispose();
      pos.dispose();
      auth.dispose();
    });
  });

  group('showMmSnackBar consistency helper', () {
    testWidgets(
        'renders floating neutral and danger SnackBars and replaces prior messages',
        (WidgetTester tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                ctx = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      showMmSnackBar(ctx, 'Saved successfully.');
      await tester.pump();

      final firstSnack = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(firstSnack.behavior, SnackBarBehavior.floating);
      expect(firstSnack.backgroundColor, MmColors.textPrimary);
      expect(find.text('Saved successfully.'), findsOneWidget);

      showMmSnackBar(ctx, 'Network failure.', isError: true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final secondSnack = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(secondSnack.behavior, SnackBarBehavior.floating);
      expect(secondSnack.backgroundColor, MmColors.bgDanger);
      expect(find.text('Network failure.'), findsOneWidget);
      expect(find.text('Saved successfully.'), findsNothing);
    });
  });

  group('MedicineDetailModal responsive & large-text zero-overflow matrix', () {
    testWidgets(
        'renders desktop dialog and mobile bottom sheet with zero overflow across all 8 viewports up to 2.0x text scale',
        (WidgetTester tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1.0;

      final sampleMedicine = MedicineModel(
        id: 42,
        categoryId: 1,
        categoryName: 'Antibiotics',
        name: 'Amoxicillin Trihydrate 500mg Capsule',
        genericName: 'Amoxicillin Trihydrate',
        brand: 'GSK Lanka',
        dosageForm: 'Capsule',
        strength: '500mg',
        sellingPrice: 450.0,
        costPrice: 320.0,
        reorderLevel: 15,
        availableStock: 4,
        earliestBatchNumber: 'B-2026-088',
        earliestExpiryDate: DateTime(2027, 3, 18),
        updatedAt: DateTime(2026, 12, 30, 14, 20),
      );

      for (final c in _kViewportMatrix) {
        tester.view.physicalSize = c.size;
        late BuildContext ctx;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) {
              final media = MediaQuery.of(context);
              return MediaQuery(
                data: media.copyWith(
                  textScaler: TextScaler.linear(c.textScale),
                ),
                child: child!,
              );
            },
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  ctx = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );

        unawaited(
          showMedicineDetailModal(
            ctx,
            medicine: sampleMedicine,
            isAdmin: true,
            canReceiveBatch: true,
            now: DateTime(2026, 12, 31),
          ),
        );
        await tester.pumpAndSettle();

        final expectedKey = c.size.width < 600
            ? const Key('medicine_detail_sheet')
            : const Key('medicine_detail_dialog');
        expect(
          find.byKey(expectedKey),
          findsOneWidget,
          reason: 'Detail modal failed to render on ${c.label}',
        );
        expect(
          tester.takeException(),
          isNull,
          reason: 'Overflow or exception on ${c.label}',
        );

        await tester.tap(find.byKey(const Key('medicine_detail_close')));
        await tester.pumpAndSettle();
      }
    });
  });
}
