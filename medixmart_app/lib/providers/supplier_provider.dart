import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/api_exception.dart';
import '../models/paginated_response.dart';
import '../models/supplier_model.dart';
import '../services/supplier_service.dart';

/// Active-status filter sent to `GET /api/suppliers?is_active=...`.
enum SupplierStatusFilter {
  active('true', 'Active'),
  inactive('false', 'Inactive'),
  all('all', 'All');

  final String queryValue;
  final String label;
  const SupplierStatusFilter(this.queryValue, this.label);
}

/// Sort columns supported by `GET /api/suppliers?sortBy=...`.
enum SupplierSortField {
  name('name', 'Name'),
  createdAt('created_at', 'Newest');

  final String queryValue;
  final String label;
  const SupplierSortField(this.queryValue, this.label);
}

/// Shared state provider for the Suppliers directory and reusable
/// [SupplierSelector] active-supplier cache.
class SupplierProvider extends ChangeNotifier {
  final SupplierService _service;
  final Duration _searchDebounce;

  static const int defaultPageLimit = 20;
  static const int selectableFetchLimit = 100;

  static const String _routeNotFoundMessage =
      'Suppliers API endpoint is not yet available on the connected server. '
      'Once /api/suppliers is deployed, tap Retry.';

  // Directory slice (SuppliersScreen)
  List<SupplierModel> _suppliers = const [];
  PaginationMeta _pagination =
      const PaginationMeta.empty(limit: defaultPageLimit);

  bool _isLoading = false;
  bool _isRefreshing = false;
  bool _isMutating = false;
  bool _hasLoadedOnce = false;
  bool _isDisposed = false;
  String? _errorMessage;

  String _searchQuery = '';
  SupplierStatusFilter _statusFilter = SupplierStatusFilter.active;
  SupplierSortField _sortField = SupplierSortField.name;
  bool _sortAscending = true;
  int _currentPage = 1;

  // Selectable cache slice (SupplierSelector / Receive Stock / Returns)
  List<SupplierModel> _selectableSuppliers = const [];
  bool _isSelectorLoading = false;
  bool _hasLoadedSelector = false;
  String? _selectorError;

  int _requestSeq = 0;
  int _selectorRequestSeq = 0;
  int _resetEpoch = 0;
  Timer? _searchDebounceTimer;

  SupplierProvider({
    required SupplierService service,
    Duration searchDebounce = const Duration(milliseconds: 350),
  })  : _service = service,
        _searchDebounce = searchDebounce;

  // Directory getters
  List<SupplierModel> get suppliers => _suppliers;
  PaginationMeta get pagination => _pagination;
  bool get isLoading => _isLoading;
  bool get isRefreshing => _isRefreshing;
  bool get isMutating => _isMutating;
  bool get hasLoadedOnce => _hasLoadedOnce;
  String? get errorMessage => _errorMessage;

  String get searchQuery => _searchQuery;
  SupplierStatusFilter get statusFilter => _statusFilter;
  SupplierSortField get sortField => _sortField;
  bool get sortAscending => _sortAscending;

  bool get hasActiveFilters =>
      _searchQuery.trim().isNotEmpty ||
      _statusFilter != SupplierStatusFilter.active;

  // Selectable cache getters
  List<SupplierModel> get selectableSuppliers => _selectableSuppliers;
  bool get isSelectorLoading => _isSelectorLoading;
  bool get hasLoadedSelector => _hasLoadedSelector;
  String? get selectorError => _selectorError;

  /// Resolves a supplier by [id] from the active selector cache or loaded directory.
  SupplierModel? findById(int? id) {
    if (id == null) return null;
    for (final supplier in _selectableSuppliers) {
      if (supplier.id == id) return supplier;
    }
    for (final supplier in _suppliers) {
      if (supplier.id == id) return supplier;
    }
    return null;
  }

  void _safeNotify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  String _formatApiError(ApiException exception) {
    if (exception.code == 'ROUTE_NOT_FOUND') {
      return _routeNotFoundMessage;
    }
    return exception.message;
  }

  /// Loads page 1 of the suppliers directory once on initial screen mount.
  Future<void> ensureLoaded() async {
    if (_hasLoadedOnce || _isLoading) return;
    await _fetchSuppliers(page: 1);
  }

  /// Reloads the current suppliers directory page from the server.
  Future<void> refresh() async {
    _searchDebounceTimer?.cancel();
    await _fetchSuppliers(page: _currentPage);
  }

  /// Loads active suppliers (sorted A–Z) for reusable [SupplierSelector] pickers.
  Future<void> ensureSelectableLoaded({bool forceRefresh = false}) async {
    if (!forceRefresh && (_hasLoadedSelector || _isSelectorLoading)) return;

    final seq = ++_selectorRequestSeq;
    final epoch = _resetEpoch;
    _isSelectorLoading = true;
    _selectorError = null;
    _safeNotify();

    try {
      final response = await _service.fetchSuppliers(
        isActive: 'true',
        page: 1,
        limit: selectableFetchLimit,
        sortBy: 'name',
        sortOrder: 'asc',
      );

      if (seq != _selectorRequestSeq || epoch != _resetEpoch || _isDisposed) {
        return;
      }

      final activeOnly = response.items.where((s) => s.isActive).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _selectableSuppliers = List.unmodifiable(activeOnly);
      _hasLoadedSelector = true;
      _selectorError = null;
    } on ApiException catch (e) {
      if (seq != _selectorRequestSeq || epoch != _resetEpoch || _isDisposed) {
        return;
      }
      _selectorError = _formatApiError(e);
    } catch (_) {
      if (seq != _selectorRequestSeq || epoch != _resetEpoch || _isDisposed) {
        return;
      }
      _selectorError =
          'Unable to load suppliers. Please verify server connection and retry.';
    } finally {
      if (seq == _selectorRequestSeq && epoch == _resetEpoch && !_isDisposed) {
        _isSelectorLoading = false;
        _safeNotify();
      }
    }
  }

  /// Updates search query with debounce and resets pagination to page 1.
  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    _currentPage = 1;
    _searchDebounceTimer?.cancel();
    _safeNotify();

    _searchDebounceTimer = Timer(_searchDebounce, () {
      _fetchSuppliers(page: 1);
    });
  }

  Future<void> setStatusFilter(SupplierStatusFilter filter) async {
    _searchDebounceTimer?.cancel();
    if (_statusFilter == filter) return;
    _statusFilter = filter;
    _currentPage = 1;
    await _fetchSuppliers(page: 1);
  }

  Future<void> setSort(
    SupplierSortField field, {
    required bool ascending,
  }) async {
    _searchDebounceTimer?.cancel();
    if (_sortField == field && _sortAscending == ascending) return;
    _sortField = field;
    _sortAscending = ascending;
    _currentPage = 1;
    await _fetchSuppliers(page: 1);
  }

  Future<void> clearFilters() async {
    _searchDebounceTimer?.cancel();
    _searchQuery = '';
    _statusFilter = SupplierStatusFilter.active;
    _sortField = SupplierSortField.name;
    _sortAscending = true;
    _currentPage = 1;
    await _fetchSuppliers(page: 1);
  }

  Future<void> goToPage(int page) async {
    _searchDebounceTimer?.cancel();
    final target = page.clamp(1, _pagination.totalPages);
    if (target == _currentPage && _hasLoadedOnce) return;
    _currentPage = target;
    await _fetchSuppliers(page: target);
  }

  Future<void> _fetchSuppliers({
    required int page,
    bool allowClampRetry = true,
  }) async {
    final seq = ++_requestSeq;
    final epoch = _resetEpoch;
    final showFullLoader =
        !_hasLoadedOnce || (_suppliers.isEmpty && _errorMessage != null);

    if (showFullLoader) {
      _isLoading = true;
    } else {
      _isRefreshing = true;
    }
    _errorMessage = null;
    _safeNotify();

    try {
      final response = await _service.fetchSuppliers(
        search: _searchQuery.trim().isEmpty ? null : _searchQuery.trim(),
        isActive: _statusFilter.queryValue,
        page: page,
        limit: defaultPageLimit,
        sortBy: _sortField.queryValue,
        sortOrder: _sortAscending ? 'asc' : 'desc',
      );

      if (seq != _requestSeq || epoch != _resetEpoch || _isDisposed) return;

      // Guard against backend returning an empty out-of-bounds page (e.g. after
      // edit or status change shrinks totalPages while viewing page > 1).
      if (allowClampRetry &&
          response.items.isEmpty &&
          response.pagination.totalRecords > 0 &&
          response.pagination.page > response.pagination.totalPages) {
        final clampedPage = response.pagination.totalPages;
        _currentPage = clampedPage;
        await _fetchSuppliers(page: clampedPage, allowClampRetry: false);
        return;
      }

      _suppliers = List.unmodifiable(response.items);
      _pagination = response.pagination;
      _currentPage = response.pagination.page;
      _hasLoadedOnce = true;
      _errorMessage = null;
    } on ApiException catch (e) {
      if (seq != _requestSeq || epoch != _resetEpoch || _isDisposed) return;
      _errorMessage = _formatApiError(e);
    } catch (_) {
      if (seq != _requestSeq || epoch != _resetEpoch || _isDisposed) return;
      _errorMessage =
          'Unable to load suppliers. Please verify server connection and retry.';
    } finally {
      if (seq == _requestSeq && epoch == _resetEpoch && !_isDisposed) {
        _isLoading = false;
        _isRefreshing = false;
        _safeNotify();
      }
    }
  }

  Future<T> _runMutation<T>(Future<T> Function() action) async {
    if (_isMutating) {
      throw const ApiException(
        code: 'MUTATION_IN_PROGRESS',
        message: 'Another save operation is already in progress.',
        statusCode: 409,
      );
    }

    _isMutating = true;
    _safeNotify();
    try {
      return await action();
    } finally {
      _isMutating = false;
      _safeNotify();
    }
  }

  void _syncSelectableCache(SupplierModel supplier) {
    final next = _selectableSuppliers
        .where((item) => item.id != supplier.id)
        .toList();
    if (supplier.isActive) {
      next.add(supplier);
      next.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    _selectableSuppliers = List.unmodifiable(next);
    _selectorError = null;
  }

  /// Creates a new supplier, immediately inserts it into [selectableSuppliers],
  /// and refreshes the paginated directory if already loaded.
  Future<SupplierModel> createSupplier(SupplierInput input) {
    final epoch = _resetEpoch;
    return _runMutation(() async {
      final created = await _service.createSupplier(input);
      if (epoch == _resetEpoch && !_isDisposed) {
        _syncSelectableCache(created);
        if (_hasLoadedOnce) {
          await _fetchSuppliers(page: _currentPage);
        } else {
          _safeNotify();
        }
      }
      return created;
    });
  }

  /// Updates an existing supplier, immediately syncs [selectableSuppliers],
  /// and refreshes the paginated directory if already loaded.
  Future<SupplierModel> updateSupplier(int id, SupplierInput input) {
    final epoch = _resetEpoch;
    return _runMutation(() async {
      final updated = await _service.updateSupplier(id, input);
      if (epoch == _resetEpoch && !_isDisposed) {
        _syncSelectableCache(updated);
        if (_hasLoadedOnce) {
          final leftActiveFilter =
              _statusFilter == SupplierStatusFilter.active && !updated.isActive;
          final leftInactiveFilter =
              _statusFilter == SupplierStatusFilter.inactive &&
                  updated.isActive;
          final shouldStepBack = (leftActiveFilter || leftInactiveFilter) &&
              _suppliers.length == 1 &&
              _currentPage > 1;
          final targetPage = shouldStepBack ? _currentPage - 1 : _currentPage;
          _currentPage = targetPage;
          await _fetchSuppliers(page: targetPage);
        } else {
          _safeNotify();
        }
      }
      return updated;
    });
  }

  /// Toggles a supplier's `is_active` state via `PUT /api/suppliers/:id`.
  Future<SupplierModel> setSupplierActive(
    SupplierModel supplier, {
    required bool isActive,
  }) {
    return updateSupplier(
      supplier.id,
      SupplierInput.fromSupplier(supplier, isActive: isActive),
    );
  }

  /// Clears all cached supplier directory and selector state on logout.
  void reset() {
    _searchDebounceTimer?.cancel();
    _searchDebounceTimer = null;
    _requestSeq++;
    _selectorRequestSeq++;
    _resetEpoch++;

    final hadState = _hasLoadedOnce ||
        _suppliers.isNotEmpty ||
        _searchQuery.isNotEmpty ||
        _statusFilter != SupplierStatusFilter.active ||
        _sortField != SupplierSortField.name ||
        !_sortAscending ||
        _currentPage != 1 ||
        _errorMessage != null ||
        _isLoading ||
        _isRefreshing ||
        _selectableSuppliers.isNotEmpty ||
        _isSelectorLoading ||
        _hasLoadedSelector ||
        _selectorError != null;

    _suppliers = const [];
    _pagination = const PaginationMeta.empty(limit: defaultPageLimit);
    _isLoading = false;
    _isRefreshing = false;
    _hasLoadedOnce = false;
    _errorMessage = null;
    _searchQuery = '';
    _statusFilter = SupplierStatusFilter.active;
    _sortField = SupplierSortField.name;
    _sortAscending = true;
    _currentPage = 1;

    _selectableSuppliers = const [];
    _isSelectorLoading = false;
    _hasLoadedSelector = false;
    _selectorError = null;

    if (hadState) {
      _safeNotify();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _searchDebounceTimer?.cancel();
    super.dispose();
  }
}
