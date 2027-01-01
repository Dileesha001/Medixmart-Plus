import '../models/api_exception.dart';
import 'api_client.dart';

class ReportData {
  final List<Map<String, dynamic>> rows;
  final Map<String, dynamic> totals;

  const ReportData({required this.rows, required this.totals});

  factory ReportData.fromResponse(Map<String, dynamic> response) {
    final data = response['data'];
    if (data is! Map<String, dynamic> ||
        data['rows'] is! List ||
        data['totals'] is! Map<String, dynamic>) {
      throw const ApiException(
        code: 'INVALID_RESPONSE',
        message: 'Invalid report response from pharmacy server.',
        statusCode: 200,
      );
    }
    final rawRows = data['rows'] as List;
    if (rawRows.any((row) => row is! Map<String, dynamic>)) {
      throw const ApiException(
        code: 'INVALID_RESPONSE',
        message: 'Invalid report rows from pharmacy server.',
        statusCode: 200,
      );
    }
    return ReportData(
      rows: List.unmodifiable(rawRows.cast<Map<String, dynamic>>()
          .map((row) => Map<String, dynamic>.unmodifiable(row))),
      totals: Map<String, dynamic>.unmodifiable(
        data['totals'] as Map<String, dynamic>,
      ),
    );
  }
}

class ReportService {
  final ApiClient _client;
  const ReportService(this._client);

  static String dateString(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  Future<ReportData> sales(DateTime from, DateTime to) async {
    final start = DateTime.utc(from.year, from.month, from.day);
    final end = DateTime.utc(to.year, to.month, to.day);
    final days = end.difference(start).inDays;
    if (days < 0 || days > 366) {
      throw const ApiException(
        code: 'VALIDATION_ERROR',
        message: 'Choose a valid date range of up to 367 inclusive days.',
        statusCode: 400,
      );
    }
    return ReportData.fromResponse(await _client.get(
      '/reports/sales',
      queryParameters: {'from': dateString(from), 'to': dateString(to)},
    ));
  }

  Future<ReportData> stock() async =>
      ReportData.fromResponse(await _client.get('/reports/stock'));
}
