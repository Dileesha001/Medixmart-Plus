import '../models/paginated_response.dart';
import '../models/sale_model.dart';
import 'api_client.dart';

/// REST client for `/api/sales` POS checkout and sales history endpoints.
class SaleService {
  final ApiClient _apiClient;

  const SaleService(this._apiClient);

  /// Executes an atomic FEFO checkout transaction (`POST /api/sales`).
  Future<SaleDetailModel> createSale(CreateSaleRequest request) async {
    final body = await _apiClient.post(
      '/sales',
      body: request.toJson(),
    );
    final data = body['data'] as Map<String, dynamic>? ?? const {};
    return SaleDetailModel.fromJson(data);
  }

  /// Fetches paginated sales history (`GET /api/sales`).
  Future<PaginatedResponse<SaleSummaryModel>> fetchSales({
    int page = 1,
    int limit = 20,
    int? customerId,
    SalePaymentType? paymentType,
    SalePaymentStatus? paymentStatus,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) async {
    final body = await _apiClient.get(
      '/sales',
      queryParameters: {
        'page': page,
        'limit': limit,
        if (customerId != null) 'customer_id': customerId,
        if (paymentType != null) 'payment_type': paymentType.apiValue,
        if (paymentStatus != null) 'payment_status': paymentStatus.apiValue,
        if (dateFrom != null) 'date_from': _startOfDayIso(dateFrom),
        if (dateTo != null) 'date_to': _endOfDayIso(dateTo),
      },
    );

    final rawList = body['data'] as List<dynamic>? ?? const [];
    final items = rawList
        .whereType<Map<String, dynamic>>()
        .map(SaleSummaryModel.fromJson)
        .toList(growable: false);
    final pagination = PaginationMeta.fromMetaJson(
      body['meta'] as Map<String, dynamic>?,
      itemCount: items.length,
      defaultLimit: limit,
    );

    return PaginatedResponse<SaleSummaryModel>(
      items: items,
      pagination: pagination,
    );
  }

  /// Fetches enriched sale header + FEFO batch line items (`GET /api/sales/:id`).
  Future<SaleDetailModel> fetchSaleById(int saleId) async {
    final body = await _apiClient.get('/sales/$saleId');
    final data = body['data'] as Map<String, dynamic>? ?? const {};
    return SaleDetailModel.fromJson(data);
  }

  static String _startOfDayIso(DateTime dt) {
    final start = DateTime(dt.year, dt.month, dt.day, 0, 0, 0);
    return start.toUtc().toIso8601String();
  }

  static String _endOfDayIso(DateTime dt) {
    final end = DateTime(dt.year, dt.month, dt.day, 23, 59, 59, 999);
    return end.toUtc().toIso8601String();
  }
}
