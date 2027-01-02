import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medixmart_app/config/app_theme.dart';
import 'package:medixmart_app/main.dart';
import 'package:medixmart_app/models/category_model.dart';
import 'package:medixmart_app/models/medicine_model.dart';
import 'package:medixmart_app/models/paginated_response.dart';
import 'package:medixmart_app/models/user_model.dart';
import 'package:medixmart_app/providers/auth_provider.dart';
import 'package:medixmart_app/providers/dashboard_provider.dart';
import 'package:medixmart_app/providers/medicine_provider.dart';
import 'package:medixmart_app/screens/medicines/medicines_screen.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/auth_service.dart';
import 'package:medixmart_app/services/medicine_service.dart';
import 'package:provider/provider.dart';

class _TestTokenStorage implements TokenStorage {
  final Map<String, String> store;
  _TestTokenStorage([Map<String, String>? initial])
      : store = Map<String, String>.from(initial ?? const {});

  @override
  Future<String?> read(String key) async => store[key];

  @override
  Future<void> write(String key, String value) async => store[key] = value;

  @override
  Future<void> delete(String key) async => store.remove(key);
}

class _StubAuthService extends AuthService {
  const _StubAuthService();

  @override
  Future<AuthResponse> login(String username, String password) async {
    return const AuthResponse(
      token: 'pharma-jwt',
      user: UserModel(
        id: 2,
        username: 'pharma',
        role: 'pharmacist',
        fullName: 'Saman Silva',
      ),
      expiresIn: '8h',
    );
  }

  @override
  Future<void> logout(String token) async {}
}

class _InMemoryMedicineService extends MedicineService {
  _InMemoryMedicineService({
    List<CategoryModel>? categories,
    List<MedicineModel>? medicines,
  })  : categories = List.from(
          categories ??
              const [
                CategoryModel(
                  id: 1,
                  name: 'Analgesics',
                  description: 'Pain relief medicines',
                ),
                CategoryModel(
                  id: 2,
                  name: 'Antibiotics',
                  description: 'Prescription antibacterial catalog',
                ),
              ],
        ),
        medicines = List.from(
          medicines ??
              const [
                MedicineModel(
                  id: 101,
                  categoryId: 1,
                  categoryName: 'Analgesics',
                  name: 'Panadol ActiFast',
                  genericName: 'Paracetamol',
                  brand: 'GSK',
                  dosageForm: 'Tablet',
                  strength: '500mg',
                  sellingPrice: 25.00,
                  costPrice: 18.50,
                  reorderLevel: 20,
                  isActive: true,
                ),
                MedicineModel(
                  id: 102,
                  categoryId: 2,
                  categoryName: 'Antibiotics',
                  name: 'Amoxil 250',
                  genericName: 'Amoxicillin',
                  brand: 'GSK',
                  dosageForm: 'Capsule',
                  strength: '250mg',
                  sellingPrice: 45.00,
                  costPrice: 32.00,
                  reorderLevel: 15,
                  isActive: true,
                ),
                MedicineModel(
                  id: 103,
                  categoryId: 1,
                  categoryName: 'Analgesics',
                  name: 'Old Pain Relief',
                  genericName: 'Aspirin',
                  brand: 'Legacy',
                  dosageForm: 'Sachet',
                  strength: '300mg',
                  sellingPrice: 15.00,
                  costPrice: 10.00,
                  reorderLevel: 5,
                  isActive: false,
                ),
              ],
        ),
        super(ApiClient());

  final List<CategoryModel> categories;
  final List<MedicineModel> medicines;
  int nextCategoryId = 10;
  int nextMedicineId = 200;

  bool failNextFetch = false;
  bool failNextCategoriesFetch = false;
  bool failNextCreateWithDuplicate = false;
  int pageSizeOverride = 20;

  final List<Map<String, dynamic>> fetchLog = [];
  MedicineInput? lastUpdateInput;

  @override
  Future<List<CategoryModel>> fetchCategories() async {
    if (failNextCategoriesFetch) {
      failNextCategoriesFetch = false;
      throw const ApiException(
        code: 'NETWORK_ERROR',
        message: 'Unable to load categories.',
        statusCode: 0,
      );
    }
    return List.unmodifiable(categories);
  }

  @override
  Future<CategoryModel> createCategory({
    required String name,
    String? description,
  }) async {
    if (categories.any((c) => c.name.toLowerCase() == name.toLowerCase())) {
      throw const ApiException(
        code: 'DUPLICATE_ENTRY',
        message: 'Category already exists.',
        statusCode: 409,
      );
    }
    final created = CategoryModel(
      id: nextCategoryId++,
      name: name,
      description: description,
    );
    categories.add(created);
    return created;
  }

  @override
  Future<PaginatedResponse<MedicineModel>> fetchMedicines({
    String? search,
    int? categoryId,
    String isActive = 'true',
    int page = 1,
    int limit = 20,
    String sortBy = 'name',
    String sortOrder = 'asc',
  }) async {
    fetchLog.add({
      'search': search,
      'categoryId': categoryId,
      'isActive': isActive,
      'page': page,
      'sortBy': sortBy,
      'sortOrder': sortOrder,
    });

    if (failNextFetch) {
      failNextFetch = false;
      throw const ApiException(
        code: 'NETWORK_ERROR',
        message: 'Unable to reach pharmacy server.',
        statusCode: 0,
      );
    }

    var filtered = medicines.where((m) {
      if (isActive == 'true' && !m.isActive) return false;
      if (isActive == 'false' && m.isActive) return false;
      if (categoryId != null && m.categoryId != categoryId) return false;
      if (search != null && search.trim().isNotEmpty) {
        final q = search.trim().toLowerCase();
        final matches = m.name.toLowerCase().contains(q) ||
            (m.genericName?.toLowerCase().contains(q) ?? false) ||
            (m.brand?.toLowerCase().contains(q) ?? false);
        if (!matches) return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      final cmp = switch (sortBy) {
        'selling_price' => a.sellingPrice.compareTo(b.sellingPrice),
        'reorder_level' => a.reorderLevel.compareTo(b.reorderLevel),
        'created_at' => a.id.compareTo(b.id),
        _ => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      };
      return sortOrder == 'desc' ? -cmp : cmp;
    });

    final effectiveLimit = pageSizeOverride;
    final total = filtered.length;
    final totalPages = (total / effectiveLimit).ceil().clamp(1, 999);
    final safePage = page.clamp(1, totalPages);
    final start = (safePage - 1) * effectiveLimit;
    final end = (start + effectiveLimit).clamp(0, total);
    final slice = start < total ? filtered.sublist(start, end) : <MedicineModel>[];

    return PaginatedResponse(
      items: slice,
      pagination: PaginationMeta(
        page: safePage,
        limit: effectiveLimit,
        totalRecords: total,
        totalPages: totalPages,
        hasNextPage: safePage < totalPages,
        hasPrevPage: safePage > 1,
      ),
    );
  }

  @override
  Future<MedicineModel> createMedicine(MedicineInput input) async {
    if (failNextCreateWithDuplicate) {
      failNextCreateWithDuplicate = false;
      throw const ApiException(
        code: 'DUPLICATE_ENTRY',
        message: 'Medicine with identical name and strength already exists.',
        statusCode: 409,
      );
    }
    final catName = categories
        .firstWhere(
          (c) => c.id == input.categoryId,
          orElse: () => const CategoryModel(id: 0, name: 'General'),
        )
        .name;
    final created = MedicineModel(
      id: nextMedicineId++,
      categoryId: input.categoryId,
      categoryName: catName,
      name: input.name.trim(),
      genericName: input.genericName?.trim(),
      brand: input.brand?.trim(),
      dosageForm: input.dosageForm,
      strength: input.strength?.trim(),
      sellingPrice: input.sellingPrice,
      costPrice: input.costPrice,
      reorderLevel: input.reorderLevel,
      isActive: true,
    );
    medicines.add(created);
    return created;
  }

  @override
  Future<MedicineModel> updateMedicine(int id, MedicineInput input) async {
    lastUpdateInput = input;
    final idx = medicines.indexWhere((m) => m.id == id);
    final catName = categories
        .firstWhere(
          (c) => c.id == input.categoryId,
          orElse: () => const CategoryModel(id: 0, name: 'General'),
        )
        .name;
    final updated = medicines[idx].copyWith(
      categoryId: input.categoryId,
      categoryName: catName,
      name: input.name.trim(),
      genericName: input.genericName?.trim(),
      brand: input.brand?.trim(),
      dosageForm: input.dosageForm,
      strength: input.strength?.trim(),
      sellingPrice: input.sellingPrice,
      costPrice: input.costPrice,
      reorderLevel: input.reorderLevel,
      isActive: input.isActive ?? medicines[idx].isActive,
    );
    medicines[idx] = updated;
    return updated;
  }

  @override
  Future<void> deactivateMedicine(int id) async {
    final idx = medicines.indexWhere((m) => m.id == id);
    if (idx != -1) {
      medicines[idx] = medicines[idx].copyWith(isActive: false);
    }
  }

  @override
  Future<MedicineModel> reactivateMedicine(int id) async {
    final idx = medicines.indexWhere((m) => m.id == id);
    final updated = medicines[idx].copyWith(isActive: true);
    medicines[idx] = updated;
    return updated;
  }
}

Widget _wrapMedicinesScreen({
  required _InMemoryMedicineService service,
  required UserModel user,
  MedicineProvider? provider,
}) {
  final authProvider = AuthProvider(
    initialStatus: AuthStatus.authenticated,
    initialUser: user,
    initialToken: 'jwt',
  );
  final medicineProvider = provider ??
      MedicineProvider(
        service: service,
        searchDebounce: const Duration(milliseconds: 10),
      );

  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
      ChangeNotifierProvider<MedicineProvider>.value(value: medicineProvider),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: const Scaffold(
        body: MedicinesScreen(),
      ),
    ),
  );
}

void main() {
  const adminUser = UserModel(
    id: 1,
    username: 'admin',
    role: 'admin',
    fullName: 'Ravindu Bandara',
  );
  const pharmacistUser = UserModel(
    id: 2,
    username: 'pharma',
    role: 'pharmacist',
    fullName: 'Saman Silva',
  );

  testWidgets(
      'MedicinesScreen renders desktop table at 1440x900 with LKR prices, category, form/strength, status badges, and Admin actions',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService();
    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: adminUser),
    );
    await tester.pumpAndSettle();

    expect(find.text('Medicines'), findsOneWidget);
    expect(find.text('2 items'), findsOneWidget);
    expect(find.text('Panadol ActiFast'), findsOneWidget);
    expect(find.text('Paracetamol · GSK'), findsOneWidget);
    expect(find.text('Tablet · 500mg'), findsOneWidget);
    expect(find.text('Rs. 25.00'), findsOneWidget);
    expect(find.text('Amoxil 250'), findsOneWidget);
    expect(find.text('Rs. 45.00'), findsOneWidget);

    // Admin actions visible
    expect(find.byKey(const Key('medicines_add_button')), findsOneWidget);
    expect(find.byKey(const Key('medicines_categories_button')), findsOneWidget);
    expect(find.byKey(const Key('medicine_edit_101')), findsOneWidget);
    expect(find.byKey(const Key('medicine_deactivate_101')), findsOneWidget);
  });

  testWidgets(
      'MedicinesScreen renders stacked mobile cards at 390x844 with zero overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService();
    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: adminUser),
    );
    await tester.pumpAndSettle();

    expect(find.text('Panadol ActiFast'), findsOneWidget);
    expect(find.text('Rs. 25.00'), findsOneWidget);
  });

  testWidgets(
      'MedicinesScreen renders stacked cards cleanly at tablet 862x692 with zero overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(862, 692);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService();
    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: adminUser),
    );
    await tester.pumpAndSettle();

    expect(find.text('Panadol ActiFast'), findsOneWidget);
    expect(find.text('Rs. 25.00'), findsOneWidget);
  });

  testWidgets(
      'MedicinesScreen hides Admin mutations for pharmacist while keeping read-only Categories modal accessible',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService();
    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: pharmacistUser),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('medicines_add_button')), findsNothing);
    expect(find.byKey(const Key('medicine_edit_101')), findsNothing);
    expect(find.byKey(const Key('medicine_deactivate_101')), findsNothing);
    expect(find.byKey(const Key('medicines_categories_button')), findsOneWidget);

    // Pharmacist can open Categories modal read-only and inspect descriptions
    await tester.tap(find.byKey(const Key('medicines_categories_button')));
    await tester.pumpAndSettle();

    expect(find.text('Medicine Categories'), findsOneWidget);
    expect(find.text('Pain relief medicines'), findsOneWidget);
    expect(find.text('Prescription antibacterial catalog'), findsOneWidget);
    expect(find.byKey(const Key('category_name_input')), findsNothing);
  });

  testWidgets(
      'MedicinesScreen search, category filter, active/inactive/all toggle, and pagination trigger MedicineProvider updates',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService()..pageSizeOverride = 1;
    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: adminUser),
    );
    await tester.pumpAndSettle();

    // Page 1 shows Amoxil 250 (sorted A-Z), next page shows Panadol ActiFast
    expect(find.text('Amoxil 250'), findsOneWidget);
    expect(find.text('Panadol ActiFast'), findsNothing);

    await tester.tap(find.byKey(const Key('medicines_next_page')));
    await tester.pumpAndSettle();
    expect(find.text('Panadol ActiFast'), findsOneWidget);

    // Toggle Inactive filter shows legacy inactive item
    await tester.tap(find.byKey(const Key('medicines_status_inactive')));
    await tester.pumpAndSettle();
    expect(find.text('Old Pain Relief'), findsOneWidget);

    // Toggle All and search for Panadol
    await tester.tap(find.byKey(const Key('medicines_status_all')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('medicines_search_bar')),
        matching: find.byType(TextField),
      ),
      'Panadol',
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();

    expect(find.text('Panadol ActiFast'), findsOneWidget);
    expect(find.text('Amoxil 250'), findsNothing);
  });

  testWidgets(
      'Admin Add Medicine validates required/numeric fields, supports inline + New Category, maps server 409 DUPLICATE_ENTRY without clearing inputs, and saves cleanly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService()
      ..failNextCreateWithDuplicate = true;
    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: adminUser),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('medicines_add_button')));
    await tester.pumpAndSettle();

    // Submitting empty form shows validation error
    await tester.tap(find.byKey(const Key('medicine_form_submit')));
    await tester.pump();
    expect(find.text('Medicine name is required.'), findsOneWidget);

    // Add a new category inline via + New shortcut
    await tester.tap(find.byKey(const Key('medicine_form_new_category')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('category_name_input')),
      'Vitamins',
    );
    await tester.tap(find.byKey(const Key('category_submit_button')));
    await tester.pumpAndSettle();

    // Fill medicine form fields
    await tester.enterText(
      find.byKey(const Key('medicine_form_name')),
      'Vitamin C 1000mg',
    );
    await tester.enterText(
      find.byKey(const Key('medicine_form_selling_price')),
      '120.50',
    );
    await tester.enterText(
      find.byKey(const Key('medicine_form_cost_price')),
      '85.00',
    );
    await tester.enterText(
      find.byKey(const Key('medicine_form_reorder_level')),
      '25',
    );

    // First submit returns 409 DUPLICATE_ENTRY and preserves entered values
    await tester.tap(find.byKey(const Key('medicine_form_submit')));
    await tester.pumpAndSettle();
    expect(
      find.text('Medicine with identical name and strength already exists.'),
      findsOneWidget,
    );
    expect(find.text('Vitamin C 1000mg'), findsOneWidget);

    // Second submit succeeds and displays new item in catalog
    await tester.tap(find.byKey(const Key('medicine_form_submit')));
    await tester.pumpAndSettle();
    expect(find.text('Vitamin C 1000mg'), findsOneWidget);
    expect(find.text('Vitamins'), findsWidgets);
  });

  testWidgets(
      'Admin Edit Medicine handles legacy non-preset dosage_form ("Sachet") without dropdown error and submits updates',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService();
    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: adminUser),
    );
    await tester.pumpAndSettle();

    // Switch to Inactive to edit the legacy "Sachet" medicine (id: 103)
    await tester.tap(find.byKey(const Key('medicines_status_inactive')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('medicine_edit_103')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Sachet'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('medicine_form_name')),
      'Aspirin Sachet Updated',
    );
    await tester.tap(find.byKey(const Key('medicine_form_submit')));
    await tester.pumpAndSettle();

    expect(service.lastUpdateInput?.dosageForm, 'Sachet');
    expect(find.text('Aspirin Sachet Updated'), findsOneWidget);
  });

  testWidgets(
      'Admin Safe Deactivate requires confirmation dialog and refreshes list; inactive medicine supports Reactivate',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService();
    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: adminUser),
    );
    await tester.pumpAndSettle();

    // Deactivate Panadol ActiFast (id: 101)
    await tester.tap(find.byKey(const Key('medicine_deactivate_101')));
    await tester.pumpAndSettle();
    expect(find.text('Deactivate Medicine'), findsOneWidget);

    await tester.tap(find.text('Deactivate').last);
    await tester.pumpAndSettle();
    expect(find.text('Panadol ActiFast'), findsNothing);

    // Switch to Inactive and Reactivate id 101
    await tester.tap(find.byKey(const Key('medicines_status_inactive')));
    await tester.pumpAndSettle();
    expect(find.text('Panadol ActiFast'), findsOneWidget);

    await tester.tap(find.byKey(const Key('medicine_reactivate_101')));
    await tester.pumpAndSettle();
    expect(find.text('Panadol ActiFast'), findsNothing);

    await tester.tap(find.byKey(const Key('medicines_status_active')));
    await tester.pumpAndSettle();
    expect(find.text('Panadol ActiFast'), findsOneWidget);
  });

  testWidgets(
      'MedicinesScreen renders error state with working Retry button when initial fetch fails',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService()..failNextFetch = true;
    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: adminUser),
    );
    await tester.pumpAndSettle();

    expect(find.text('Unable to reach pharmacy server.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Panadol ActiFast'), findsOneWidget);
  });

  testWidgets(
      '403 AUTH_ACCOUNT_DISABLED during medicines load revokes session, resets MedicineProvider, and returns AuthGate to LoginScreen with error banner',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final storage = _TestTokenStorage({
      AuthProvider.tokenStorageKey: 'admin-jwt',
    });
    final authProvider = AuthProvider(
      tokenStorage: storage,
      initialStatus: AuthStatus.authenticated,
      initialUser: adminUser,
      initialToken: 'admin-jwt',
    );
    final apiClient = ApiClient(
      httpClient: MockClient((request) async {
        if (request.method == 'GET' && request.url.path == '/api/alerts/summary') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'total_active': 0,
                'danger_count': 0,
                'warning_count': 0,
                'info_count': 0,
                'expired_count': 0,
                'expiring_soon_count': 0,
                'low_stock_count': 0,
              },
            }),
            200,
          );
        }
        if (request.method == 'GET' && request.url.path == '/api/alerts') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [],
              'meta': {
                'page': 1,
                'limit': 3,
                'totalRecords': 0,
                'totalPages': 1,
                'hasNextPage': false,
                'hasPrevPage': false,
              },
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'success': false,
            'error': {
              'code': 'AUTH_ACCOUNT_DISABLED',
              'message': 'Your account has been disabled by an administrator.',
            },
          }),
          403,
        );
      }),
      tokenStorage: storage,
      baseUrlOverride: 'http://127.0.0.1:3000/api',
    );
    final medicineProvider = MedicineProvider(
      service: MedicineService(apiClient),
    );

    await tester.pumpWidget(
      MedixmartApp(
        authProvider: authProvider,
        dashboardProvider: DashboardProvider(),
        apiClient: apiClient,
        medicineProvider: medicineProvider,
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to Medicines, triggering protected API fetch that returns 403 AUTH_ACCOUNT_DISABLED
    await tester.tap(find.text('Medicines'));
    await tester.pumpAndSettle();

    expect(find.text('Staff Sign In'), findsOneWidget);
    expect(
      find.text('Your account has been disabled by an administrator.'),
      findsOneWidget,
    );
    expect(storage.store.containsKey(AuthProvider.tokenStorageKey), isFalse);
    expect(medicineProvider.hasLoadedOnce, isFalse);
    expect(medicineProvider.medicines, isEmpty);
  });

  testWidgets(
      'Logging out and signing in as pharmacist resets cached MedicineProvider state and hides Admin actions',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final storage = _TestTokenStorage({
      AuthProvider.tokenStorageKey: 'admin-jwt',
    });
    final authProvider = AuthProvider(
      authService: const _StubAuthService(),
      tokenStorage: storage,
      initialStatus: AuthStatus.authenticated,
      initialUser: adminUser,
      initialToken: 'admin-jwt',
    );
    final service = _InMemoryMedicineService();
    final medicineProvider = MedicineProvider(
      service: service,
      searchDebounce: const Duration(milliseconds: 10),
    );

    await tester.pumpWidget(
      MedixmartApp(
        authProvider: authProvider,
        medicineProvider: medicineProvider,
      ),
    );
    await tester.pumpAndSettle();

    // Admin opens Medicines and sets Inactive filter
    await tester.tap(find.text('Medicines'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('medicines_add_button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('medicines_status_inactive')));
    await tester.pumpAndSettle();
    expect(medicineProvider.statusFilter, MedicineStatusFilter.inactive);

    // Sign out -> resets MedicineProvider & returns to LoginScreen
    await tester.tap(find.byKey(const Key('sidebar_logout_button')));
    await tester.pumpAndSettle();
    expect(find.text('Staff Sign In'), findsOneWidget);
    expect(medicineProvider.hasLoadedOnce, isFalse);
    expect(medicineProvider.medicines, isEmpty);
    expect(medicineProvider.statusFilter, MedicineStatusFilter.active);

    // Sign back in as Pharmacist
    await tester.enterText(
      find.byKey(const Key('login_username_field')),
      'pharma',
    );
    await tester.enterText(
      find.byKey(const Key('login_password_field')),
      'Pharma@123',
    );
    await tester.tap(find.byKey(const Key('login_submit_button')));
    await tester.pumpAndSettle();

    // Lands back on Dashboard (not stuck on Medicines) with Add Medicine hidden
    expect(find.text("Today's Sales"), findsOneWidget);
    expect(find.text('Add Medicine'), findsNothing);

    await tester.tap(find.text('Medicines'));
    await tester.pumpAndSettle();

    // Pharmacist sees fresh Active filter and no Admin buttons
    expect(medicineProvider.statusFilter, MedicineStatusFilter.active);
    expect(find.text('Panadol ActiFast'), findsOneWidget);
    expect(find.byKey(const Key('medicines_add_button')), findsNothing);
  });

  testWidgets(
      'MedicinesScreen displays inline error banner with Retry when post-initial reload fails while keeping existing rows visible',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService();
    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: adminUser),
    );
    await tester.pumpAndSettle();

    expect(find.text('Panadol ActiFast'), findsOneWidget);

    // Trigger post-initial failure on status filter change
    service.failNextFetch = true;
    await tester.tap(find.byKey(const Key('medicines_status_inactive')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('medicines_inline_error_banner')), findsOneWidget);
    expect(find.text('Unable to reach pharmacy server.'), findsOneWidget);
    // Previous rows stay visible until retry succeeds
    expect(find.text('Panadol ActiFast'), findsOneWidget);

    // Tapping Retry in banner recovers and displays Inactive items
    await tester.tap(find.byKey(const Key('medicines_inline_error_retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('medicines_inline_error_banner')), findsNothing);
    expect(find.text('Old Pain Relief'), findsOneWidget);
  });

  testWidgets(
      'Session revocation while MedicineFormDialog is open automatically closes the modal and returns to LoginScreen',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final storage = _TestTokenStorage({
      AuthProvider.tokenStorageKey: 'admin-jwt',
    });
    final authProvider = AuthProvider(
      tokenStorage: storage,
      initialStatus: AuthStatus.authenticated,
      initialUser: adminUser,
      initialToken: 'admin-jwt',
    );
    final apiClient = ApiClient(
      httpClient: MockClient((request) async {
        if (request.method == 'GET' && request.url.path == '/api/alerts/summary') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'total_active': 0,
                'danger_count': 0,
                'warning_count': 0,
                'info_count': 0,
                'expired_count': 0,
                'expiring_soon_count': 0,
                'low_stock_count': 0,
              },
            }),
            200,
          );
        }
        if (request.method == 'GET' && request.url.path == '/api/alerts') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [],
              'meta': {
                'page': 1,
                'limit': 3,
                'totalRecords': 0,
                'totalPages': 1,
                'hasNextPage': false,
                'hasPrevPage': false,
              },
            }),
            200,
          );
        }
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
        if (request.method == 'GET' && request.url.path == '/api/medicines') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [],
              'meta': {
                'page': 1,
                'limit': 20,
                'totalRecords': 0,
                'totalPages': 1,
                'hasNextPage': false,
                'hasPrevPage': false,
              },
            }),
            200,
          );
        }
        // POST /api/medicines returns 403 AUTH_ACCOUNT_DISABLED
        return http.Response(
          jsonEncode({
            'success': false,
            'error': {
              'code': 'AUTH_ACCOUNT_DISABLED',
              'message': 'Account disabled during edit.',
            },
          }),
          403,
        );
      }),
      tokenStorage: storage,
      baseUrlOverride: 'http://127.0.0.1:3000/api',
    );
    final medicineProvider = MedicineProvider(
      service: MedicineService(apiClient),
    );

    await tester.pumpWidget(
      MedixmartApp(
        authProvider: authProvider,
        dashboardProvider: DashboardProvider(),
        apiClient: apiClient,
        medicineProvider: medicineProvider,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Medicines'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('medicines_add_button')));
    await tester.pumpAndSettle();

    // Select category and fill required fields
    await tester.tap(find.byKey(const Key('medicine_form_category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Analgesics').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('medicine_form_name')),
      'Test Med',
    );
    await tester.enterText(
      find.byKey(const Key('medicine_form_selling_price')),
      '50.00',
    );

    await tester.tap(find.byKey(const Key('medicine_form_submit')));
    await tester.pumpAndSettle();

    // Modal must be dismissed and LoginScreen visible on top
    expect(find.byKey(const Key('medicine_form_submit')), findsNothing);
    expect(find.text('Staff Sign In'), findsOneWidget);
    expect(find.text('Account disabled during edit.'), findsOneWidget);
  });

  testWidgets(
      'CategoryModal scrolls without overflow when Admin form shows error and category filter has zero matches on compact viewport',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService();
    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: adminUser),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('medicines_categories_button')));
    await tester.pumpAndSettle();

    // Trigger duplicate error banner in Admin form
    await tester.enterText(
      find.byKey(const Key('category_name_input')),
      'Analgesics',
    );
    await tester.tap(find.byKey(const Key('category_submit_button')));
    await tester.pumpAndSettle();
    expect(find.text('Category already exists.'), findsOneWidget);

    // Filter categories to 0 matches to render empty state inside dialog
    await tester.enterText(
      find.byKey(const Key('category_search_input')),
      'zzz-no-match',
    );
    await tester.pumpAndSettle();

    expect(find.text('No matching categories'), findsOneWidget);
  });

  testWidgets(
      'Admin Edit Medicine preserves initial category option even when categories fetch failed',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService()..failNextCategoriesFetch = true;
    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: adminUser),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('medicine_edit_101')));
    await tester.pumpAndSettle();

    // Existing category "Analgesics" stays selected and savable
    expect(find.text('Analgesics'), findsWidgets);
    await tester.tap(find.byKey(const Key('medicine_form_submit')));
    await tester.pumpAndSettle();
    expect(service.lastUpdateInput?.categoryId, 1);
  });

  testWidgets(
      'MedicinesScreen renders AVAILABLE STOCK & FEFO column across In Stock, Low Stock, Expiring 7M, Expired Hold, Inactive, and null-stock fallback on desktop',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final farFuture = DateTime.now().add(const Duration(days: 400));
    final soonFuture = DateTime.now().add(const Duration(days: 90));
    final pastExpiry = DateTime.now().subtract(const Duration(days: 30));

    final service = _InMemoryMedicineService(
      medicines: [
        MedicineModel(
          id: 201,
          categoryId: 1,
          categoryName: 'Analgesics',
          name: 'Paracetamol BP 500mg',
          genericName: 'Paracetamol',
          brand: 'SPC Lanka',
          dosageForm: 'Tablet',
          strength: '500mg',
          sellingPrice: 120.0,
          costPrice: 85.0,
          reorderLevel: 20,
          availableStock: 140,
          earliestBatchNumber: 'B-2026-102',
          earliestExpiryDate: farFuture,
        ),
        MedicineModel(
          id: 202,
          categoryId: 2,
          categoryName: 'Antibiotics',
          name: 'Amoxicillin 250mg Cap',
          genericName: 'Amoxicillin Trihydrate',
          brand: 'GSK',
          dosageForm: 'Capsule',
          strength: '250mg',
          sellingPrice: 450.0,
          costPrice: 320.0,
          reorderLevel: 15,
          availableStock: 4,
          earliestBatchNumber: 'B-2026-088',
          earliestExpiryDate: soonFuture,
        ),
        MedicineModel(
          id: 203,
          categoryId: 1,
          categoryName: 'Analgesics',
          name: 'Losartan 50mg',
          dosageForm: 'Tablet',
          strength: '50mg',
          sellingPrice: 310.0,
          costPrice: 225.0,
          reorderLevel: 20,
          availableStock: 30,
          earliestBatchNumber: 'B-2026-061',
          earliestExpiryDate: soonFuture,
        ),
        MedicineModel(
          id: 204,
          categoryId: 1,
          categoryName: 'Analgesics',
          name: 'Cetirizine 10mg Tab',
          dosageForm: 'Tablet',
          strength: '10mg',
          sellingPrice: 95.0,
          costPrice: 60.0,
          reorderLevel: 10,
          availableStock: 0,
          earliestBatchNumber: 'B-2026-014',
          earliestExpiryDate: pastExpiry,
          isExpiredHold: true,
        ),
        const MedicineModel(
          id: 205,
          categoryId: 1,
          categoryName: 'Analgesics',
          name: 'Fallback Med',
          dosageForm: 'Tablet',
          sellingPrice: 50.0,
          costPrice: 30.0,
          reorderLevel: 12,
          availableStock: null,
        ),
      ],
    );

    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: adminUser),
    );
    await tester.pumpAndSettle();

    expect(find.text('AVAILABLE STOCK'), findsOneWidget);
    expect(find.text('140 Units'), findsOneWidget);
    expect(find.text('04 Units'), findsOneWidget);
    expect(find.text('30 Units'), findsOneWidget);
    expect(find.text('00 Units'), findsOneWidget);
    expect(find.text('Expired Hold · B-2026-014'), findsOneWidget);
    expect(find.text('Auto FEFO'), findsOneWidget);

    expect(find.text('In Stock'), findsOneWidget);
    expect(find.text('Low Stock'), findsOneWidget);
    expect(find.text('Expiring 7M'), findsOneWidget);
    expect(find.text('Expired'), findsOneWidget);
    expect(find.text('Active'), findsWidgets);
  });

  testWidgets(
      'Tapping a desktop medicine row opens Medicine Detail dialog with Admin actions and Receive Batch callback',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final soonFuture = DateTime.now().add(const Duration(days: 77));
    MedicineModel? receivedBatchMedicine;

    final service = _InMemoryMedicineService(
      medicines: [
        MedicineModel(
          id: 301,
          categoryId: 2,
          categoryName: 'Antibiotics',
          name: 'Amoxicillin 250mg Cap',
          genericName: 'Amoxicillin Trihydrate',
          brand: 'GSK Lanka',
          dosageForm: 'Capsule',
          strength: '250mg',
          sellingPrice: 450.0,
          costPrice: 320.0,
          reorderLevel: 15,
          availableStock: 4,
          earliestBatchNumber: 'B-2026-088',
          earliestExpiryDate: soonFuture,
          updatedAt: DateTime(2026, 12, 30, 14, 20),
        ),
      ],
    );

    final authProvider = AuthProvider(
      initialStatus: AuthStatus.authenticated,
      initialUser: adminUser,
      initialToken: 'jwt',
    );
    final medProvider = MedicineProvider(
      service: service,
      searchDebounce: const Duration(milliseconds: 10),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
          ChangeNotifierProvider<MedicineProvider>.value(value: medProvider),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: MedicinesScreen(
              onReceiveBatch: (med) => receivedBatchMedicine = med,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('medicine_row_301')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('medicine_detail_dialog')), findsOneWidget);
    expect(find.byKey(const Key('medicine_detail_alert_banner')), findsOneWidget);
    expect(find.text('EARLIEST BATCH'), findsOneWidget);
    expect(find.text('EXPIRY DATE'), findsOneWidget);
    expect(find.text('B-2026-088'), findsOneWidget);
    expect(find.text('Rs. 130.00 (28.9%)'), findsOneWidget);
    expect(find.byKey(const Key('medicine_detail_edit')), findsOneWidget);
    expect(find.byKey(const Key('medicine_detail_deactivate')), findsOneWidget);
    expect(find.byKey(const Key('medicine_detail_receive_batch')), findsOneWidget);
    expect(find.byKey(const Key('medicine_detail_readonly_pill')), findsNothing);

    // Clicking Receive Batch closes dialog and fires callback with the medicine
    await tester.tap(find.byKey(const Key('medicine_detail_receive_batch')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('medicine_detail_dialog')), findsNothing);
    expect(receivedBatchMedicine?.id, 301);

    // Reopen and click Edit Medicine -> launches MedicineFormDialog
    await tester.tap(find.byKey(const Key('medicine_row_301')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('medicine_detail_edit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('medicine_form_name')), findsOneWidget);
  });

  testWidgets(
      'Pharmacist tapping Expired Hold row sees Read-Only Medicine Detail dialog without Admin edit/deactivate controls',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService(
      medicines: [
        MedicineModel(
          id: 401,
          categoryId: 1,
          categoryName: 'Analgesics',
          name: 'Cetirizine 10mg Tab',
          genericName: 'Cetirizine HCl',
          brand: 'Hemas Pharmaceuticals',
          dosageForm: 'Tablet',
          strength: '10mg',
          sellingPrice: 95.0,
          costPrice: 60.0,
          reorderLevel: 10,
          availableStock: 0,
          earliestBatchNumber: 'B-2026-014',
          earliestExpiryDate: DateTime(2026, 9, 12),
          isExpiredHold: true,
        ),
      ],
    );

    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: pharmacistUser),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('medicine_row_401')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('medicine_detail_dialog')), findsOneWidget);
    expect(find.byKey(const Key('medicine_detail_readonly_pill')), findsOneWidget);
    expect(find.text('Expired Hold'), findsOneWidget);
    expect(find.textContaining('Dispensing blocked'), findsOneWidget);
    expect(find.text('AVAILABLE SELLABLE STOCK'), findsOneWidget);
    expect(find.text('EXPIRED BATCH HELD'), findsOneWidget);
    expect(find.byKey(const Key('medicine_detail_edit')), findsNothing);
    expect(find.byKey(const Key('medicine_detail_deactivate')), findsNothing);
    expect(find.byKey(const Key('medicine_detail_close_button')), findsOneWidget);
  });

  testWidgets(
      'Mobile MedicinesScreen renders Stock & FEFO card strip and opens Mobile Detail Bottom Sheet with zero overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService(
      medicines: [
        MedicineModel(
          id: 501,
          categoryId: 2,
          categoryName: 'Antibiotics',
          name: 'Amoxicillin 250mg Cap',
          genericName: 'Amoxicillin Trihydrate',
          brand: 'GSK',
          dosageForm: 'Capsule',
          strength: '250mg',
          sellingPrice: 450.0,
          costPrice: 320.0,
          reorderLevel: 15,
          availableStock: 4,
          earliestBatchNumber: 'B-2026-088',
          earliestExpiryDate: DateTime.now().add(const Duration(days: 60)),
        ),
        const MedicineModel(
          id: 502,
          categoryId: 1,
          categoryName: 'Analgesics',
          name: 'Null Stock Med',
          dosageForm: 'Tablet',
          sellingPrice: 75.0,
          costPrice: 50.0,
          reorderLevel: 10,
          availableStock: null,
        ),
      ],
    );

    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: adminUser),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('medicine_card_stock_strip_501')), findsOneWidget);
    expect(find.text('04 Units (Min 15)'), findsOneWidget);
    expect(find.text('— (Min 10)'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('medicine_details_501')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('medicine_detail_sheet')), findsOneWidget);
    expect(find.byKey(const Key('medicine_detail_edit')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Close bottom sheet and verify null-stock sheet shows em-dash without fake 0
    await tester.tap(find.byKey(const Key('medicine_detail_close')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('medicine_details_502')));
    await tester.tap(find.byKey(const Key('medicine_details_502')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('medicine_detail_sheet')), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('Auto FEFO'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Inactive medicine with null stock displays em-dash (never fake 00 Units) and Reactivate in Desktop Detail dialog',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService(
      medicines: const [
        MedicineModel(
          id: 601,
          categoryId: 1,
          categoryName: 'Analgesics',
          name: 'Ranitidine 150mg Tab',
          dosageForm: 'Tablet',
          strength: '150mg',
          sellingPrice: 180.0,
          costPrice: 120.0,
          reorderLevel: 10,
          isActive: false,
          availableStock: null,
        ),
      ],
    );

    await tester.pumpWidget(
      _wrapMedicinesScreen(service: service, user: adminUser),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('medicines_status_inactive')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('medicine_row_601')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('medicine_detail_dialog')), findsOneWidget);
    expect(find.text('—'), findsWidgets);
    expect(find.text('00 Units'), findsNothing);
    expect(find.text('Inactive · Hidden from POS search'), findsOneWidget);
    expect(find.byKey(const Key('medicine_detail_reactivate')), findsOneWidget);
    expect(find.byKey(const Key('medicine_detail_receive_batch')), findsNothing);
  });

  testWidgets(
      'MedicineProvider enriches categoryName after createMedicine and ACTIONS cell absorbs stray taps without opening Detail',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService();
    final provider = MedicineProvider(
      service: service,
      searchDebounce: const Duration(milliseconds: 10),
    );
    await provider.ensureLoaded();

    // Simulate POST /api/medicines returning a row with category_name omitted
    final created = await provider.createMedicine(
      const MedicineInput(
        categoryId: 1,
        name: 'Paracetamol 500mg',
        dosageForm: 'Tablet',
        strength: '500mg',
        sellingPrice: 15.0,
        costPrice: 9.5,
        reorderLevel: 20,
      ),
    );
    expect(provider.findById(created.id)?.categoryName, 'Analgesics');

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(
            value: AuthProvider(
              initialStatus: AuthStatus.authenticated,
              initialUser: adminUser,
              initialToken: 'test-token',
            ),
          ),
          ChangeNotifierProvider<MedicineProvider>.value(value: provider),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(body: MedicinesScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Stray taps on both top and bottom edges of the ACTIONS cell (full row height)
    // must not open Detail dialog
    final rowRect =
        tester.getRect(find.byKey(Key('medicine_row_${created.id}')));
    final actionsRect =
        tester.getRect(find.byKey(Key('medicine_actions_cell_${created.id}')));
    await tester.tapAt(Offset(actionsRect.left + 2, rowRect.top + 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('medicine_detail_dialog')), findsNothing);

    await tester.tapAt(Offset(actionsRect.right - 8, rowRect.bottom - 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('medicine_detail_dialog')), findsNothing);

    // Direct tap on Deactivate button triggers Deactivate confirmation directly
    await tester.tap(find.byKey(Key('medicine_deactivate_${created.id}')));
    await tester.pumpAndSettle();
    expect(find.text('Deactivate Medicine'), findsOneWidget);
    expect(find.byKey(const Key('medicine_detail_dialog')), findsNothing);
  });

  testWidgets(
      'MedicinesScreen preserves fresher initialDetailMedicine stock/status/FEFO over older cached catalog while enriching missing categoryName',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _InMemoryMedicineService(
      medicines: [
        MedicineModel(
          id: 701,
          categoryId: 2,
          categoryName: 'Antibiotics',
          name: 'Amoxicillin 250mg',
          genericName: 'Amoxicillin Trihydrate',
          brand: 'GSK',
          dosageForm: 'Capsule',
          strength: '250mg',
          sellingPrice: 450.0,
          costPrice: 320.0,
          reorderLevel: 10,
          availableStock: 15,
          earliestBatchNumber: 'B-OLD-01',
          earliestExpiryDate: DateTime(2028, 6, 15),
        ),
      ],
    );
    final provider = MedicineProvider(
      service: service,
      searchDebounce: const Duration(milliseconds: 10),
    );
    // Load and cache older stock (15 units) earlier
    await provider.ensureLoaded();
    expect(provider.hasLoadedOnce, isTrue);
    expect(provider.findById(701)?.availableStock, 15);

    // Handoff from refreshed Watchlist reports 0 units, new FEFO batch, and
    // omitted categoryName that should be enriched without clobbering stock
    final freshHandoff = MedicineModel(
      id: 701,
      categoryId: 2,
      categoryName: null,
      name: 'Amoxicillin 250mg',
      genericName: 'Amoxicillin Trihydrate',
      brand: 'GSK',
      dosageForm: 'Capsule',
      strength: '250mg',
      sellingPrice: 450.0,
      costPrice: 320.0,
      reorderLevel: 10,
      availableStock: 0,
      earliestBatchNumber: 'B-NEW-02',
      earliestExpiryDate: DateTime(2027, 2, 10),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(
            value: AuthProvider(
              initialStatus: AuthStatus.authenticated,
              initialUser: adminUser,
              initialToken: 'test-token',
            ),
          ),
          ChangeNotifierProvider<MedicineProvider>.value(value: provider),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: MedicinesScreen(
              initialDetailMedicine: freshHandoff,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final detailDialog = find.byKey(const Key('medicine_detail_dialog'));
    expect(detailDialog, findsOneWidget);
    expect(
      find.descendant(of: detailDialog, matching: find.text('00 Units')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: detailDialog, matching: find.text('15 Units')),
      findsNothing,
    );
    expect(
      find.descendant(of: detailDialog, matching: find.text('Out of Stock')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: detailDialog, matching: find.text('B-NEW-02')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: detailDialog, matching: find.text('2027-02-10')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: detailDialog, matching: find.text('B-OLD-01')),
      findsNothing,
    );
    expect(
      find.descendant(of: detailDialog, matching: find.text('Antibiotics')),
      findsOneWidget,
    );

    // Dismissing the dialog also shows the reconciled fresh stock on the row
    await tester.tap(find.byKey(const Key('medicine_detail_close')));
    await tester.pumpAndSettle();
    expect(find.text('00 Units'), findsOneWidget);
    expect(find.text('Out of Stock'), findsOneWidget);
    expect(find.text('15 Units'), findsNothing);
  });
}
