import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medixmart_app/models/api_exception.dart';
import 'package:medixmart_app/models/supplier_model.dart';
import 'package:medixmart_app/providers/auth_provider.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/supplier_service.dart';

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
  group('SupplierModel & SupplierInput', () {
    test('SupplierModel.fromJson parses full supplier record and helpers', () {
      final supplier = SupplierModel.fromJson({
        'id': 7,
        'name': '  Hemas Pharmaceuticals (Pvt) Ltd  ',
        'contact_person': ' Dr. Nimal Perera ',
        'phone': ' +94 11 269 1234 ',
        'email': ' orders@hemaspharma.lk ',
        'address': ' No. 75 Braybrooke Place, Colombo 02 ',
        'is_active': true,
        'created_at': '2026-11-19T06:00:00.000Z',
        'updated_at': '2026-11-20T08:30:00.000Z',
      });

      expect(supplier.id, 7);
      expect(supplier.name, 'Hemas Pharmaceuticals (Pvt) Ltd');
      expect(supplier.contactPerson, 'Dr. Nimal Perera');
      expect(supplier.phone, '+94 11 269 1234');
      expect(supplier.email, 'orders@hemaspharma.lk');
      expect(supplier.address, 'No. 75 Braybrooke Place, Colombo 02');
      expect(supplier.isActive, isTrue);
      expect(supplier.hasContactPerson, isTrue);
      expect(supplier.hasEmail, isTrue);
      expect(supplier.hasAddress, isTrue);
      expect(
        supplier.primaryContactSummary,
        '+94 11 269 1234 · orders@hemaspharma.lk',
      );
      expect(
        supplier.selectorSubtitle,
        'Dr. Nimal Perera · +94 11 269 1234',
      );
      expect(supplier.createdAt, isNotNull);
      expect(supplier.updatedAt, isNotNull);
    });

    test('SupplierModel.fromJson handles string IDs, blank optionals, and copyWith',
        () {
      final supplier = SupplierModel.fromJson({
        'id': '12',
        'name': 'State Pharmaceuticals Corp',
        'contact_person': '   ',
        'phone': '0112320356',
        'email': '',
        'address': null,
        'is_active': false,
      });

      expect(supplier.id, 12);
      expect(supplier.contactPerson, isNull);
      expect(supplier.email, isNull);
      expect(supplier.address, isNull);
      expect(supplier.isActive, isFalse);
      expect(supplier.hasContactPerson, isFalse);
      expect(supplier.hasEmail, isFalse);
      expect(supplier.hasAddress, isFalse);
      expect(supplier.primaryContactSummary, '0112320356');
      expect(supplier.selectorSubtitle, '0112320356');

      final updated = supplier.copyWith(
        name: 'SPC Lanka',
        isActive: true,
      );
      expect(updated.id, 12);
      expect(updated.name, 'SPC Lanka');
      expect(updated.isActive, isTrue);
      expect(updated.phone, '0112320356');
    });

    test('SupplierInput.toJson trims values, converts blank optionals to null, and conditionally includes is_active',
        () {
      const createInput = SupplierInput(
        name: '  Sunshine Healthcare  ',
        contactPerson: '   ',
        phone: ' +94 11 470 2400 ',
        email: '',
        address: '  Colombo 02  ',
      );

      expect(createInput.toJson(), {
        'name': 'Sunshine Healthcare',
        'contact_person': null,
        'phone': '+94 11 470 2400',
        'email': null,
        'address': 'Colombo 02',
      });

      const existing = SupplierModel(
        id: 4,
        name: 'George Steuart Health',
        contactPerson: 'Kasun Silva',
        phone: '0112326411',
        email: 'sales@gsh.lk',
        address: 'Colombo 03',
        isActive: true,
      );
      final deactivateInput = SupplierInput.fromSupplier(
        existing,
        isActive: false,
      );
      expect(deactivateInput.toJson(), {
        'name': 'George Steuart Health',
        'contact_person': 'Kasun Silva',
        'phone': '0112326411',
        'email': 'sales@gsh.lk',
        'address': 'Colombo 03',
        'is_active': false,
      });
    });
  });

  group('SupplierService', () {
    test(
        'fetchSuppliers sends standard query parameters, attaches Bearer JWT, and parses PaginatedResponse',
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
                  'id': 1,
                  'name': 'Hemas Pharmaceuticals',
                  'contact_person': 'Dr. Nimal Perera',
                  'phone': '+94 11 269 1234',
                  'email': 'orders@hemaspharma.lk',
                  'address': 'Colombo 02',
                  'is_active': true,
                },
              ],
              'meta': {
                'page': 2,
                'limit': 15,
                'totalRecords': 24,
                'totalPages': 2,
                'hasNextPage': false,
                'hasPrevPage': true,
              },
            }),
            200,
          );
        }),
        tokenStorage: _MemStorage({AuthProvider.tokenStorageKey: 'secret-jwt'}),
        baseUrlOverride: 'http://127.0.0.1:3000/api',
      );

      final service = SupplierService(apiClient);
      final result = await service.fetchSuppliers(
        search: '  hemas ',
        isActive: 'all',
        page: 2,
        limit: 15,
        sortBy: 'created_at',
        sortOrder: 'desc',
      );

      expect(captured.method, 'GET');
      expect(captured.url.path, '/api/suppliers');
      expect(captured.headers['Authorization'], 'Bearer secret-jwt');
      expect(captured.url.queryParameters, {
        'search': 'hemas',
        'is_active': 'all',
        'page': '2',
        'limit': '15',
        'sortBy': 'created_at',
        'sortOrder': 'desc',
      });
      expect(result.items.length, 1);
      expect(result.items.first.name, 'Hemas Pharmaceuticals');
      expect(result.pagination.totalRecords, 24);
      expect(result.pagination.totalPages, 2);
      expect(result.pagination.hasPrevPage, isTrue);
      expect(result.pagination.hasNextPage, isFalse);
    });

    test('fetchSuppliers supports non-paginated array response without meta',
        () async {
      final apiClient = ApiClient(
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {
                  'id': 1,
                  'name': 'Supplier A',
                  'phone': '0112223344',
                  'is_active': true,
                },
                {
                  'id': 2,
                  'name': 'Supplier B',
                  'phone': '0115556677',
                  'is_active': true,
                },
              ],
            }),
            200,
          );
        }),
        tokenStorage: _MemStorage({AuthProvider.tokenStorageKey: 'jwt'}),
        baseUrlOverride: 'http://127.0.0.1:3000/api',
      );

      final service = SupplierService(apiClient);
      final result = await service.fetchSuppliers();

      expect(result.items.length, 2);
      expect(result.pagination.totalRecords, 2);
      expect(result.pagination.page, 1);
      expect(result.pagination.totalPages, 1);
    });

    test(
        'fetchSupplierById, createSupplier, and updateSupplier hit exact REST endpoints and HTTP methods',
        () async {
      final calls = <String>[];
      final apiClient = ApiClient(
        httpClient: MockClient((request) async {
          calls.add('${request.method} ${request.url.path} ${request.body}');
          if (request.method == 'GET' && request.url.path == '/api/suppliers/5') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'id': 5,
                  'name': 'Hemas Pharmaceuticals',
                  'phone': '+94 11 269 1234',
                  'is_active': true,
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
                'name': 'Sunshine Healthcare',
                'contact_person': 'Anura Bandara',
                'phone': '+94 11 470 2400',
                'email': 'info@sunshine.lk',
                'address': 'Colombo 02',
                'is_active': request.method == 'PUT' ? false : true,
              },
            }),
            request.method == 'POST' ? 201 : 200,
          );
        }),
        tokenStorage: _MemStorage({AuthProvider.tokenStorageKey: 'jwt'}),
        baseUrlOverride: 'http://127.0.0.1:3000/api',
      );

      final service = SupplierService(apiClient);
      final fetched = await service.fetchSupplierById(5);
      expect(fetched.id, 5);

      const createInput = SupplierInput(
        name: 'Sunshine Healthcare',
        contactPerson: 'Anura Bandara',
        phone: '+94 11 470 2400',
        email: 'info@sunshine.lk',
        address: 'Colombo 02',
      );
      final created = await service.createSupplier(createInput);
      expect(created.id, 5);
      expect(created.isActive, isTrue);

      final updated = await service.updateSupplier(
        5,
        SupplierInput.fromSupplier(created, isActive: false),
      );
      expect(updated.isActive, isFalse);

      expect(calls[0], startsWith('GET /api/suppliers/5'));
      expect(calls[1], startsWith('POST /api/suppliers '));
      expect(calls[2], startsWith('PUT /api/suppliers/5 '));
      expect(calls[2], contains('"is_active":false'));
    });

    test(
        'propagates 409 DUPLICATE_ENTRY, 422 VALIDATION_ERROR field details, and 401 session revocation',
        () async {
      String? revokedMessage;
      final storage = _MemStorage({AuthProvider.tokenStorageKey: 'expired-jwt'});
      var mode = 'duplicate';

      final apiClient = ApiClient(
        httpClient: MockClient((request) async {
          if (mode == 'duplicate') {
            return http.Response(
              jsonEncode({
                'success': false,
                'error': {
                  'code': 'DUPLICATE_ENTRY',
                  'message': 'A supplier with this name already exists.',
                },
              }),
              409,
            );
          }
          if (mode == 'validation') {
            return http.Response(
              jsonEncode({
                'success': false,
                'error': {
                  'code': 'VALIDATION_ERROR',
                  'message': 'Validation failed.',
                  'details': [
                    {'field': 'phone', 'message': 'Invalid Sri Lankan phone.'},
                    {'field': 'email', 'message': 'Email format is invalid.'},
                  ],
                },
              }),
              422,
            );
          }
          return http.Response(
            jsonEncode({
              'success': false,
              'error': {
                'code': 'AUTH_EXPIRED_TOKEN',
                'message': 'Session expired. Please sign in again.',
              },
            }),
            401,
          );
        }),
        tokenStorage: storage,
        baseUrlOverride: 'http://127.0.0.1:3000/api',
        onSessionRevoked: (msg) => revokedMessage = msg,
      );

      final service = SupplierService(apiClient);
      const input = SupplierInput(name: 'Dup', phone: '0112223344');

      await expectLater(
        service.createSupplier(input),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 409)
              .having((e) => e.isDuplicate, 'isDuplicate', isTrue),
        ),
      );

      mode = 'validation';
      await expectLater(
        service.createSupplier(input),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 422)
              .having(
                (e) => e.fieldError('phone'),
                'phone',
                'Invalid Sri Lankan phone.',
              )
              .having(
                (e) => e.fieldError('email'),
                'email',
                'Email format is invalid.',
              ),
        ),
      );

      mode = 'expired';
      await expectLater(
        service.fetchSuppliers(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.isSessionRevoked, 'isSessionRevoked', isTrue),
        ),
      );
      expect(revokedMessage, 'Session expired. Please sign in again.');
      expect(await storage.read(AuthProvider.tokenStorageKey), isNull);
    });
  });
}
