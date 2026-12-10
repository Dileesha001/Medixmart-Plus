import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/config/app_theme.dart';
import 'package:medixmart_app/models/api_exception.dart';
import 'package:medixmart_app/models/paginated_response.dart';
import 'package:medixmart_app/models/supplier_model.dart';
import 'package:medixmart_app/models/user_model.dart';
import 'package:medixmart_app/providers/auth_provider.dart';
import 'package:medixmart_app/providers/supplier_provider.dart';
import 'package:medixmart_app/screens/suppliers/suppliers_screen.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/supplier_service.dart';
import 'package:medixmart_app/widgets/supplier_selector.dart';
import 'package:provider/provider.dart';

class _InMemorySupplierService extends SupplierService {
  _InMemorySupplierService({List<SupplierModel>? suppliers})
      : suppliers = List<SupplierModel>.from(
          suppliers ??
              [
                SupplierModel(
                  id: 1,
                  name: 'Hemas Pharmaceuticals (Pvt) Ltd',
                  contactPerson: 'Dr. Nimal Perera',
                  phone: '+94 11 269 1234',
                  email: 'orders@hemaspharma.lk',
                  address: 'No. 75 Braybrooke Place, Colombo 02',
                  isActive: true,
                  createdAt: DateTime(2026, 11, 1),
                ),
                SupplierModel(
                  id: 2,
                  name: 'Sunshine Healthcare Lanka',
                  contactPerson: 'Anura Bandara',
                  phone: '+94 11 470 2400',
                  email: 'supply@sunshinehealth.lk',
                  address: 'No. 60 Dharmapala Mawatha, Colombo 03',
                  isActive: true,
                  createdAt: DateTime(2026, 11, 10),
                ),
                SupplierModel(
                  id: 3,
                  name: 'Legacy Wholesale Meds',
                  contactPerson: 'Rohan Silva',
                  phone: '0112584920',
                  email: 'legacy@meds.lk',
                  address: 'Kandy Road, Kelaniya',
                  isActive: false,
                  createdAt: DateTime(2026, 10, 5),
                ),
              ],
        ),
        super(ApiClient());

  final List<SupplierModel> suppliers;
  int _nextId = 100;
  int pageLimitOverride = 20;

  ApiException? fetchError;
  ApiException? createError;
  Completer<SupplierModel>? createGate;

  @override
  Future<PaginatedResponse<SupplierModel>> fetchSuppliers({
    String? search,
    String isActive = 'true',
    int page = 1,
    int limit = 20,
    String sortBy = 'name',
    String sortOrder = 'asc',
  }) async {
    if (fetchError != null) {
      throw fetchError!;
    }

    var filtered = suppliers.where((s) {
      if (isActive == 'true' && !s.isActive) return false;
      if (isActive == 'false' && s.isActive) return false;
      if (search != null && search.trim().isNotEmpty) {
        final q = search.trim().toLowerCase();
        final match = s.name.toLowerCase().contains(q) ||
            (s.contactPerson?.toLowerCase().contains(q) ?? false) ||
            s.phone.toLowerCase().contains(q) ||
            (s.email?.toLowerCase().contains(q) ?? false);
        if (!match) return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      int cmp;
      if (sortBy == 'created_at') {
        final aDate = a.createdAt ?? DateTime(2000);
        final bDate = b.createdAt ?? DateTime(2000);
        cmp = aDate.compareTo(bDate);
      } else {
        cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
      return sortOrder == 'desc' ? -cmp : cmp;
    });

    final effectiveLimit =
        limit == SupplierProvider.selectableFetchLimit ? limit : pageLimitOverride;
    final total = filtered.length;
    final totalPages =
        total == 0 ? 1 : ((total + effectiveLimit - 1) ~/ effectiveLimit);
    final safePage = page.clamp(1, totalPages);
    final start = (safePage - 1) * effectiveLimit;
    final pageItems = start >= total
        ? const <SupplierModel>[]
        : filtered.skip(start).take(effectiveLimit).toList();

    return PaginatedResponse<SupplierModel>(
      items: pageItems,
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
  Future<SupplierModel> createSupplier(SupplierInput input) async {
    if (createGate != null) {
      return createGate!.future;
    }
    if (createError != null) {
      throw createError!;
    }
    final created = SupplierModel(
      id: _nextId++,
      name: input.name.trim(),
      contactPerson: input.contactPerson?.trim().isEmpty ?? true
          ? null
          : input.contactPerson!.trim(),
      phone: input.phone.trim(),
      email: input.email?.trim().isEmpty ?? true ? null : input.email!.trim(),
      address:
          input.address?.trim().isEmpty ?? true ? null : input.address!.trim(),
      isActive: input.isActive ?? true,
      createdAt: DateTime.now(),
    );
    suppliers.add(created);
    return created;
  }

  @override
  Future<SupplierModel> updateSupplier(int id, SupplierInput input) async {
    final idx = suppliers.indexWhere((s) => s.id == id);
    if (idx < 0) {
      throw const ApiException(
        code: 'NOT_FOUND',
        message: 'Supplier not found.',
        statusCode: 404,
      );
    }
    final updated = suppliers[idx].copyWith(
      name: input.name.trim(),
      contactPerson: input.contactPerson?.trim().isEmpty ?? true
          ? null
          : input.contactPerson!.trim(),
      phone: input.phone.trim(),
      email: input.email?.trim().isEmpty ?? true ? null : input.email!.trim(),
      address:
          input.address?.trim().isEmpty ?? true ? null : input.address!.trim(),
      isActive: input.isActive ?? suppliers[idx].isActive,
    );
    suppliers[idx] = updated;
    return updated;
  }
}

AuthProvider _authForRole(String role) {
  return AuthProvider(
    initialStatus: AuthStatus.authenticated,
    initialUser: UserModel(
      id: role == 'admin' ? 1 : 2,
      username: role,
      role: role,
      fullName: role == 'admin' ? 'Ravindu Bandara' : 'Saman Silva',
    ),
    initialToken: 'test-jwt',
  );
}

Widget _buildSuppliersTestApp({
  required SupplierProvider supplierProvider,
  required AuthProvider authProvider,
  Widget? home,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
      ChangeNotifierProvider<SupplierProvider>.value(value: supplierProvider),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: home ?? const Scaffold(body: SuppliersScreen()),
    ),
  );
}

void main() {
  group('SuppliersScreen Responsive Layouts & Filtering', () {
    testWidgets(
        'renders desktop 5-column table at 1440x900 with zero overflow and supports search, status filter, sort, and pagination',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final service = _InMemorySupplierService()..pageLimitOverride = 1;
      final provider = SupplierProvider(
        service: service,
        searchDebounce: const Duration(milliseconds: 10),
      );
      final auth = _authForRole('admin');
      addTearDown(() {
        provider.dispose();
        auth.dispose();
      });

      await tester.pumpWidget(
        _buildSuppliersTestApp(
          supplierProvider: provider,
          authProvider: auth,
        ),
      );
      await tester.pumpAndSettle();

      // Header, count pill, table headers, and page 1 item
      expect(find.text('Suppliers'), findsOneWidget);
      expect(find.text('2 suppliers'), findsOneWidget);
      expect(find.text('SUPPLIER'), findsOneWidget);
      expect(find.text('CONTACT PERSON'), findsOneWidget);
      expect(find.text('PHONE & EMAIL'), findsOneWidget);
      expect(find.text('STATUS'), findsOneWidget);
      expect(find.text('ACTIONS'), findsOneWidget);
      expect(find.text('Hemas Pharmaceuticals (Pvt) Ltd'), findsOneWidget);
      expect(find.text('Dr. Nimal Perera'), findsOneWidget);
      expect(find.text('+94 11 269 1234'), findsOneWidget);
      expect(find.text('orders@hemaspharma.lk'), findsOneWidget);
      expect(find.text('Page 1 of 2'), findsOneWidget);

      // Pagination Next -> page 2
      await tester.tap(find.byKey(const Key('suppliers_next_page')));
      await tester.pumpAndSettle();
      expect(find.text('Sunshine Healthcare Lanka'), findsOneWidget);
      expect(find.text('Page 2 of 2'), findsOneWidget);

      // Status filter -> Inactive
      await tester.tap(find.byKey(const Key('suppliers_status_inactive')));
      await tester.pumpAndSettle();
      expect(find.text('Legacy Wholesale Meds'), findsOneWidget);
      expect(find.text('1 supplier'), findsOneWidget);
      expect(find.byKey(const Key('suppliers_clear_filters')), findsOneWidget);

      // Reset filters restores active list
      await tester.tap(find.byKey(const Key('suppliers_clear_filters')));
      await tester.pumpAndSettle();
      expect(find.text('Hemas Pharmaceuticals (Pvt) Ltd'), findsOneWidget);

      // Search filters by phone/name
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('suppliers_search_bar')),
          matching: find.byType(TextField),
        ),
        'Sunshine',
      );
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pumpAndSettle();
      expect(find.text('Sunshine Healthcare Lanka'), findsOneWidget);
      expect(find.text('Hemas Pharmaceuticals (Pvt) Ltd'), findsNothing);

      // Empty search state + Clear Filters CTA
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('suppliers_search_bar')),
          matching: find.byType(TextField),
        ),
        'NoSuchSupplierXYZ',
      );
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pumpAndSettle();
      expect(find.text('No matching suppliers'), findsOneWidget);
      await tester.tap(find.text('Clear Filters'));
      await tester.pumpAndSettle();
      expect(find.text('Hemas Pharmaceuticals (Pvt) Ltd'), findsOneWidget);
    });

    testWidgets(
        'renders mobile card layout at 390x844 with zero overflow and classic phone icon',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final service = _InMemorySupplierService();
      final provider = SupplierProvider(service: service);
      final auth = _authForRole('admin');
      addTearDown(() {
        provider.dispose();
        auth.dispose();
      });

      await tester.pumpWidget(
        _buildSuppliersTestApp(
          supplierProvider: provider,
          authProvider: auth,
          home: const Scaffold(
            body: SuppliersScreen(showMenuButton: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('dashboard_menu_button')), findsOneWidget);
      expect(find.text('SUPPLIER'), findsNothing); // Mobile uses cards, not table
      expect(find.text('Hemas Pharmaceuticals (Pvt) Ltd'), findsOneWidget);
      expect(find.text('Sunshine Healthcare Lanka'), findsOneWidget);
      expect(find.byIcon(Icons.phone_outlined), findsNWidgets(2));
      expect(find.byKey(const Key('supplier_edit_1')), findsOneWidget);
      expect(find.byKey(const Key('supplier_deactivate_1')), findsOneWidget);
    });

    testWidgets(
        'handles ROUTE_NOT_FOUND error state with Retry recovery and empty catalog state',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final service = _InMemorySupplierService(suppliers: const [])
        ..fetchError = const ApiException(
          code: 'ROUTE_NOT_FOUND',
          message: 'Route GET /api/suppliers not found',
          statusCode: 404,
        );
      final provider = SupplierProvider(service: service);
      final auth = _authForRole('admin');
      addTearDown(() {
        provider.dispose();
        auth.dispose();
      });

      await tester.pumpWidget(
        _buildSuppliersTestApp(
          supplierProvider: provider,
          authProvider: auth,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Could not load suppliers'), findsOneWidget);
      expect(find.textContaining('/api/suppliers'), findsOneWidget);

      // Clear error and tap Retry -> lands in empty state with Admin CTA
      service.fetchError = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('No suppliers registered yet'), findsOneWidget);
      expect(find.text('Add Supplier'), findsNWidgets(2)); // Header + Empty CTA
    });
  });

  group('SuppliersScreen Admin CRUD & Pharmacist RBAC', () {
    testWidgets(
        'Admin Add Supplier validates fields, maps server errors, prevents duplicate submits, and updates list + selectable cache',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final service = _InMemorySupplierService();
      final provider = SupplierProvider(service: service);
      final auth = _authForRole('admin');
      addTearDown(() {
        provider.dispose();
        auth.dispose();
      });

      await tester.pumpWidget(
        _buildSuppliersTestApp(
          supplierProvider: provider,
          authProvider: auth,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('suppliers_add_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('supplier_form_dialog')), findsOneWidget);

      // Submit empty -> required errors
      await tester.tap(find.byKey(const Key('supplier_form_submit')));
      await tester.pumpAndSettle();
      expect(find.text('Supplier name is required.'), findsOneWidget);
      expect(find.text('Phone number is required.'), findsOneWidget);

      // Enter invalid short name, invalid phone, invalid email
      await tester.enterText(find.byKey(const Key('supplier_form_name')), 'A');
      await tester.enterText(
        find.byKey(const Key('supplier_form_phone')),
        '123',
      );
      await tester.enterText(
        find.byKey(const Key('supplier_form_email')),
        'bad-email',
      );
      await tester.tap(find.byKey(const Key('supplier_form_submit')));
      await tester.pumpAndSettle();
      expect(
        find.text('Supplier name must be at least 2 characters.'),
        findsOneWidget,
      );
      expect(
        find.text('Enter a valid phone number (at least 7 digits).'),
        findsOneWidget,
      );
      expect(find.text('Enter a valid email address.'), findsOneWidget);

      // Enter valid data, simulate server 409/422 error -> preserves user input
      service.createError = const ApiException(
        code: 'DUPLICATE_ENTRY',
        message: 'A supplier with this name already exists.',
        statusCode: 409,
        details: [
          ApiErrorDetail(field: 'name', message: 'Supplier name already taken.'),
        ],
      );
      await tester.enterText(
        find.byKey(const Key('supplier_form_name')),
        'Baur & Co Pharma',
      );
      await tester.enterText(
        find.byKey(const Key('supplier_form_contact_person')),
        'Suresh Fernando',
      );
      await tester.enterText(
        find.byKey(const Key('supplier_form_phone')),
        '+94 11 232 0551',
      );
      await tester.enterText(
        find.byKey(const Key('supplier_form_email')),
        'orders@baurs.lk',
      );
      await tester.enterText(
        find.byKey(const Key('supplier_form_address')),
        'No. 5 Upper Chatham Street, Colombo 01',
      );
      await tester.tap(find.byKey(const Key('supplier_form_submit')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('supplier_form_error_banner')),
        findsOneWidget,
      );
      expect(find.text('Supplier name already taken.'), findsOneWidget);
      // User input is preserved
      expect(find.text('Baur & Co Pharma'), findsOneWidget);

      // Clear server error and test duplicate-tap lock with pending gate
      service.createError = null;
      final gate = Completer<SupplierModel>();
      service.createGate = gate;

      await tester.tap(find.byKey(const Key('supplier_form_submit')));
      await tester.pump();
      expect(find.text('Saving...'), findsOneWidget);

      // Resolve creation
      const createdSupplier = SupplierModel(
        id: 105,
        name: 'Baur & Co Pharma',
        contactPerson: 'Suresh Fernando',
        phone: '+94 11 232 0551',
        email: 'orders@baurs.lk',
        address: 'No. 5 Upper Chatham Street, Colombo 01',
        isActive: true,
      );
      service.suppliers.add(createdSupplier);
      service.createGate = null;
      gate.complete(createdSupplier);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('supplier_form_dialog')), findsNothing);
      expect(find.text('Baur & Co Pharma'), findsOneWidget);
      expect(provider.findById(105)?.name, 'Baur & Co Pharma');
    });

    testWidgets(
        'Admin Edit dialog and Deactivate/Activate confirmation update supplier record',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final service = _InMemorySupplierService();
      final provider = SupplierProvider(service: service);
      final auth = _authForRole('admin');
      addTearDown(() {
        provider.dispose();
        auth.dispose();
      });

      await tester.pumpWidget(
        _buildSuppliersTestApp(
          supplierProvider: provider,
          authProvider: auth,
        ),
      );
      await tester.pumpAndSettle();

      // Edit Supplier #1
      await tester.tap(find.byKey(const Key('supplier_edit_1')));
      await tester.pumpAndSettle();
      expect(find.text('Edit Supplier'), findsOneWidget);
      expect(
        find.byKey(const Key('supplier_form_active_switch')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('supplier_form_contact_person')),
        'Dr. Ruwan Perera',
      );
      await tester.tap(find.byKey(const Key('supplier_form_submit')));
      await tester.pumpAndSettle();

      expect(find.text('Dr. Ruwan Perera'), findsOneWidget);

      // Deactivate Supplier #1 -> confirmation dialog -> cancel then confirm
      await tester.tap(find.byKey(const Key('supplier_deactivate_1')));
      await tester.pumpAndSettle();
      expect(find.text('Deactivate Supplier'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Hemas Pharmaceuticals (Pvt) Ltd'), findsOneWidget);

      await tester.tap(find.byKey(const Key('supplier_deactivate_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Deactivate').last);
      await tester.pumpAndSettle();

      // Removed from Active view
      expect(find.text('Hemas Pharmaceuticals (Pvt) Ltd'), findsNothing);

      // Switch to Inactive -> activate back
      await tester.tap(find.byKey(const Key('suppliers_status_inactive')));
      await tester.pumpAndSettle();
      expect(find.text('Hemas Pharmaceuticals (Pvt) Ltd'), findsOneWidget);

      await tester.tap(find.byKey(const Key('supplier_activate_1')));
      await tester.pumpAndSettle();
      expect(find.text('Activate Supplier'), findsOneWidget);
      await tester.tap(find.text('Activate').last);
      await tester.pumpAndSettle();
      expect(find.text('Hemas Pharmaceuticals (Pvt) Ltd'), findsNothing);
    });

    testWidgets(
        'Pharmacist RBAC renders read-only directory without Add, Edit, or Deactivate buttons',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final service = _InMemorySupplierService();
      final provider = SupplierProvider(service: service);
      final auth = _authForRole('pharmacist');
      addTearDown(() {
        provider.dispose();
        auth.dispose();
      });

      await tester.pumpWidget(
        _buildSuppliersTestApp(
          supplierProvider: provider,
          authProvider: auth,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hemas Pharmaceuticals (Pvt) Ltd'), findsOneWidget);
      expect(find.text('Dr. Nimal Perera'), findsOneWidget);
      expect(find.text('ACTIONS'), findsNothing);
      expect(find.byKey(const Key('suppliers_add_button')), findsNothing);
      expect(find.byKey(const Key('supplier_edit_1')), findsNothing);
      expect(find.byKey(const Key('supplier_deactivate_1')), findsNothing);
    });
  });

  group('SupplierSelector Reusable Widget', () {
    testWidgets(
        'supports validation, searchable picking, clearing, and Admin inline + New Supplier auto-select',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final service = _InMemorySupplierService();
      final provider = SupplierProvider(service: service);
      final auth = _authForRole('admin');
      addTearDown(() {
        provider.dispose();
        auth.dispose();
      });

      final formKey = GlobalKey<FormState>();
      SupplierModel? selected;

      await tester.pumpWidget(
        _buildSuppliersTestApp(
          supplierProvider: provider,
          authProvider: auth,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: formKey,
                    child: Column(
                      children: [
                        SupplierSelector(
                          label: 'Supplier *',
                          selectedSupplier: selected,
                          onChanged: (value) {
                            setState(() => selected = value);
                          },
                          validator: (value) => value == null
                              ? 'Please select a supplier.'
                              : null,
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          onPressed: () => formKey.currentState!.validate(),
                          child: const Text('Validate'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Required validation error
      await tester.tap(find.text('Validate'));
      await tester.pumpAndSettle();
      expect(find.text('Please select a supplier.'), findsOneWidget);

      // 2. Open picker, search by contact/name, pick Sunshine Healthcare Lanka
      await tester.tap(find.byKey(const Key('supplier_selector_trigger')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('supplier_picker_dialog')), findsOneWidget);
      // Inactive supplier must NOT appear in active picker
      expect(find.text('Legacy Wholesale Meds'), findsNothing);

      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('supplier_picker_search')),
          matching: find.byType(TextField),
        ),
        'Anura',
      );
      await tester.pumpAndSettle();
      expect(find.text('Sunshine Healthcare Lanka'), findsOneWidget);
      expect(find.text('Hemas Pharmaceuticals (Pvt) Ltd'), findsNothing);

      await tester.tap(find.byKey(const Key('supplier_picker_item_2')));
      await tester.pumpAndSettle();

      expect(selected?.id, 2);
      expect(find.text('Sunshine Healthcare Lanka'), findsOneWidget);
      expect(find.text('Anura Bandara · +94 11 470 2400'), findsOneWidget);

      // 3. Clear selection
      await tester.tap(find.byKey(const Key('supplier_selector_clear')));
      await tester.pumpAndSettle();
      expect(selected, isNull);
      expect(find.text('Select supplier...'), findsOneWidget);

      // 4. Admin inline "+ New Supplier" immediately creates & auto-selects
      await tester.tap(find.byKey(const Key('supplier_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('supplier_picker_new_supplier')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('supplier_form_dialog')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('supplier_form_name')),
        'CIC MediTech Distributors',
      );
      await tester.enterText(
        find.byKey(const Key('supplier_form_contact_person')),
        'Mahesh Jayawardena',
      );
      await tester.enterText(
        find.byKey(const Key('supplier_form_phone')),
        '+94 11 235 9359',
      );
      await tester.tap(find.byKey(const Key('supplier_form_submit')));
      await tester.pumpAndSettle();

      // Picker auto-closes and selects the new supplier
      expect(find.byKey(const Key('supplier_picker_dialog')), findsNothing);
      expect(selected?.name, 'CIC MediTech Distributors');
      expect(find.text('CIC MediTech Distributors'), findsOneWidget);
      expect(
        find.text('Mahesh Jayawardena · +94 11 235 9359'),
        findsOneWidget,
      );
      expect(
        provider.selectableSuppliers.any(
          (s) => s.name == 'CIC MediTech Distributors',
        ),
        isTrue,
      );
    });

    testWidgets(
        'Pharmacist hides inline + New Supplier in picker and resolves selectedSupplierId',
        (WidgetTester tester) async {
      final service = _InMemorySupplierService();
      final provider = SupplierProvider(service: service);
      final auth = _authForRole('pharmacist');
      addTearDown(() {
        provider.dispose();
        auth.dispose();
      });

      await tester.pumpWidget(
        _buildSuppliersTestApp(
          supplierProvider: provider,
          authProvider: auth,
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(24),
              child: SupplierSelector(
                selectedSupplierId: 1,
                allowClear: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Auto-resolved from selectedSupplierId = 1
      expect(find.text('Hemas Pharmaceuticals (Pvt) Ltd'), findsOneWidget);
      expect(find.byKey(const Key('supplier_selector_clear')), findsNothing);

      // Open picker -> inline + New Supplier hidden for Pharmacist
      await tester.tap(find.byKey(const Key('supplier_selector_trigger')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('supplier_picker_dialog')), findsOneWidget);
      expect(
        find.byKey(const Key('supplier_picker_new_supplier')),
        findsNothing,
      );
    });
  });
}
