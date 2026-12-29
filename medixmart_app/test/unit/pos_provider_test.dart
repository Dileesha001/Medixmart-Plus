import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/models/api_exception.dart';
import 'package:medixmart_app/models/category_model.dart';
import 'package:medixmart_app/models/medicine_model.dart';
import 'package:medixmart_app/models/paginated_response.dart';
import 'package:medixmart_app/models/sale_model.dart';
import 'package:medixmart_app/providers/pos_provider.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/medicine_service.dart';
import 'package:medixmart_app/services/sale_service.dart';

class _FakeMedicineService extends MedicineService {
  final List<CategoryModel> categories = const [
    CategoryModel(id: 1, name: 'Analgesics'),
    CategoryModel(id: 2, name: 'Antibiotics'),
  ];
  final List<MedicineModel> medicines = const [
    MedicineModel(
      id: 1,
      categoryId: 1,
      categoryName: 'Analgesics',
      name: 'Paracetamol 500mg Tab',
      sellingPrice: 450,
      availableStock: 120,
      earliestBatchNumber: 'B-2026-04',
    ),
    MedicineModel(
      id: 2,
      categoryId: 2,
      categoryName: 'Antibiotics',
      name: 'Amoxicillin 500mg Cap',
      sellingPrice: 620,
      availableStock: 64,
      earliestBatchNumber: 'B-2026-11',
    ),
    MedicineModel(
      id: 3,
      categoryId: 1,
      categoryName: 'Gastro',
      name: 'Omeprazole 20mg Cap',
      sellingPrice: 540,
      isExpiredHold: true,
    ),
  ];

  _FakeMedicineService() : super(ApiClient());

  @override
  Future<List<CategoryModel>> fetchCategories() async => categories;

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
    var list = medicines;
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

class _FakeSaleService extends SaleService {
  CreateSaleRequest? lastCreateRequest;
  ApiException? errorOnCreate;
  bool failDetailLookup = false;
  final List<SaleSummaryModel> sales;

  _FakeSaleService({List<SaleSummaryModel>? initialSales})
      : sales = List.from(initialSales ?? const []),
        super(ApiClient());

  @override
  Future<SaleDetailModel> createSale(CreateSaleRequest request) async {
    lastCreateRequest = request;
    if (errorOnCreate != null) throw errorOnCreate!;

    final total = request.items.fold<double>(
      0.0,
      (sum, i) => sum + ((i.unitPrice ?? 100) * i.quantity),
    );
    final finalTotal = (total - request.discountAmount).clamp(0.0, total);
    final credit = request.paymentType == SalePaymentType.cash ||
            request.paymentType == SalePaymentType.card
        ? 0.0
        : (finalTotal - request.paidAmount).clamp(0.0, finalTotal);
    final status = credit == 0
        ? SalePaymentStatus.paid
        : (request.paidAmount > 0
            ? SalePaymentStatus.partial
            : SalePaymentStatus.unpaid);

    final summary = SaleSummaryModel(
      id: 99,
      invoiceNumber: 'INV-20261201-9901',
      userId: 1,
      cashierName: 'ravindu_admin',
      customerId: request.customerId,
      subtotal: total,
      discountAmount: request.discountAmount,
      totalAmount: finalTotal,
      paymentType: request.paymentType,
      paidAmount: request.paymentType == SalePaymentType.cash ||
              request.paymentType == SalePaymentType.card
          ? finalTotal
          : request.paidAmount,
      creditAmount: credit,
      paymentStatus: status,
      createdAt: DateTime(2026, 12, 1, 15, 30),
    );
    sales.insert(0, summary);

    return SaleDetailModel(
      sale: summary,
      items: [
        for (var i = 0; i < request.items.length; i++)
          SaleLineItemModel(
            id: 200 + i,
            medicineId: request.items[i].medicineId,
            batchId: 10 + i,
            quantity: request.items[i].quantity,
            unitPrice: request.items[i].unitPrice ?? 100,
            subtotal:
                (request.items[i].unitPrice ?? 100) * request.items[i].quantity,
          ),
      ],
    );
  }

  @override
  Future<SaleDetailModel> fetchSaleById(int saleId) async {
    if (failDetailLookup) {
      throw const ApiException(
        code: 'NETWORK_ERROR',
        message: 'Temporary error',
        statusCode: 0,
      );
    }
    final summary = sales.firstWhere((s) => s.id == saleId);
    return SaleDetailModel(
      sale: summary,
      items: [
        SaleLineItemModel(
          id: 501,
          medicineId: 1,
          medicineName: 'Paracetamol 500mg Tab',
          batchId: 4,
          batchNumber: 'B-2026-04',
          expiryDate: DateTime(2027, 2, 1),
          quantity: 2,
          unitPrice: 450,
          subtotal: 900,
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
        page: page,
        limit: limit,
        totalRecords: list.length,
        totalPages: 1,
        hasNextPage: false,
        hasPrevPage: false,
      ),
    );
  }
}

void main() {
  group('PosProvider', () {
    test('limits repeat additions and increments when stock is known', () {
      final pos = PosProvider(
          saleService: _FakeSaleService(),
          medicineService: _FakeMedicineService());
      addTearDown(pos.dispose);
      const item = MedicineModel(
          id: 71,
          categoryId: 1,
          name: 'Sample',
          sellingPrice: 12,
          availableStock: 1);
      pos.addMedicine(item);
      pos.incrementItem(71);
      pos.addMedicine(item);
      expect(pos.totalUnits, 1);
      expect(pos.checkoutError?.code, 'INSUFFICIENT_STOCK');
    });
    test(
        'cart add/increment/decrement/remove, blocks expired hold, computes totals & change',
        () async {
      final medService = _FakeMedicineService();
      final saleService = _FakeSaleService();
      final provider = PosProvider(
        saleService: saleService,
        medicineService: medService,
      );
      await provider.ensureLoaded();

      final paracetamol = provider.catalogMedicines[0];
      final amox = provider.catalogMedicines[1];
      final expired = provider.catalogMedicines[2];

      provider.addMedicine(expired);
      expect(provider.isCartEmpty, isTrue);

      provider.addMedicine(paracetamol);
      provider.addMedicine(paracetamol);
      provider.addMedicine(amox);
      expect(provider.cartLineCount, 2);
      expect(provider.totalUnits, 3);
      expect(provider.subtotal, 1520.0);

      provider.setDiscountAmount(120.0);
      expect(provider.totalDue, 1400.0);

      provider.setCashTendered(2000.0);
      expect(provider.changeDue, 600.0);

      provider.decrementItem(amox.id);
      expect(provider.cartLineCount, 1);
      expect(provider.subtotal, 900.0);

      provider.removeItem(paracetamol.id);
      expect(provider.isCartEmpty, isTrue);
    });

    test(
        'validates credit/split customer requirement and submits enriched sale',
        () async {
      final medService = _FakeMedicineService();
      final saleService = _FakeSaleService();
      final provider = PosProvider(
        saleService: saleService,
        medicineService: medService,
      );
      await provider.ensureLoaded();

      provider.addMedicine(provider.catalogMedicines[0]);
      provider.incrementItem(1); // 2 × 450 = 900
      provider.setPaymentType(SalePaymentType.split);
      provider.setPaidNowAmount(400.0);

      // Missing customer rejected locally before network call
      await expectLater(
        provider.completeSale(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'CUSTOMER_REQUIRED'),
        ),
      );
      expect(saleService.lastCreateRequest, isNull);
      expect(provider.checkoutError?.code, 'CUSTOMER_REQUIRED');

      provider.assignCustomer(
        const PosCustomerSelection(
          id: 14,
          name: 'Kamal Perera',
          currentBalance: 8500,
          creditLimit: 20000,
        ),
      );
      expect(provider.creditAmountToAdd, 500.0);

      final receipt = await provider.completeSale();
      expect(receipt.sale.invoiceNumber, 'INV-20261201-9901');
      expect(receipt.items.first.batchNumber, 'B-2026-04');
      expect(saleService.lastCreateRequest?.customerId, 14);
      expect(saleService.lastCreateRequest?.paymentType, SalePaymentType.split);
      expect(saleService.lastCreateRequest?.paidAmount, 400.0);

      // Cart cleared after successful sale
      expect(provider.isCartEmpty, isTrue);
      expect(provider.selectedCustomer, isNull);
      expect(provider.paymentType, SalePaymentType.cash);
    });

    test('captures backend rollback error and preserves cart items for retry',
        () async {
      final medService = _FakeMedicineService();
      final saleService = _FakeSaleService()
        ..errorOnCreate = const ApiException(
          code: 'INSUFFICIENT_STOCK',
          message:
              "Insufficient stock for 'Paracetamol'. Available: 1, Requested: 2.",
          statusCode: 400,
        );
      final provider = PosProvider(
        saleService: saleService,
        medicineService: medService,
      );
      await provider.ensureLoaded();

      provider.addMedicine(provider.catalogMedicines[0]);
      provider.incrementItem(1);

      await expectLater(
        provider.completeSale(),
        throwsA(isA<ApiException>()),
      );

      expect(provider.checkoutError?.code, 'INSUFFICIENT_STOCK');
      expect(provider.cartLineCount, 1);
      expect(provider.totalUnits, 2);
    });

    test('reset clears catalog, cart, and sales history state on logout',
        () async {
      final medService = _FakeMedicineService();
      final saleService = _FakeSaleService(
        initialSales: [
          SaleSummaryModel(
            id: 1,
            invoiceNumber: 'INV-20261130-4821',
            userId: 1,
            cashierName: 'ravindu_admin',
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
        ],
      );
      final provider = PosProvider(
        saleService: saleService,
        medicineService: medService,
      );
      await provider.ensureLoaded();
      provider.addMedicine(provider.catalogMedicines[0]);
      provider.updateHistorySearch('kamal');
      expect(provider.filteredSales.length, 1);

      provider.reset();
      expect(provider.isCartEmpty, isTrue);
      expect(provider.catalogMedicines, isEmpty);
      expect(provider.sales, isEmpty);
      expect(provider.historySearchQuery, isEmpty);
    });
  });
}
