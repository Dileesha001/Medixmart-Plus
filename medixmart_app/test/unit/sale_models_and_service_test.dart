import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medixmart_app/models/api_exception.dart';
import 'package:medixmart_app/models/sale_model.dart';
import 'package:medixmart_app/providers/auth_provider.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/sale_service.dart';

class _MemStorage implements TokenStorage {
  final Map<String, String> _map;
  _MemStorage([Map<String, String>? initial])
      : _map = Map<String, String>.from(initial ?? const {});

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async => _map[key] = value;

  @override
  Future<void> delete(String key) async => _map.remove(key);
}

void main() {
  group('Sale Models', () {
    test('SaleSummaryModel.fromJson parses PostgreSQL string numerics and fallbacks',
        () {
      final split = SaleSummaryModel.fromJson({
        'id': 42,
        'invoice_number': 'INV-20261130-4821',
        'user_id': 1,
        'cashier_name': 'ravindu_admin',
        'customer_id': 14,
        'customer_name': 'Kamal Perera',
        'subtotal': '2990.00',
        'discount_amount': '240.00',
        'total_amount': '2750.00',
        'payment_type': 'split',
        'paid_amount': '1500.00',
        'credit_amount': '1250.00',
        'payment_status': 'partial',
        'created_at': '2026-11-30T04:12:00.000Z',
      });

      expect(split.id, 42);
      expect(split.invoiceNumber, 'INV-20261130-4821');
      expect(split.displayCashier, 'ravindu_admin');
      expect(split.displayCustomer, 'Kamal Perera');
      expect(split.displayCustomerWithId, 'Kamal Perera (#14)');
      expect(split.subtotal, 2990.0);
      expect(split.discountAmount, 240.0);
      expect(split.totalAmount, 2750.0);
      expect(split.paymentType, SalePaymentType.split);
      expect(split.paidAmount, 1500.0);
      expect(split.creditAmount, 1250.0);
      expect(split.paymentStatus, SalePaymentStatus.partial);

      final walkIn = SaleSummaryModel.fromJson({
        'id': 43,
        'invoice_number': 'INV-20261130-4822',
        'user_id': 2,
        'customer_id': null,
        'customer_name': null,
        'subtotal': 500,
        'discount_amount': 0,
        'total_amount': 500,
        'payment_type': 'cash',
        'paid_amount': 500,
        'credit_amount': 0,
        'payment_status': 'paid',
        'created_at': '2026-11-30T05:00:00.000Z',
      });
      expect(walkIn.displayCustomer, 'Walk-in Customer');
      expect(walkIn.displayCashier, 'Staff #2');
      expect(walkIn.paymentType, SalePaymentType.cash);
      expect(walkIn.paymentStatus, SalePaymentStatus.paid);
    });

    test('SaleLineItemModel formats medicine strength and FEFO batch expiry', () {
      final item = SaleLineItemModel.fromJson({
        'id': 101,
        'medicine_id': 7,
        'medicine_name': 'Amoxicillin',
        'strength': '500mg',
        'batch_id': 11,
        'batch_number': 'B-2026-11',
        'expiry_date': '2027-01-15T00:00:00.000Z',
        'quantity': 2,
        'unit_price': '620.00',
        'subtotal': '1240.00',
      });

      expect(item.displayMedicineName, 'Amoxicillin 500mg');
      expect(item.displayBatchNumber, 'B-2026-11');
      expect(item.formattedExpiryYearMonth, '2027-01');
      expect(item.quantity, 2);
      expect(item.unitPrice, 620.0);
      expect(item.subtotal, 1240.0);
    });

    test('PosCustomerSelection computes credit limit exposure and overflow', () {
      const customer = PosCustomerSelection(
        id: 14,
        name: 'Kamal Perera',
        currentBalance: 8500.0,
        creditLimit: 20000.0,
      );

      expect(customer.hasCreditProfile, isTrue);
      expect(customer.proposedBalance(1250.0), 9750.0);
      expect(customer.remainingCreditAfter(1250.0), 10250.0);
      expect(customer.exceedsLimit(1250.0), isFalse);
      expect(customer.usageRatio(1250.0), closeTo(0.4875, 0.001));

      expect(customer.exceedsLimit(12000.0), isTrue);
      expect(customer.usageRatio(12000.0), 1.0);
    });

    test('SalesHistoryKpiSummary aggregates revenue, settled, partial, and credit',
        () {
      final kpi = SalesHistoryKpiSummary.fromSales([
        SaleSummaryModel(
          id: 1,
          invoiceNumber: 'INV-1',
          userId: 1,
          subtotal: 2990,
          discountAmount: 240,
          totalAmount: 2750,
          paymentType: SalePaymentType.split,
          paidAmount: 1500,
          creditAmount: 1250,
          paymentStatus: SalePaymentStatus.partial,
          createdAt: DateTime(2026, 11, 30, 9, 42),
        ),
        SaleSummaryModel(
          id: 2,
          invoiceNumber: 'INV-2',
          userId: 1,
          subtotal: 2900,
          discountAmount: 0,
          totalAmount: 2900,
          paymentType: SalePaymentType.cash,
          paidAmount: 2900,
          creditAmount: 0,
          paymentStatus: SalePaymentStatus.paid,
          createdAt: DateTime(2026, 11, 30, 9, 18),
        ),
        SaleSummaryModel(
          id: 3,
          invoiceNumber: 'INV-3',
          userId: 2,
          subtotal: 5200,
          discountAmount: 0,
          totalAmount: 5200,
          paymentType: SalePaymentType.credit,
          paidAmount: 0,
          creditAmount: 5200,
          paymentStatus: SalePaymentStatus.unpaid,
          createdAt: DateTime(2026, 11, 30, 8, 30),
        ),
      ]);

      expect(kpi.totalRevenue, 10850.0);
      expect(kpi.totalBills, 3);
      expect(kpi.cashAndCardTotal, 2900.0);
      expect(kpi.settledInvoices, 1);
      expect(kpi.partialSplitBills, 1);
      expect(kpi.partialUpfrontTotal, 1500.0);
      expect(kpi.creditIssuedTotal, 6450.0);
      expect(kpi.creditTransactions, 2);
    });
  });

  group('SaleService HTTP Contract', () {
    test('createSale sends exact POST /api/sales JSON payload and parses response',
        () async {
      late http.Request captured;
      final client = ApiClient(
        baseUrlOverride: 'http://localhost:3000/api',
        tokenStorage: _MemStorage({'medixmart_jwt_token': 'test-jwt'}),
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'message': 'Sale transaction completed successfully.',
                'invoice_number': 'INV-20261130-4821',
                'sale': {
                  'id': 42,
                  'invoice_number': 'INV-20261130-4821',
                  'user_id': 1,
                  'customer_id': 14,
                  'subtotal': '2990.00',
                  'discount_amount': '240.00',
                  'total_amount': '2750.00',
                  'payment_type': 'split',
                  'paid_amount': '1500.00',
                  'credit_amount': '1250.00',
                  'payment_status': 'partial',
                  'created_at': '2026-11-30T04:12:00.000Z',
                },
                'items': [
                  {
                    'id': 101,
                    'sale_id': 42,
                    'medicine_id': 1,
                    'batch_id': 4,
                    'quantity': 2,
                    'unit_price': '450.00',
                    'subtotal': '900.00',
                  },
                ],
              },
            }),
            201,
          );
        }),
      );

      final service = SaleService(client);
      final result = await service.createSale(
        const CreateSaleRequest(
          customerId: 14,
          paymentType: SalePaymentType.split,
          paidAmount: 1500.0,
          discountAmount: 240.0,
          items: [
            CreateSaleItemRequest(medicineId: 1, quantity: 2, unitPrice: 450.0),
          ],
        ),
      );

      expect(captured.method, 'POST');
      expect(captured.url.path, '/api/sales');
      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(body['customer_id'], 14);
      expect(body['payment_type'], 'split');
      expect(body['paid_amount'], 1500.0);
      expect(body['discount_amount'], 240.0);
      expect((body['items'] as List).length, 1);

      expect(result.sale.id, 42);
      expect(result.sale.invoiceNumber, 'INV-20261130-4821');
      expect(result.items.length, 1);
      expect(result.items.first.batchId, 4);
    });

    test('fetchSales forwards payment_type, payment_status, date filters, and parses pagination',
        () async {
      late Uri capturedUri;
      final client = ApiClient(
        baseUrlOverride: 'http://localhost:3000/api',
        tokenStorage: _MemStorage({'medixmart_jwt_token': 'test-jwt'}),
        httpClient: MockClient((request) async {
          capturedUri = request.url;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {
                  'id': 42,
                  'invoice_number': 'INV-20261130-4821',
                  'user_id': 1,
                  'cashier_name': 'ravindu_admin',
                  'customer_id': 14,
                  'customer_name': 'Kamal Perera',
                  'subtotal': '2990.00',
                  'discount_amount': '240.00',
                  'total_amount': '2750.00',
                  'payment_type': 'split',
                  'paid_amount': '1500.00',
                  'credit_amount': '1250.00',
                  'payment_status': 'partial',
                  'created_at': '2026-11-30T04:12:00.000Z',
                },
              ],
              'meta': {
                'page': 2,
                'limit': 20,
                'total': 34,
                'totalPages': 2,
                'hasNext': false,
                'hasPrev': true,
              },
            }),
            200,
          );
        }),
      );

      final service = SaleService(client);
      final page = await service.fetchSales(
        page: 2,
        limit: 20,
        paymentType: SalePaymentType.split,
        paymentStatus: SalePaymentStatus.partial,
        dateFrom: DateTime(2026, 11, 1),
        dateTo: DateTime(2026, 11, 30),
      );

      expect(capturedUri.path, '/api/sales');
      expect(capturedUri.queryParameters['page'], '2');
      expect(capturedUri.queryParameters['payment_type'], 'split');
      expect(capturedUri.queryParameters['payment_status'], 'partial');
      expect(capturedUri.queryParameters['date_from'], isNotNull);
      expect(capturedUri.queryParameters['date_to'], isNotNull);
      expect(page.items.length, 1);
      expect(page.pagination.totalRecords, 34);
      expect(page.pagination.hasPrevPage, isTrue);
      expect(page.pagination.hasNextPage, isFalse);
    });

    test('createSale surfaces backend 400 rollback ApiException cleanly',
        () async {
      final client = ApiClient(
        baseUrlOverride: 'http://localhost:3000/api',
        tokenStorage: _MemStorage({'medixmart_jwt_token': 'test-jwt'}),
        httpClient: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'success': false,
              'error': {
                'code': 'INSUFFICIENT_STOCK',
                'message':
                    "Insufficient stock for 'Amoxicillin 500mg'. Available: 1, Requested: 4.",
              },
            }),
            400,
          );
        }),
      );

      final service = SaleService(client);
      await expectLater(
        service.createSale(
          const CreateSaleRequest(
            paymentType: SalePaymentType.cash,
            items: [CreateSaleItemRequest(medicineId: 2, quantity: 4)],
          ),
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.code, 'code', 'INSUFFICIENT_STOCK'),
        ),
      );
    });
  });
}
