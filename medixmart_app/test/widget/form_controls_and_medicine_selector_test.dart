import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/config/app_theme.dart';
import 'package:medixmart_app/models/category_model.dart';
import 'package:medixmart_app/models/medicine_model.dart';
import 'package:medixmart_app/models/paginated_response.dart';
import 'package:medixmart_app/models/user_model.dart';
import 'package:medixmart_app/providers/auth_provider.dart';
import 'package:medixmart_app/providers/medicine_provider.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/auth_service.dart';
import 'package:medixmart_app/services/medicine_service.dart';
import 'package:medixmart_app/utils/validators.dart';
import 'package:medixmart_app/widgets/medicine_selector.dart';
import 'package:medixmart_app/widgets/mm_date_picker_field.dart';
import 'package:medixmart_app/widgets/mm_dropdown_field.dart';
import 'package:medixmart_app/widgets/mm_input_field.dart';
import 'package:provider/provider.dart';

class _InMemoryTokenStorage implements TokenStorage {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);
}

class _StubAuthService extends AuthService {
  final UserModel user;
  const _StubAuthService(this.user);

  @override
  Future<AuthResponse> login(String username, String password) async {
    return AuthResponse(token: 'jwt-token', user: user, expiresIn: '8h');
  }

  @override
  Future<void> logout(String token) async {}
}

class _InMemoryMedicineService extends MedicineService {
  _InMemoryMedicineService()
      : categories = [
          const CategoryModel(id: 1, name: 'Analgesics'),
          const CategoryModel(id: 2, name: 'Antibiotics'),
        ],
        medicines = [
          const MedicineModel(
            id: 1,
            categoryId: 1,
            categoryName: 'Analgesics',
            name: 'Panadol ActiFast',
            genericName: 'Paracetamol',
            brand: 'GSK',
            dosageForm: 'Tablet',
            strength: '500mg',
            sellingPrice: 25.00,
            costPrice: 18.00,
            reorderLevel: 20,
            availableStock: 120,
            isActive: true,
          ),
          const MedicineModel(
            id: 2,
            categoryId: 2,
            categoryName: 'Antibiotics',
            name: 'Amoxil 250',
            genericName: 'Amoxicillin',
            brand: 'GSK',
            dosageForm: 'Capsule',
            strength: '250mg',
            sellingPrice: 45.00,
            costPrice: 30.00,
            reorderLevel: 15,
            availableStock: 8,
            isActive: true,
          ),
          const MedicineModel(
            id: 3,
            categoryId: 1,
            categoryName: 'Analgesics',
            name: 'Disprin 300',
            genericName: 'Aspirin',
            brand: 'Reckitt',
            dosageForm: 'Tablet',
            strength: '300mg',
            sellingPrice: 15.00,
            costPrice: 10.00,
            reorderLevel: 10,
            availableStock: 0,
            isActive: true,
          ),
          const MedicineModel(
            id: 4,
            categoryId: 1,
            categoryName: 'Analgesics',
            name: 'Archived Compound',
            genericName: 'Legacy',
            dosageForm: 'Syrup',
            sellingPrice: 12.00,
            isActive: false,
          ),
        ],
        super(ApiClient());

  final List<CategoryModel> categories;
  final List<MedicineModel> medicines;
  int _nextId = 10;
  int remainingFetchFailures = 0;

  @override
  Future<List<CategoryModel>> fetchCategories() async =>
      List.unmodifiable(categories);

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
    if (remainingFetchFailures > 0) {
      remainingFetchFailures--;
      throw const ApiException(
        code: 'NETWORK_ERROR',
        message: 'Unable to reach pharmacy server.',
        statusCode: 0,
      );
    }

    final filtered = medicines.where((m) {
      if (isActive == 'true' && !m.isActive) return false;
      if (isActive == 'false' && m.isActive) return false;
      return true;
    }).toList();

    return PaginatedResponse<MedicineModel>(
      items: filtered,
      pagination: PaginationMeta(
        page: 1,
        limit: limit,
        totalRecords: filtered.length,
        totalPages: 1,
        hasNextPage: false,
        hasPrevPage: false,
      ),
    );
  }

  @override
  Future<MedicineModel> createMedicine(MedicineInput input) async {
    final categoryName = categories
        .firstWhere(
          (c) => c.id == input.categoryId,
          orElse: () => const CategoryModel(id: 0, name: 'General'),
        )
        .name;
    final created = MedicineModel(
      id: _nextId++,
      categoryId: input.categoryId,
      categoryName: categoryName,
      name: input.name,
      genericName: input.genericName,
      brand: input.brand,
      dosageForm: input.dosageForm,
      strength: input.strength,
      sellingPrice: input.sellingPrice,
      costPrice: input.costPrice,
      reorderLevel: input.reorderLevel,
      isActive: true,
    );
    medicines.add(created);
    return created;
  }
}

Future<AuthProvider> _authenticatedProvider(String role) async {
  final user = UserModel(
    id: role == 'admin' ? 1 : 2,
    username: role,
    role: role,
    fullName: role == 'admin' ? 'Admin User' : 'Pharmacist User',
  );
  final auth = AuthProvider(
    authService: _StubAuthService(user),
    tokenStorage: _InMemoryTokenStorage(),
  );
  await auth.login(role, 'password123');
  return auth;
}

Widget _wrapWithProviders({
  required MedicineProvider medicineProvider,
  required AuthProvider authProvider,
  required Widget home,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
      ChangeNotifierProvider<MedicineProvider>.value(value: medicineProvider),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: home,
    ),
  );
}

void main() {
  group('MmDropdownField', () {
    testWidgets(
        'renders label, trailing widget, helper text, validates selection, and updates value',
        (WidgetTester tester) async {
      final formKey = GlobalKey<FormState>();
      String? selectedForm;
      var trailingTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: formKey,
                    child: Column(
                      children: [
                        MmDropdownField<String>(
                          fieldKey: const Key('dosage_dropdown'),
                          label: 'Dosage Form *',
                          labelTrailing: TextButton(
                            key: const Key('trailing_action'),
                            onPressed: () => trailingTapped = true,
                            child: const Text('+ Add'),
                          ),
                          hintText: 'Select dosage form',
                          helperText: 'Choose standard dispensing form',
                          value: selectedForm,
                          items: const [
                            DropdownMenuItem(
                              value: 'Tablet',
                              child: Text('Tablet'),
                            ),
                            DropdownMenuItem(
                              value: 'Syrup',
                              child: Text('Syrup'),
                            ),
                          ],
                          onChanged: (value) {
                            setState(() => selectedForm = value);
                          },
                          validator: (value) =>
                              MmValidators.requiredSelection<String>(
                            value,
                            fieldName: 'a dosage form',
                          ),
                        ),
                        ElevatedButton(
                          onPressed: () => formKey.currentState!.validate(),
                          child: const Text('Submit'),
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

      expect(find.text('Dosage Form *'), findsOneWidget);
      expect(find.text('Choose standard dispensing form'), findsOneWidget);

      await tester.tap(find.byKey(const Key('trailing_action')));
      expect(trailingTapped, isTrue);

      await tester.tap(find.text('Submit'));
      await tester.pump();
      expect(find.text('Please select a dosage form.'), findsOneWidget);
      expect(find.text('Choose standard dispensing form'), findsNothing);

      await tester.tap(find.byKey(const Key('dosage_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Syrup').last);
      await tester.pumpAndSettle();

      expect(selectedForm, 'Syrup');
      expect(formKey.currentState!.validate(), isTrue);
      await tester.pump();
      expect(find.text('Please select a dosage form.'), findsNothing);
    });

    testWidgets(
        'applies disabled surface and safely ignores values not in items',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(24),
              child: MmDropdownField<int>(
                label: 'Category',
                hintText: 'No categories loaded',
                value: 999,
                enabled: false,
                size: MmInputSize.large,
                items: [
                  DropdownMenuItem(value: 1, child: Text('Analgesics')),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('No categories loaded'), findsOneWidget);
      final box = tester.widget<AnimatedContainer>(
        find.byKey(const Key('mm_dropdown_box')),
      );
      expect((box.decoration! as BoxDecoration).color, MmColors.bgSubtle);
    });
  });

  group('MmDatePickerField', () {
    testWidgets(
        'validates required/future date, picks normalized date-only value, and clears selection',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final formKey = GlobalKey<FormState>();
      DateTime? expiryDate;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: formKey,
                    child: Column(
                      children: [
                        MmDatePickerField(
                          label: 'Expiry Date *',
                          hintText: 'Choose expiry date',
                          helperText: 'Batches must expire in the future',
                          selectedDate: expiryDate,
                          firstDate: DateTime(2027, 3, 1),
                          lastDate: DateTime(2030, 12, 31),
                          onChanged: (value) {
                            setState(() => expiryDate = value);
                          },
                          validator: (value) => MmValidators.dateValue(
                            value,
                            fieldName: 'Expiry date',
                            mustBeFuture: true,
                            allowToday: false,
                            referenceDate: DateTime(2026, 12, 13),
                          ),
                        ),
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

      expect(find.text('Choose expiry date'), findsOneWidget);

      await tester.tap(find.text('Validate'));
      await tester.pump();
      expect(find.text('Expiry date is required.'), findsOneWidget);

      // Open calendar (firstDate is in the future — verifies initialDate clamping works cleanly)
      await tester.tap(find.byKey(const Key('mm_date_picker_trigger')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('15'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(expiryDate, DateTime(2027, 3, 15));
      expect(find.text('15 Mar 2027'), findsOneWidget);
      expect(formKey.currentState!.validate(), isTrue);
      await tester.pump();
      expect(find.text('Expiry date is required.'), findsNothing);

      // Clear date
      await tester.tap(find.byKey(const Key('mm_date_picker_clear')));
      await tester.pumpAndSettle();
      expect(expiryDate, isNull);
      expect(find.text('Choose expiry date'), findsOneWidget);
    });

    testWidgets('disabled state hides clear button and uses subtle surface',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(24),
              child: MmDatePickerField(
                label: 'Received Date',
                selectedDate: DateTime(2026, 12, 10),
                enabled: false,
              ),
            ),
          ),
        ),
      );

      expect(find.text('10 Dec 2026'), findsOneWidget);
      expect(find.byKey(const Key('mm_date_picker_clear')), findsNothing);
      final box = tester.widget<AnimatedContainer>(
        find.byKey(const Key('mm_date_picker_box')),
      );
      expect((box.decoration! as BoxDecoration).color, MmColors.bgSubtle);
    });
  });

  group('MedicineSelector', () {
    testWidgets(
        'supports validation, searchable picking with stock badges, clearing, and Admin inline + New Medicine auto-select',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final service = _InMemoryMedicineService();
      final provider = MedicineProvider(service: service);
      final auth = await _authenticatedProvider('admin');
      addTearDown(() {
        provider.dispose();
        auth.dispose();
      });

      final formKey = GlobalKey<FormState>();
      MedicineModel? selected;

      await tester.pumpWidget(
        _wrapWithProviders(
          medicineProvider: provider,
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
                        MedicineSelector(
                          label: 'Medicine *',
                          selectedMedicine: selected,
                          onChanged: (value) {
                            setState(() => selected = value);
                          },
                          validator: (value) =>
                              MmValidators.requiredSelection<MedicineModel>(
                            value,
                            fieldName: 'a medicine',
                          ),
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

      // 1. Validation failure when empty
      await tester.tap(find.text('Validate'));
      await tester.pumpAndSettle();
      expect(find.text('Please select a medicine.'), findsOneWidget);

      // 2. Open picker -> active items shown with stock badges & LKR prices; inactive excluded
      await tester.tap(find.byKey(const Key('medicine_selector_trigger')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('medicine_picker_dialog')), findsOneWidget);
      expect(find.text('Archived Compound'), findsNothing);
      expect(find.text('120 in stock'), findsOneWidget);
      expect(find.text('8 left'), findsOneWidget);
      expect(find.text('Out of Stock'), findsOneWidget);
      expect(find.text('Rs. 45.00'), findsOneWidget);

      // Search by generic name "Amoxicillin"
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('medicine_picker_search')),
          matching: find.byType(TextField),
        ),
        'Amoxicillin',
      );
      await tester.pumpAndSettle();
      expect(find.text('Amoxil 250'), findsOneWidget);
      expect(find.text('Panadol ActiFast'), findsNothing);

      // Select Amoxil 250
      await tester.tap(find.byKey(const Key('medicine_picker_item_2')));
      await tester.pumpAndSettle();

      expect(selected?.id, 2);
      expect(find.text('Amoxil 250'), findsOneWidget);
      expect(
        find.text('Antibiotics · Capsule · 250mg · Amoxicillin'),
        findsOneWidget,
      );

      // 3. Clear selection
      await tester.tap(find.byKey(const Key('medicine_selector_clear')));
      await tester.pumpAndSettle();
      expect(selected, isNull);
      expect(find.text('Select medicine...'), findsOneWidget);

      // 4. Admin inline "+ New Medicine" auto-loads categories, creates, and auto-selects
      await tester.tap(find.byKey(const Key('medicine_selector_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('medicine_picker_new_medicine')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('medicine_form_dialog')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('medicine_form_name')),
        'Losartan Potassium 50mg',
      );
      await tester.tap(find.byKey(const Key('medicine_form_category')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Analgesics').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('medicine_form_selling_price')),
        '65.00',
      );
      await tester.tap(find.byKey(const Key('medicine_form_submit')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('medicine_picker_dialog')), findsNothing);
      expect(selected?.name, 'Losartan Potassium 50mg');
      expect(find.text('Losartan Potassium 50mg'), findsOneWidget);
      expect(
        provider.selectableMedicines
            .any((m) => m.name == 'Losartan Potassium 50mg'),
        isTrue,
      );
    });

    testWidgets(
        'Pharmacist hides + New Medicine, resolves selectedMedicineId, and recovers from load error via Retry',
        (WidgetTester tester) async {
      // Fail initial ID-resolution fetch and first picker open, then succeed on Retry.
      final service = _InMemoryMedicineService()..remainingFetchFailures = 2;
      final provider = MedicineProvider(service: service);
      final auth = await _authenticatedProvider('pharmacist');
      addTearDown(() {
        provider.dispose();
        auth.dispose();
      });

      await tester.pumpWidget(
        _wrapWithProviders(
          medicineProvider: provider,
          authProvider: auth,
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(24),
              child: MedicineSelector(
                selectedMedicineId: 1,
                allowClear: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initial load failed -> open picker -> error state + Retry recovers and resolves ID 1
      await tester.tap(find.byKey(const Key('medicine_selector_trigger')));
      await tester.pumpAndSettle();
      expect(find.text('Could not load medicines'), findsOneWidget);
      expect(
        find.byKey(const Key('medicine_picker_new_medicine')),
        findsNothing,
      );

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('medicine_picker_item_1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('medicine_picker_cancel')));
      await tester.pumpAndSettle();

      // Trigger now displays auto-resolved medicine ID 1 without clear button
      expect(find.text('Panadol ActiFast'), findsOneWidget);
      expect(find.byKey(const Key('medicine_selector_clear')), findsNothing);
    });
  });
}
