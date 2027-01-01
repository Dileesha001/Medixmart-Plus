import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/api_exception.dart';
import '../models/category_model.dart';
import '../models/medicine_model.dart';
import '../models/paginated_response.dart';
import '../services/medicine_service.dart';

/// Active-status filter sent to `GET /api/medicines?is_active=...`.
enum MedicineStatusFilter {
  active('true', 'Active'),
  inactive('false', 'Inactive'),
  all('all', 'All');

  final String queryValue;
  final String label;
  const MedicineStatusFilter(this.queryValue, this.label);
}

/// Sort columns supported by `GET /api/medicines?sortBy=...`.
enum MedicineSortField {
  name('name', 'Name'),
  sellingPrice('selling_price', 'Selling Price'),
  reorderLevel('reorder_level', 'Reorder Level'),
  createdAt('created_at', 'Newest');

  final String queryValue;
  final String label;
  const MedicineSortField(this.queryValue, this.label);
}

/// Shared state provider for the Medicine & Category catalog.
class MedicineProvider extends ChangeNotifier {
  final MedicineService _service;
  final Duration _searchDebounce;

  static const int defaultPageLimit = 20;
  static const int selectableFetchLimit = 100;

  List<CategoryModel> _categories = const [];
  List<MedicineModel> _medicines = const [];
  PaginationMeta _pagination =
      const PaginationMeta.empty(limit: defaultPageLimit);

  bool _isLoading = false;
  bool _isRefreshing = false;
  bool _isCategoriesLoading = false;
  bool _isMutating = false;
  bool _hasLoadedOnce = false;
  bool _isDisposed = false;
  String? _errorMessage;
  String? _categoriesError;

  String _searchQuery = '';
  int? _selectedCategoryId;
  MedicineStatusFilter _statusFilter = MedicineStatusFilter.active;
  MedicineSortField _sortField = MedicineSortField.name;
  bool _sortAscending = true;
  int _currentPage = 1;

  // Selectable cache slice (MedicineSelector / Receive Stock / Inventory forms)
  List<MedicineModel> _selectableMedicines = const [];
  bool _isSelectorLoading = false;
  bool _hasLoadedSelector = false;
  String? _selectorError;

  int _requestSeq = 0;
  int _selectorRequestSeq = 0;
  int _resetEpoch = 0;
  Timer? _searchDebounceTimer;

  MedicineProvider({
    required MedicineService service,
    Duration searchDebounce = const Duration(milliseconds: 350),
  })  : _service = service,
        _searchDebounce = searchDebounce;

  List<CategoryModel> get categories => _categories;
  List<MedicineModel> get medicines => _medicines;
  PaginationMeta get pagination => _pagination;
  bool get isLoading => _isLoading;
  bool get isRefreshing => _isRefreshing;
  bool get isCategoriesLoading => _isCategoriesLoading;
  bool get isMutating => _isMutating;
  bool get hasLoadedOnce => _hasLoadedOnce;
  String? get errorMessage => _errorMessage;
  String? get categoriesError => _categoriesError;

  String get searchQuery => _searchQuery;
  int? get selectedCategoryId => _selectedCategoryId;
  MedicineStatusFilter get statusFilter => _statusFilter;
  MedicineSortField get sortField => _sortField;
  bool get sortAscending => _sortAscending;

  bool get hasActiveFilters =>
      _searchQuery.trim().isNotEmpty ||
      _selectedCategoryId != null ||
      _statusFilter != MedicineStatusFilter.active;

  // Selectable cache getters
  List<MedicineModel> get selectableMedicines => _selectableMedicines;
  bool get isSelectorLoading => _isSelectorLoading;
  bool get hasLoadedSelector => _hasLoadedSelector;
  String? get selectorError => _selectorError;

  MedicineModel _enrichCategoryName(MedicineModel medicine) {
    if (medicine.categoryName != null &&
        medicine.categoryName!.trim().isNotEmpty) {
      return medicine;
    }
    for (final category in _categories) {
      if (category.id == medicine.categoryId) {
        return medicine.copyWith(categoryName: category.name);
      }
    }
    return medicine;
  }

  /// Returns [medicine] with `categoryName` resolved from [_categories] (or a
  /// matching cached record with the same `categoryId`) when missing, without
  /// replacing stock, status, or FEFO fields.
  MedicineModel enrichCategoryName(MedicineModel medicine) {
    final enriched = _enrichCategoryName(medicine);
    if (enriched.categoryName != null &&
        enriched.categoryName!.trim().isNotEmpty) {
      return enriched;
    }
    final cached = findById(medicine.id);
    if (cached != null &&
        cached.categoryId == medicine.categoryId &&
        cached.categoryName != null &&
        cached.categoryName!.trim().isNotEmpty) {
      return medicine.copyWith(categoryName: cached.categoryName);
    }
    return enriched;
  }

  /// Reconciles an already-cached catalog/selector entry for [medicine.id]
  /// with a fresher snapshot (e.g., from a Dashboard Watchlist handoff)
  /// without issuing a network call or inserting rows outside the active page.
  MedicineModel reconcileMedicine(MedicineModel medicine) {
    final enriched = enrichCategoryName(medicine);
    var changed = false;

    final medIndex = _medicines.indexWhere((m) => m.id == enriched.id);
    if (medIndex != -1) {
      final updated = List<MedicineModel>.from(_medicines);
      updated[medIndex] = enriched;
      _medicines = List.unmodifiable(updated);
      changed = true;
    }

    final selIndex =
        _selectableMedicines.indexWhere((m) => m.id == enriched.id);
    if (selIndex != -1) {
      _syncSelectableCache(enriched);
      changed = true;
    }

    if (changed) {
      _safeNotify();
    }
    return enriched;
  }

  /// Resolves a medicine by [id] from the loaded catalog or active selector cache.
  MedicineModel? findById(int? id) {
    if (id == null) return null;
    for (final medicine in _medicines) {
      if (medicine.id == id) return _enrichCategoryName(medicine);
    }
    for (final medicine in _selectableMedicines) {
      if (medicine.id == id) return _enrichCategoryName(medicine);
    }
    return null;
  }

  void _safeNotify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  /// Loads categories and page 1 medicines once on initial screen mount.
  Future<void> ensureLoaded() async {
    if (_hasLoadedOnce || _isLoading) return;
    await Future.wait([
      loadCategories(),
      _fetchMedicines(page: 1),
    ]);
  }

  /// Reloads categories and the current medicines page from the server.
  Future<void> refresh() async {
    _searchDebounceTimer?.cancel();
    await Future.wait([
      loadCategories(),
      _fetchMedicines(page: _currentPage),
    ]);
  }

  /// Loads active medicines (sorted A–Z) for reusable [MedicineSelector] pickers.
  Future<void> ensureSelectableLoaded({bool forceRefresh = false}) async {
    if (!forceRefresh && (_hasLoadedSelector || _isSelectorLoading)) return;

    final seq = ++_selectorRequestSeq;
    final epoch = _resetEpoch;
    _isSelectorLoading = true;
    _selectorError = null;
    _safeNotify();

    try {
      final response = await _service.fetchMedicines(
        isActive: 'true',
        page: 1,
        limit: selectableFetchLimit,
        sortBy: 'name',
        sortOrder: 'asc',
      );

      if (seq != _selectorRequestSeq || epoch != _resetEpoch || _isDisposed) {
        return;
      }

      final activeOnly = response.items.where((m) => m.isActive).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _selectableMedicines = List.unmodifiable(activeOnly);
      _hasLoadedSelector = true;
      _selectorError = null;
    } on ApiException catch (e) {
      if (seq != _selectorRequestSeq || epoch != _resetEpoch || _isDisposed) {
        return;
      }
      _selectorError = e.message;
    } catch (_) {
      if (seq != _selectorRequestSeq || epoch != _resetEpoch || _isDisposed) {
        return;
      }
      _selectorError =
          'Unable to load medicines. Please verify server connection and retry.';
    } finally {
      if (seq == _selectorRequestSeq && epoch == _resetEpoch && !_isDisposed) {
        _isSelectorLoading = false;
        _safeNotify();
      }
    }
  }

  Future<void> loadCategories() async {
    final epoch = _resetEpoch;
    _isCategoriesLoading = true;
    _categoriesError = null;
    _safeNotify();
    try {
      final fetched = await _service.fetchCategories();
      if (epoch != _resetEpoch || _isDisposed) return;
      final sorted = List<CategoryModel>.from(fetched)
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _categories = List.unmodifiable(sorted);
      _categoriesError = null;
    } on ApiException catch (e) {
      if (epoch != _resetEpoch || _isDisposed) return;
      _categoriesError = e.message;
    } catch (_) {
      if (epoch != _resetEpoch || _isDisposed) return;
      _categoriesError = 'Unable to load categories.';
    } finally {
      if (epoch == _resetEpoch && !_isDisposed) {
        _isCategoriesLoading = false;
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
      _fetchMedicines(page: 1);
    });
  }

  Future<void> setCategoryFilter(int? categoryId) async {
    _searchDebounceTimer?.cancel();
    if (_selectedCategoryId == categoryId) return;
    _selectedCategoryId = categoryId;
    _currentPage = 1;
    await _fetchMedicines(page: 1);
  }

  Future<void> setStatusFilter(MedicineStatusFilter filter) async {
    _searchDebounceTimer?.cancel();
    if (_statusFilter == filter) return;
    _statusFilter = filter;
    _currentPage = 1;
    await _fetchMedicines(page: 1);
  }

  Future<void> setSort(
    MedicineSortField field, {
    required bool ascending,
  }) async {
    _searchDebounceTimer?.cancel();
    if (_sortField == field && _sortAscending == ascending) return;
    _sortField = field;
    _sortAscending = ascending;
    _currentPage = 1;
    await _fetchMedicines(page: 1);
  }

  Future<void> clearFilters() async {
    _searchDebounceTimer?.cancel();
    _searchQuery = '';
    _selectedCategoryId = null;
    _statusFilter = MedicineStatusFilter.active;
    _sortField = MedicineSortField.name;
    _sortAscending = true;
    _currentPage = 1;
    await _fetchMedicines(page: 1);
  }

  Future<void> goToPage(int page) async {
    _searchDebounceTimer?.cancel();
    final target = page.clamp(1, _pagination.totalPages);
    if (target == _currentPage && _hasLoadedOnce) return;
    _currentPage = target;
    await _fetchMedicines(page: target);
  }

  Future<void> _fetchMedicines({
    required int page,
    bool allowClampRetry = true,
  }) async {
    final seq = ++_requestSeq;
    final showFullLoader =
        !_hasLoadedOnce || (_medicines.isEmpty && _errorMessage != null);

    if (showFullLoader) {
      _isLoading = true;
    } else {
      _isRefreshing = true;
    }
    _errorMessage = null;
    _safeNotify();

    try {
      final response = await _service.fetchMedicines(
        search: _searchQuery.trim().isEmpty ? null : _searchQuery.trim(),
        categoryId: _selectedCategoryId,
        isActive: _statusFilter.queryValue,
        page: page,
        limit: defaultPageLimit,
        sortBy: _sortField.queryValue,
        sortOrder: _sortAscending ? 'asc' : 'desc',
      );

      if (seq != _requestSeq || _isDisposed) return;

      // Guard against backend returning an empty out-of-bounds page (e.g. after
      // edit or concurrent deletion shrinks totalPages while viewing page > 1).
      if (allowClampRetry &&
          response.items.isEmpty &&
          response.pagination.totalRecords > 0 &&
          response.pagination.page > response.pagination.totalPages) {
        final clampedPage = response.pagination.totalPages;
        _currentPage = clampedPage;
        await _fetchMedicines(page: clampedPage, allowClampRetry: false);
        return;
      }

      _medicines = List.unmodifiable(response.items);
      if (_selectableMedicines.isNotEmpty && response.items.isNotEmpty) {
        final byId = <int, MedicineModel>{
          for (final item in response.items) item.id: item,
        };
        var updatedSelectable = false;
        final refreshedSelectable = <MedicineModel>[];
        for (final existing in _selectableMedicines) {
          final fresh = byId[existing.id];
          if (fresh != null) {
            updatedSelectable = true;
            if (fresh.isActive) {
              refreshedSelectable.add(_enrichCategoryName(fresh));
            }
          } else {
            refreshedSelectable.add(existing);
          }
        }
        if (updatedSelectable) {
          refreshedSelectable.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
          _selectableMedicines = List.unmodifiable(refreshedSelectable);
        }
      }
      _pagination = response.pagination;
      _currentPage = response.pagination.page;
      _hasLoadedOnce = true;
      _errorMessage = null;
    } on ApiException catch (e) {
      if (seq != _requestSeq || _isDisposed) return;
      _errorMessage = e.message;
    } catch (_) {
      if (seq != _requestSeq || _isDisposed) return;
      _errorMessage =
          'Unable to load medicines. Please verify server connection and retry.';
    } finally {
      if (seq == _requestSeq && !_isDisposed) {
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

  Future<CategoryModel> createCategory({
    required String name,
    String? description,
  }) {
    final epoch = _resetEpoch;
    return _runMutation(() async {
      final created = await _service.createCategory(
        name: name,
        description: description,
      );
      if (epoch == _resetEpoch && !_isDisposed) {
        final updated = [
          ..._categories.where((c) => c.id != created.id),
          created,
        ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _categories = List.unmodifiable(updated);
        _categoriesError = null;
        _safeNotify();
      }
      return created;
    });
  }

  void _syncSelectableCache(MedicineModel medicine) {
    final enriched = _enrichCategoryName(medicine);
    final next = _selectableMedicines
        .where((item) => item.id != enriched.id)
        .toList();
    if (enriched.isActive) {
      next.add(enriched);
      next.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    _selectableMedicines = List.unmodifiable(next);
    _selectorError = null;
  }

  void _removeFromSelectableCache(int id) {
    if (_selectableMedicines.every((item) => item.id != id)) return;
    _selectableMedicines = List.unmodifiable(
      _selectableMedicines.where((item) => item.id != id),
    );
  }

  Future<MedicineModel> createMedicine(MedicineInput input) {
    final epoch = _resetEpoch;
    return _runMutation(() async {
      final created = await _service.createMedicine(input);
      if (epoch == _resetEpoch && !_isDisposed) {
        _syncSelectableCache(created);
        if (_hasLoadedOnce) {
          await _fetchMedicines(page: _currentPage);
        } else {
          _safeNotify();
        }
      }
      return created;
    });
  }

  Future<MedicineModel> updateMedicine(int id, MedicineInput input) {
    final epoch = _resetEpoch;
    return _runMutation(() async {
      final updated = await _service.updateMedicine(id, input);
      if (epoch == _resetEpoch && !_isDisposed) {
        _syncSelectableCache(updated);
        if (_hasLoadedOnce) {
          await _fetchMedicines(page: _currentPage);
        } else {
          _safeNotify();
        }
      }
      return updated;
    });
  }

  Future<void> deactivateMedicine(int id) {
    final epoch = _resetEpoch;
    return _runMutation(() async {
      await _service.deactivateMedicine(id);
      if (epoch == _resetEpoch && !_isDisposed) {
        _removeFromSelectableCache(id);
        if (_hasLoadedOnce) {
          final shouldStepBack = _statusFilter == MedicineStatusFilter.active &&
              _medicines.length == 1 &&
              _currentPage > 1;
          final targetPage = shouldStepBack ? _currentPage - 1 : _currentPage;
          _currentPage = targetPage;
          await _fetchMedicines(page: targetPage);
        } else {
          _safeNotify();
        }
      }
    });
  }

  Future<MedicineModel> reactivateMedicine(int id) {
    final epoch = _resetEpoch;
    return _runMutation(() async {
      final updated = await _service.reactivateMedicine(id);
      if (epoch == _resetEpoch && !_isDisposed) {
        _syncSelectableCache(updated);
        if (_hasLoadedOnce) {
          final shouldStepBack =
              _statusFilter == MedicineStatusFilter.inactive &&
                  _medicines.length == 1 &&
                  _currentPage > 1;
          final targetPage = shouldStepBack ? _currentPage - 1 : _currentPage;
          _currentPage = targetPage;
          await _fetchMedicines(page: targetPage);
        } else {
          _safeNotify();
        }
      }
      return updated;
    });
  }

  /// Clears all cached catalog data, pending searches, and filters on logout.
  void reset() {
    _searchDebounceTimer?.cancel();
    _searchDebounceTimer = null;
    _requestSeq++;
    _selectorRequestSeq++;
    _resetEpoch++;

    final hadState = _hasLoadedOnce ||
        _medicines.isNotEmpty ||
        _categories.isNotEmpty ||
        _searchQuery.isNotEmpty ||
        _selectedCategoryId != null ||
        _statusFilter != MedicineStatusFilter.active ||
        _sortField != MedicineSortField.name ||
        !_sortAscending ||
        _currentPage != 1 ||
        _errorMessage != null ||
        _categoriesError != null ||
        _isLoading ||
        _isRefreshing ||
        _isCategoriesLoading ||
        _selectableMedicines.isNotEmpty ||
        _isSelectorLoading ||
        _hasLoadedSelector ||
        _selectorError != null;

    _categories = const [];
    _medicines = const [];
    _pagination = const PaginationMeta.empty(limit: defaultPageLimit);
    _isLoading = false;
    _isRefreshing = false;
    _isCategoriesLoading = false;
    _hasLoadedOnce = false;
    _errorMessage = null;
    _categoriesError = null;
    _searchQuery = '';
    _selectedCategoryId = null;
    _statusFilter = MedicineStatusFilter.active;
    _sortField = MedicineSortField.name;
    _sortAscending = true;
    _currentPage = 1;

    _selectableMedicines = const [];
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
