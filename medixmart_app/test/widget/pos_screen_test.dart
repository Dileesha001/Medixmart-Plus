import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/config/app_theme.dart';
import 'package:medixmart_app/models/api_exception.dart';
import 'package:medixmart_app/models/category_model.dart';
import 'package:medixmart_app/models/medicine_model.dart';
import 'package:medixmart_app/models/paginated_response.dart';
import 'package:medixmart_app/models/sale_model.dart';
import 'package:medixmart_app/models/user_model.dart';
import 'package:medixmart_app/providers/auth_provider.dart';
import 'package:medixmart_app/providers/dashboard_provider.dart';
import 'package:medixmart_app/providers/medicine_provider.dart';
import 'package:medixmart_app/providers/pos_provider.dart';
import 'package:medixmart_app/screens/dashboard/admin_dashboard_screen.dart';
import 'package:medixmart_app/screens/pos/pos_screen.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/medicine_service.dart';
import 'package:medixmart_app/services/sale_service.dart';
import 'package:provider/provider.dart';

class _StubPosMedicineService extends MedicineService {
  _StubPosMedicineService() : super(ApiClient());

  static final List<MedicineModel> sampleMedicines = [
    MedicineModel(
      id: 1,
      categoryId: 1,
      categoryName: 'Analgesics',
      name: 'Paracetamol 500mg Tab',
      sellingPrice: 450,
      availableStock: 120,
      earliestBatchNumber: 'B-2026-04',
      earliestExpiryDate: DateTime(2027, 2, 1),
    ),
    MedicineModel(
      id: 2,
      categoryId: 2,
      categoryName: 'Antibiotics',
      name: 'Amoxicillin 500mg Cap',
      sellingPrice: 620,
      availableStock: 64,
      earliestBatchNumber: 'B-2026-11',
      earliestExpiryDate: DateTime(2027, 1, 1),
    ),
    MedicineModel(
      id: 3,
      categoryId: 3,
      categoryName: 'Endocrine',
      name: 'Metformin 500mg Tab',
      sellingPrice: 320,
      reorderLevel: 15,
      availableStock: 6,
      earliestBatchNumber: 'B-2026-02',
      earliestExpiryDate: DateTime(2026, 12, 1),
    ),
    MedicineModel(
      id: 4,
      categoryId: 4,
      categoryName: 'Gastro',
      name: 'Omeprazole 20mg Cap',
      sellingPrice: 540,
      isExpiredHold: true,
      earliestBatchNumber: 'B-2025-08',
      earliestExpiryDate: DateTime(2026, 10, 1),
    ),
  ];

  @override
  Future<List<CategoryModel>> fetchCategories() async => const [
        CategoryModel(id: 1, name: 'Analgesics'),
        CategoryModel(id: 2, name: 'Antibiotics'),
        CategoryModel(id: 3, name: 'Endocrine'),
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
    var list = List<MedicineModel>.from(sampleMedicines);
    if (categoryId != null) {
      list = list.where((m) => m.categoryId == categoryId).toList();
    }
    if (search != null && search.trim().isNotEmpty) {
      final q = search.trim().toLowerCase();
      list = list.where((m) => m.name.toLowerCase().contains(q)).toList();
    }
    return PaginatedResponse(
      items: list,
      pagination: PaginationMeta(
        page: 1,
        limit: limit,
        totalRecords: list.length,
        totalPages: 1,
        hasNextPage: false,
        hasPrevPage: false,
      ),
    );
  }
}

class _StubPosSaleService extends SaleService {
  ApiException? errorOnCreate;
  final List<SaleSummaryModel> sales = [
    SaleSummaryModel(
      id: 42,
      invoiceNumber: 'INV-20261130-4821',
      userId: 1,
      cashierName: 'ravindu_admin',
      customerId: 14,
      customerName: 'Kamal Perera',
      subtotal: 2990,
      discountAmount: 240,
      totalAmount: 2750,
      paymentType: SalePaymentType.split,
      paidAmount: 1500,
      creditAmount: 1250,
      paymentStatus: SalePaymentStatus.partial,
      createdAt: DateTime(2026, 11, 30, 9, 42),
    ),
    SaleSummaryModel(
      id: 41,
      invoiceNumber: 'INV-20261130-4819',
      userId: 1,
      cashierName: 'ravindu_admin',
      subtotal: 2900,
      discountAmount: 0,
      totalAmount: 2900,
      paymentType: SalePaymentType.cash,
      paidAmount: 2900,
      creditAmount: 0,
      paymentStatus: SalePaymentStatus.paid,
      createdAt: DateTime(2026, 11, 30, 9, 18),
    ),
  ];

  _StubPosSaleService() : super(ApiClient());

  @override
  Future<SaleDetailModel> createSale(CreateSaleRequest request) async {
    if (errorOnCreate != null) throw errorOnCreate!;

    final summary = SaleSummaryModel(
      id: 99,
      invoiceNumber: 'INV-20261201-9901',
      userId: 1,
      cashierName: 'ravindu_admin',
      customerId: request.customerId,
      customerName: request.customerId == 14 ? 'Kamal Perera' : null,
      subtotal: 900,
      discountAmount: request.discountAmount,
      totalAmount: 900 - request.discountAmount,
      paymentType: request.paymentType,
      paidAmount: request.paymentType == SalePaymentType.cash
          ? 900 - request.discountAmount
          : request.paidAmount,
      creditAmount: request.paymentType == SalePaymentType.split
          ? (900 - request.discountAmount - request.paidAmount)
          : 0,
      paymentStatus: request.paymentType == SalePaymentType.split
          ? SalePaymentStatus.partial
          : SalePaymentStatus.paid,
      createdAt: DateTime(2026, 12, 1, 15, 45),
    );
    sales.insert(0, summary);
    return SaleDetailModel(sale: summary, items: const []);
  }

  @override
  Future<SaleDetailModel> fetchSaleById(int saleId) async {
    final summary = sales.firstWhere((s) => s.id == saleId);
    return SaleDetailModel(
      sale: summary,
      items: [
        SaleLineItemModel(
          id: 1,
          medicineId: 1,
          medicineName: 'Paracetamol 500mg Tab',
          batchId: 4,
          batchNumber: 'B-2026-04',
          expiryDate: DateTime(2027, 2, 1),
          quantity: 1,
          unitPrice: 450,
          subtotal: 450,
        ),
        SaleLineItemModel(
          id: 2,
          medicineId: 1,
          medicineName: 'Paracetamol 500mg Tab',
          batchId: 5,
          batchNumber: 'B-2026-08',
          expiryDate: DateTime(2027, 5, 1),
          quantity: 1,
          unitPrice: 450,
          subtotal: 450,
        ),
      ],
    );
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
    var list = List<SaleSummaryModel>.from(sales);
    if (paymentType != null) {
      list = list.where((s) => s.paymentType == paymentType).toList();
    }
    if (paymentStatus != null) {
      list = list.where((s) => s.paymentStatus == paymentStatus).toList();
    }
    return PaginatedResponse(
      items: list,
      pagination: PaginationMeta(
        page: 1,
        limit: limit,
        totalRecords: list.length,
        totalPages: 1,
        hasNextPage: false,
        hasPrevPage: false,
      ),
    );
  }
}

Widget _wrapPosScreen(PosProvider provider) {
  return ChangeNotifierProvider<PosProvider>.value(
    value: provider,
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: const Scaffold(
        backgroundColor: MmColors.bgCanvas,
        body: PosScreen(),
      ),
    ),
  );
}

void main() {
  testWidgets(
      'POS Checkout desktop (1440x900) adds items, computes totals, completes sale, and opens FEFO receipt modal',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final saleService = _StubPosSaleService();
    final provider = PosProvider(
      saleService: saleService,
      medicineService: _StubPosMedicineService(),
    );
    addTearDown(provider.dispose);

    await tester.pumpWidget(_wrapPosScreen(provider));
    await tester.pumpAndSettle();

    // Verify refined header & 3 stock states rendered
    expect(find.text('POS Checkout'), findsNWidgets(2)); // Title + active switcher
    expect(find.text('Medicine Catalog'), findsOneWidget);
    expect(find.text('Paracetamol 500mg Tab'), findsOneWidget);
    expect(find.text('Low Stock'), findsOneWidget);
    expect(find.text('Expired Hold'), findsOneWidget);

    // Tapping expired-hold card does nothing
    await tester.tap(find.byKey(const Key('pos_med_card_4')));
    await tester.pumpAndSettle();
    expect(provider.isCartEmpty, isTrue);

    // Add Paracetamol twice
    await tester.tap(find.byKey(const Key('pos_med_card_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos_cart_inc_1')));
    await tester.pumpAndSettle();

    expect(find.text('B-2026-04'), findsOneWidget);
    expect(find.text('Complete Sale · Rs. 900.00'), findsOneWidget);

    // Apply discount and cash tendered
    await tester.enterText(find.byKey(const Key('pos_discount_field')), '100');
    await tester.enterText(
      find.byKey(const Key('pos_cash_tendered_field')),
      '1000',
    );
    await tester.pumpAndSettle();
    expect(find.text('Complete Sale · Rs. 800.00'), findsOneWidget);
    expect(find.text('Rs. 200.00'), findsOneWidget); // Change Due

    // Complete sale -> opens Invoice Receipt Modal with multi-batch FEFO lines
    await tester.ensureVisible(
      find.byKey(const Key('pos_complete_sale_button')),
    );
    await tester.tap(find.byKey(const Key('pos_complete_sale_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('invoice_receipt_dialog')), findsOneWidget);
    expect(find.text('Sale Completed'), findsOneWidget);
    expect(find.text('INV-20261201-9901'), findsOneWidget);
    expect(find.text('DISPENSED ITEMS (FEFO BATCH BREAKDOWN)'), findsOneWidget);
    expect(
      find.textContaining('Batch B-2026-04 · Exp 2027-02'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Batch B-2026-08 · Exp 2027-05'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('receipt_new_sale_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('invoice_receipt_dialog')), findsNothing);
    expect(provider.isCartEmpty, isTrue);
  });

  testWidgets(
      'Split payment shows Customer Credit Limit meter and rollback banner displays backend errors',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final saleService = _StubPosSaleService()
      ..errorOnCreate = const ApiException(
        code: 'INSUFFICIENT_STOCK',
        message:
            "Insufficient stock for 'Paracetamol 500mg Tab'. Available: 1, Requested: 2.",
        statusCode: 400,
      );
    final provider = PosProvider(
      saleService: saleService,
      medicineService: _StubPosMedicineService(),
    );
    addTearDown(provider.dispose);

    await tester.pumpWidget(_wrapPosScreen(provider));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pos_med_card_1')));
    await tester.pumpAndSettle();

    // Switch to Split payment and assign customer with credit profile
    await tester.tap(find.byKey(const Key('pos_pay_split')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pos_assign_customer_button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('assign_customer_id_field')),
      '14',
    );
    await tester.enterText(
      find.byKey(const Key('assign_customer_name_field')),
      'Kamal Perera',
    );
    await tester.enterText(
      find.byKey(const Key('assign_customer_balance_field')),
      '8500',
    );
    await tester.enterText(
      find.byKey(const Key('assign_customer_limit_field')),
      '20000',
    );
    await tester.tap(find.byKey(const Key('assign_customer_confirm_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pos_credit_limit_card')), findsOneWidget);
    expect(find.text('Kamal Perera (#14)'), findsOneWidget);
    expect(find.text('Paid Now (LKR)'), findsOneWidget);

    // Attempt sale -> backend rollback banner renders inline
    await tester.ensureVisible(
      find.byKey(const Key('pos_complete_sale_button')),
    );
    await tester.tap(find.byKey(const Key('pos_complete_sale_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pos_checkout_error_banner')), findsOneWidget);
    expect(
      find.text('400 · INSUFFICIENT_STOCK (Transaction Rolled Back)'),
      findsOneWidget,
    );
  });

  testWidgets(
      'Sales History desktop renders KPIs, filters invoices, and opens historical receipt',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final provider = PosProvider(
      saleService: _StubPosSaleService(),
      medicineService: _StubPosMedicineService(),
    );
    addTearDown(provider.dispose);

    await tester.pumpWidget(_wrapPosScreen(provider));
    await tester.pumpAndSettle();

    // Switch to Sales History tab
    await tester.tap(find.byKey(const Key('pos_tab_history')));
    await tester.pumpAndSettle();

    expect(find.text("Today's Revenue"), findsOneWidget);
    expect(find.text('Cash & Card Sales'), findsOneWidget);
    expect(find.text('Partial Split Bills'), findsOneWidget);
    expect(find.text('Credit Issued Today'), findsOneWidget);
    expect(find.text('INV-20261130-4821'), findsOneWidget);
    expect(find.text('INV-20261130-4819'), findsOneWidget);

    // Filter by Split payment type
    await tester.tap(find.byKey(const Key('sales_filter_pay_split')));
    await tester.pumpAndSettle();
    expect(find.text('INV-20261130-4821'), findsOneWidget);
    expect(find.text('INV-20261130-4819'), findsNothing);

    // Open receipt modal from history row
    await tester.tap(find.byKey(const Key('sales_receipt_btn_42')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('invoice_receipt_dialog')), findsOneWidget);
    expect(find.text('Invoice Receipt'), findsOneWidget);
    expect(find.text('Kamal Perera (#14)'), findsOneWidget);
  });

  testWidgets(
      'Mobile 390x844 POS layout renders Catalog, Cart, and History tabs with zero overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final provider = PosProvider(
      saleService: _StubPosSaleService(),
      medicineService: _StubPosMedicineService(),
    );
    addTearDown(provider.dispose);

    await tester.pumpWidget(_wrapPosScreen(provider));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pos_mobile_tab_catalog')), findsOneWidget);
    expect(find.byKey(const Key('pos_mobile_tab_cart')), findsOneWidget);
    expect(find.byKey(const Key('pos_mobile_tab_history')), findsOneWidget);
    expect(find.byKey(const Key('pos_mobile_sticky_summary')), findsOneWidget);
    expect(find.text('RECENT SALES HISTORY'), findsOneWidget);

    // Add item and switch to Cart tab
    await tester.tap(find.byKey(const Key('pos_med_card_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pos_mobile_tab_cart')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pos_cart_panel')), findsOneWidget);

    // Switch to History tab
    await tester.tap(find.byKey(const Key('pos_mobile_tab_history')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sales_mobile_card_42')), findsOneWidget);
  });

  testWidgets(
      'AdminDashboardScreen navigates to PosScreen via Checkout nav and New Sale CTA',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final medService = _StubPosMedicineService();
    final posProvider = PosProvider(
      saleService: _StubPosSaleService(),
      medicineService: medService,
    );
    final medProvider = MedicineProvider(service: medService);
    addTearDown(posProvider.dispose);
    addTearDown(medProvider.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => AuthProvider(
              initialStatus: AuthStatus.authenticated,
              initialUser: const UserModel(
                id: 1,
                username: 'admin',
                role: 'admin',
                fullName: 'Ravindu Bandara',
              ),
              initialToken: 'jwt',
            ),
          ),
          ChangeNotifierProvider(create: (_) => DashboardProvider()),
          ChangeNotifierProvider<MedicineProvider>.value(value: medProvider),
          ChangeNotifierProvider<PosProvider>.value(value: posProvider),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const AdminDashboardScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap New Sale button in Dashboard top header
    await tester.tap(find.text('New Sale'));
    await tester.pumpAndSettle();

    expect(find.text('Medicine Catalog'), findsOneWidget);
    expect(find.byKey(const Key('pos_cart_panel')), findsOneWidget);
    // Sidebar remains visible
    expect(find.text('Medixmart Plus'), findsOneWidget);
  });
}
