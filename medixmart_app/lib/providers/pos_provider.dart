import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/api_exception.dart';
import '../models/category_model.dart';
import '../models/medicine_model.dart';
import '../models/paginated_response.dart';
import '../models/sale_model.dart';
import '../services/medicine_service.dart';
import '../services/sale_service.dart';

/// Top-level workspace tab inside the Checkout module.
enum PosWorkspaceTab { checkout, history }

/// Compact mobile sub-tab matching Figma `80:574` (`Catalog | Cart | History`).
enum PosMobileTab { catalog, cart, history }

/// Shared state provider for POS Checkout & Sales History (`/api/sales`).
class PosProvider extends ChangeNotifier {
  final SaleService _saleService;
  final MedicineService _medicineService;
  final Duration searchDebounceDuration;
  final VoidCallback? onSaleCompleted;

  static const int catalogPageLimit = 50;
  static const int historyPageLimit = 20;

  // Navigation mode state
  PosWorkspaceTab _activeTab = PosWorkspaceTab.checkout;
  PosMobileTab _mobileTab = PosMobileTab.catalog;

  // Catalog state (isolated from MedicineProvider tab filters)
  List<CategoryModel> _categories = const [];
  List<MedicineModel> _catalogMedicines = const [];
  int _catalogTotalCount = 0;
  String _catalogSearchQuery = '';
  int? _selectedCategoryId;
  bool _isCatalogLoading = false;
  bool _isCatalogRefreshing = false;
  bool _hasLoadedCatalog = false;
  String? _catalogError;
  Timer? _catalogSearchDebounce;

  // Cart & checkout state
  final List<PosCartItem> _cartItems = [];
  PosCustomerSelection? _selectedCustomer;
  final List<PosCustomerSelection> _recentCustomers = [];
  SalePaymentType _paymentType = SalePaymentType.cash;
  double _discountAmount = 0.0;
  double _cashTendered = 0.0;
  double _paidNowAmount = 0.0;
  bool _isSubmittingSale = false;
  ApiException? _checkoutError;
  SaleDetailModel? _lastCompletedSale;

  // Sales history state
  List<SaleSummaryModel> _sales = const [];
  PaginationMeta _historyPagination =
      const PaginationMeta.empty(limit: historyPageLimit);
  int _historyPage = 1;
  String _historySearchQuery = '';
  SalePaymentType? _paymentTypeFilter;
  SalePaymentStatus? _paymentStatusFilter;
  DateTime? _dateFrom;
  DateTime? _dateTo;
  bool _isHistoryLoading = false;
  bool _isHistoryRefreshing = false;
  bool _hasLoadedHistory = false;
  String? _historyError;
  int? _loadingReceiptSaleId;

  // Concurrency & lifecycle tracking
  int _catalogSeq = 0;
  int _historySeq = 0;
  int _resetEpoch = 0;
  bool _isDisposed = false;

  PosProvider({
    required SaleService saleService,
    required MedicineService medicineService,
    this.searchDebounceDuration = const Duration(milliseconds: 280),
    this.onSaleCompleted,
  })  : _saleService = saleService,
        _medicineService = medicineService;

  // --- Navigation getters ---
  PosWorkspaceTab get activeTab => _activeTab;
  PosMobileTab get mobileTab => _mobileTab;

  // --- Catalog getters ---
  List<CategoryModel> get categories => _categories;
  List<MedicineModel> get catalogMedicines => _catalogMedicines;
  int get catalogTotalCount => _catalogTotalCount;
  String get catalogSearchQuery => _catalogSearchQuery;
  int? get selectedCategoryId => _selectedCategoryId;
  bool get isCatalogLoading => _isCatalogLoading;
  bool get isCatalogRefreshing => _isCatalogRefreshing;
  bool get hasLoadedCatalog => _hasLoadedCatalog;
  String? get catalogError => _catalogError;

  // --- Cart & checkout getters ---
  List<PosCartItem> get cartItems => List.unmodifiable(_cartItems);
  bool get isCartEmpty => _cartItems.isEmpty;
  int get cartLineCount => _cartItems.length;
  int get totalUnits =>
      _cartItems.fold<int>(0, (sum, item) => sum + item.quantity);

  double get subtotal => _round(
        _cartItems.fold<double>(0.0, (sum, item) => sum + item.lineSubtotal),
      );

  double get discountAmount => _discountAmount;
  double get effectiveDiscount => _round(_discountAmount.clamp(0.0, subtotal));

  double get totalDue =>
      _round((subtotal - effectiveDiscount).clamp(0.0, double.infinity));

  SalePaymentType get paymentType => _paymentType;
  PosCustomerSelection? get selectedCustomer => _selectedCustomer;
  List<PosCustomerSelection> get recentCustomers =>
      List.unmodifiable(_recentCustomers);

  double get cashTendered => _cashTendered;
  double get paidNowAmount => _paidNowAmount;

  double get changeDue {
    if (_paymentType != SalePaymentType.cash) return 0.0;
    final diff = _cashTendered - totalDue;
    return diff > 0 ? _round(diff) : 0.0;
  }

  double get effectivePaidNow {
    switch (_paymentType) {
      case SalePaymentType.cash:
      case SalePaymentType.card:
        return totalDue;
      case SalePaymentType.credit:
        return 0.0;
      case SalePaymentType.split:
        return _round(_paidNowAmount.clamp(0.0, totalDue));
    }
  }

  double get creditAmountToAdd {
    switch (_paymentType) {
      case SalePaymentType.cash:
      case SalePaymentType.card:
        return 0.0;
      case SalePaymentType.credit:
        return totalDue;
      case SalePaymentType.split:
        return _round((totalDue - effectivePaidNow).clamp(0.0, totalDue));
    }
  }

  bool get isSubmittingSale => _isSubmittingSale;
  ApiException? get checkoutError => _checkoutError;
  SaleDetailModel? get lastCompletedSale => _lastCompletedSale;

  int quantityInCart(int medicineId) {
    for (final item in _cartItems) {
      if (item.medicine.id == medicineId) return item.quantity;
    }
    return 0;
  }

  // --- Sales history getters ---
  List<SaleSummaryModel> get sales => _sales;
  PaginationMeta get historyPagination => _historyPagination;
  int get historyPage => _historyPage;
  String get historySearchQuery => _historySearchQuery;
  SalePaymentType? get paymentTypeFilter => _paymentTypeFilter;
  SalePaymentStatus? get paymentStatusFilter => _paymentStatusFilter;
  DateTime? get dateFrom => _dateFrom;
  DateTime? get dateTo => _dateTo;
  bool get isHistoryLoading => _isHistoryLoading;
  bool get isHistoryRefreshing => _isHistoryRefreshing;
  bool get hasLoadedHistory => _hasLoadedHistory;
  String? get historyError => _historyError;
  int? get loadingReceiptSaleId => _loadingReceiptSaleId;

  bool get hasHistoryFilters =>
      _historySearchQuery.trim().isNotEmpty ||
      _paymentTypeFilter != null ||
      _paymentStatusFilter != null ||
      _dateFrom != null ||
      _dateTo != null;

  /// Client-side search across the loaded invoice page (invoice #, customer, cashier).
  List<SaleSummaryModel> get filteredSales {
    final query = _historySearchQuery.trim().toLowerCase();
    if (query.isEmpty) return _sales;
    return _sales.where((sale) {
      return sale.invoiceNumber.toLowerCase().contains(query) ||
          sale.displayCustomer.toLowerCase().contains(query) ||
          sale.displayCashier.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  SalesHistoryKpiSummary get historyKpiSummary =>
      SalesHistoryKpiSummary.fromSales(
        _sales,
        totalRecordsOverride: _historyPagination.totalRecords > 0
            ? _historyPagination.totalRecords
            : _sales.length,
      );

  void _safeNotify() {
    if (!_isDisposed) notifyListeners();
  }

  // --- Workspace & Mobile Navigation ---
  void setActiveTab(PosWorkspaceTab tab) {
    if (_activeTab == tab) return;
    _activeTab = tab;
    if (tab == PosWorkspaceTab.history) {
      _mobileTab = PosMobileTab.history;
      unawaited(ensureHistoryLoaded());
    } else if (_mobileTab == PosMobileTab.history) {
      _mobileTab = PosMobileTab.catalog;
    }
    _safeNotify();
  }

  void setMobileTab(PosMobileTab tab) {
    if (_mobileTab == tab) return;
    _mobileTab = tab;
    if (tab == PosMobileTab.history) {
      _activeTab = PosWorkspaceTab.history;
      unawaited(ensureHistoryLoaded());
    } else {
      _activeTab = PosWorkspaceTab.checkout;
    }
    _safeNotify();
  }

  // --- Catalog Operations ---
  Future<void> ensureLoaded() async {
    final futures = <Future<void>>[];
    if (!_hasLoadedCatalog && !_isCatalogLoading) {
      futures.add(_loadCatalog(includeCategories: true));
    }
    if (!_hasLoadedHistory && !_isHistoryLoading) {
      futures.add(_loadHistory(page: 1));
    }
    if (futures.isNotEmpty) {
      await Future.wait(futures);
    }
  }

  Future<void> ensureHistoryLoaded() async {
    if (_hasLoadedHistory || _isHistoryLoading) return;
    await _loadHistory(page: 1);
  }

  Future<void> refreshCatalog() async {
    await _loadCatalog(includeCategories: true);
  }

  void updateCatalogSearch(String query) {
    if (_catalogSearchQuery == query) return;
    _catalogSearchQuery = query;
    _safeNotify();

    _catalogSearchDebounce?.cancel();
    _catalogSearchDebounce = Timer(searchDebounceDuration, () {
      if (!_isDisposed) {
        unawaited(_loadCatalog(includeCategories: false));
      }
    });
  }

  Future<void> selectCategory(int? categoryId) async {
    if (_selectedCategoryId == categoryId) return;
    _selectedCategoryId = categoryId;
    await _loadCatalog(includeCategories: false);
  }

  Future<void> _loadCatalog({required bool includeCategories}) async {
    final epoch = _resetEpoch;
    final seq = ++_catalogSeq;
    final showFullLoader = !_hasLoadedCatalog ||
        (_catalogMedicines.isEmpty && _catalogError != null);

    if (showFullLoader) {
      _isCatalogLoading = true;
    } else {
      _isCatalogRefreshing = true;
    }
    _catalogError = null;
    _safeNotify();

    try {
      List<CategoryModel>? fetchedCategories;
      if (includeCategories) {
        try {
          fetchedCategories = await _medicineService.fetchCategories();
        } catch (_) {
          // Non-fatal: still load medicines even if categories request fails.
        }
      }

      final response = await _medicineService.fetchMedicines(
        search: _catalogSearchQuery,
        categoryId: _selectedCategoryId,
        isActive: 'true',
        page: 1,
        limit: catalogPageLimit,
        sortBy: 'name',
        sortOrder: 'asc',
      );

      if (epoch != _resetEpoch || seq != _catalogSeq || _isDisposed) return;

      if (fetchedCategories != null) {
        _categories = List.unmodifiable(fetchedCategories);
      }
      _catalogMedicines = List.unmodifiable(response.items);
      if (_selectedCategoryId == null && _catalogSearchQuery.trim().isEmpty) {
        _catalogTotalCount = response.pagination.totalRecords;
      }
      _hasLoadedCatalog = true;
      _catalogError = null;
    } on ApiException catch (e) {
      if (epoch != _resetEpoch || seq != _catalogSeq || _isDisposed) return;
      _catalogError = e.message;
    } catch (_) {
      if (epoch != _resetEpoch || seq != _catalogSeq || _isDisposed) return;
      _catalogError =
          'Unable to load POS medicine catalog. Check server connection and retry.';
    } finally {
      if (epoch == _resetEpoch && seq == _catalogSeq && !_isDisposed) {
        _isCatalogLoading = false;
        _isCatalogRefreshing = false;
        _safeNotify();
      }
    }
  }

  // --- Cart Operations ---
  bool _canAdd(MedicineModel medicine) {
    final stock = medicine.availableStock;
    if (stock == null || quantityInCart(medicine.id) < stock) return true;
    _checkoutError = ApiException(
        code: 'INSUFFICIENT_STOCK',
        message: 'Only $stock units available for ${medicine.name}.',
        statusCode: 400);
    _safeNotify();
    return false;
  }

  void addMedicine(MedicineModel medicine) {
    if (!_canAdd(medicine)) return;
    if (medicine.isExpiredHold || !medicine.isActive) return;
    _checkoutError = null;

    final existingIdx =
        _cartItems.indexWhere((item) => item.medicine.id == medicine.id);
    if (existingIdx >= 0) {
      final current = _cartItems[existingIdx];
      _cartItems[existingIdx] =
          current.copyWith(quantity: current.quantity + 1);
    } else {
      _cartItems.add(PosCartItem(medicine: medicine, quantity: 1));
    }
    _safeNotify();
  }

  void incrementItem(int medicineId) {
    final idx = _cartItems.indexWhere((item) => item.medicine.id == medicineId);
    if (idx < 0) return;
    if (!_canAdd(_cartItems[idx].medicine)) return;
    _checkoutError = null;
    _cartItems[idx] = _cartItems[idx].copyWith(
      quantity: _cartItems[idx].quantity + 1,
    );
    _safeNotify();
  }

  void decrementItem(int medicineId) {
    final idx = _cartItems.indexWhere((item) => item.medicine.id == medicineId);
    if (idx < 0) return;
    _checkoutError = null;
    final current = _cartItems[idx];
    if (current.quantity <= 1) {
      _cartItems.removeAt(idx);
    } else {
      _cartItems[idx] = current.copyWith(quantity: current.quantity - 1);
    }
    _safeNotify();
  }

  void removeItem(int medicineId) {
    final before = _cartItems.length;
    _cartItems.removeWhere((item) => item.medicine.id == medicineId);
    if (_cartItems.length != before) {
      _checkoutError = null;
      _safeNotify();
    }
  }

  void clearCart() {
    if (_cartItems.isEmpty &&
        _discountAmount == 0.0 &&
        _cashTendered == 0.0 &&
        _paidNowAmount == 0.0 &&
        _checkoutError == null) {
      return;
    }
    _cartItems.clear();
    _discountAmount = 0.0;
    _cashTendered = 0.0;
    _paidNowAmount = 0.0;
    _checkoutError = null;
    _safeNotify();
  }

  void setPaymentType(SalePaymentType type) {
    if (_paymentType == type) return;
    _paymentType = type;
    _checkoutError = null;
    _safeNotify();
  }

  void setDiscountAmount(double value) {
    final sanitized = value.isNaN || value < 0 ? 0.0 : _round(value);
    if (_discountAmount == sanitized) return;
    _discountAmount = sanitized;
    _checkoutError = null;
    _safeNotify();
  }

  void setCashTendered(double value) {
    final sanitized = value.isNaN || value < 0 ? 0.0 : _round(value);
    if (_cashTendered == sanitized) return;
    _cashTendered = sanitized;
    _safeNotify();
  }

  void setPaidNowAmount(double value) {
    final sanitized = value.isNaN || value < 0 ? 0.0 : _round(value);
    if (_paidNowAmount == sanitized) return;
    _paidNowAmount = sanitized;
    _checkoutError = null;
    _safeNotify();
  }

  void assignCustomer(PosCustomerSelection customer) {
    _selectedCustomer = customer;
    _recentCustomers.removeWhere((c) => c.id == customer.id);
    _recentCustomers.insert(0, customer);
    if (_recentCustomers.length > 6) {
      _recentCustomers.removeLast();
    }
    _checkoutError = null;
    _safeNotify();
  }

  void clearCustomer() {
    if (_selectedCustomer == null) return;
    _selectedCustomer = null;
    _checkoutError = null;
    _safeNotify();
  }

  void clearCheckoutError() {
    if (_checkoutError == null) return;
    _checkoutError = null;
    _safeNotify();
  }

  /// Submits an atomic checkout to `POST /api/sales`, loads the enriched receipt
  /// via `GET /api/sales/:id`, clears the cart on success, and refreshes history.
  Future<SaleDetailModel> completeSale() async {
    if (_isSubmittingSale) {
      throw const ApiException(
        code: 'CHECKOUT_IN_PROGRESS',
        message: 'A checkout transaction is already in progress.',
        statusCode: 409,
      );
    }

    if (_cartItems.isEmpty) {
      const err = ApiException(
        code: 'EMPTY_CART',
        message:
            'Add at least one medicine to the bill before completing a sale.',
        statusCode: 400,
      );
      _checkoutError = err;
      _safeNotify();
      throw err;
    }

    if (_paymentType.requiresCustomer && _selectedCustomer == null) {
      const err = ApiException(
        code: 'CUSTOMER_REQUIRED',
        message:
            'Assign a registered customer before completing a Credit or Split sale.',
        statusCode: 400,
      );
      _checkoutError = err;
      _safeNotify();
      throw err;
    }

    if (_discountAmount > subtotal) {
      const err = ApiException(
        code: 'INVALID_DISCOUNT',
        message: 'Discount amount cannot exceed the bill subtotal.',
        statusCode: 400,
      );
      _checkoutError = err;
      _safeNotify();
      throw err;
    }

    if (_paymentType == SalePaymentType.split && _paidNowAmount > totalDue) {
      const err = ApiException(
        code: 'INVALID_PAID_AMOUNT',
        message: 'Paid Now amount cannot exceed the total due.',
        statusCode: 400,
      );
      _checkoutError = err;
      _safeNotify();
      throw err;
    }

    final epoch = _resetEpoch;
    final cartSnapshot = List<PosCartItem>.from(_cartItems);
    final request = CreateSaleRequest(
      customerId: _selectedCustomer?.id,
      paymentType: _paymentType,
      paidAmount: effectivePaidNow,
      discountAmount: effectiveDiscount,
      items: cartSnapshot
          .map(
            (item) => CreateSaleItemRequest(
              medicineId: item.medicine.id,
              quantity: item.quantity,
              unitPrice: item.unitPrice,
              batchId: item.batchId,
            ),
          )
          .toList(growable: false),
    );

    _isSubmittingSale = true;
    _checkoutError = null;
    _safeNotify();

    try {
      final created = await _saleService.createSale(request);
      if (epoch != _resetEpoch || _isDisposed) return created;

      // Enrich receipt with batch numbers, expiry dates, medicine names & cashier
      // via GET /api/sales/:id, falling back gracefully if that lookup fails.
      SaleDetailModel receipt = created;
      try {
        receipt = await _saleService.fetchSaleById(created.sale.id);
      } catch (_) {
        receipt = _enrichFallbackReceipt(created, cartSnapshot);
      }

      if (epoch != _resetEpoch || _isDisposed) return receipt;

      _lastCompletedSale = receipt;
      _cartItems.clear();
      _discountAmount = 0.0;
      _cashTendered = 0.0;
      _paidNowAmount = 0.0;
      _selectedCustomer = null;
      _paymentType = SalePaymentType.cash;
      _checkoutError = null;

      // Refresh history & catalog in background without blocking the receipt modal
      unawaited(_loadHistory(page: 1));
      unawaited(_loadCatalog(includeCategories: false));
      onSaleCompleted?.call();

      return receipt;
    } on ApiException catch (e) {
      if (epoch == _resetEpoch && !_isDisposed) {
        _checkoutError = e;
      }
      rethrow;
    } catch (_) {
      const fallbackErr = ApiException(
        code: 'CHECKOUT_FAILED',
        message: 'Unable to complete sale. Verify server connection and retry.',
        statusCode: 0,
      );
      if (epoch == _resetEpoch && !_isDisposed) {
        _checkoutError = fallbackErr;
      }
      throw fallbackErr;
    } finally {
      if (epoch == _resetEpoch && !_isDisposed) {
        _isSubmittingSale = false;
        _safeNotify();
      }
    }
  }

  SaleDetailModel _enrichFallbackReceipt(
    SaleDetailModel raw,
    List<PosCartItem> cartSnapshot,
  ) {
    final medById = {
      for (final c in cartSnapshot) c.medicine.id: c.medicine,
    };
    final enrichedItems = raw.items.map((line) {
      final med = medById[line.medicineId];
      if (med == null) return line;
      return SaleLineItemModel(
        id: line.id,
        medicineId: line.medicineId,
        medicineName: line.medicineName ?? med.name,
        strength: line.strength ?? med.strength,
        batchId: line.batchId,
        batchNumber: line.batchNumber,
        expiryDate: line.expiryDate,
        quantity: line.quantity,
        unitPrice: line.unitPrice,
        subtotal: line.subtotal,
      );
    }).toList(growable: false);

    return SaleDetailModel(sale: raw.sale, items: enrichedItems);
  }

  // --- Sales History Operations ---

  /// Switches to the Sales History tab, applies optional drill-down filters,
  /// resets pagination to page 1, and loads matching sales.
  Future<void> openHistoryWithFilters({
    SalePaymentType? paymentType,
    SalePaymentStatus? paymentStatus,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) async {
    _activeTab = PosWorkspaceTab.history;
    _mobileTab = PosMobileTab.history;
    _historySearchQuery = '';
    _paymentTypeFilter = paymentType;
    _paymentStatusFilter = paymentStatus;
    _dateFrom = dateFrom;
    _dateTo = dateTo;
    _historyPage = 1;
    await _loadHistory(page: 1);
  }

  Future<void> refreshHistory() async {
    await _loadHistory(page: _historyPage);
  }

  void updateHistorySearch(String query) {
    if (_historySearchQuery == query) return;
    _historySearchQuery = query;
    _safeNotify();
  }

  Future<void> setPaymentTypeFilter(SalePaymentType? type) async {
    if (_paymentTypeFilter == type) return;
    _paymentTypeFilter = type;
    _historyPage = 1;
    await _loadHistory(page: 1);
  }

  Future<void> setPaymentStatusFilter(SalePaymentStatus? status) async {
    if (_paymentStatusFilter == status) return;
    _paymentStatusFilter = status;
    _historyPage = 1;
    await _loadHistory(page: 1);
  }

  Future<void> setDateRange({DateTime? from, DateTime? to}) async {
    _dateFrom = from;
    _dateTo = to;
    _historyPage = 1;
    await _loadHistory(page: 1);
  }

  Future<void> clearHistoryFilters() async {
    _historySearchQuery = '';
    _paymentTypeFilter = null;
    _paymentStatusFilter = null;
    _dateFrom = null;
    _dateTo = null;
    _historyPage = 1;
    await _loadHistory(page: 1);
  }

  Future<void> goToHistoryPage(int page) async {
    final target = page.clamp(1, _historyPagination.totalPages);
    if (target == _historyPage && _hasLoadedHistory) return;
    _historyPage = target;
    await _loadHistory(page: target);
  }

  Future<SaleDetailModel> fetchReceiptDetail(int saleId) async {
    final epoch = _resetEpoch;
    _loadingReceiptSaleId = saleId;
    _safeNotify();
    try {
      return await _saleService.fetchSaleById(saleId);
    } finally {
      if (epoch == _resetEpoch && !_isDisposed) {
        _loadingReceiptSaleId = null;
        _safeNotify();
      }
    }
  }

  Future<void> _loadHistory({required int page}) async {
    final epoch = _resetEpoch;
    final seq = ++_historySeq;
    final showFullLoader =
        !_hasLoadedHistory || (_sales.isEmpty && _historyError != null);

    if (showFullLoader) {
      _isHistoryLoading = true;
    } else {
      _isHistoryRefreshing = true;
    }
    _historyError = null;
    _safeNotify();

    try {
      final response = await _saleService.fetchSales(
        page: page,
        limit: historyPageLimit,
        paymentType: _paymentTypeFilter,
        paymentStatus: _paymentStatusFilter,
        dateFrom: _dateFrom,
        dateTo: _dateTo,
      );

      if (epoch != _resetEpoch || seq != _historySeq || _isDisposed) return;

      _sales = List.unmodifiable(response.items);
      _historyPagination = response.pagination;
      _historyPage = response.pagination.page;
      _hasLoadedHistory = true;
      _historyError = null;
    } on ApiException catch (e) {
      if (epoch != _resetEpoch || seq != _historySeq || _isDisposed) return;
      _historyError = e.message;
    } catch (_) {
      if (epoch != _resetEpoch || seq != _historySeq || _isDisposed) return;
      _historyError =
          'Unable to load sales history. Check server connection and retry.';
    } finally {
      if (epoch == _resetEpoch && seq == _historySeq && !_isDisposed) {
        _isHistoryLoading = false;
        _isHistoryRefreshing = false;
        _safeNotify();
      }
    }
  }

  /// Clears all cached catalog, cart, and history state on logout.
  void reset() {
    _catalogSearchDebounce?.cancel();
    _catalogSeq++;
    _historySeq++;
    _resetEpoch++;

    _activeTab = PosWorkspaceTab.checkout;
    _mobileTab = PosMobileTab.catalog;
    _categories = const [];
    _catalogMedicines = const [];
    _catalogTotalCount = 0;
    _catalogSearchQuery = '';
    _selectedCategoryId = null;
    _isCatalogLoading = false;
    _isCatalogRefreshing = false;
    _hasLoadedCatalog = false;
    _catalogError = null;

    _cartItems.clear();
    _selectedCustomer = null;
    _recentCustomers.clear();
    _paymentType = SalePaymentType.cash;
    _discountAmount = 0.0;
    _cashTendered = 0.0;
    _paidNowAmount = 0.0;
    _isSubmittingSale = false;
    _checkoutError = null;
    _lastCompletedSale = null;

    _sales = const [];
    _historyPagination = const PaginationMeta.empty(limit: historyPageLimit);
    _historyPage = 1;
    _historySearchQuery = '';
    _paymentTypeFilter = null;
    _paymentStatusFilter = null;
    _dateFrom = null;
    _dateTo = null;
    _isHistoryLoading = false;
    _isHistoryRefreshing = false;
    _hasLoadedHistory = false;
    _historyError = null;
    _loadingReceiptSaleId = null;

    _safeNotify();
  }

  static double _round(double value) => double.parse(value.toStringAsFixed(2));

  @override
  void dispose() {
    _isDisposed = true;
    _catalogSearchDebounce?.cancel();
    super.dispose();
  }
}
