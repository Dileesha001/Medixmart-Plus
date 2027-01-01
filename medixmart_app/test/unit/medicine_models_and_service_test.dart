import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medixmart_app/models/category_model.dart';
import 'package:medixmart_app/models/medicine_model.dart';
import 'package:medixmart_app/models/paginated_response.dart';
import 'package:medixmart_app/providers/auth_provider.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/medicine_service.dart';
import 'package:medixmart_app/utils/formatters.dart';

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
  group('Models & Formatters', () {
    test('CategoryModel.fromJson parses category payload', () {
      final cat = CategoryModel.fromJson({
        'id': 3,
        'name': 'Antibiotics',
        'description': 'Prescription antibacterial medicines',
        'created_at': '2026-11-19T06:00:00.000Z',
      });

      expect(cat.id, 3);
      expect(cat.name, 'Antibiotics');
      expect(cat.description, 'Prescription antibacterial medicines');
      expect(cat.createdAt, isNotNull);
    });

    test(
        'MedicineModel.fromJson parses PostgreSQL NUMERIC strings and numeric values plus optional available_stock',
        () {
      final fromStrings = MedicineModel.fromJson({
        'id': 5,
        'category_id': 1,
        'category_name': 'Analgesics',
        'name': 'Panadol ActiFast',
        'generic_name': 'Paracetamol',
        'brand': 'GSK',
        'dosage_form': 'Tablet',
        'strength': '500mg',
        'selling_price': '25.00',
        'cost_price': '18.50',
        'reorder_level': 20,
        'is_active': true,
        'created_at': '2026-11-19T06:00:00.000Z',
        'updated_at': '2026-11-19T06:00:00.000Z',
      });

      expect(fromStrings.sellingPrice, 25.0);
      expect(fromStrings.costPrice, 18.5);
      expect(fromStrings.reorderLevel, 20);
      expect(fromStrings.isActive, isTrue);
      expect(fromStrings.availableStock, isNull);

      final fromNums = MedicineModel.fromJson({
        'id': 6,
        'category_id': 2,
        'name': 'Amoxil',
        'dosage_form': 'Capsule',
        'selling_price': 45,
        'cost_price': 32.25,
        'reorder_level': '15',
        'is_active': false,
        'available_stock': 40,
      });

      expect(fromNums.sellingPrice, 45.0);
      expect(fromNums.costPrice, 32.25);
      expect(fromNums.reorderLevel, 15);
      expect(fromNums.isActive, isFalse);
      expect(fromNums.availableStock, 40);
    });

    test(
        'MedicineModel.evaluateStock classifies all 7 stock/FEFO states and computes unitMargin/marginPercent safely',
        () {
      final now = DateTime(2026, 12, 31);

      const inactive = MedicineModel(
        id: 1,
        categoryId: 1,
        name: 'Ranitidine 150mg',
        sellingPrice: 180,
        costPrice: 120,
        reorderLevel: 10,
        isActive: false,
        availableStock: 0,
      );
      expect(inactive.evaluateStock(now: now).state, MedicineStockState.inactive);
      expect(inactive.evaluateStock(now: now).badgeLabel, 'Inactive');
      expect(inactive.unitMargin, 60.0);
      expect(inactive.marginPercent, closeTo(33.33, 0.05));

      final expiredFlag = MedicineModel(
        id: 2,
        categoryId: 1,
        name: 'Cetirizine 10mg',
        sellingPrice: 95,
        costPrice: 60,
        reorderLevel: 10,
        availableStock: 0,
        earliestBatchNumber: 'B-2026-014',
        earliestExpiryDate: DateTime(2026, 9, 12),
        isExpiredHold: true,
      );
      final expiredSummary = expiredFlag.evaluateStock(now: now);
      expect(expiredSummary.state, MedicineStockState.expiredHold);
      expect(expiredSummary.badgeLabel, 'Expired');
      expect(expiredSummary.detailBadgeLabel, 'Expired Hold');
      expect(expiredSummary.isUrgentRow, isTrue);
      expect(expiredSummary.hasOperationalAlert, isTrue);

      const unknownStock = MedicineModel(
        id: 3,
        categoryId: 1,
        name: 'Legacy Med',
        sellingPrice: 0,
        costPrice: 0,
        reorderLevel: 10,
        availableStock: null,
      );
      final unknownSummary = unknownStock.evaluateStock(now: now);
      expect(unknownSummary.state, MedicineStockState.stockUnknown);
      expect(unknownSummary.badgeLabel, 'Active');
      expect(unknownSummary.hasOperationalAlert, isFalse);
      expect(unknownStock.marginPercent, isNull);

      const outOfStock = MedicineModel(
        id: 4,
        categoryId: 1,
        name: 'Zinc Syrup',
        sellingPrice: 200,
        costPrice: 150,
        reorderLevel: 10,
        availableStock: 0,
      );
      expect(outOfStock.evaluateStock(now: now).state, MedicineStockState.outOfStock);
      expect(outOfStock.evaluateStock(now: now).badgeLabel, 'Out of Stock');

      final lowStock = MedicineModel(
        id: 5,
        categoryId: 2,
        name: 'Amoxicillin 250mg Cap',
        sellingPrice: 450,
        costPrice: 320,
        reorderLevel: 15,
        availableStock: 4,
        earliestBatchNumber: 'B-2026-088',
        earliestExpiryDate: DateTime(2027, 3, 18),
      );
      final lowSummary = lowStock.evaluateStock(now: now);
      expect(lowSummary.state, MedicineStockState.lowStock);
      expect(lowSummary.badgeLabel, 'Low Stock');
      expect(lowSummary.isUrgentRow, isTrue);
      expect(lowSummary.isExpiringWithinReturnWindow, isTrue);
      expect(lowSummary.daysUntilExpiry, 77);
      expect(lowStock.unitMargin, 130.0);
      expect(lowStock.marginPercent, closeTo(28.89, 0.05));

      final expiringSoon = MedicineModel(
        id: 6,
        categoryId: 2,
        name: 'Losartan 50mg',
        sellingPrice: 310,
        costPrice: 225,
        reorderLevel: 20,
        availableStock: 30,
        earliestBatchNumber: 'B-2026-061',
        earliestExpiryDate: DateTime(2027, 4, 15),
      );
      final expSummary = expiringSoon.evaluateStock(now: now);
      expect(expSummary.state, MedicineStockState.expiringSoon);
      expect(expSummary.badgeLabel, 'Expiring 7M');
      expect(expSummary.isUrgentRow, isFalse);

      final healthy = MedicineModel(
        id: 7,
        categoryId: 1,
        name: 'Paracetamol BP 500mg',
        sellingPrice: 120,
        costPrice: 85,
        reorderLevel: 20,
        availableStock: 140,
        earliestBatchNumber: 'B-2026-102',
        earliestExpiryDate: DateTime(2027, 11, 20),
      );
      final healthySummary = healthy.evaluateStock(now: now);
      expect(healthySummary.state, MedicineStockState.inStock);
      expect(healthySummary.badgeLabel, 'In Stock');
      expect(healthySummary.hasOperationalAlert, isFalse);
    });

    test(
        'addCalendarMonthsClamped and evaluateStock clamp month-end and leap-year expiry boundaries like PostgreSQL INTERVAL',
        () {
      // Direct calendar-month clamping checks
      expect(
        MedicineModel.addCalendarMonthsClamped(DateTime(2026, 7, 31), 7),
        DateTime(2027, 2, 28),
      );
      expect(
        MedicineModel.addCalendarMonthsClamped(DateTime(2027, 7, 31), 7),
        DateTime(2028, 2, 29),
      );
      expect(
        MedicineModel.addCalendarMonthsClamped(DateTime(2026, 3, 31), 6),
        DateTime(2026, 9, 30),
      );
      expect(
        MedicineModel.addCalendarMonthsClamped(DateTime(2028, 2, 29), 7),
        DateTime(2028, 9, 29),
      );
      expect(
        MedicineModel.addCalendarMonthsClamped(DateTime(2026, 8, 31), 7),
        DateTime(2027, 3, 31),
      );

      MedicineModel medExpiringOn(DateTime expiry) => MedicineModel(
            id: 99,
            categoryId: 1,
            name: 'Boundary Test Med',
            sellingPrice: 100,
            costPrice: 70,
            reorderLevel: 10,
            availableStock: 50,
            earliestBatchNumber: 'B-BOUND',
            earliestExpiryDate: expiry,
          );

      // Non-leap year month-end: 2026-07-31 + 7 months => cutoff 2027-02-28
      final nonLeapNow = DateTime(2026, 7, 31, 14, 30);
      final nonLeapCutoff =
          medExpiringOn(DateTime(2027, 2, 28)).evaluateStock(now: nonLeapNow);
      expect(nonLeapCutoff.state, MedicineStockState.expiringSoon);
      expect(nonLeapCutoff.isExpiringWithinReturnWindow, isTrue);

      final nonLeapDayAfter =
          medExpiringOn(DateTime(2027, 3, 1)).evaluateStock(now: nonLeapNow);
      expect(nonLeapDayAfter.state, MedicineStockState.inStock);
      expect(nonLeapDayAfter.isExpiringWithinReturnWindow, isFalse);

      // Leap year month-end: 2027-07-31 + 7 months => cutoff 2028-02-29
      final leapNow = DateTime(2027, 7, 31, 9, 0);
      final leapCutoff =
          medExpiringOn(DateTime(2028, 2, 29)).evaluateStock(now: leapNow);
      expect(leapCutoff.state, MedicineStockState.expiringSoon);
      expect(leapCutoff.isExpiringWithinReturnWindow, isTrue);

      final leapDayAfter =
          medExpiringOn(DateTime(2028, 3, 1)).evaluateStock(now: leapNow);
      expect(leapDayAfter.state, MedicineStockState.inStock);
      expect(leapDayAfter.isExpiringWithinReturnWindow, isFalse);

      // 31-day -> 30-day month clamp: 2026-03-31 + 6 months => cutoff 2026-09-30
      final thirtyDayNow = DateTime(2026, 3, 31);
      final thirtyDayCutoff = medExpiringOn(DateTime(2026, 9, 30))
          .evaluateStock(now: thirtyDayNow, expiryWindowMonths: 6);
      expect(thirtyDayCutoff.state, MedicineStockState.expiringSoon);
      expect(thirtyDayCutoff.isExpiringWithinReturnWindow, isTrue);

      final thirtyDayAfter = medExpiringOn(DateTime(2026, 10, 1))
          .evaluateStock(now: thirtyDayNow, expiryWindowMonths: 6);
      expect(thirtyDayAfter.state, MedicineStockState.inStock);
      expect(thirtyDayAfter.isExpiringWithinReturnWindow, isFalse);

      // Leap-day origin: 2028-02-29 + 7 months => cutoff 2028-09-29
      final leapDayOrigin = DateTime(2028, 2, 29);
      final leapOriginCutoff = medExpiringOn(DateTime(2028, 9, 29))
          .evaluateStock(now: leapDayOrigin);
      expect(leapOriginCutoff.state, MedicineStockState.expiringSoon);

      final leapOriginDayAfter = medExpiringOn(DateTime(2028, 9, 30))
          .evaluateStock(now: leapDayOrigin);
      expect(leapOriginDayAfter.state, MedicineStockState.inStock);
    });

    test('MedicineInput.toJson trims strings and converts empty optionals to null',
        () {
      const input = MedicineInput(
        categoryId: 2,
        name: '  Amoxil  ',
        genericName: '   ',
        brand: ' GSK ',
        dosageForm: 'Capsule',
        strength: '',
        sellingPrice: 45.5,
        costPrice: 30,
        reorderLevel: 25,
      );

      expect(input.toJson(), {
        'category_id': 2,
        'name': 'Amoxil',
        'generic_name': null,
        'brand': 'GSK',
        'dosage_form': 'Capsule',
        'strength': null,
        'selling_price': 45.5,
        'cost_price': 30.0,
        'reorder_level': 25,
      });
    });

    test(
        'PaginationMeta.fromMetaJson parses flat backend meta and falls back to nested meta.pagination',
        () {
      final flat = PaginationMeta.fromMetaJson(
        {
          'page': 2,
          'limit': 20,
          'totalRecords': 45,
          'totalPages': 3,
          'hasNextPage': true,
          'hasPrevPage': true,
        },
        itemCount: 20,
      );
      expect(flat.page, 2);
      expect(flat.limit, 20);
      expect(flat.totalRecords, 45);
      expect(flat.totalPages, 3);
      expect(flat.hasNextPage, isTrue);
      expect(flat.hasPrevPage, isTrue);

      final nested = PaginationMeta.fromMetaJson(
        {
          'pagination': {
            'page': 1,
            'limit': 10,
            'total': 12,
            'totalPages': 2,
            'hasNext': true,
            'hasPrev': false,
          },
        },
        itemCount: 10,
      );
      expect(nested.page, 1);
      expect(nested.limit, 10);
      expect(nested.totalRecords, 12);
      expect(nested.totalPages, 2);
      expect(nested.hasNextPage, isTrue);
      expect(nested.hasPrevPage, isFalse);
    });

    test('MmFormatters.currencyLkr formats Sri Lankan rupee amounts with thousand separators',
        () {
      expect(MmFormatters.currencyLkr(0), 'Rs. 0.00');
      expect(MmFormatters.currencyLkr(25.5), 'Rs. 25.50');
      expect(MmFormatters.currencyLkr(48750), 'Rs. 48,750.00');
      expect(MmFormatters.currencyLkr(1234567.89), 'Rs. 1,234,567.89');
      expect(MmFormatters.currencyLkr(-1500.5), '-Rs. 1,500.50');
    });
  });

  group('MedicineService', () {
    test(
        'fetchMedicines sends camelCase sortBy/sortOrder, is_active, search, category_id, page, limit and parses PaginatedResponse',
        () async {
      late http.Request captured;
      final apiClient = ApiClient(
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {
                  'id': 5,
                  'category_id': 1,
                  'category_name': 'Analgesics',
                  'name': 'Panadol',
                  'dosage_form': 'Tablet',
                  'strength': '500mg',
                  'selling_price': '25.00',
                  'cost_price': '18.50',
                  'reorder_level': 20,
                  'is_active': true,
                },
              ],
              'meta': {
                'page': 2,
                'limit': 15,
                'totalRecords': 31,
                'totalPages': 3,
                'hasNextPage': true,
                'hasPrevPage': true,
              },
            }),
            200,
          );
        }),
        tokenStorage: _MemStorage({AuthProvider.tokenStorageKey: 'jwt'}),
        baseUrlOverride: 'http://127.0.0.1:3000/api',
      );

      final service = MedicineService(apiClient);
      final result = await service.fetchMedicines(
        search: '  para ',
        categoryId: 1,
        isActive: 'all',
        page: 2,
        limit: 15,
        sortBy: 'selling_price',
        sortOrder: 'desc',
      );

      expect(captured.method, 'GET');
      expect(captured.url.path, '/api/medicines');
      expect(captured.url.queryParameters, {
        'search': 'para',
        'category_id': '1',
        'is_active': 'all',
        'page': '2',
        'limit': '15',
        'sortBy': 'selling_price',
        'sortOrder': 'desc',
      });
      expect(result.items.length, 1);
      expect(result.items.first.name, 'Panadol');
      expect(result.pagination.totalRecords, 31);
      expect(result.pagination.hasNextPage, isTrue);
    });

    test(
        'fetchCategories, createCategory, createMedicine, updateMedicine, deactivateMedicine, and reactivateMedicine hit exact REST paths and HTTP methods',
        () async {
      final calls = <String>[];
      final apiClient = ApiClient(
        httpClient: MockClient((request) async {
          calls.add('${request.method} ${request.url.path} ${request.body}');
          if (request.method == 'GET' && request.url.path == '/api/categories') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': [
                  {'id': 1, 'name': 'Analgesics', 'description': 'Pain relief'},
                ],
              }),
              200,
            );
          }
          if (request.method == 'POST' && request.url.path == '/api/categories') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {'id': 2, 'name': 'Vitamins', 'description': 'OTC'},
              }),
              201,
            );
          }
          if (request.method == 'PATCH' &&
              request.url.path == '/api/medicines/5/deactivate') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'medicine': {'id': 5, 'name': 'Panadol', 'is_active': false},
                  'message': 'Deactivated',
                },
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'id': 5,
                'category_id': 2,
                'name': 'Amoxil',
                'dosage_form': 'Capsule',
                'selling_price': '45.00',
                'cost_price': '30.00',
                'reorder_level': 10,
                'is_active': true,
              },
            }),
            request.method == 'POST' ? 201 : 200,
          );
        }),
        tokenStorage: _MemStorage({AuthProvider.tokenStorageKey: 'jwt'}),
        baseUrlOverride: 'http://127.0.0.1:3000/api',
      );

      final service = MedicineService(apiClient);
      final cats = await service.fetchCategories();
      expect(cats.single.name, 'Analgesics');

      final newCat =
          await service.createCategory(name: 'Vitamins', description: 'OTC');
      expect(newCat.id, 2);

      const input = MedicineInput(
        categoryId: 2,
        name: 'Amoxil',
        dosageForm: 'Capsule',
        sellingPrice: 45,
        costPrice: 30,
        reorderLevel: 10,
      );
      final created = await service.createMedicine(input);
      expect(created.id, 5);

      final updated = await service.updateMedicine(5, input);
      expect(updated.id, 5);

      await service.deactivateMedicine(5);
      final reactivated = await service.reactivateMedicine(5);
      expect(reactivated.isActive, isTrue);

      expect(calls[0], startsWith('GET /api/categories'));
      expect(calls[1], startsWith('POST /api/categories'));
      expect(calls[2], startsWith('POST /api/medicines '));
      expect(calls[3], startsWith('PUT /api/medicines/5 '));
      expect(calls[4], startsWith('PATCH /api/medicines/5/deactivate'));
      expect(calls[5], 'PUT /api/medicines/5 {"is_active":true}');
    });
  });
}
