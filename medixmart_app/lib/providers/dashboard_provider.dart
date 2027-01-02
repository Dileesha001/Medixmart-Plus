import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/alert_model.dart';
import '../models/api_exception.dart';
import '../models/dashboard_models.dart';
import '../models/medicine_model.dart';
import '../models/sale_model.dart';
import '../services/alert_service.dart';
import '../services/customer_service.dart';
import '../services/medicine_service.dart';
import '../services/report_service.dart';
import '../services/sale_service.dart';
import '../utils/formatters.dart';

class _PaginatedSalesResult {
  final List<SaleSummaryModel> items;
  final bool isTruncated;

  const _PaginatedSalesResult({
    required this.items,
    required this.isTruncated,
  });
}

class _WatchlistCandidate {
  final MedicineModel medicine;
  final String displayName;
  final String category;
  final String earliestBatchFefo;
  final String totalStock;
  final String unitPrice;
  final StatusTone statusTone;
  final String statusLabel;
  final int priority;

  const _WatchlistCandidate({
    required this.medicine,
    required this.displayName,
    required this.category,
    required this.earliestBatchFefo,
    required this.totalStock,
    required this.unitPrice,
    required this.statusTone,
    required this.statusLabel,
    required this.priority,
  });
}

/// State provider for the Admin Dashboard (`46:355` / Live Dashboard `106:2`).
///
/// Supports two explicit operating modes:
/// - **Static preview mode** (`saleService == null && medicineService == null`):
///   preserves 100% static [AdminDashboardDefaults] with zero HTTP calls and
///   zero timers for standalone Figma/navigation widget tests.
/// - **Live API mode** (`saleService != null || medicineService != null`):
///   loads real 7-day sales, unsettled credit bills, and active medicines
///   with per-section error isolation, concurrency protection, and optional
///   periodic auto-refresh.
class DashboardProvider extends ChangeNotifier {
  static const int salesPageLimit = 100;
  static const int maxSalesPages = 5;
  static const int watchlistMedicineLimit = 50;
  static const int alertSnapshotLimit = 50;
  static const double chartMaxFillHeight = 112.0;
  static const double chartMinNonZeroFillHeight = 8.0;

  /// Pharmacy business timezone offset (`Asia/Colombo`, UTC+05:30), matching
  /// `medixmart-backend/src/routes/report.routes.js` and `ReportsScreen`.
  static const Duration pharmacyUtcOffset = Duration(hours: 5, minutes: 30);

  static final RegExp _batchTokenPattern = RegExp(
    r'batch\s+#?([A-Za-z0-9\-_]+)',
    caseSensitive: false,
  );
  static final RegExp _explicitExpiryYearMonthPattern = RegExp(
    r'\b(?:expir(?:es|ed)\s+on|exp(?:iry)?(?:\s+date)?(?:\s*[:.]?\s*))\s*(\d{4}-\d{2})(?:-\d{2})?\b',
    caseSensitive: false,
  );
  static final RegExp _standaloneYearMonthPattern = RegExp(
    r'(?<![A-Za-z0-9\-])(\d{4}-\d{2})(?:-\d{2})?(?![A-Za-z0-9\-])',
  );
  static final RegExp _remainingStockPattern = RegExp(
    r'\b(\d+)\s+(?:sellable\s+)?(unit(?:\(s\)|s)?|packs?|tablets?|tabs?|capsules?|caps?|bottles?|vials?|boxes?)(?=$|[\s.,;:)])',
    caseSensitive: false,
  );
  static final RegExp _strengthTokenPattern = RegExp(
    r'\b\d+(?:\.\d+)?\s*(?:mg|mcg|ml|g|iu|%)\b',
    caseSensitive: false,
  );

  final ReportService? _reportService;
  final SaleService? _saleService;
  final MedicineService? _medicineService;
  final AlertService? _alertService;
  final CustomerService? _customerService;
  final DateTime Function() _clock;
  final Duration _businessUtcOffset;
  final Duration? autoRefreshInterval;

  String _selectedNavId = 'dashboard';
  String _searchQuery = '';

  // Static preview defaults (used when isLiveMode == false)
  final List<SidebarNavItemData> _navItems =
      List.unmodifiable(AdminDashboardDefaults.navItems);
  final List<KpiCardData> _kpiCards =
      List.unmodifiable(AdminDashboardDefaults.kpiCards);
  final List<DailySalesBarData> _dailySalesBars =
      List.unmodifiable(AdminDashboardDefaults.dailySalesBars);
  final List<AlertItemData> _recentAlerts =
      List.unmodifiable(AdminDashboardDefaults.recentAlerts);
  final List<InventoryWatchlistItemData> _watchlistItems = List.from(
    AdminDashboardDefaults.watchlistItems,
  );

  // Live API state
  DashboardSalesAnalytics? _salesAnalytics;
  String? _salesError;
  bool _hasLoadedSales = false;

  List<MedicineModel> _watchlistMedicines = const [];
  String? _watchlistError;
  bool _hasLoadedWatchlist = false;

  List<AlertModel> _activeAlertSnapshot = const [];
  bool _hasLoadedAlertSnapshot = false;

  CreditReport? _creditReport;
  String? _creditError;
  bool _hasLoadedCredit = false;

  DashboardStockSnapshot? _stockSnapshot;
  String? _stockError;
  bool _hasLoadedStock = false;

  bool _isLoading = false;
  bool _isRefreshing = false;
  DateTime? _lastUpdatedAt;
  bool _isDirty = false;

  // Concurrency & lifecycle tracking
  int _requestSeq = 0;
  int _resetEpoch = 0;
  bool _isDisposed = false;
  Timer? _autoRefreshTimer;
  VoidCallback? _autoRefreshCallback;

  DashboardProvider({
    ReportService? reportService,
    SaleService? saleService,
    MedicineService? medicineService,
    AlertService? alertService,
    CustomerService? customerService,
    DateTime Function()? clock,
    Duration businessUtcOffset = pharmacyUtcOffset,
    this.autoRefreshInterval = const Duration(seconds: 60),
  })  : _reportService = reportService,
        _saleService = saleService,
        _medicineService = medicineService,
        _alertService = alertService,
        _customerService = customerService,
        _clock = clock ?? DateTime.now,
        _businessUtcOffset = businessUtcOffset;

  // --- Mode & Navigation getters ---

  bool get isLiveMode =>
      _reportService != null ||
      _saleService != null ||
      _medicineService != null ||
      _customerService != null;
  bool get usesReportsApi => _reportService != null;
  ReportService? get reportService => _reportService;
  bool get usesCustomerCreditLedger => _customerService != null;
  CustomerService? get customerService => _customerService;
  DateTime get currentDate => _clock();
  DateTime get businessToday {
    final base = usesReportsApi
        ? _toBusinessDateTime(_clock(), businessUtcOffset: _businessUtcOffset)
        : _clock().toLocal();
    return DateTime(base.year, base.month, base.day);
  }

  String get formattedCurrentDate => isLiveMode
      ? MmFormatters.weekdayDayMonthYear(businessToday)
      : AdminDashboardDefaults.headerDate;

  String get selectedNavId => _selectedNavId;
  String get searchQuery => _searchQuery;

  List<SidebarNavItemData> get navItems => _navItems;
  List<KpiCardData> get kpiCards =>
      isLiveMode ? buildLiveKpiCards() : _kpiCards;
  List<DailySalesBarData> get dailySalesBars => isLiveMode
      ? (_salesAnalytics?.dailySalesBars ?? const [])
      : _dailySalesBars;
  List<AlertItemData> get recentAlerts => _recentAlerts;

  // --- Live state getters ---

  bool get isInitialLoading =>
      isLiveMode &&
      _isLoading &&
      !_hasLoadedSales &&
      !_hasLoadedWatchlist &&
      !_hasLoadedCredit &&
      !_hasLoadedStock;
  bool get isLoading => _isLoading;
  bool get isRefreshing => _isRefreshing;
  bool get isBusy => _isLoading || _isRefreshing;

  bool get hasLoadedSales => _hasLoadedSales;
  bool get hasLoadedWatchlist => _hasLoadedWatchlist;
  bool get hasLoadedCredit => _hasLoadedCredit;
  bool get hasLoadedStock => _hasLoadedStock;

  DashboardSalesAnalytics? get salesAnalytics => _salesAnalytics;
  String? get salesError => _salesError;

  CreditReport? get creditReport => _creditReport;
  String? get creditError => _creditError;

  DashboardStockSnapshot? get stockSnapshot => _stockSnapshot;
  String? get stockError => _stockError;

  List<MedicineModel> get watchlistMedicines => _watchlistMedicines;
  String? get watchlistError => _watchlistError;
  bool get hasLiveWatchlistSourceMedicines => _watchlistMedicines.isNotEmpty;

  List<AlertModel> get activeAlertSnapshot => _activeAlertSnapshot;
  bool get hasLoadedAlertSnapshot => _hasLoadedAlertSnapshot;

  /// Preferred `GET /api/sales` `payment_status` filter when drilling down from
  /// the Outstanding Credit KPI card: defaults to [SalePaymentStatus.unpaid],
  /// or [SalePaymentStatus.partial] when all unsettled credit bills are partial.
  SalePaymentStatus get preferredCreditDrilldownStatus {
    final analytics = _salesAnalytics;
    if (analytics != null &&
        analytics.unpaidCreditBillCount == 0 &&
        analytics.partialCreditBillCount > 0) {
      return SalePaymentStatus.partial;
    }
    return SalePaymentStatus.unpaid;
  }

  DateTime? get lastUpdatedAt => _lastUpdatedAt;
  String? get formattedLastUpdatedAt =>
      _lastUpdatedAt != null ? MmFormatters.time24(_lastUpdatedAt!) : null;
  String get formattedSevenDayTotal {
    if (!isLiveMode) return AdminDashboardDefaults.last7DaysTotal;
    final analytics = _salesAnalytics;
    final formatted = MmFormatters.currencyLkr(analytics?.sevenDayTotal ?? 0.0);
    if (analytics != null && analytics.isSalesTruncated) {
      return '$formatted+ total (${salesPageLimit * maxSalesPages}+ bills)';
    }
    return '$formatted total';
  }

  bool get isDirty => _isDirty;
  bool get isAutoRefreshActive =>
      _autoRefreshTimer != null && _autoRefreshTimer!.isActive;

  bool get _hasAttemptedInitialLoad =>
      _hasLoadedSales ||
      _hasLoadedWatchlist ||
      _hasLoadedCredit ||
      _hasLoadedStock ||
      _salesError != null ||
      _watchlistError != null ||
      _creditError != null ||
      _stockError != null;

  List<InventoryWatchlistItemData> get filteredWatchlistItems {
    if (isLiveMode) {
      return buildLiveWatchlistItems();
    }
    final query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) {
      return List.unmodifiable(_watchlistItems);
    }
    return _watchlistItems.where((item) {
      return item.medicineName.toLowerCase().contains(query) ||
          item.category.toLowerCase().contains(query) ||
          item.earliestBatchFefo.toLowerCase().contains(query) ||
          item.statusLabel.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  void _safeNotify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  // --- Navigation & Search actions ---

  void selectNavItem(String navId) {
    if (_selectedNavId == navId) return;
    _selectedNavId = navId;
    _safeNotify();
  }

  void updateSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    _safeNotify();
  }

  void addWatchlistMedicine(InventoryWatchlistItemData newItem) {
    _watchlistItems.add(newItem);
    _safeNotify();
  }

  /// Marks live dashboard data stale so returning to the Dashboard triggers a
  /// silent refresh via [ensureLoaded].
  void markDirty() {
    if (!isLiveMode || _isDisposed) return;
    _isDirty = true;
  }

  // --- Live Data Loading & Refresh Lifecycle ---

  /// Loads live Dashboard data once on initial entry, or silently refreshes if
  /// [isDirty] was set while away from the Dashboard tab.
  Future<void> ensureLoaded() async {
    if (!isLiveMode || _isDisposed || isBusy) return;
    if (!_hasAttemptedInitialLoad) {
      await refresh(silent: false);
    } else if (_isDirty) {
      await refresh(silent: true);
    }
  }

  /// Refreshes all configured live Dashboard sections in parallel with
  /// independent per-section error isolation and non-overlapping protection.
  Future<void> refresh({bool silent = false}) async {
    if (!isLiveMode || _isDisposed) return;
    if (isBusy) return;

    final epoch = _resetEpoch;
    final seq = ++_requestSeq;
    final showInitialLoader = !silent &&
        !_hasLoadedSales &&
        !_hasLoadedWatchlist &&
        !_hasLoadedCredit &&
        !_hasLoadedStock;

    _isDirty = false;
    if (showInitialLoader) {
      _isLoading = true;
    } else {
      _isRefreshing = true;
    }
    if (_reportService != null || _saleService != null) {
      _salesError = null;
    }
    if (_medicineService != null) {
      _watchlistError = null;
    }
    if (_customerService != null) {
      _creditError = null;
    }
    if (_reportService != null) {
      _stockError = null;
    }
    _safeNotify();

    var anySectionSucceeded = false;
    final tasks = <Future<void>>[];

    if (_reportService != null) {
      tasks.add(() async {
        try {
          final today = businessToday;
          final windowStart = DateTime(today.year, today.month, today.day - 6);

          final ReportData salesReport;
          final List<SaleSummaryModel> unsettledSales;
          final bool isCreditTruncated;

          if (_customerService != null || _saleService == null) {
            salesReport = await _reportService.sales(windowStart, today);
            unsettledSales = const [];
            isCreditTruncated = false;
          } else {
            final reportFuture = _reportService.sales(windowStart, today);
            final unpaidFuture = _fetchPaginatedSales(
              epoch: epoch,
              seq: seq,
              paymentStatus: SalePaymentStatus.unpaid,
            );
            final partialFuture = _fetchPaginatedSales(
              epoch: epoch,
              seq: seq,
              paymentStatus: SalePaymentStatus.partial,
            );
            salesReport = await reportFuture;
            final unpaidResult = await unpaidFuture;
            final partialResult = await partialFuture;
            unsettledSales = <SaleSummaryModel>[
              ...unpaidResult.items
                  .where((s) => s.paymentStatus == SalePaymentStatus.unpaid),
              ...partialResult.items
                  .where((s) => s.paymentStatus == SalePaymentStatus.partial),
            ];
            isCreditTruncated =
                unpaidResult.isTruncated || partialResult.isTruncated;
          }

          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;

          _salesAnalytics = buildSalesAnalyticsFromReport(
            salesReport: salesReport,
            businessToday: today,
            businessUtcOffset: _businessUtcOffset,
            unsettledCreditSales: unsettledSales,
            isCreditTruncated: isCreditTruncated,
          );
          _hasLoadedSales = true;
          _salesError = null;
          anySectionSucceeded = true;
        } on ApiException catch (e) {
          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;
          _salesError = e.message;
        } catch (_) {
          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;
          _salesError =
              'Unable to load sales metrics. Verify server connection and retry.';
        }
      }());

      tasks.add(() async {
        try {
          final stockReport = await _reportService.stock();
          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;

          _stockSnapshot = DashboardStockSnapshot.fromReport(stockReport);
          _hasLoadedStock = true;
          _stockError = null;
          anySectionSucceeded = true;
        } on ApiException catch (e) {
          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;
          _stockError = e.message;
        } catch (_) {
          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;
          _stockError =
              'Unable to load stock report. Verify server connection and retry.';
        }
      }());
    } else if (_saleService != null) {
      tasks.add(() async {
        try {
          final now = _clock().toLocal();
          final windowStart = DateTime(now.year, now.month, now.day - 6);
          final todayEnd =
              DateTime(now.year, now.month, now.day, 23, 59, 59, 999);

          final _PaginatedSalesResult sevenDayResult;
          final List<SaleSummaryModel> unsettledSales;
          final bool isCreditTruncated;

          if (_customerService != null) {
            sevenDayResult = await _fetchPaginatedSales(
              epoch: epoch,
              seq: seq,
              dateFrom: windowStart,
              dateTo: todayEnd,
            );
            unsettledSales = const [];
            isCreditTruncated = false;
          } else {
            final results = await Future.wait<_PaginatedSalesResult>([
              _fetchPaginatedSales(
                epoch: epoch,
                seq: seq,
                dateFrom: windowStart,
                dateTo: todayEnd,
              ),
              _fetchPaginatedSales(
                epoch: epoch,
                seq: seq,
                paymentStatus: SalePaymentStatus.unpaid,
              ),
              _fetchPaginatedSales(
                epoch: epoch,
                seq: seq,
                paymentStatus: SalePaymentStatus.partial,
              ),
            ]);
            sevenDayResult = results[0];
            final unpaidResult = results[1];
            final partialResult = results[2];
            unsettledSales = <SaleSummaryModel>[
              ...unpaidResult.items
                  .where((s) => s.paymentStatus == SalePaymentStatus.unpaid),
              ...partialResult.items
                  .where((s) => s.paymentStatus == SalePaymentStatus.partial),
            ];
            isCreditTruncated =
                unpaidResult.isTruncated || partialResult.isTruncated;
          }

          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;

          _salesAnalytics = buildSalesAnalytics(
            sevenDaySales: sevenDayResult.items,
            unsettledCreditSales: unsettledSales,
            now: now,
            isSalesTruncated: sevenDayResult.isTruncated,
            isCreditTruncated: isCreditTruncated,
          );
          _hasLoadedSales = true;
          _salesError = null;
          anySectionSucceeded = true;
        } on ApiException catch (e) {
          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;
          _salesError = e.message;
        } catch (_) {
          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;
          _salesError =
              'Unable to load sales metrics. Verify server connection and retry.';
        }
      }());
    }

    if (_customerService != null) {
      tasks.add(() async {
        try {
          final report = await _customerService.outstandingCredit();
          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;

          _creditReport = report;
          _hasLoadedCredit = true;
          _creditError = null;
          anySectionSucceeded = true;
        } on ApiException catch (e) {
          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;
          _creditError = e.message;
        } catch (_) {
          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;
          _creditError =
              'Unable to load customer credit. Verify server connection and retry.';
        }
      }());
    }

    if (_medicineService != null) {
      tasks.add(() async {
        try {
          final response = await _medicineService.fetchMedicines(
            isActive: 'true',
            page: 1,
            limit: watchlistMedicineLimit,
            sortBy: 'name',
            sortOrder: 'asc',
          );

          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;

          _watchlistMedicines = List.unmodifiable(response.items);
          _hasLoadedWatchlist = true;
          _watchlistError = null;
          anySectionSucceeded = true;
        } on ApiException catch (e) {
          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;
          _watchlistError = e.message;
        } catch (_) {
          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;
          _watchlistError =
              'Unable to load inventory watchlist. Verify server connection and retry.';
        }
      }());
    }

    if (_alertService != null) {
      tasks.add(() async {
        try {
          final response = await _alertService.fetchAlerts(
            isResolved: false,
            page: 1,
            limit: alertSnapshotLimit,
          );
          if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;
          _activeAlertSnapshot = List.unmodifiable(response.items);
          _hasLoadedAlertSnapshot = true;
        } catch (_) {
          // Non-fatal: watchlist still builds from medicine catalog fields.
        }
      }());
    }

    try {
      await Future.wait(tasks);
      if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) return;
      if (anySectionSucceeded) {
        _lastUpdatedAt = _clock();
      }
    } finally {
      if (epoch == _resetEpoch && seq == _requestSeq && !_isDisposed) {
        _isLoading = false;
        _isRefreshing = false;
        _safeNotify();
      }
    }
  }

  Future<_PaginatedSalesResult> _fetchPaginatedSales({
    required int epoch,
    required int seq,
    SalePaymentStatus? paymentStatus,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) async {
    final collected = <SaleSummaryModel>[];
    var page = 1;
    var truncated = false;

    while (page <= maxSalesPages) {
      if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) {
        break;
      }
      final response = await _saleService!.fetchSales(
        page: page,
        limit: salesPageLimit,
        paymentStatus: paymentStatus,
        dateFrom: dateFrom,
        dateTo: dateTo,
      );
      if (epoch != _resetEpoch || seq != _requestSeq || _isDisposed) {
        break;
      }
      collected.addAll(response.items);

      if (!response.pagination.hasNextPage) {
        break;
      }
      if (page == maxSalesPages) {
        truncated = true;
        break;
      }
      if (response.items.isEmpty) {
        break;
      }
      page++;
    }

    return _PaginatedSalesResult(
      items: collected,
      isTruncated: truncated,
    );
  }

  // --- Auto-Refresh Timer Lifecycle ---

  /// Starts periodic background refresh when in live mode.
  ///
  /// Safe to call repeatedly; never creates overlapping timers and automatically
  /// skips ticks while a refresh is already in flight.
  void startAutoRefresh({VoidCallback? onTick}) {
    if (!isLiveMode || _isDisposed) return;
    final interval = autoRefreshInterval;
    if (interval == null || interval <= Duration.zero) return;

    _autoRefreshCallback = onTick;
    if (_autoRefreshTimer != null && _autoRefreshTimer!.isActive) return;

    _autoRefreshTimer = Timer.periodic(interval, (_) {
      if (_isDisposed || !isLiveMode || isBusy) return;
      final callback = _autoRefreshCallback;
      if (callback != null) {
        callback();
      } else {
        unawaited(refresh(silent: true));
      }
    });
  }

  /// Stops and cancels any active periodic refresh timer.
  void stopAutoRefresh() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
    _autoRefreshCallback = null;
  }

  // --- Pure Analytics, KPI & Watchlist Builders ---

  /// Aggregates authoritative `GET /api/reports/sales` rows into 7 pharmacy
  /// business-calendar buckets (`Asia/Colombo` by default) using exact integer
  /// cents and reconciles the 7-day total with server `totals['total_amount']`.
  static DashboardSalesAnalytics buildSalesAnalyticsFromReport({
    required ReportData salesReport,
    required DateTime businessToday,
    Duration businessUtcOffset = pharmacyUtcOffset,
    List<SaleSummaryModel> unsettledCreditSales = const [],
    bool isCreditTruncated = false,
  }) {
    final todayDay = DateTime(
      businessToday.year,
      businessToday.month,
      businessToday.day,
    );
    final days = List<DateTime>.generate(
      7,
      (index) => DateTime(
        todayDay.year,
        todayDay.month,
        todayDay.day - (6 - index),
      ),
      growable: false,
    );

    final centsByDay = List<int>.filled(7, 0);
    final countsByDay = List<int>.filled(7, 0);
    final seenRowIds = <int>{};

    for (final row in salesReport.rows) {
      final rawId = row['id'];
      final rowId = rawId is int ? rawId : int.tryParse('${rawId ?? ''}');
      if (rowId != null && rowId > 0 && !seenRowIds.add(rowId)) {
        continue;
      }

      final createdRaw = row['created_at']?.toString();
      final parsedCreated =
          createdRaw != null ? DateTime.tryParse(createdRaw) : null;
      if (parsedCreated == null) continue;

      final businessDt = _toBusinessDateTime(
        parsedCreated,
        businessUtcOffset: businessUtcOffset,
      );
      final amountCents = _parseCents(row['total_amount']) ?? 0;

      for (var i = 0; i < 7; i++) {
        final day = days[i];
        if (businessDt.year == day.year &&
            businessDt.month == day.month &&
            businessDt.day == day.day) {
          centsByDay[i] += amountCents;
          countsByDay[i] += 1;
          break;
        }
      }
    }

    var summedCents = 0;
    var peakCents = 0;
    var hasAnyBucketSales = false;

    for (var i = 0; i < 7; i++) {
      summedCents += centsByDay[i];
      if (centsByDay[i] > peakCents) {
        peakCents = centsByDay[i];
      }
      if (countsByDay[i] > 0) {
        hasAnyBucketSales = true;
      }
    }

    final authoritativeTotalCents =
        _parseCents(salesReport.totals['total_amount']) ?? summedCents;
    final rawTx = salesReport.totals['transactions'];
    final authoritativeTxCount =
        rawTx is int ? rawTx : int.tryParse('${rawTx ?? ''}');
    final hasAnySales = hasAnyBucketSales || (authoritativeTxCount ?? 0) > 0;

    final bars = List<DailySalesBarData>.generate(7, (i) {
      final dayCents = centsByDay[i];
      final dayTotal = dayCents / 100.0;
      final double fillHeight;
      if (dayCents <= 0 || peakCents <= 0) {
        fillHeight = 0.0;
      } else {
        fillHeight = ((dayCents / peakCents) * chartMaxFillHeight)
            .clamp(chartMinNonZeroFillHeight, chartMaxFillHeight);
      }

      return DailySalesBarData(
        dayLabel: i == 6 ? 'Today' : MmFormatters.shortWeekday(days[i]),
        formattedAmount: MmFormatters.compactCurrency(dayTotal),
        fillHeight: fillHeight,
      );
    }, growable: false);

    var creditTotal = 0.0;
    var unsettledBillCount = 0;
    var unpaidBillCount = 0;
    var partialBillCount = 0;
    final customerIds = <int>{};
    final seenCreditIds = <int>{};

    for (final sale in unsettledCreditSales) {
      if (sale.paymentStatus != SalePaymentStatus.unpaid &&
          sale.paymentStatus != SalePaymentStatus.partial) {
        continue;
      }
      if (sale.id > 0 && !seenCreditIds.add(sale.id)) {
        continue;
      }
      unsettledBillCount++;
      if (sale.paymentStatus == SalePaymentStatus.unpaid) {
        unpaidBillCount++;
      } else if (sale.paymentStatus == SalePaymentStatus.partial) {
        partialBillCount++;
      }
      if (sale.creditAmount > 0) {
        creditTotal += sale.creditAmount;
      }
      if (sale.customerId != null) {
        customerIds.add(sale.customerId!);
      }
    }

    return DashboardSalesAnalytics(
      todaySalesTotal: centsByDay[6] / 100.0,
      todayBillCount: countsByDay[6],
      sevenDayTotal: authoritativeTotalCents / 100.0,
      dailySalesBars: List.unmodifiable(bars),
      hasAnySalesInWindow: hasAnySales,
      outstandingCreditTotal: _roundMoney(creditTotal),
      unsettledCreditBillCount: unsettledBillCount,
      unpaidCreditBillCount: unpaidBillCount,
      partialCreditBillCount: partialBillCount,
      unsettledCustomerCount: customerIds.length,
      isSalesTruncated: false,
      isCreditTruncated: isCreditTruncated,
    );
  }

  /// Aggregates 7-day sales into local calendar buckets and summarizes
  /// unsettled credit bills into an immutable [DashboardSalesAnalytics] snapshot.
  static DashboardSalesAnalytics buildSalesAnalytics({
    required List<SaleSummaryModel> sevenDaySales,
    required List<SaleSummaryModel> unsettledCreditSales,
    required DateTime now,
    bool isSalesTruncated = false,
    bool isCreditTruncated = false,
  }) {
    final localNow = now.toLocal();
    final days = List<DateTime>.generate(
      7,
      (index) => DateTime(
        localNow.year,
        localNow.month,
        localNow.day - (6 - index),
      ),
      growable: false,
    );

    final totalsByDay = List<double>.filled(7, 0.0);
    final countsByDay = List<int>.filled(7, 0);
    final seenSevenDayIds = <int>{};

    for (final sale in sevenDaySales) {
      if (sale.id > 0 && !seenSevenDayIds.add(sale.id)) {
        continue;
      }
      final saleLocal = sale.createdAt.toLocal();
      for (var i = 0; i < 7; i++) {
        final day = days[i];
        if (saleLocal.year == day.year &&
            saleLocal.month == day.month &&
            saleLocal.day == day.day) {
          totalsByDay[i] += sale.totalAmount;
          countsByDay[i] += 1;
          break;
        }
      }
    }

    var sevenDayTotal = 0.0;
    var peak = 0.0;
    var hasAnySales = false;

    for (var i = 0; i < 7; i++) {
      totalsByDay[i] = _roundMoney(totalsByDay[i]);
      sevenDayTotal += totalsByDay[i];
      if (totalsByDay[i] > peak) {
        peak = totalsByDay[i];
      }
      if (countsByDay[i] > 0) {
        hasAnySales = true;
      }
    }

    final bars = List<DailySalesBarData>.generate(7, (i) {
      final dayTotal = totalsByDay[i];
      final double fillHeight;
      if (dayTotal <= 0 || peak <= 0) {
        fillHeight = 0.0;
      } else {
        fillHeight = ((dayTotal / peak) * chartMaxFillHeight)
            .clamp(chartMinNonZeroFillHeight, chartMaxFillHeight);
      }

      return DailySalesBarData(
        dayLabel: i == 6 ? 'Today' : MmFormatters.shortWeekday(days[i]),
        formattedAmount: MmFormatters.compactCurrency(dayTotal),
        fillHeight: fillHeight,
      );
    }, growable: false);

    var creditTotal = 0.0;
    var unsettledBillCount = 0;
    var unpaidBillCount = 0;
    var partialBillCount = 0;
    final customerIds = <int>{};
    final seenCreditIds = <int>{};

    for (final sale in unsettledCreditSales) {
      if (sale.paymentStatus != SalePaymentStatus.unpaid &&
          sale.paymentStatus != SalePaymentStatus.partial) {
        continue;
      }
      if (sale.id > 0 && !seenCreditIds.add(sale.id)) {
        continue;
      }
      unsettledBillCount++;
      if (sale.paymentStatus == SalePaymentStatus.unpaid) {
        unpaidBillCount++;
      } else if (sale.paymentStatus == SalePaymentStatus.partial) {
        partialBillCount++;
      }
      if (sale.creditAmount > 0) {
        creditTotal += sale.creditAmount;
      }
      if (sale.customerId != null) {
        customerIds.add(sale.customerId!);
      }
    }

    return DashboardSalesAnalytics(
      todaySalesTotal: totalsByDay[6],
      todayBillCount: countsByDay[6],
      sevenDayTotal: _roundMoney(sevenDayTotal),
      dailySalesBars: List.unmodifiable(bars),
      hasAnySalesInWindow: hasAnySales,
      outstandingCreditTotal: _roundMoney(creditTotal),
      unsettledCreditBillCount: unsettledBillCount,
      unpaidCreditBillCount: unpaidBillCount,
      partialCreditBillCount: partialBillCount,
      unsettledCustomerCount: customerIds.length,
      isSalesTruncated: isSalesTruncated,
      isCreditTruncated: isCreditTruncated,
    );
  }

  /// Builds the 4 live Dashboard KPI cards from live sales/credit analytics and
  /// optional [AlertSummary]. Displays `'—'` for sections not yet loaded.
  List<KpiCardData> buildLiveKpiCards({AlertSummary? alertSummary}) {
    final analytics = _salesAnalytics;

    final String todayValue;
    final String todaySubtitle;
    if (analytics != null) {
      todayValue = MmFormatters.currencyLkr(analytics.todaySalesTotal);
      final bills = analytics.todayBillCount;
      const salesCap = salesPageLimit * maxSalesPages;
      if (analytics.isSalesTruncated && bills >= salesCap) {
        todaySubtitle = '$bills+ bills completed today';
      } else {
        todaySubtitle =
            '$bills ${bills == 1 ? 'bill' : 'bills'} completed today';
      }
    } else {
      todayValue = '—';
      todaySubtitle =
          _salesError != null ? 'Unable to load sales' : 'Loading live sales...';
    }

    final String lowStockValue;
    if (_stockSnapshot != null) {
      final count = _stockSnapshot!.lowStockCount;
      lowStockValue =
          '${MmFormatters.twoDigitCount(count)} ${count == 1 ? 'Item' : 'Items'}';
    } else if (alertSummary != null) {
      final count = alertSummary.lowStockCount;
      lowStockValue =
          '${MmFormatters.twoDigitCount(count)} ${count == 1 ? 'Item' : 'Items'}';
    } else {
      lowStockValue = '—';
    }

    final String expiringValue;
    final String expiringSubtitle;
    if (alertSummary != null) {
      final count = alertSummary.expiringSoonCount;
      expiringValue =
          '${MmFormatters.twoDigitCount(count)} ${count == 1 ? 'Batch' : 'Batches'}';
      expiringSubtitle = alertSummary.expiredCount > 0
          ? '${alertSummary.expiredCount} expired · Eligible for return'
          : 'Eligible for supplier return';
    } else {
      expiringValue = '—';
      expiringSubtitle = 'Eligible for supplier return';
    }

    final String creditValue;
    final String creditSubtitle;
    if (usesCustomerCreditLedger) {
      final report = _creditReport;
      if (report != null) {
        creditValue = MmFormatters.currencyLkr(report.total);
        final count = report.customers.length;
        if (count == 0) {
          creditSubtitle = 'No customers with balance due';
        } else if (count == 1) {
          creditSubtitle = '1 customer with balance due';
        } else {
          creditSubtitle = '$count customers with balance due';
        }
      } else {
        creditValue = '—';
        creditSubtitle = _creditError != null
            ? 'Unable to load credit'
            : 'Loading customer credit...';
      }
    } else if (analytics != null) {
      creditValue = MmFormatters.currencyLkr(analytics.outstandingCreditTotal);
      final count = analytics.unsettledCreditBillCount;
      if (count == 0) {
        creditSubtitle = 'No unpaid credit bills';
      } else if (count == 1) {
        creditSubtitle = '1 unsettled credit bill';
      } else if (analytics.isCreditTruncated) {
        creditSubtitle = '$count+ unsettled credit bills';
      } else {
        creditSubtitle = '$count unsettled credit bills';
      }
    } else {
      creditValue = '—';
      creditSubtitle = _salesError != null
          ? 'Unable to load credit'
          : 'Loading credit bills...';
    }

    return List.unmodifiable([
      KpiCardData(
        metric: KpiMetricType.todaySales,
        title: "Today's Sales",
        value: todayValue,
        subtitle: todaySubtitle,
      ),
      KpiCardData(
        metric: KpiMetricType.lowStock,
        title: 'Low Stock',
        value: lowStockValue,
        subtitle: 'At or below reorder level',
      ),
      KpiCardData(
        metric: KpiMetricType.expiring7M,
        title: 'Expiring ≤ 7 Months',
        value: expiringValue,
        subtitle: expiringSubtitle,
      ),
      KpiCardData(
        metric: KpiMetricType.creditDue,
        title: 'Outstanding Credit',
        value: creditValue,
        subtitle: creditSubtitle,
      ),
    ]);
  }

  /// Cross-references live active medicines with unresolved inventory alerts
  /// (`expired`, `low_stock`, `expiry_warning`), sorts by operational urgency
  /// (`Expired` -> `Low Stock` -> `Expiring 7M` -> `In Stock`, alphabetical
  /// tiebreak), applies [_searchQuery], and maps semantic row surfaces.
  List<InventoryWatchlistItemData> buildLiveWatchlistItems({
    List<AlertModel>? activeAlerts,
  }) {
    final effectiveAlerts = (activeAlerts ?? _activeAlertSnapshot)
        .where((a) => !a.isResolved)
        .toList(growable: false);

    final now = _clock().toLocal();
    final todayStart = DateTime(now.year, now.month, now.day);
    final sevenMonthsAhead = MedicineModel.addCalendarMonthsClamped(
      todayStart,
      7,
    );

    final candidates = <_WatchlistCandidate>[];

    for (final med in _watchlistMedicines) {
      AlertModel? expiredAlert;
      AlertModel? lowStockAlert;
      AlertModel? expiryWarningAlert;

      for (final alert in effectiveAlerts) {
        final type = alert.alertType;
        if (type != AlertType.expired &&
            type != AlertType.lowStock &&
            type != AlertType.expiryWarning) {
          continue;
        }
        if (!_alertMatchesMedicine(med, alert)) continue;

        if (type == AlertType.expired && expiredAlert == null) {
          expiredAlert = alert;
        } else if (type == AlertType.lowStock && lowStockAlert == null) {
          lowStockAlert = alert;
        } else if (type == AlertType.expiryWarning &&
            expiryWarningAlert == null) {
          expiryWarningAlert = alert;
        }
      }

      final DateTime? medExpiryDay = med.earliestExpiryDate != null
          ? DateTime(
              med.earliestExpiryDate!.toLocal().year,
              med.earliestExpiryDate!.toLocal().month,
              med.earliestExpiryDate!.toLocal().day,
            )
          : null;

      final stockItem = _stockSnapshot?.byMedicineId[med.id];
      final effectiveStock = stockItem?.sellableStock ?? med.availableStock;

      final isExpired = med.isExpiredHold ||
          expiredAlert != null ||
          (stockItem?.isExpiredHold ?? false) ||
          (medExpiryDay != null && medExpiryDay.isBefore(todayStart));
      final isLowStock = lowStockAlert != null ||
          (stockItem?.isLowStock ?? false) ||
          (effectiveStock != null && effectiveStock <= med.reorderLevel);
      final isExpiringSoon = expiryWarningAlert != null ||
          (medExpiryDay != null && !medExpiryDay.isAfter(sevenMonthsAhead));

      final StatusTone tone;
      final String label;
      final int priority;
      if (isExpired) {
        tone = StatusTone.expired;
        label = StatusTone.expired.defaultLabel;
        priority = 0;
      } else if (isLowStock) {
        tone = StatusTone.lowStock;
        label = StatusTone.lowStock.defaultLabel;
        priority = 1;
      } else if (isExpiringSoon) {
        tone = StatusTone.expiring7M;
        label = StatusTone.expiring7M.defaultLabel;
        priority = 2;
      } else {
        tone = StatusTone.inStock;
        label = StatusTone.inStock.defaultLabel;
        priority = 3;
      }

      candidates.add(
        _WatchlistCandidate(
          medicine: med,
          displayName: _displayMedicineName(med),
          category: _displayCategory(med),
          earliestBatchFefo: _formatWatchlistBatch(
            med,
            batchAlert: expiredAlert ?? expiryWarningAlert,
          ),
          totalStock: _formatWatchlistStock(
            med,
            effectiveStock: effectiveStock,
            lowStockAlert: lowStockAlert,
          ),
          unitPrice: MmFormatters.currencyLkr(med.sellingPrice),
          statusTone: tone,
          statusLabel: label,
          priority: priority,
        ),
      );
    }

    candidates.sort((a, b) {
      final byPriority = a.priority.compareTo(b.priority);
      if (byPriority != 0) return byPriority;
      final byName =
          a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
      if (byName != 0) return byName;
      return a.medicine.id.compareTo(b.medicine.id);
    });

    final query = _searchQuery.trim().toLowerCase();
    final filtered = query.isEmpty
        ? candidates
        : candidates.where((c) {
            return c.displayName.toLowerCase().contains(query) ||
                c.category.toLowerCase().contains(query) ||
                c.earliestBatchFefo.toLowerCase().contains(query) ||
                c.statusLabel.toLowerCase().contains(query) ||
                (c.medicine.genericName?.toLowerCase().contains(query) ??
                    false) ||
                (c.medicine.brand?.toLowerCase().contains(query) ?? false) ||
                (c.medicine.strength?.toLowerCase().contains(query) ?? false);
          });

    var inStockRowIndex = 0;
    final rows = <InventoryWatchlistItemData>[];
    for (final c in filtered) {
      final WatchlistRowSurface surface;
      switch (c.statusTone) {
        case StatusTone.expired:
        case StatusTone.lowStock:
          surface = WatchlistRowSurface.dangerSubtle;
          break;
        case StatusTone.expiring7M:
          surface = WatchlistRowSurface.surface;
          break;
        case StatusTone.inStock:
        case StatusTone.creditDue:
        case StatusTone.fefoBatch:
          surface = inStockRowIndex.isEven
              ? WatchlistRowSurface.surface
              : WatchlistRowSurface.brandSubtle;
          inStockRowIndex++;
          break;
      }

      rows.add(
        InventoryWatchlistItemData(
          medicineId: c.medicine.id,
          medicineName: c.displayName,
          category: c.category,
          earliestBatchFefo: c.earliestBatchFefo,
          totalStock: c.totalStock,
          unitPrice: c.unitPrice,
          statusTone: c.statusTone,
          statusLabel: c.statusLabel,
          rowSurface: surface,
        ),
      );
    }

    return List.unmodifiable(rows);
  }

  // --- Reset & Disposal ---

  /// Stops timers, invalidates any in-flight fetches, and clears live caches,
  /// errors, search query, and selected navigation tab (used on logout).
  void reset() {
    stopAutoRefresh();
    _requestSeq++;
    _resetEpoch++;

    final hadState = _selectedNavId != 'dashboard' ||
        _searchQuery.isNotEmpty ||
        _salesAnalytics != null ||
        _salesError != null ||
        _hasLoadedSales ||
        _watchlistMedicines.isNotEmpty ||
        _watchlistError != null ||
        _hasLoadedWatchlist ||
        _activeAlertSnapshot.isNotEmpty ||
        _hasLoadedAlertSnapshot ||
        _creditReport != null ||
        _creditError != null ||
        _hasLoadedCredit ||
        _stockSnapshot != null ||
        _stockError != null ||
        _hasLoadedStock ||
        _isLoading ||
        _isRefreshing ||
        _lastUpdatedAt != null ||
        _isDirty;

    _selectedNavId = 'dashboard';
    _searchQuery = '';
    _salesAnalytics = null;
    _salesError = null;
    _hasLoadedSales = false;
    _watchlistMedicines = const [];
    _watchlistError = null;
    _hasLoadedWatchlist = false;
    _activeAlertSnapshot = const [];
    _hasLoadedAlertSnapshot = false;
    _creditReport = null;
    _creditError = null;
    _hasLoadedCredit = false;
    _stockSnapshot = null;
    _stockError = null;
    _hasLoadedStock = false;
    _isLoading = false;
    _isRefreshing = false;
    _lastUpdatedAt = null;
    _isDirty = false;

    if (hadState) {
      _safeNotify();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    stopAutoRefresh();
    _requestSeq++;
    _resetEpoch++;
    super.dispose();
  }

  // --- Private Helpers ---

  static DateTime _toBusinessDateTime(
    DateTime instant, {
    Duration businessUtcOffset = pharmacyUtcOffset,
  }) {
    final shifted = instant.toUtc().add(businessUtcOffset);
    return DateTime(
      shifted.year,
      shifted.month,
      shifted.day,
      shifted.hour,
      shifted.minute,
      shifted.second,
      shifted.millisecond,
      shifted.microsecond,
    );
  }

  static int? _parseCents(dynamic raw) {
    if (raw == null) return null;
    if (raw is int) return raw * 100;
    if (raw is double) {
      if (raw.isNaN || raw.isInfinite) return null;
      return (raw * 100).round();
    }
    final text = raw.toString().trim();
    if (text.isEmpty) return null;
    final match = RegExp(r'^([+-]?)(\d+)(?:\.(\d+))?$').firstMatch(text);
    if (match != null) {
      final negative = match.group(1) == '-';
      final whole = int.tryParse(match.group(2)!);
      if (whole == null) return null;
      final fracRaw = match.group(3) ?? '';
      final int fracCents;
      if (fracRaw.isEmpty) {
        fracCents = 0;
      } else if (fracRaw.length == 1) {
        fracCents = int.parse(fracRaw) * 10;
      } else if (fracRaw.length == 2) {
        fracCents = int.parse(fracRaw);
      } else {
        final firstTwo = int.parse(fracRaw.substring(0, 2));
        final thirdDigit = int.parse(fracRaw[2]);
        fracCents = firstTwo + (thirdDigit >= 5 ? 1 : 0);
      }
      final total = (whole * 100) + fracCents;
      return negative ? -total : total;
    }
    final parsed = double.tryParse(text);
    if (parsed == null || parsed.isNaN || parsed.isInfinite) return null;
    return (parsed * 100).round();
  }

  static double _roundMoney(double value) =>
      double.parse(value.toStringAsFixed(2));

  static String _displayMedicineName(MedicineModel med) {
    final strength = med.strength?.trim();
    if (strength == null || strength.isEmpty) return med.name;
    if (med.name.toLowerCase().contains(strength.toLowerCase())) {
      return med.name;
    }
    return '${med.name} $strength';
  }

  static String _displayCategory(MedicineModel med) {
    final cat = med.categoryName?.trim();
    if (cat != null && cat.isNotEmpty) return cat;
    return 'Uncategorized';
  }

  static String _formatWatchlistBatch(
    MedicineModel med, {
    AlertModel? batchAlert,
  }) {
    final batchNumber = med.earliestBatchNumber?.trim();
    if (batchNumber != null && batchNumber.isNotEmpty) {
      if (med.earliestExpiryDate != null) {
        final exp = med.earliestExpiryDate!.toLocal();
        final ym = '${exp.year}-${MmFormatters.twoDigitCount(exp.month)}';
        return '$batchNumber · $ym';
      }
      return batchNumber;
    }

    if (batchAlert != null) {
      final text = '${batchAlert.title} ${batchAlert.message}';
      final batchMatch = _batchTokenPattern.firstMatch(text);
      final parsedBatch = batchMatch?.group(1);

      var parsedExpiry =
          _explicitExpiryYearMonthPattern.firstMatch(text)?.group(1);
      if (parsedExpiry == null) {
        final scrubbedText =
            parsedBatch != null ? text.replaceAll(parsedBatch, '') : text;
        parsedExpiry =
            _standaloneYearMonthPattern.firstMatch(scrubbedText)?.group(1);
      }

      if (parsedBatch != null && parsedExpiry != null) {
        return '$parsedBatch · $parsedExpiry';
      }
      if (parsedBatch != null) {
        return parsedBatch;
      }
      if (batchAlert.referenceLabel != null) {
        return batchAlert.referenceLabel!;
      }
    }

    return 'Auto FEFO';
  }

  static String _formatWatchlistStock(
    MedicineModel med, {
    int? effectiveStock,
    AlertModel? lowStockAlert,
  }) {
    final stock = effectiveStock ?? med.availableStock;
    if (stock != null) {
      return '${MmFormatters.twoDigitCount(stock)} ${stock == 1 ? 'Unit' : 'Units'}';
    }

    if (lowStockAlert != null) {
      final match = _remainingStockPattern.firstMatch(lowStockAlert.message);
      if (match != null) {
        final parsedQty = int.tryParse(match.group(1) ?? '');
        final rawUnit = (match.group(2) ?? 'units').toLowerCase();
        if (parsedQty != null) {
          final String normalizedUnit;
          if (rawUnit.startsWith('unit')) {
            normalizedUnit = parsedQty == 1 ? 'Unit' : 'Units';
          } else if (rawUnit.startsWith('pack')) {
            normalizedUnit = parsedQty == 1 ? 'Pack' : 'Packs';
          } else if (rawUnit.startsWith('tab')) {
            normalizedUnit = parsedQty == 1 ? 'Tab' : 'Tabs';
          } else if (rawUnit.startsWith('cap')) {
            normalizedUnit = parsedQty == 1 ? 'Cap' : 'Caps';
          } else {
            normalizedUnit = rawUnit[0].toUpperCase() + rawUnit.substring(1);
          }
          return '${MmFormatters.twoDigitCount(parsedQty)} $normalizedUnit';
        }
      }
    }

    return 'Reorder ≤ ${med.reorderLevel}';
  }

  static bool _alertMatchesMedicine(MedicineModel med, AlertModel alert) {
    final refTable = alert.referenceTable?.trim().toLowerCase();
    if (refTable == 'medicines' && alert.referenceId != null) {
      return alert.referenceId == med.id;
    }

    final haystack = '${alert.title} ${alert.message}'.toLowerCase();
    final fullName = med.name.trim().toLowerCase();
    if (fullName.length >= 3 && haystack.contains(fullName)) {
      return true;
    }

    final strength = med.strength?.trim().toLowerCase();
    final haystackStrengths = _strengthTokenPattern
        .allMatches(haystack)
        .map((m) => m.group(0)!.replaceAll(RegExp(r'\s+'), ''))
        .toSet();
    final normalizedStrength = strength?.replaceAll(RegExp(r'\s+'), '');

    bool strengthCompatible() {
      if (normalizedStrength == null || normalizedStrength.isEmpty) {
        return true;
      }
      if (haystackStrengths.isEmpty) return true;
      return haystackStrengths.contains(normalizedStrength);
    }

    final generic = med.genericName?.trim().toLowerCase();
    if (generic != null &&
        generic.length >= 4 &&
        haystack.contains(generic) &&
        strengthCompatible()) {
      return true;
    }

    if (strength != null && strength.isNotEmpty) {
      final baseName = fullName
          .replaceAll(strength, '')
          .replaceAll(RegExp(r'\b(tab|tablet|cap|capsule|syrup|inj)\b'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (baseName.length >= 4 &&
          haystack.contains(baseName) &&
          strengthCompatible()) {
        return true;
      }
    }

    return false;
  }
}
