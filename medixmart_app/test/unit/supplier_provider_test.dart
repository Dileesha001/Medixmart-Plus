import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/models/api_exception.dart';
import 'package:medixmart_app/models/paginated_response.dart';
import 'package:medixmart_app/models/supplier_model.dart';
import 'package:medixmart_app/providers/supplier_provider.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/supplier_service.dart';

class _SupplierFetchReq {
  final String? search;
  final String isActive;
  final int page;
  final int limit;
  final String sortBy;
  final String sortOrder;

  const _SupplierFetchReq({
    this.search,
    required this.isActive,
    required this.page,
    required this.limit,
    required this.sortBy,
    required this.sortOrder,
  });
}

class _FakeSupplierService extends SupplierService {
  _FakeSupplierService() : super(ApiClient());

  final List<_SupplierFetchReq> fetchRequests = [];

  Future<PaginatedResponse<SupplierModel>> Function(_SupplierFetchReq req)?
      onFetchSuppliers;
  Future<SupplierModel> Function(SupplierInput input)? onCreateSupplier;
  Future<SupplierModel> Function(int id, SupplierInput input)? onUpdateSupplier;

  @override
  Future<PaginatedResponse<SupplierModel>> fetchSuppliers({
    String? search,
    String isActive = 'true',
    int page = 1,
    int limit = 20,
    String sortBy = 'name',
    String sortOrder = 'asc',
  }) async {
    final req = _SupplierFetchReq(
      search: search,
      isActive: isActive,
      page: page,
      limit: limit,
      sortBy: sortBy,
      sortOrder: sortOrder,
    );
    fetchRequests.add(req);
    if (onFetchSuppliers != null) {
      return onFetchSuppliers!(req);
    }
    return const PaginatedResponse<SupplierModel>(
      items: [
        SupplierModel(
          id: 1,
          name: 'Hemas Pharmaceuticals',
          contactPerson: 'Dr. Nimal Perera',
          phone: '+94 11 269 1234',
          email: 'orders@hemaspharma.lk',
          address: 'Colombo 02',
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

  @override
  Future<SupplierModel> createSupplier(SupplierInput input) async {
    if (onCreateSupplier != null) {
      return onCreateSupplier!(input);
    }
    return SupplierModel(
      id: 10,
      name: input.name,
      contactPerson: input.contactPerson,
      phone: input.phone,
      email: input.email,
      address: input.address,
      isActive: input.isActive ?? true,
    );
  }

  @override
  Future<SupplierModel> updateSupplier(int id, SupplierInput input) async {
    if (onUpdateSupplier != null) {
      return onUpdateSupplier!(id, input);
    }
    return SupplierModel(
      id: id,
      name: input.name,
      contactPerson: input.contactPerson,
      phone: input.phone,
      email: input.email,
      address: input.address,
      isActive: input.isActive ?? true,
    );
  }
}

void main() {
  group('SupplierProvider', () {
    test('ensureLoaded loads page 1 once and ignores duplicate calls',
        () async {
      final service = _FakeSupplierService();
      final provider = SupplierProvider(
        service: service,
        searchDebounce: const Duration(milliseconds: 10),
      );
      addTearDown(provider.dispose);

      await provider.ensureLoaded();
      await provider.ensureLoaded();

      expect(service.fetchRequests.length, 1);
      expect(provider.hasLoadedOnce, isTrue);
      expect(provider.suppliers.single.name, 'Hemas Pharmaceuticals');
      expect(provider.errorMessage, isNull);
    });

    test('setSearchQuery debounces requests and discards stale responses',
        () async {
      final service = _FakeSupplierService();
      final firstCompleter = Completer<PaginatedResponse<SupplierModel>>();
      final secondCompleter = Completer<PaginatedResponse<SupplierModel>>();

      service.onFetchSuppliers = (req) {
        if (req.search == 'sun') return firstCompleter.future;
        if (req.search == 'hemas') return secondCompleter.future;
        return Future.value(
          const PaginatedResponse(items: [], pagination: PaginationMeta.empty()),
        );
      };

      final provider = SupplierProvider(
        service: service,
        searchDebounce: const Duration(milliseconds: 15),
      );
      addTearDown(provider.dispose);

      provider.setSearchQuery('sun');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(service.fetchRequests.last.search, 'sun');

      provider.setSearchQuery('hemas');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(service.fetchRequests.last.search, 'hemas');

      // Newer response completes first.
      secondCompleter.complete(
        const PaginatedResponse(
          items: [
            SupplierModel(
              id: 2,
              name: 'Hemas Pharmaceuticals',
              phone: '0112691234',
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
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(provider.suppliers.single.name, 'Hemas Pharmaceuticals');

      // Stale response arrives late and is discarded.
      firstCompleter.complete(
        const PaginatedResponse(
          items: [
            SupplierModel(
              id: 1,
              name: 'Sunshine Healthcare',
              phone: '0114702400',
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
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(provider.suppliers.single.name, 'Hemas Pharmaceuticals');
    });

    test(
        'status filter, sort, pagination, and clearFilters send exact query params',
        () async {
      final service = _FakeSupplierService();
      service.onFetchSuppliers = (req) async {
        return PaginatedResponse(
          items: const [
            SupplierModel(id: 1, name: 'Hemas', phone: '0112691234'),
          ],
          pagination: PaginationMeta(
            page: req.page,
            limit: req.limit,
            totalRecords: 40,
            totalPages: 2,
            hasNextPage: req.page < 2,
            hasPrevPage: req.page > 1,
          ),
        );
      };

      final provider = SupplierProvider(
        service: service,
        searchDebounce: const Duration(milliseconds: 10),
      );
      addTearDown(provider.dispose);

      await provider.ensureLoaded();
      await provider.goToPage(2);
      expect(service.fetchRequests.last.page, 2);

      await provider.setStatusFilter(SupplierStatusFilter.inactive);
      expect(service.fetchRequests.last.page, 1);
      expect(service.fetchRequests.last.isActive, 'false');
      expect(provider.hasActiveFilters, isTrue);

      await provider.setSort(SupplierSortField.createdAt, ascending: false);
      expect(service.fetchRequests.last.sortBy, 'created_at');
      expect(service.fetchRequests.last.sortOrder, 'desc');

      await provider.clearFilters();
      expect(service.fetchRequests.last.isActive, 'true');
      expect(service.fetchRequests.last.sortBy, 'name');
      expect(service.fetchRequests.last.sortOrder, 'asc');
      expect(service.fetchRequests.last.search, isNull);
      expect(provider.hasActiveFilters, isFalse);
    });

    test(
        'setSupplierActive on sole item of page 2 steps back to page 1 and syncs selectableSuppliers',
        () async {
      final service = _FakeSupplierService();
      var deactivated = false;
      const page2Supplier = SupplierModel(
        id: 21,
        name: 'Zeta Pharma',
        phone: '0119998888',
        isActive: true,
      );

      service.onUpdateSupplier = (id, input) async {
        deactivated = !(input.isActive ?? true);
        return SupplierModel(
          id: id,
          name: input.name,
          phone: input.phone,
          isActive: input.isActive ?? true,
        );
      };
      service.onFetchSuppliers = (req) async {
        if (req.limit == SupplierProvider.selectableFetchLimit) {
          return const PaginatedResponse(
            items: [
              SupplierModel(id: 1, name: 'Alpha Pharma', phone: '0111111111'),
              page2Supplier,
            ],
            pagination: PaginationMeta(
              page: 1,
              limit: 100,
              totalRecords: 2,
              totalPages: 1,
              hasNextPage: false,
              hasPrevPage: false,
            ),
          );
        }
        if (!deactivated && req.page == 2) {
          return const PaginatedResponse(
            items: [page2Supplier],
            pagination: PaginationMeta(
              page: 2,
              limit: 20,
              totalRecords: 21,
              totalPages: 2,
              hasNextPage: false,
              hasPrevPage: true,
            ),
          );
        }
        return PaginatedResponse(
          items: const [
            SupplierModel(id: 1, name: 'Alpha Pharma', phone: '0111111111'),
          ],
          pagination: PaginationMeta(
            page: 1,
            limit: 20,
            totalRecords: deactivated ? 20 : 21,
            totalPages: deactivated ? 1 : 2,
            hasNextPage: !deactivated,
            hasPrevPage: false,
          ),
        );
      };

      final provider = SupplierProvider(service: service);
      addTearDown(provider.dispose);

      await provider.ensureLoaded();
      await provider.ensureSelectableLoaded();
      expect(provider.selectableSuppliers.length, 2);

      await provider.goToPage(2);
      expect(provider.pagination.page, 2);

      await provider.setSupplierActive(page2Supplier, isActive: false);

      expect(provider.pagination.page, 1);
      expect(provider.suppliers.single.id, 1);
      // Immediately removed from selectableSuppliers
      expect(
        provider.selectableSuppliers.map((s) => s.id).toList(),
        [1],
      );
    });

    test(
        'createSupplier and updateSupplier immediately sync selectableSuppliers in sorted A-Z order',
        () async {
      final service = _FakeSupplierService();
      service.onFetchSuppliers = (req) async {
        return const PaginatedResponse(
          items: [
            SupplierModel(id: 2, name: 'Sunshine Healthcare', phone: '0114702400'),
            SupplierModel(id: 1, name: 'George Steuart', phone: '0112326411'),
          ],
          pagination: PaginationMeta(
            page: 1,
            limit: 100,
            totalRecords: 2,
            totalPages: 1,
            hasNextPage: false,
            hasPrevPage: false,
          ),
        );
      };
      service.onCreateSupplier = (input) async => SupplierModel(
            id: 3,
            name: input.name,
            contactPerson: input.contactPerson,
            phone: input.phone,
            isActive: true,
          );
      service.onUpdateSupplier = (id, input) async => SupplierModel(
            id: id,
            name: input.name,
            contactPerson: input.contactPerson,
            phone: input.phone,
            isActive: input.isActive ?? true,
          );

      final provider = SupplierProvider(service: service);
      addTearDown(provider.dispose);

      await provider.ensureSelectableLoaded();
      expect(
        provider.selectableSuppliers.map((s) => s.name).toList(),
        ['George Steuart', 'Sunshine Healthcare'],
      );

      // Creating a new supplier immediately inserts it sorted without refetching selector cache
      final created = await provider.createSupplier(
        const SupplierInput(
          name: 'Baur & Co Pharma',
          contactPerson: 'Suresh Fernando',
          phone: '+94 11 232 0551',
        ),
      );
      expect(created.id, 3);
      expect(
        provider.selectableSuppliers.map((s) => s.name).toList(),
        ['Baur & Co Pharma', 'George Steuart', 'Sunshine Healthcare'],
      );
      expect(provider.findById(3)?.name, 'Baur & Co Pharma');

      // Updating its name re-sorts immediately
      await provider.updateSupplier(
        3,
        const SupplierInput(
          name: 'Zylink Pharma',
          phone: '+94 11 232 0551',
          isActive: true,
        ),
      );
      expect(
        provider.selectableSuppliers.map((s) => s.name).toList(),
        ['George Steuart', 'Sunshine Healthcare', 'Zylink Pharma'],
      );
    });

    test(
        'automatically clamps back to totalPages when backend returns empty items on out-of-bounds page',
        () async {
      final service = _FakeSupplierService();
      var shrunk = false;
      service.onUpdateSupplier = (id, input) async {
        shrunk = true;
        return SupplierModel(
          id: id,
          name: input.name,
          phone: input.phone,
          isActive: input.isActive ?? true,
        );
      };
      service.onFetchSuppliers = (req) async {
        if (req.page == 2) {
          if (shrunk) {
            return const PaginatedResponse(
              items: [],
              pagination: PaginationMeta(
                page: 2,
                limit: 20,
                totalRecords: 20,
                totalPages: 1,
                hasNextPage: false,
                hasPrevPage: true,
              ),
            );
          }
          return const PaginatedResponse(
            items: [
              SupplierModel(id: 21, name: 'Page 2 Supplier', phone: '0111234567'),
            ],
            pagination: PaginationMeta(
              page: 2,
              limit: 20,
              totalRecords: 21,
              totalPages: 2,
              hasNextPage: false,
              hasPrevPage: true,
            ),
          );
        }
        return PaginatedResponse(
          items: const [
            SupplierModel(id: 1, name: 'Page 1 Supplier', phone: '0117654321'),
          ],
          pagination: PaginationMeta(
            page: 1,
            limit: 20,
            totalRecords: shrunk ? 20 : 21,
            totalPages: shrunk ? 1 : 2,
            hasNextPage: !shrunk,
            hasPrevPage: false,
          ),
        );
      };

      final provider = SupplierProvider(service: service);
      addTearDown(provider.dispose);

      await provider.ensureLoaded();
      await provider.goToPage(2);
      expect(provider.pagination.page, 2);

      await provider.updateSupplier(
        21,
        const SupplierInput(
          name: 'Updated Name',
          phone: '0111234567',
          isActive: true,
        ),
      );
      expect(provider.pagination.page, 1);
      expect(provider.suppliers.single.name, 'Page 1 Supplier');
    });

    test(
        'isMutating blocks overlapping create calls and formats ROUTE_NOT_FOUND cleanly',
        () async {
      final service = _FakeSupplierService();
      final pending = Completer<SupplierModel>();
      service.onCreateSupplier = (_) => pending.future;

      final provider = SupplierProvider(service: service);
      addTearDown(provider.dispose);
      await provider.ensureLoaded();

      const input = SupplierInput(name: 'New Vendor', phone: '0112223344');
      final first = provider.createSupplier(input);
      expect(provider.isMutating, isTrue);

      await expectLater(
        provider.createSupplier(input),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'MUTATION_IN_PROGRESS'),
        ),
      );

      pending.completeError(
        const ApiException(
          code: 'DUPLICATE_ENTRY',
          message: 'Supplier already exists.',
          statusCode: 409,
        ),
      );
      await expectLater(
        first,
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'DUPLICATE_ENTRY'),
        ),
      );
      expect(provider.isMutating, isFalse);
      expect(provider.suppliers.single.name, 'Hemas Pharmaceuticals');

      service.onFetchSuppliers = (_) async {
        throw const ApiException(
          code: 'ROUTE_NOT_FOUND',
          message: 'Route GET /api/suppliers not found',
          statusCode: 404,
        );
      };
      await provider.refresh();
      expect(
        provider.errorMessage,
        contains('/api/suppliers'),
      );
    });

    test(
        'reset cancels pending search debounce, clears both directory & selector caches, and discards in-flight selector fetch',
        () async {
      final service = _FakeSupplierService();
      final provider = SupplierProvider(
        service: service,
        searchDebounce: const Duration(milliseconds: 50),
      );
      addTearDown(provider.dispose);

      await provider.ensureLoaded();
      await provider.ensureSelectableLoaded();
      expect(provider.suppliers, isNotEmpty);
      expect(provider.selectableSuppliers, isNotEmpty);

      final callsBeforeReset = service.fetchRequests.length;
      provider.setSearchQuery('pending');

      final slowSelector = Completer<PaginatedResponse<SupplierModel>>();
      service.onFetchSuppliers = (_) => slowSelector.future;
      final refreshSelectorFuture =
          provider.ensureSelectableLoaded(forceRefresh: true);

      provider.reset();

      slowSelector.complete(
        const PaginatedResponse(
          items: [
            SupplierModel(id: 99, name: 'Stale Post Logout', phone: '0110000000'),
          ],
          pagination: PaginationMeta.empty(),
        ),
      );
      await refreshSelectorFuture;
      await Future<void>.delayed(const Duration(milliseconds: 80));

      // Only the explicit forceRefresh call happened; debounced search was cancelled.
      expect(service.fetchRequests.length, callsBeforeReset + 1);
      expect(provider.hasLoadedOnce, isFalse);
      expect(provider.hasLoadedSelector, isFalse);
      expect(provider.suppliers, isEmpty);
      expect(provider.selectableSuppliers, isEmpty);
      expect(provider.searchQuery, isEmpty);
      expect(provider.errorMessage, isNull);
      expect(provider.selectorError, isNull);
    });
  });
}
