import '../utils/formatters.dart';
import 'api_client.dart';

class BatchService {
  const BatchService(this.client);
  final ApiClient client;

  Future<int> receive({
    required int medicineId,
    required int supplierId,
    required String batchNumber,
    required int quantity,
    required String purchasePrice,
    required String sellingPrice,
    required DateTime received,
    required DateTime expiry,
  }) async {
    final response = await client.post('/batches', body: {
      'medicine_id': medicineId,
      'supplier_id': supplierId,
      'batch_number': batchNumber,
      'initial_quantity': quantity,
      'purchase_price': purchasePrice,
      'selling_price': sellingPrice,
      'received_date': MmFormatters.isoDate(received),
      'expiry_date': MmFormatters.isoDate(expiry),
    });
    final data = response['data'];
    if (data is! Map || data['id'] is! int) {
      throw const FormatException('Missing batch ID');
    }
    return data['id'] as int;
  }
}
