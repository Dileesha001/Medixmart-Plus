import '../models/paginated_response.dart';
import '../models/supplier_model.dart';
import 'api_client.dart';

/// REST client for `/api/suppliers`.
class SupplierService {
  final ApiClient _apiClient;

  const SupplierService(this._apiClient);

  Future<PaginatedResponse<SupplierModel>> fetchSuppliers({
    String? search,
    String isActive = 'true',
    int page = 1,
    int limit = 20,
    String sortBy = 'name',
    String sortOrder = 'asc',
  }) async {
    final trimmedSearch = search?.trim();
    final body = await _apiClient.get(
      '/suppliers',
      queryParameters: {
        if (trimmedSearch != null && trimmedSearch.isNotEmpty)
          'search': trimmedSearch,
        'is_active': isActive,
        'page': page,
        'limit': limit,
        'sortBy': sortBy,
        'sortOrder': sortOrder,
      },
    );

    final rawList = body['data'] as List<dynamic>? ?? const [];
    final items = rawList
        .whereType<Map<String, dynamic>>()
        .map(SupplierModel.fromJson)
        .toList(growable: false);
    final pagination = PaginationMeta.fromMetaJson(
      body['meta'] as Map<String, dynamic>?,
      itemCount: items.length,
      defaultLimit: limit,
    );

    return PaginatedResponse<SupplierModel>(
      items: items,
      pagination: pagination,
    );
  }

  Future<SupplierModel> fetchSupplierById(int id) async {
    final body = await _apiClient.get('/suppliers/$id');
    return SupplierModel.fromJson(body['data'] as Map<String, dynamic>);
  }

  Future<SupplierModel> createSupplier(SupplierInput input) async {
    final body = await _apiClient.post('/suppliers', body: input.toJson());
    return SupplierModel.fromJson(body['data'] as Map<String, dynamic>);
  }

  Future<SupplierModel> updateSupplier(int id, SupplierInput input) async {
    final body = await _apiClient.put('/suppliers/$id', body: input.toJson());
    return SupplierModel.fromJson(body['data'] as Map<String, dynamic>);
  }
}
