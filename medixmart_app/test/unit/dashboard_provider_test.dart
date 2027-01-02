import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/models/alert_model.dart';
import 'package:medixmart_app/models/api_exception.dart';
import 'package:medixmart_app/models/category_model.dart';
import 'package:medixmart_app/models/dashboard_models.dart';
import 'package:medixmart_app/models/medicine_model.dart';
import 'package:medixmart_app/models/paginated_response.dart';
import 'package:medixmart_app/models/sale_model.dart';
import 'package:medixmart_app/providers/alert_provider.dart';
import 'package:medixmart_app/providers/dashboard_provider.dart';
import 'package:medixmart_app/providers/pos_provider.dart';
import 'package:medixmart_app/services/alert_service.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/customer_service.dart';
import 'package:medixmart_app/services/medicine_service.dart';
import 'package:medixmart_app/services/report_service.dart';
import 'package:medixmart_app/services/sale_service.dart';
import 'package:medixmart_app/utils/formatters.dart';

class _SaleFetchCall {
  final int page;
  final int limit;
  final SalePaymentType? paymentType;
  final SalePaymentStatus? paymentStatus;
  final DateTime? dateFrom;
  final DateTime? dateTo;

  const _SaleFetchCall({
    required this.page,
    required this.limit,
    this.paymentType,
    this.paymentStatus,
    this.dateFrom,
    this.dateTo,
  });
}

class _FakeSaleService extends SaleService {
  _FakeSaleService() : super(ApiClient());

  final List<_SaleFetchCall> fetchCalls = [];
  Future<PaginatedResponse<SaleSummaryModel>> Function(_SaleFetchCall call)?
      onFetchSales;
  Future<SaleDetailModel> Function(CreateSaleRequest request)? onCreateSale;
  Future<SaleDetailModel> Function(int saleId)? onFetchSaleById;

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
    final call = _SaleFetchCall(
      page: page,
      limit: limit,
      paymentType: paymentType,
      paymentStatus: paymentStatus,
      dateFrom: dateFrom,
      dateTo: dateTo,
    );
    fetchCalls.add(call);
    if (onFetchSales != null) {
      return onFetchSales!(call);
    }
    return PaginatedResponse<SaleSummaryModel>(
      items: const [],
      pagination: PaginationMeta.empty(limit: limit),
    );
  }

  @override
  Future<SaleDetailModel> createSale(CreateSaleRequest request) async {
    if (onCreateSale != null) {
      return onCreateSale!(request);
    }
    final summary = SaleSummaryModel(
      id: 101,
      invoiceNumber: 'INV-20261205-101',
      userId: 1,
      cashierName: 'admin',
      subtotal: 450,
      discountAmount: 0,
      totalAmount: 450,
      paymentType: request.paymentType,
      paidAmount: 450,
      creditAmount: 0,
      paymentStatus: SalePaymentStatus.paid,
      createdAt: DateTime(2026, 12, 5, 17, 15),
    );
    return SaleDetailModel(sale: summary, items: const []);
  }

  @override
  Future<SaleDetailModel> fetchSaleById(int saleId) async {
    if (onFetchSaleById != null) {
      return onFetchSaleById!(saleId);
    }
    return SaleDetailModel(
      sale: SaleSummaryModel(
        id: saleId,
        invoiceNumber: 'INV-20261205-$saleId',
        userId: 1,
        subtotal: 450,
        discountAmount: 0,
        totalAmount: 450,
        paymentType: SalePaymentType.cash,
        paidAmount: 450,
        creditAmount: 0,
        paymentStatus: SalePaymentStatus.paid,
        createdAt: DateTime(2026, 12, 5, 17, 15),
      ),
      items: const [],
    );
  }
}

class _FakeMedicineService extends MedicineService {
  _FakeMedicineService() : super(ApiClient());

  int fetchCount = 0;
  Future<PaginatedResponse<MedicineModel>> Function({
    String? search,
    int? categoryId,
    String isActive,
    int page,
    int limit,
  })? onFetchMedicines;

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
    fetchCount++;
    if (onFetchMedicines != null) {
      return onFetchMedicines!(
        search: search,
        categoryId: categoryId,
        isActive: isActive,
        page: page,
        limit: limit,
      );
    }
    return PaginatedResponse<MedicineModel>(
      items: const [],
      pagination: PaginationMeta.empty(limit: limit),
    );
  }
}

class _FakeAlertService extends AlertService {
  _FakeAlertService() : super(ApiClient());

  int summaryCalls = 0;
  final List<int> alertLimits = [];

  Future<AlertSummary> Function()? onFetchSummary;
  Future<PaginatedResponse<AlertModel>> Function(int page, int limit)?
      onFetchAlerts;

  @override
  Future<AlertSummary> fetchSummary() async {
    summaryCalls++;
    if (onFetchSummary != null) {
      return onFetchSummary!();
    }
    return const AlertSummary(
      totalActive: 4,
      dangerCount: 1,
      warningCount: 3,
      infoCount: 0,
      expiredCount: 1,
      expiringSoonCount: 1,
      lowStockCount: 2,
    );
  }

  @override
  Future<PaginatedResponse<AlertModel>> fetchAlerts({
    bool isResolved = false,
    AlertType? alertType,
    AlertSeverity? severity,
    int page = 1,
    int limit = 20,
  }) async {
    alertLimits.add(limit);
    if (onFetchAlerts != null) {
      return onFetchAlerts!(page, limit);
    }
    return PaginatedResponse<AlertModel>(
      items: const [],
      pagination: PaginationMeta.empty(limit: limit),
    );
  }
}

class _FakeCustomerService extends CustomerService {
  _FakeCustomerService() : super(ApiClient());

  int outstandingCreditCalls = 0;
  Future<CreditReport> Function(String search)? onOutstandingCredit;

  @override
  Future<CreditReport> outstandingCredit({String search = ''}) async {
    outstandingCreditCalls++;
    if (onOutstandingCredit != null) {
      return onOutstandingCredit!(search);
    }
    return const CreditReport([], 0.0);
  }
}

class _FakeReportService extends ReportService {
  _FakeReportService() : super(ApiClient());

  int salesCalls = 0;
  int stockCalls = 0;
  DateTime? lastFrom;
  DateTime? lastTo;
  Future<ReportData> Function(DateTime from, DateTime to)? onSales;
  Future<ReportData> Function()? onStock;

  @override
  Future<ReportData> sales(DateTime from, DateTime to) async {
    salesCalls++;
    lastFrom = from;
    lastTo = to;
    if (onSales != null) {
      return onSales!(from, to);
    }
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
    if (onStock != null) {
      return onStock!();
    }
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

SaleSummaryModel _makeSale({
  required int id,
  required double totalAmount,
  required DateTime createdAt,
  SalePaymentType paymentType = SalePaymentType.cash,
  SalePaymentStatus paymentStatus = SalePaymentStatus.paid,
  double? paidAmount,
  double creditAmount = 0.0,
  int? customerId,
}) {
  return SaleSummaryModel(
    id: id,
    invoiceNumber: 'INV-$id',
    userId: 1,
    cashierName: 'ravindu_admin',
    customerId: customerId,
    subtotal: totalAmount,
    discountAmount: 0.0,
    totalAmount: totalAmount,
    paymentType: paymentType,
    paidAmount: paidAmount ?? (totalAmount - creditAmount),
    creditAmount: creditAmount,
    paymentStatus: paymentStatus,
    createdAt: createdAt,
  );
}

void main() {
  group('MmFormatters live dashboard helpers', () {
    test('weekdayDayMonthYear, shortWeekday, time24, and compactCurrency', () {
      expect(
        MmFormatters.weekdayDayMonthYear(DateTime(2026, 12, 5, 17, 15)),
        'Sat, 05 Dec 2026',
      );
      expect(
        MmFormatters.weekdayDayMonthYear(DateTime(2026, 11, 18, 9, 0)),
        'Wed, 18 Nov 2026',
      );

      // Mon..Sun check (2026-11-30 is Monday .. 2026-12-06 is Sunday)
      final weekdays = [
        for (var day = 30; day <= 30; day++)
          MmFormatters.shortWeekday(DateTime(2026, 11, day)),
        for (var day = 1; day <= 6; day++)
          MmFormatters.shortWeekday(DateTime(2026, 12, day)),
      ];
      expect(weekdays, ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']);

      expect(MmFormatters.time24(DateTime(2026, 12, 5, 7, 5)), '07:05');
      expect(MmFormatters.time24(DateTime(2026, 12, 5, 17, 15)), '17:15');
      expect(MmFormatters.time24(DateTime(2026, 12, 5, 0, 0)), '00:00');

      expect(MmFormatters.compactCurrency(-100), '0');
      expect(MmFormatters.compactCurrency(0), '0');
      expect(MmFormatters.compactCurrency(450), '450');
      expect(MmFormatters.compactCurrency(999.4), '999');
      expect(MmFormatters.compactCurrency(999.6), '1k');
      expect(MmFormatters.compactCurrency(1000), '1k');
      expect(MmFormatters.compactCurrency(10000), '10k');
      expect(MmFormatters.compactCurrency(12500), '12.5k');
      expect(MmFormatters.compactCurrency(34200), '34.2k');
      expect(MmFormatters.compactCurrency(48750), '48.8k');
      expect(MmFormatters.compactCurrency(999960), '1M');
      expect(MmFormatters.compactCurrency(1000000), '1M');
      expect(MmFormatters.compactCurrency(1200000), '1.2M');
    });
  });

  group('DashboardProvider', () {
    final fixedNow = DateTime(2026, 12, 5, 17, 15); // Saturday, 05 Dec 2026

    test('static fallback mode keeps isLiveMode false with zero HTTP or timers',
        () async {
      final provider = DashboardProvider(clock: () => fixedNow);
      addTearDown(provider.dispose);

      expect(provider.isLiveMode, isFalse);
      expect(provider.formattedCurrentDate, AdminDashboardDefaults.headerDate);
      expect(
        provider.formattedSevenDayTotal,
        AdminDashboardDefaults.last7DaysTotal,
      );
      expect(provider.kpiCards.length, 4);
      expect(provider.kpiCards.first.value, 'Rs. 48,750.00');
      expect(provider.dailySalesBars.length, 7);
      expect(provider.filteredWatchlistItems.length, 3);

      await provider.ensureLoaded();
      await provider.refresh();
      provider.startAutoRefresh();
      expect(provider.isAutoRefreshActive, isFalse);
      expect(provider.lastUpdatedAt, isNull);

      provider.updateSearchQuery('amoxicillin');
      expect(provider.filteredWatchlistItems.length, 1);
      expect(
        provider.filteredWatchlistItems.single.medicineName,
        'Amoxicillin 250mg Cap',
      );
    });

    test(
        'aggregates 7-day sales with zero days, min/max bar heights, and multi-page truncation',
        () async {
      final saleService = _FakeSaleService()
        ..onFetchSales = (call) async {
          if (call.paymentStatus != null) {
            return PaginatedResponse<SaleSummaryModel>(
              items: const [],
              pagination: PaginationMeta.empty(limit: call.limit),
            );
          }
          // Verify local 7-day window [2026-11-29 .. 2026-12-05]
          expect(call.dateFrom, DateTime(2026, 11, 29));
          expect(call.dateTo, DateTime(2026, 12, 5, 23, 59, 59, 999));

          if (call.page == 1) {
            return PaginatedResponse<SaleSummaryModel>(
              items: [
                // Today (Sat 2026-12-05): 2 bills totaling 30,000
                _makeSale(
                  id: 1,
                  totalAmount: 18500,
                  createdAt: DateTime(2026, 12, 5, 10, 0),
                ),
                _makeSale(
                  id: 2,
                  totalAmount: 11500,
                  createdAt: DateTime(2026, 12, 5, 16, 45),
                ),
                // Peak day (Wed 2026-12-02): 50,000
                _makeSale(
                  id: 3,
                  totalAmount: 50000,
                  createdAt: DateTime(2026, 12, 2, 11, 30),
                ),
              ],
              pagination: const PaginationMeta(
                page: 1,
                limit: 100,
                totalRecords: 4,
                totalPages: 2,
                hasNextPage: true,
                hasPrevPage: false,
              ),
            );
          }

          // Page 2: tiny sale on Sun 2026-11-29 (100 -> clamps to min height 8.0)
          return PaginatedResponse<SaleSummaryModel>(
            items: [
              _makeSale(
                id: 4,
                totalAmount: 100,
                createdAt: DateTime(2026, 11, 29, 9, 15),
              ),
              // Outside window (should be ignored)
              _makeSale(
                id: 5,
                totalAmount: 99999,
                createdAt: DateTime(2026, 11, 28, 23, 59),
              ),
            ],
            pagination: const PaginationMeta(
              page: 2,
              limit: 100,
              totalRecords: 4,
              totalPages: 2,
              hasNextPage: false,
              hasPrevPage: true,
            ),
          );
        };

      final provider = DashboardProvider(
        saleService: saleService,
        medicineService: _FakeMedicineService(),
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      addTearDown(provider.dispose);

      await provider.ensureLoaded();

      expect(provider.hasLoadedSales, isTrue);
      expect(provider.salesError, isNull);
      expect(provider.formattedCurrentDate, 'Sat, 05 Dec 2026');
      expect(provider.formattedLastUpdatedAt, '17:15');

      final analytics = provider.salesAnalytics!;
      expect(analytics.hasAnySalesInWindow, isTrue);
      expect(analytics.todaySalesTotal, 30000.0);
      expect(analytics.todayBillCount, 2);
      expect(analytics.sevenDayTotal, 80100.0);
      expect(analytics.isSalesTruncated, isFalse);
      expect(provider.formattedSevenDayTotal, 'Rs. 80,100.00 total');

      final bars = analytics.dailySalesBars;
      expect(bars.length, 7);
      expect(
        bars.map((b) => b.dayLabel).toList(),
        ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Today'],
      );
      // Sun (100 / 50000 * 112 = 0.224 -> clamped to 8.0)
      expect(bars[0].formattedAmount, '100');
      expect(bars[0].fillHeight, 8.0);
      // Mon, Tue, Thu, Fri zero days
      expect(bars[1].formattedAmount, '0');
      expect(bars[1].fillHeight, 0.0);
      expect(bars[2].formattedAmount, '0');
      expect(bars[2].fillHeight, 0.0);
      // Wed peak (50,000 -> 112.0)
      expect(bars[3].formattedAmount, '50k');
      expect(bars[3].fillHeight, 112.0);
      expect(bars[4].fillHeight, 0.0);
      expect(bars[5].fillHeight, 0.0);
      // Today (30,000 / 50,000 * 112 = 67.2)
      expect(bars[6].formattedAmount, '30k');
      expect(bars[6].fillHeight, closeTo(67.2, 0.001));

      // Verify pagination truncation flag when >5 pages exist
      final truncatedSaleService = _FakeSaleService()
        ..onFetchSales = (call) async {
          if (call.paymentStatus != null) {
            return PaginatedResponse<SaleSummaryModel>(
              items: const [],
              pagination: PaginationMeta.empty(limit: call.limit),
            );
          }
          return PaginatedResponse<SaleSummaryModel>(
            items: [
              _makeSale(
                id: call.page,
                totalAmount: 1000,
                createdAt: fixedNow,
              ),
            ],
            pagination: PaginationMeta(
              page: call.page,
              limit: call.limit,
              totalRecords: 600,
              totalPages: 6,
              hasNextPage: true,
              hasPrevPage: call.page > 1,
            ),
          );
        };
      final truncatedProvider = DashboardProvider(
        saleService: truncatedSaleService,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      addTearDown(truncatedProvider.dispose);

      await truncatedProvider.refresh();
      expect(truncatedProvider.salesAnalytics!.isSalesTruncated, isTrue);
      expect(truncatedProvider.salesAnalytics!.todayBillCount, 5);
      expect(truncatedProvider.salesAnalytics!.todaySalesTotal, 5000.0);
    });

    test('aggregates unsettled credit KPI across unpaid and partial sales',
        () async {
      final saleService = _FakeSaleService()
        ..onFetchSales = (call) async {
          if (call.paymentStatus == SalePaymentStatus.unpaid) {
            return PaginatedResponse<SaleSummaryModel>(
              items: [
                _makeSale(
                  id: 10,
                  totalAmount: 8000,
                  paidAmount: 0,
                  creditAmount: 8000,
                  paymentType: SalePaymentType.credit,
                  paymentStatus: SalePaymentStatus.unpaid,
                  customerId: 4,
                  createdAt: DateTime(2026, 11, 10),
                ),
                _makeSale(
                  id: 11,
                  totalAmount: 4500,
                  paidAmount: 0,
                  creditAmount: 4500,
                  paymentType: SalePaymentType.credit,
                  paymentStatus: SalePaymentStatus.unpaid,
                  customerId: 7,
                  createdAt: DateTime(2026, 11, 20),
                ),
              ],
              pagination: const PaginationMeta(
                page: 1,
                limit: 100,
                totalRecords: 2,
                totalPages: 1,
                hasNextPage: false,
                hasPrevPage: false,
              ),
            );
          }
          if (call.paymentStatus == SalePaymentStatus.partial) {
            return PaginatedResponse<SaleSummaryModel>(
              items: [
                _makeSale(
                  id: 12,
                  totalAmount: 5000,
                  paidAmount: 2000,
                  creditAmount: 3000,
                  paymentType: SalePaymentType.split,
                  paymentStatus: SalePaymentStatus.partial,
                  customerId: 4, // Same customer as sale #10
                  createdAt: DateTime(2026, 12, 4),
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
          }
          return PaginatedResponse<SaleSummaryModel>(
            items: [
              _makeSale(
                id: 20,
                totalAmount: 1250,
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
        };

      final provider = DashboardProvider(
        saleService: saleService,
        medicineService: _FakeMedicineService(),
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      addTearDown(provider.dispose);

      // Before loading, buildLiveKpiCards shows em-dash placeholders
      final preLoadKpis = provider.buildLiveKpiCards();
      expect(preLoadKpis[0].value, '—');
      expect(preLoadKpis[1].value, '—');
      expect(preLoadKpis[2].value, '—');
      expect(preLoadKpis[3].value, '—');

      await provider.refresh();

      final analytics = provider.salesAnalytics!;
      expect(analytics.outstandingCreditTotal, 15500.0);
      expect(analytics.unsettledCreditBillCount, 3);
      expect(analytics.unsettledCustomerCount, 2);
      expect(analytics.isCreditTruncated, isFalse);

      final kpisNoAlerts = provider.buildLiveKpiCards();
      expect(kpisNoAlerts[0].value, 'Rs. 1,250.00');
      expect(kpisNoAlerts[0].subtitle, '1 bill completed today');
      expect(kpisNoAlerts[1].value, '—');
      expect(kpisNoAlerts[2].value, '—');
      expect(kpisNoAlerts[3].value, 'Rs. 15,500.00');
      expect(kpisNoAlerts[3].subtitle, '3 unsettled credit bills');

      final kpisWithAlerts = provider.buildLiveKpiCards(
        alertSummary: const AlertSummary(
          totalActive: 9,
          dangerCount: 2,
          warningCount: 7,
          infoCount: 0,
          expiredCount: 2,
          expiringSoonCount: 4,
          lowStockCount: 3,
        ),
      );
      expect(kpisWithAlerts[1].value, '03 Items');
      expect(kpisWithAlerts[2].value, '04 Batches');
      expect(
        kpisWithAlerts[2].subtitle,
        '2 expired · Eligible for return',
      );

      // Single & zero credit bill subtitle variants via pure builder
      final singleCredit = DashboardProvider.buildSalesAnalytics(
        sevenDaySales: const [],
        unsettledCreditSales: [
          _makeSale(
            id: 50,
            totalAmount: 900,
            paidAmount: 0,
            creditAmount: 900,
            paymentType: SalePaymentType.credit,
            paymentStatus: SalePaymentStatus.unpaid,
            customerId: 9,
            createdAt: fixedNow,
          ),
        ],
        now: fixedNow,
      );
      expect(singleCredit.hasAnySalesInWindow, isFalse);
      expect(singleCredit.unsettledCreditBillCount, 1);
      expect(singleCredit.outstandingCreditTotal, 900.0);
    });

    test(
        'Watchlist cross-references alerts, sorts by urgency, maps surfaces, and filters search',
        () async {
      final medService = _FakeMedicineService()
        ..onFetchMedicines = ({
          String? search,
          int? categoryId,
          String isActive = 'true',
          int page = 1,
          int limit = 20,
        }) async {
          return const PaginatedResponse<MedicineModel>(
            items: [
              // Healthy In Stock #2 (alphabetically second)
              MedicineModel(
                id: 1,
                categoryId: 1,
                categoryName: 'Analgesics',
                name: 'Paracetamol BP 500mg',
                genericName: 'Paracetamol',
                strength: '500mg',
                sellingPrice: 120,
                reorderLevel: 20,
                availableStock: 140,
                earliestBatchNumber: 'B-2026-102',
              ),
              // Healthy In Stock #1 (alphabetically first)
              MedicineModel(
                id: 2,
                categoryId: 3,
                categoryName: 'Antidiabetic',
                name: 'Metformin HCl 500mg',
                genericName: 'Metformin',
                strength: '500mg',
                sellingPrice: 210,
                reorderLevel: 15,
                availableStock: 85,
                earliestBatchNumber: 'B-2026-119',
              ),
              // Low Stock matched via medicine referenceId
              MedicineModel(
                id: 8,
                categoryId: 2,
                categoryName: 'Antibiotics',
                name: 'Amoxicillin 250mg Cap',
                genericName: 'Amoxicillin',
                strength: '250mg',
                sellingPrice: 450,
                reorderLevel: 15,
              ),
              // Expiring 7M matched via batch alert text
              MedicineModel(
                id: 9,
                categoryId: 4,
                categoryName: 'Cardiology',
                name: 'Losartan Potassium 50mg',
                strength: '50mg',
                sellingPrice: 310,
                reorderLevel: 10,
              ),
              // Expired matched via batch alert generic+strength
              MedicineModel(
                id: 10,
                categoryId: 5,
                categoryName: 'Antihistamines',
                name: 'Cetirizine 10mg Tab',
                genericName: 'Cetirizine',
                strength: '10mg',
                sellingPrice: 95,
                reorderLevel: 10,
              ),
              // Different strength of Cetirizine should NOT inherit 10mg expired alert
              MedicineModel(
                id: 11,
                categoryId: 5,
                categoryName: 'Antihistamines',
                name: 'Cetirizine 5mg Tab',
                genericName: 'Cetirizine',
                strength: '5mg',
                sellingPrice: 80,
                reorderLevel: 10,
                availableStock: 50,
              ),
            ],
            pagination: PaginationMeta(
              page: 1,
              limit: 50,
              totalRecords: 6,
              totalPages: 1,
              hasNextPage: false,
              hasPrevPage: false,
            ),
          );
        };

      final activeAlerts = [
        const AlertModel(
          id: 1,
          alertType: AlertType.expired,
          rawAlertType: 'expired',
          severity: AlertSeverity.danger,
          title: 'Batch B-014 Expired',
          message:
              'Batch B-014 of Cetirizine (10mg) expired on 2026-09-30. Quarantine required.',
          referenceTable: 'batches',
          referenceId: 14,
        ),
        const AlertModel(
          id: 2,
          alertType: AlertType.expiryWarning,
          rawAlertType: 'expiry_warning',
          severity: AlertSeverity.warning,
          title: 'Batch B-061 Near Expiry',
          message:
              'Batch B-061 of Losartan Potassium (50mg) expires on 2027-04-15.',
          referenceTable: 'batches',
          referenceId: 61,
        ),
        const AlertModel(
          id: 3,
          alertType: AlertType.lowStock,
          rawAlertType: 'low_stock',
          severity: AlertSeverity.warning,
          title: 'Amoxicillin 250mg Cap Low Stock',
          message: '04 Packs remaining. Reorder level is 15 packs.',
          referenceTable: 'medicines',
          referenceId: 8,
        ),
      ];

      final alertService = _FakeAlertService()
        ..onFetchAlerts = (page, limit) async => PaginatedResponse<AlertModel>(
              items: activeAlerts,
              pagination: PaginationMeta.empty(limit: limit),
            );

      final provider = DashboardProvider(
        saleService: _FakeSaleService(),
        medicineService: medService,
        alertService: alertService,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      addTearDown(provider.dispose);

      expect(provider.hasLiveWatchlistSourceMedicines, isFalse);
      await provider.refresh();

      expect(provider.hasLoadedWatchlist, isTrue);
      expect(provider.hasLiveWatchlistSourceMedicines, isTrue);
      expect(provider.activeAlertSnapshot.length, 3);

      final rows = provider.buildLiveWatchlistItems(activeAlerts: activeAlerts);
      expect(rows.length, 6);

      // Order: Expired -> Low Stock -> Expiring 7M -> In Stock (alphabetical)
      expect(rows[0].medicineId, 10);
      expect(rows[0].statusTone, StatusTone.expired);
      expect(rows[0].rowSurface, WatchlistRowSurface.dangerSubtle);
      expect(rows[0].earliestBatchFefo, 'B-014 · 2026-09');

      expect(rows[1].medicineId, 8);
      expect(rows[1].statusTone, StatusTone.lowStock);
      expect(rows[1].rowSurface, WatchlistRowSurface.dangerSubtle);
      expect(rows[1].totalStock, '04 Packs');

      expect(rows[2].medicineId, 9);
      expect(rows[2].statusTone, StatusTone.expiring7M);
      expect(rows[2].rowSurface, WatchlistRowSurface.surface);
      expect(rows[2].earliestBatchFefo, 'B-061 · 2027-04');

      // In Stock rows sorted alphabetically with alternating surfaces
      expect(rows[3].medicineId, 11); // Cetirizine 5mg Tab
      expect(rows[3].statusTone, StatusTone.inStock);
      expect(rows[3].rowSurface, WatchlistRowSurface.surface);

      expect(rows[4].medicineId, 2); // Metformin HCl 500mg
      expect(rows[4].statusTone, StatusTone.inStock);
      expect(rows[4].rowSurface, WatchlistRowSurface.brandSubtle);

      expect(rows[5].medicineId, 1); // Paracetamol BP 500mg
      expect(rows[5].statusTone, StatusTone.inStock);
      expect(rows[5].rowSurface, WatchlistRowSurface.surface);

      // Case-insensitive search query filters results while keeping source flag true
      provider.updateSearchQuery('cardiology');
      final cardioRows =
          provider.buildLiveWatchlistItems(activeAlerts: activeAlerts);
      expect(cardioRows.length, 1);
      expect(cardioRows.single.medicineId, 9);

      provider.updateSearchQuery('zzz-no-match');
      expect(
        provider.buildLiveWatchlistItems(activeAlerts: activeAlerts),
        isEmpty,
      );
      expect(provider.hasLiveWatchlistSourceMedicines, isTrue);
    });

    test(
        'buildLiveWatchlistItems clamps month-end and leap-year 7-month expiry boundaries identically to MedicineModel',
        () async {
      Future<List<InventoryWatchlistItemData>> loadAt(
        DateTime now,
        List<MedicineModel> meds,
      ) async {
        final medService = _FakeMedicineService()
          ..onFetchMedicines = ({
            String? search,
            int? categoryId,
            String isActive = 'true',
            int page = 1,
            int limit = 20,
          }) async =>
              PaginatedResponse<MedicineModel>(
                items: meds,
                pagination: PaginationMeta(
                  page: 1,
                  limit: limit,
                  totalRecords: meds.length,
                  totalPages: 1,
                  hasNextPage: false,
                  hasPrevPage: false,
                ),
              );
        final provider = DashboardProvider(
          medicineService: medService,
          clock: () => now,
          autoRefreshInterval: null,
        );
        addTearDown(provider.dispose);
        await provider.refresh();
        return provider.buildLiveWatchlistItems();
      }

      // Non-leap year: 2026-07-31 + 7 months => cutoff 2027-02-28
      final nonLeapRows = await loadAt(DateTime(2026, 7, 31, 10, 0), [
        MedicineModel(
          id: 1,
          categoryId: 1,
          categoryName: 'Analgesics',
          name: 'At Cutoff Feb 28',
          sellingPrice: 100,
          reorderLevel: 10,
          availableStock: 40,
          earliestBatchNumber: 'B-FEB28',
          earliestExpiryDate: DateTime(2027, 2, 28),
        ),
        MedicineModel(
          id: 2,
          categoryId: 1,
          categoryName: 'Analgesics',
          name: 'After Cutoff Mar 01',
          sellingPrice: 100,
          reorderLevel: 10,
          availableStock: 40,
          earliestBatchNumber: 'B-MAR01',
          earliestExpiryDate: DateTime(2027, 3, 1),
        ),
      ]);
      expect(
        nonLeapRows.firstWhere((r) => r.medicineId == 1).statusTone,
        StatusTone.expiring7M,
      );
      expect(
        nonLeapRows.firstWhere((r) => r.medicineId == 2).statusTone,
        StatusTone.inStock,
      );

      // Leap year: 2027-07-31 + 7 months => cutoff 2028-02-29
      final leapRows = await loadAt(DateTime(2027, 7, 31, 10, 0), [
        MedicineModel(
          id: 3,
          categoryId: 1,
          categoryName: 'Analgesics',
          name: 'Leap Cutoff Feb 29',
          sellingPrice: 100,
          reorderLevel: 10,
          availableStock: 40,
          earliestBatchNumber: 'B-FEB29',
          earliestExpiryDate: DateTime(2028, 2, 29),
        ),
        MedicineModel(
          id: 4,
          categoryId: 1,
          categoryName: 'Analgesics',
          name: 'Leap After Mar 01',
          sellingPrice: 100,
          reorderLevel: 10,
          availableStock: 40,
          earliestBatchNumber: 'B-MAR01L',
          earliestExpiryDate: DateTime(2028, 3, 1),
        ),
      ]);
      expect(
        leapRows.firstWhere((r) => r.medicineId == 3).statusTone,
        StatusTone.expiring7M,
      );
      expect(
        leapRows.firstWhere((r) => r.medicineId == 4).statusTone,
        StatusTone.inStock,
      );
    });

    test('handles independent partial API failures cleanly', () async {
      final saleService = _FakeSaleService()
        ..onFetchSales = (_) async => throw const ApiException(
              code: 'NETWORK_ERROR',
              message: 'Sales service temporarily offline.',
              statusCode: 503,
            );
      final medService = _FakeMedicineService()
        ..onFetchMedicines = ({
          String? search,
          int? categoryId,
          String isActive = 'true',
          int page = 1,
          int limit = 20,
        }) async {
          return const PaginatedResponse<MedicineModel>(
            items: [
              MedicineModel(
                id: 1,
                categoryId: 1,
                categoryName: 'Analgesics',
                name: 'Paracetamol 500mg',
                sellingPrice: 120,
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
        };

      final provider = DashboardProvider(
        saleService: saleService,
        medicineService: medService,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      addTearDown(provider.dispose);

      await provider.refresh();

      expect(provider.hasLoadedSales, isFalse);
      expect(provider.salesAnalytics, isNull);
      expect(provider.salesError, 'Sales service temporarily offline.');
      // Watchlist still succeeded independently
      expect(provider.hasLoadedWatchlist, isTrue);
      expect(provider.watchlistError, isNull);
      expect(provider.watchlistMedicines.length, 1);
      expect(provider.lastUpdatedAt, fixedNow);
    });

    test(
        'guards against overlapping refreshes and ignores stale responses after reset',
        () async {
      final firstSalesGate = Completer<PaginatedResponse<SaleSummaryModel>>();
      var salesCallIndex = 0;

      final saleService = _FakeSaleService()
        ..onFetchSales = (call) {
          salesCallIndex++;
          if (salesCallIndex <= 3) {
            return firstSalesGate.future;
          }
          return Future.value(
            PaginatedResponse<SaleSummaryModel>(
              items: call.paymentStatus == null
                  ? [
                      _makeSale(
                        id: 77,
                        totalAmount: 4200,
                        createdAt: fixedNow,
                      ),
                    ]
                  : const [],
              pagination: PaginationMeta.empty(limit: call.limit),
            ),
          );
        };

      final provider = DashboardProvider(
        saleService: saleService,
        medicineService: _FakeMedicineService(),
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      addTearDown(provider.dispose);

      // Rapid double refresh -> second call ignored while first is in flight
      final firstRefresh = provider.refresh();
      expect(provider.isInitialLoading, isTrue);
      expect(provider.isBusy, isTrue);

      await provider.refresh();
      await provider.refresh(silent: true);
      expect(saleService.fetchCalls.length, 3); // Only 1st refresh's 3 calls

      // Reset invalidates the in-flight refresh and lets a fresh load succeed
      provider.reset();
      expect(provider.isBusy, isFalse);

      await provider.refresh();
      expect(provider.salesAnalytics?.todaySalesTotal, 4200.0);

      // Stale first refresh completes later -> must NOT overwrite fresh data
      firstSalesGate.complete(
        PaginatedResponse<SaleSummaryModel>(
          items: [
            _makeSale(id: 999, totalAmount: 99999, createdAt: fixedNow),
          ],
          pagination: const PaginationMeta.empty(limit: 100),
        ),
      );
      await firstRefresh;
      expect(provider.salesAnalytics?.todaySalesTotal, 4200.0);
    });

    test('markDirty forces silent reload on next ensureLoaded', () async {
      var revenue = 1000.0;
      final saleService = _FakeSaleService()
        ..onFetchSales = (call) async => PaginatedResponse<SaleSummaryModel>(
              items: call.paymentStatus == null
                  ? [_makeSale(id: 1, totalAmount: revenue, createdAt: fixedNow)]
                  : const [],
              pagination: PaginationMeta.empty(limit: call.limit),
            );

      final provider = DashboardProvider(
        saleService: saleService,
        medicineService: _FakeMedicineService(),
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      addTearDown(provider.dispose);

      await provider.ensureLoaded();
      expect(provider.salesAnalytics?.todaySalesTotal, 1000.0);
      final callsAfterInitial = saleService.fetchCalls.length;

      // Second ensureLoaded while clean is a no-op
      await provider.ensureLoaded();
      expect(saleService.fetchCalls.length, callsAfterInitial);

      // Mark dirty after a sale on POS tab -> next ensureLoaded refreshes silently
      revenue = 3500.0;
      provider.markDirty();
      expect(provider.isDirty, isTrue);

      var sawInitialLoading = false;
      var sawRefreshing = false;
      provider.addListener(() {
        if (provider.isInitialLoading) sawInitialLoading = true;
        if (provider.isRefreshing) sawRefreshing = true;
      });

      await provider.ensureLoaded();
      expect(sawInitialLoading, isFalse);
      expect(sawRefreshing, isTrue);
      expect(provider.isDirty, isFalse);
      expect(provider.salesAnalytics?.todaySalesTotal, 3500.0);
    });

    testWidgets(
        'auto-refresh timer fires periodically and cancels cleanly on stopAutoRefresh, reset, and dispose',
        (WidgetTester tester) async {
      var now = fixedNow;
      final saleService = _FakeSaleService();
      final medService = _FakeMedicineService();

      final provider = DashboardProvider(
        saleService: saleService,
        medicineService: medService,
        clock: () => now,
        autoRefreshInterval: const Duration(seconds: 60),
      );

      // 1. Timer fires with custom onTick and stops via stopAutoRefresh()
      var tickCount = 0;
      provider.startAutoRefresh(onTick: () => tickCount++);
      expect(provider.isAutoRefreshActive, isTrue);

      await tester.pump(const Duration(seconds: 60));
      expect(tickCount, 1);
      await tester.pump(const Duration(seconds: 60));
      expect(tickCount, 2);

      provider.stopAutoRefresh();
      expect(provider.isAutoRefreshActive, isFalse);
      await tester.pump(const Duration(seconds: 120));
      expect(tickCount, 2);

      // 2. Default tick refreshes silently and reset() cancels timer
      provider.startAutoRefresh();
      expect(provider.isAutoRefreshActive, isTrue);
      now = fixedNow.add(const Duration(minutes: 1));
      await tester.pump(const Duration(seconds: 60));
      expect(medService.fetchCount, 1);

      provider.reset();
      expect(provider.isAutoRefreshActive, isFalse);
      expect(provider.selectedNavId, 'dashboard');
      expect(provider.lastUpdatedAt, isNull);
      await tester.pump(const Duration(seconds: 120));
      expect(medService.fetchCount, 1);

      // 3. dispose() cancels active timer leaving zero pending timers
      provider.startAutoRefresh();
      expect(provider.isAutoRefreshActive, isTrue);
      provider.dispose();
      expect(provider.isAutoRefreshActive, isFalse);
    });

    test(
        'deduplicates duplicate sale IDs in 7-day & credit aggregation and aborts pagination on reset',
        () async {
      // 1. Pure deduplication on pagination drift & mid-flight status transition
      final analytics = DashboardProvider.buildSalesAnalytics(
        sevenDaySales: [
          _makeSale(id: 10, totalAmount: 1500, createdAt: fixedNow),
          _makeSale(id: 10, totalAmount: 1500, createdAt: fixedNow), // dup
          _makeSale(
            id: 11,
            totalAmount: 2500,
            createdAt: fixedNow.subtract(const Duration(days: 1)),
          ),
        ],
        unsettledCreditSales: [
          _makeSale(
            id: 20,
            totalAmount: 5000,
            paidAmount: 0,
            creditAmount: 5000,
            paymentType: SalePaymentType.credit,
            paymentStatus: SalePaymentStatus.unpaid,
            customerId: 7,
            createdAt: fixedNow,
          ),
          _makeSale(
            id: 20,
            totalAmount: 5000,
            paidAmount: 2000,
            creditAmount: 3000,
            paymentType: SalePaymentType.split,
            paymentStatus: SalePaymentStatus.partial,
            customerId: 7,
            createdAt: fixedNow,
          ), // dup id across unpaid/partial
          _makeSale(
            id: 21,
            totalAmount: 4000,
            paidAmount: 1500,
            creditAmount: 2500,
            paymentType: SalePaymentType.split,
            paymentStatus: SalePaymentStatus.partial,
            customerId: 8,
            createdAt: fixedNow,
          ),
        ],
        now: fixedNow,
      );

      expect(analytics.todayBillCount, 1);
      expect(analytics.todaySalesTotal, 1500.0);
      expect(analytics.sevenDayTotal, 4000.0);
      expect(analytics.unsettledCreditBillCount, 2);
      expect(analytics.unpaidCreditBillCount, 1);
      expect(analytics.partialCreditBillCount, 1);
      expect(analytics.outstandingCreditTotal, 7500.0);
      expect(analytics.unsettledCustomerCount, 2);

      // 2. Pagination loop aborts before page 2 when reset() fires during page 1
      final page1Gate = Completer<PaginatedResponse<SaleSummaryModel>>();
      var requestedPage2 = false;
      final saleService = _FakeSaleService()
        ..onFetchSales = (call) async {
          if (call.paymentStatus != null) {
            return PaginatedResponse<SaleSummaryModel>(
              items: const [],
              pagination: PaginationMeta.empty(limit: call.limit),
            );
          }
          if (call.page == 1) {
            return page1Gate.future;
          }
          requestedPage2 = true;
          return PaginatedResponse<SaleSummaryModel>(
            items: const [],
            pagination: PaginationMeta.empty(limit: call.limit),
          );
        };

      final provider = DashboardProvider(
        saleService: saleService,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      addTearDown(provider.dispose);

      final pending = provider.refresh();
      provider.reset();

      page1Gate.complete(
        PaginatedResponse<SaleSummaryModel>(
          items: [_makeSale(id: 1, totalAmount: 500, createdAt: fixedNow)],
          pagination: const PaginationMeta(
            page: 1,
            limit: 100,
            totalRecords: 200,
            totalPages: 2,
            hasNextPage: true,
            hasPrevPage: false,
          ),
        ),
      );
      await pending;
      expect(requestedPage2, isFalse);
      expect(provider.hasLoadedSales, isFalse);
    });

    test(
        'parses real backend SQL low-stock sellable unit(s) and ignores YYYY-MM inside batch numbers',
        () async {
      final medService = _FakeMedicineService()
        ..onFetchMedicines = ({
          String? search,
          int? categoryId,
          String isActive = 'true',
          int page = 1,
          int limit = 20,
        }) async {
          return const PaginatedResponse<MedicineModel>(
            items: [
              MedicineModel(
                id: 1,
                categoryId: 1,
                categoryName: 'Antibiotics',
                name: 'Amoxicillin 250mg',
                strength: '250mg',
                sellingPrice: 450,
                reorderLevel: 15,
              ),
              MedicineModel(
                id: 2,
                categoryId: 1,
                categoryName: 'Analgesics',
                name: 'Ibuprofen 400mg',
                strength: '400mg',
                sellingPrice: 120,
                reorderLevel: 10,
              ),
              MedicineModel(
                id: 3,
                categoryId: 2,
                categoryName: 'Cardiology',
                name: 'Losartan Potassium 50mg',
                strength: '50mg',
                sellingPrice: 310,
                reorderLevel: 10,
              ),
              MedicineModel(
                id: 4,
                categoryId: 3,
                categoryName: 'Antihistamines',
                name: 'Cetirizine 10mg',
                strength: '10mg',
                sellingPrice: 95,
                reorderLevel: 10,
              ),
            ],
            pagination: PaginationMeta(
              page: 1,
              limit: 50,
              totalRecords: 4,
              totalPages: 1,
              hasNextPage: false,
              hasPrevPage: false,
            ),
          );
        };

      final provider = DashboardProvider(
        medicineService: medService,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      addTearDown(provider.dispose);
      await provider.refresh();

      final rows = provider.buildLiveWatchlistItems(
        activeAlerts: const [
          // Real backend 06_create_low_stock_alert_function.sql plural message
          AlertModel(
            id: 1,
            alertType: AlertType.lowStock,
            rawAlertType: 'low_stock',
            severity: AlertSeverity.warning,
            title: 'Low Stock: Amoxicillin',
            message:
                'Amoxicillin (250mg) has 4 sellable unit(s) remaining (Reorder level: 15). Replenishment required.',
            referenceTable: 'medicines',
            referenceId: 1,
          ),
          // Real backend singular message (1 unit)
          AlertModel(
            id: 2,
            alertType: AlertType.lowStock,
            rawAlertType: 'low_stock',
            severity: AlertSeverity.warning,
            title: 'Low Stock: Ibuprofen',
            message:
                'Ibuprofen (400mg) has 1 sellable unit(s) remaining (Reorder level: 10). Replenishment required.',
            referenceTable: 'medicines',
            referenceId: 2,
          ),
          // Real backend 05_create_expiry_alert_function.sql with B-2026-088 batch number
          AlertModel(
            id: 3,
            alertType: AlertType.expiryWarning,
            rawAlertType: 'expiry_warning',
            severity: AlertSeverity.warning,
            title: 'Batch B-2026-088 Near Expiry (Return Window)',
            message:
                'Batch B-2026-088 of Losartan Potassium (50mg) expires on 2027-04-15 (142 days remaining). Quantity: 25 units. Eligible for vendor return to Cipla Lanka.',
            referenceTable: 'batches',
            referenceId: 88,
          ),
          // Batch number containing YYYY-MM pattern with NO expiry date in message
          AlertModel(
            id: 4,
            alertType: AlertType.expired,
            rawAlertType: 'expired',
            severity: AlertSeverity.danger,
            title: 'Batch B-2026-088 Expired',
            message: 'Batch B-2026-088 of Cetirizine (10mg) quarantined.',
            referenceTable: 'batches',
            referenceId: 89,
          ),
        ],
      );

      final byId = {for (final r in rows) r.medicineId: r};
      expect(byId[1]!.totalStock, '04 Units');
      expect(byId[2]!.totalStock, '01 Unit');
      expect(byId[3]!.earliestBatchFefo, 'B-2026-088 · 2027-04');
      expect(byId[4]!.earliestBatchFefo, 'B-2026-088');
    });

    test(
        'tracks hasLoadedAlertSnapshot without stamping lastUpdatedAt when sales and watchlist both fail',
        () async {
      final failingSales = _FakeSaleService()
        ..onFetchSales = (_) async => throw const ApiException(
              code: 'NETWORK_ERROR',
              message: 'Sales down',
              statusCode: 503,
            );
      final failingMeds = _FakeMedicineService()
        ..onFetchMedicines = ({
          String? search,
          int? categoryId,
          String isActive = 'true',
          int page = 1,
          int limit = 20,
        }) async =>
            throw const ApiException(
              code: 'NETWORK_ERROR',
              message: 'Medicines down',
              statusCode: 503,
            );
      final workingAlerts = _FakeAlertService()
        ..onFetchAlerts = (page, limit) async => PaginatedResponse<AlertModel>(
              items: const [
                AlertModel(
                  id: 9,
                  alertType: AlertType.lowStock,
                  rawAlertType: 'low_stock',
                  severity: AlertSeverity.warning,
                  title: 'Low Stock: Amoxicillin',
                  message: 'Amoxicillin has 2 sellable unit(s) remaining.',
                  referenceTable: 'medicines',
                  referenceId: 1,
                ),
              ],
              pagination: PaginationMeta.empty(limit: limit),
            );

      final provider = DashboardProvider(
        saleService: failingSales,
        medicineService: failingMeds,
        alertService: workingAlerts,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      addTearDown(provider.dispose);

      expect(provider.hasLoadedAlertSnapshot, isFalse);
      await provider.refresh();

      expect(provider.hasLoadedAlertSnapshot, isTrue);
      expect(provider.activeAlertSnapshot.length, 1);
      // Both core sections failed -> lastUpdatedAt must remain null
      expect(provider.lastUpdatedAt, isNull);
      expect(provider.salesError, 'Sales down');
      expect(provider.watchlistError, 'Medicines down');

      provider.reset();
      expect(provider.hasLoadedAlertSnapshot, isFalse);
      expect(provider.activeAlertSnapshot, isEmpty);
    });

    test(
        'preferredCreditDrilldownStatus selects partial when only partial credit bills exist and formats truncated sales totals',
        () async {
      final partialOnlySales = _FakeSaleService()
        ..onFetchSales = (call) async {
          if (call.paymentStatus == SalePaymentStatus.partial) {
            return PaginatedResponse<SaleSummaryModel>(
              items: [
                _makeSale(
                  id: 30,
                  totalAmount: 3000,
                  paidAmount: 1000,
                  creditAmount: 2000,
                  paymentType: SalePaymentType.split,
                  paymentStatus: SalePaymentStatus.partial,
                  customerId: 5,
                  createdAt: fixedNow,
                ),
              ],
              pagination: PaginationMeta.empty(limit: call.limit),
            );
          }
          if (call.paymentStatus == SalePaymentStatus.unpaid) {
            return PaginatedResponse<SaleSummaryModel>(
              items: const [],
              pagination: PaginationMeta.empty(limit: call.limit),
            );
          }
          // Return 100 sales per page across 5 pages with hasNextPage=true (500+ bills today)
          return PaginatedResponse<SaleSummaryModel>(
            items: List<SaleSummaryModel>.generate(
              100,
              (i) => _makeSale(
                id: (call.page - 1) * 100 + i + 1,
                totalAmount: 10,
                createdAt: fixedNow,
              ),
            ),
            pagination: PaginationMeta(
              page: call.page,
              limit: call.limit,
              totalRecords: 600,
              totalPages: 6,
              hasNextPage: true,
              hasPrevPage: call.page > 1,
            ),
          );
        };

      final provider = DashboardProvider(
        saleService: partialOnlySales,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      addTearDown(provider.dispose);

      expect(provider.preferredCreditDrilldownStatus, SalePaymentStatus.unpaid);
      await provider.refresh();

      expect(provider.salesAnalytics!.unpaidCreditBillCount, 0);
      expect(provider.salesAnalytics!.partialCreditBillCount, 1);
      expect(
        provider.preferredCreditDrilldownStatus,
        SalePaymentStatus.partial,
      );
      expect(
        provider.formattedSevenDayTotal,
        'Rs. 5,000.00+ total (500+ bills)',
      );
      final kpis = provider.buildLiveKpiCards();
      expect(kpis[0].subtitle, '500+ bills completed today');
      expect(kpis[3].subtitle, '1 unsettled credit bill');
    });

    test(
        'loads live customer credit ledger, skips redundant unpaid/partial sales queries, and formats 0/1/N debtor subtitles',
        () async {
      var report = const CreditReport(
        [
          CreditCustomer(1, 'Kamal Perera', '0771111111', 12500.0, null),
          CreditCustomer(2, 'Nimal Silva', '0772222222', 6900.0, null),
        ],
        19400.0,
      );
      final saleService = _FakeSaleService()
        ..onFetchSales = (call) async => PaginatedResponse<SaleSummaryModel>(
              items: [
                _makeSale(
                  id: 1,
                  totalAmount: 4200,
                  createdAt: fixedNow,
                ),
              ],
              pagination: PaginationMeta.empty(limit: call.limit),
            );
      final customerService = _FakeCustomerService()
        ..onOutstandingCredit = (_) async => report;

      final provider = DashboardProvider(
        saleService: saleService,
        medicineService: _FakeMedicineService(),
        customerService: customerService,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      addTearDown(provider.dispose);

      expect(provider.isLiveMode, isTrue);
      expect(provider.usesCustomerCreditLedger, isTrue);
      expect(provider.buildLiveKpiCards()[3].value, '—');
      expect(
        provider.buildLiveKpiCards()[3].subtitle,
        'Loading customer credit...',
      );

      await provider.refresh();

      // Only the 7-day sales call is issued (no unpaid/partial sales scans)
      expect(saleService.fetchCalls.length, 1);
      expect(saleService.fetchCalls.single.paymentStatus, isNull);
      expect(customerService.outstandingCreditCalls, 1);
      expect(provider.hasLoadedCredit, isTrue);
      expect(provider.creditError, isNull);
      expect(provider.creditReport?.total, 19400.0);

      final kpis2 = provider.buildLiveKpiCards();
      expect(kpis2[3].value, 'Rs. 19,400.00');
      expect(kpis2[3].subtitle, '2 customers with balance due');

      // Single debtor
      report = const CreditReport(
        [CreditCustomer(1, 'Kamal Perera', '0771111111', 2500.0, null)],
        2500.0,
      );
      await provider.refresh();
      final kpis1 = provider.buildLiveKpiCards();
      expect(kpis1[3].value, 'Rs. 2,500.00');
      expect(kpis1[3].subtitle, '1 customer with balance due');

      // Zero debtors
      report = const CreditReport([], 0.0);
      await provider.refresh();
      final kpis0 = provider.buildLiveKpiCards();
      expect(kpis0[3].value, 'Rs. 0.00');
      expect(kpis0[3].subtitle, 'No customers with balance due');
    });

    test(
        'isolates customer credit failure independently from sales/watchlist and ignores stale responses after reset',
        () async {
      var failCredit = true;
      final saleService = _FakeSaleService()
        ..onFetchSales = (call) async => PaginatedResponse<SaleSummaryModel>(
              items: [_makeSale(id: 1, totalAmount: 1500, createdAt: fixedNow)],
              pagination: PaginationMeta.empty(limit: call.limit),
            );
      final customerService = _FakeCustomerService()
        ..onOutstandingCredit = (_) async {
          if (failCredit) {
            throw const ApiException(
              code: 'CREDIT_UNAVAILABLE',
              message: 'Customer credit endpoint offline.',
              statusCode: 503,
            );
          }
          return const CreditReport(
            [CreditCustomer(5, 'Saman', '0773333333', 800.0, null)],
            800.0,
          );
        };

      final provider = DashboardProvider(
        saleService: saleService,
        medicineService: _FakeMedicineService(),
        customerService: customerService,
        clock: () => fixedNow,
        autoRefreshInterval: null,
      );
      addTearDown(provider.dispose);

      await provider.refresh();
      expect(provider.hasLoadedSales, isTrue);
      expect(provider.salesError, isNull);
      expect(provider.hasLoadedCredit, isFalse);
      expect(provider.creditReport, isNull);
      expect(provider.creditError, 'Customer credit endpoint offline.');
      expect(provider.buildLiveKpiCards()[3].value, '—');
      expect(provider.buildLiveKpiCards()[3].subtitle, 'Unable to load credit');

      // Retry succeeds and clears error
      failCredit = false;
      await provider.refresh();
      expect(provider.hasLoadedCredit, isTrue);
      expect(provider.creditError, isNull);
      expect(provider.buildLiveKpiCards()[3].value, 'Rs. 800.00');

      // Stale in-flight credit fetch ignored after reset
      final staleGate = Completer<CreditReport>();
      customerService.onOutstandingCredit = (_) => staleGate.future;
      final pending = provider.refresh();
      provider.reset();
      expect(provider.hasLoadedCredit, isFalse);
      expect(provider.creditReport, isNull);
      expect(provider.creditError, isNull);

      staleGate.complete(
        const CreditReport(
          [CreditCustomer(99, 'Stale', '0770000000', 99999.0, null)],
          99999.0,
        ),
      );
      await pending;
      expect(provider.hasLoadedCredit, isFalse);
      expect(provider.creditReport, isNull);
    });
  });

  group('PosProvider Dashboard hooks', () {
    test('completeSale invokes onSaleCompleted only on successful commit',
        () async {
      var completedCalls = 0;
      var shouldFail = true;
      final saleService = _FakeSaleService()
        ..onCreateSale = (req) async {
          if (shouldFail) {
            throw const ApiException(
              code: 'INSUFFICIENT_STOCK',
              message: 'Insufficient stock',
              statusCode: 400,
            );
          }
          return SaleDetailModel(
            sale: _makeSale(
              id: 55,
              totalAmount: 450,
              createdAt: DateTime(2026, 12, 5, 17, 20),
            ),
            items: const [],
          );
        };

      final provider = PosProvider(
        saleService: saleService,
        medicineService: _FakeMedicineService(),
        onSaleCompleted: () => completedCalls++,
      );
      addTearDown(provider.dispose);

      provider.addMedicine(
        const MedicineModel(
          id: 1,
          categoryId: 1,
          name: 'Paracetamol 500mg',
          sellingPrice: 450,
        ),
      );

      await expectLater(provider.completeSale(), throwsA(isA<ApiException>()));
      expect(completedCalls, 0);

      shouldFail = false;
      await provider.completeSale();
      expect(completedCalls, 1);
    });

    test(
        'openHistoryWithFilters activates history tabs, sets filters, resets page to 1, and loads sales',
        () async {
      final saleService = _FakeSaleService();
      final provider = PosProvider(
        saleService: saleService,
        medicineService: _FakeMedicineService(),
      );
      addTearDown(provider.dispose);

      provider.updateHistorySearch('old-query');
      final today = DateTime(2026, 12, 5);

      await provider.openHistoryWithFilters(
        paymentType: SalePaymentType.credit,
        paymentStatus: SalePaymentStatus.unpaid,
        dateFrom: today,
        dateTo: today,
      );

      expect(provider.activeTab, PosWorkspaceTab.history);
      expect(provider.mobileTab, PosMobileTab.history);
      expect(provider.historySearchQuery, isEmpty);
      expect(provider.paymentTypeFilter, SalePaymentType.credit);
      expect(provider.paymentStatusFilter, SalePaymentStatus.unpaid);
      expect(provider.dateFrom, today);
      expect(provider.dateTo, today);
      expect(provider.historyPage, 1);
      expect(provider.hasLoadedHistory, isTrue);

      final lastCall = saleService.fetchCalls.last;
      expect(lastCall.page, 1);
      expect(lastCall.paymentType, SalePaymentType.credit);
      expect(lastCall.paymentStatus, SalePaymentStatus.unpaid);
      expect(lastCall.dateFrom, today);
      expect(lastCall.dateTo, today);
    });
  });

  group('AlertProvider Dashboard preview error & refresh', () {
    test(
        'populates dashboardError on failure, guards overlapping refreshDashboardPreview, and clears on retry/reset',
        () async {
      var shouldFail = true;
      Completer<AlertSummary>? summaryGate;

      final service = _FakeAlertService()
        ..onFetchSummary = () {
          final gate = summaryGate;
          if (gate != null) return gate.future;
          if (shouldFail) {
            throw const ApiException(
              code: 'NETWORK_ERROR',
              message: 'Alerts server unreachable.',
              statusCode: 0,
            );
          }
          return Future.value(
            const AlertSummary(
              totalActive: 2,
              dangerCount: 1,
              warningCount: 1,
              infoCount: 0,
              expiredCount: 1,
              expiringSoonCount: 0,
              lowStockCount: 1,
            ),
          );
        };

      final provider = AlertProvider(service: service);
      addTearDown(provider.dispose);

      await provider.ensureDashboardLoaded();
      expect(provider.hasLoadedDashboardPreview, isFalse);
      expect(provider.dashboardError, 'Alerts server unreachable.');

      // Non-overlapping refreshDashboardPreview recovery
      shouldFail = false;
      summaryGate = Completer<AlertSummary>();
      final firstRefresh = provider.refreshDashboardPreview();
      expect(provider.isDashboardLoading, isTrue);
      expect(provider.dashboardError, isNull);

      // Overlapping call is ignored while loading
      await provider.refreshDashboardPreview();
      expect(service.summaryCalls, 2);

      summaryGate.complete(
        const AlertSummary(
          totalActive: 5,
          dangerCount: 1,
          warningCount: 4,
          infoCount: 0,
          expiredCount: 1,
          expiringSoonCount: 2,
          lowStockCount: 2,
        ),
      );
      summaryGate = null;
      await firstRefresh;

      expect(provider.hasLoadedDashboardPreview, isTrue);
      expect(provider.dashboardError, isNull);
      expect(provider.summary?.totalActive, 5);
      // Preserves dashboardPreviewLimit == 3
      expect(
        service.alertLimits.every((l) => l == AlertProvider.dashboardPreviewLimit),
        isTrue,
      );

      // Generic error fallback message & reset cleanup
      service.onFetchSummary = () async => throw StateError('unexpected');
      await provider.refreshDashboardPreview();
      expect(
        provider.dashboardError,
        'Unable to load alerts. Please verify server connection and retry.',
      );

      provider.reset();
      expect(provider.dashboardError, isNull);
      expect(provider.hasLoadedDashboardPreview, isFalse);
    });
  });

  group('DashboardProvider Reports API integration', () {
    // 2026-12-05T11:45:00Z == 2026-12-05 17:15 Asia/Colombo (Saturday)
    final fixedUtcNow = DateTime.utc(2026, 12, 5, 11, 45);

    test(
      'reconciles 7-day sales in Asia/Colombo timezone with exact integer cents and cross-midnight UTC rows',
      () async {
        final reportService = _FakeReportService()
          ..onSales = (from, to) async {
            expect(from, DateTime(2026, 11, 29));
            expect(to, DateTime(2026, 12, 5));
            return const ReportData(
              rows: [
                // 2026-12-04T19:30:00Z == 2026-12-05 01:00 Asia/Colombo (Today!)
                {
                  'id': 1,
                  'invoice_number': 'INV-1',
                  'created_at': '2026-12-04T19:30:00.000Z',
                  'payment_type': 'cash',
                  'payment_status': 'paid',
                  'total_amount': '1234.56',
                  'paid_amount': '1234.56',
                  'credit_amount': '0.00',
                },
                // Duplicate row id=1 must be ignored
                {
                  'id': 1,
                  'invoice_number': 'INV-1',
                  'created_at': '2026-12-04T19:30:00.000Z',
                  'payment_type': 'cash',
                  'payment_status': 'paid',
                  'total_amount': '1234.56',
                  'paid_amount': '1234.56',
                  'credit_amount': '0.00',
                },
                // Same SLST day afternoon: 2026-12-05 14:00 SLST
                {
                  'id': 2,
                  'invoice_number': 'INV-2',
                  'created_at': '2026-12-05T08:30:00.000Z',
                  'payment_type': 'credit',
                  'payment_status': 'unpaid',
                  'total_amount': '0.44',
                  'paid_amount': '0.00',
                  'credit_amount': '0.44',
                },
                // 2026-12-04T18:00:00Z == 2026-12-04 23:30 Asia/Colombo (Yesterday: Fri)
                {
                  'id': 3,
                  'invoice_number': 'INV-3',
                  'created_at': '2026-12-04T18:00:00.000Z',
                  'payment_type': 'cash',
                  'payment_status': 'paid',
                  'total_amount': '2500.00',
                  'paid_amount': '2500.00',
                  'credit_amount': '0.00',
                },
              ],
              totals: {
                'transactions': 3,
                'total_amount': '3735.00',
                'paid_amount': '3734.56',
                'credit_amount': '0.44',
              },
            );
          };

        final saleService = _FakeSaleService();
        final customerService = _FakeCustomerService();
        final provider = DashboardProvider(
          reportService: reportService,
          saleService: saleService,
          customerService: customerService,
          clock: () => fixedUtcNow,
          autoRefreshInterval: null,
        );
        addTearDown(provider.dispose);

        await provider.refresh();

        expect(provider.usesReportsApi, isTrue);
        expect(provider.businessToday, DateTime(2026, 12, 5));
        expect(provider.formattedCurrentDate, 'Sat, 05 Dec 2026');
        expect(reportService.salesCalls, 1);
        expect(reportService.stockCalls, 1);
        // Should not loop GET /api/sales when ReportService + CustomerService are wired
        expect(saleService.fetchCalls, isEmpty);

        final analytics = provider.salesAnalytics!;
        expect(analytics.isSalesTruncated, isFalse);
        expect(analytics.todaySalesTotal, 1235.00);
        expect(analytics.todayBillCount, 2);
        expect(analytics.sevenDayTotal, 3735.00);
        expect(provider.formattedSevenDayTotal, 'Rs. 3,735.00 total');

        // Bars: Sun..Fri + Today
        expect(analytics.dailySalesBars.length, 7);
        expect(analytics.dailySalesBars[5].dayLabel, 'Fri');
        expect(analytics.dailySalesBars[5].formattedAmount, '2.5k');
        expect(analytics.dailySalesBars[6].dayLabel, 'Today');
        expect(analytics.dailySalesBars[6].formattedAmount, '1.2k');
      },
    );

    test(
      'reconciles Low Stock KPI and Watchlist stock/expired status from /api/reports/stock when GET /api/medicines omits available_stock',
      () async {
        final reportService = _FakeReportService()
          ..onStock = () async => const ReportData(
                rows: [
                  {
                    'id': 10,
                    'name': 'Expired Hold Syrup',
                    'category': 'Syrups',
                    'reorder_level': 5,
                    'total_stock': 12,
                    'sellable_stock': 0,
                    'low_stock': true,
                  },
                  {
                    'id': 11,
                    'name': 'Low Stock Amoxicillin',
                    'category': 'Antibiotics',
                    'reorder_level': 10,
                    'total_stock': 4,
                    'sellable_stock': 4,
                    'low_stock': true,
                  },
                  {
                    'id': 12,
                    'name': 'Healthy Panadol',
                    'category': 'Analgesics',
                    'reorder_level': 10,
                    'total_stock': 40,
                    'sellable_stock': 35,
                    'low_stock': false,
                  },
                ],
                totals: {
                  'medicines': 3,
                  'total_stock': 56,
                  'sellable_stock': 39,
                  'low_stock': 2,
                },
              );

        final medicineService = _FakeMedicineService()
          ..onFetchMedicines = ({
            search,
            categoryId,
            isActive = 'true',
            page = 1,
            limit = 20,
          }) async =>
              const PaginatedResponse(
                items: [
                  MedicineModel(
                    id: 10,
                    categoryId: 3,
                    categoryName: 'Syrups',
                    name: 'Expired Hold Syrup',
                    sellingPrice: 450,
                    reorderLevel: 5,
                  ),
                  MedicineModel(
                    id: 11,
                    categoryId: 2,
                    categoryName: 'Antibiotics',
                    name: 'Low Stock Amoxicillin',
                    sellingPrice: 320,
                    reorderLevel: 10,
                  ),
                  MedicineModel(
                    id: 12,
                    categoryId: 1,
                    categoryName: 'Analgesics',
                    name: 'Healthy Panadol',
                    sellingPrice: 120,
                    reorderLevel: 10,
                  ),
                ],
                pagination: PaginationMeta(
                  page: 1,
                  limit: 50,
                  totalRecords: 3,
                  totalPages: 1,
                  hasNextPage: false,
                  hasPrevPage: false,
                ),
              );

        final provider = DashboardProvider(
          reportService: reportService,
          medicineService: medicineService,
          clock: () => fixedUtcNow,
          autoRefreshInterval: null,
        );
        addTearDown(provider.dispose);

        await provider.refresh();

        expect(provider.hasLoadedStock, isTrue);
        expect(provider.stockSnapshot?.expiredStockUnits, 17);
        expect(provider.stockSnapshot?.lowStockCount, 2);

        // Low Stock KPI reflects authoritative /api/reports/stock count even without AlertSummary
        final kpis = provider.buildLiveKpiCards();
        final lowStockCard =
            kpis.firstWhere((c) => c.metric == KpiMetricType.lowStock);
        expect(lowStockCard.value, '02 Items');

        // Watchlist displays live sellable_stock units & Expired / Low Stock / In Stock urgency order
        final watchlist = provider.buildLiveWatchlistItems();
        expect(watchlist.length, 3);
        expect(watchlist[0].medicineName, 'Expired Hold Syrup');
        expect(watchlist[0].statusTone, StatusTone.expired);
        expect(watchlist[0].totalStock, '00 Units');

        expect(watchlist[1].medicineName, 'Low Stock Amoxicillin');
        expect(watchlist[1].statusTone, StatusTone.lowStock);
        expect(watchlist[1].totalStock, '04 Units');

        expect(watchlist[2].medicineName, 'Healthy Panadol');
        expect(watchlist[2].statusTone, StatusTone.inStock);
        expect(watchlist[2].totalStock, '35 Units');
      },
    );

    test(
      'isolates /api/reports/stock and /api/reports/sales errors independently and clears stock state on reset()',
      () async {
        var failStock = true;
        var failSales = false;

        final reportService = _FakeReportService()
          ..onSales = (from, to) async {
            if (failSales) {
              throw const ApiException(
                code: 'SERVER_ERROR',
                message: 'Sales report unavailable.',
                statusCode: 503,
              );
            }
            return const ReportData(
              rows: [
                {
                  'id': 5,
                  'created_at': '2026-12-05T06:00:00.000Z',
                  'total_amount': '900.00',
                },
              ],
              totals: {'transactions': 1, 'total_amount': '900.00'},
            );
          }
          ..onStock = () async {
            if (failStock) {
              throw const ApiException(
                code: 'SERVER_ERROR',
                message: 'Stock report failed.',
                statusCode: 500,
              );
            }
            return const ReportData(
              rows: [],
              totals: {
                'medicines': 4,
                'total_stock': 20,
                'sellable_stock': 20,
                'low_stock': 3,
              },
            );
          };

        final provider = DashboardProvider(
          reportService: reportService,
          clock: () => fixedUtcNow,
          autoRefreshInterval: null,
        );
        addTearDown(provider.dispose);

        await provider.refresh();
        expect(provider.hasLoadedSales, isTrue);
        expect(provider.salesError, isNull);
        expect(provider.salesAnalytics?.todaySalesTotal, 900.0);
        expect(provider.hasLoadedStock, isFalse);
        expect(provider.stockError, 'Stock report failed.');

        // Falls back to AlertSummary.lowStockCount while stock report is errored
        const fallbackAlerts = AlertSummary(
          totalActive: 5,
          dangerCount: 0,
          warningCount: 5,
          infoCount: 0,
          expiredCount: 0,
          expiringSoonCount: 1,
          lowStockCount: 4,
        );
        expect(
          provider
              .buildLiveKpiCards(alertSummary: fallbackAlerts)
              .firstWhere((c) => c.metric == KpiMetricType.lowStock)
              .value,
          '04 Items',
        );

        // Retry with stock succeeding and sales failing preserves prior sales & updates stock
        failStock = false;
        failSales = true;
        await provider.refresh();
        expect(provider.hasLoadedStock, isTrue);
        expect(provider.stockError, isNull);
        expect(provider.salesError, 'Sales report unavailable.');
        expect(
          provider
              .buildLiveKpiCards(alertSummary: fallbackAlerts)
              .firstWhere((c) => c.metric == KpiMetricType.lowStock)
              .value,
          '03 Items',
        );

        // reset() clears stock snapshot, error, and loaded flag
        provider.reset();
        expect(provider.stockSnapshot, isNull);
        expect(provider.stockError, isNull);
        expect(provider.hasLoadedStock, isFalse);
        expect(provider.salesAnalytics, isNull);
      },
    );
  });
}
