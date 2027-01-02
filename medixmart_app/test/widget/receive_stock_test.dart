import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:medixmart_app/providers/medicine_provider.dart';
import 'package:medixmart_app/providers/supplier_provider.dart';
import 'package:medixmart_app/services/medicine_service.dart';
import 'package:medixmart_app/services/supplier_service.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/models/api_exception.dart';
import 'package:medixmart_app/models/medicine_model.dart';
import 'package:medixmart_app/widgets/mm_date_picker_field.dart';
import 'package:medixmart_app/screens/stock/receive_stock_screen.dart';

class _Api extends Fake implements ApiClient {
  Map? saved;
  bool unavailable = true;
  @override
  Future<Map<String, dynamic>> get(String endpoint,
          {Map<String, dynamic>? queryParameters,
          bool requiresAuth = true}) async =>
      {
        'data': [
          if (endpoint == '/suppliers')
            {
              'id': 1,
              'name': 'Distributor',
              'phone': '0112223333',
              'is_active': true
            },
          if (endpoint == '/medicines')
            {
              'id': 2,
              'name': 'Test tablets',
              'category_id': 1,
              'selling_price': 20,
              'is_active': true
            },
        ]
      };
  @override
  Future<Map<String, dynamic>> post(String endpoint,
      {Object? body,
      Map<String, dynamic>? queryParameters,
      bool requiresAuth = true}) async {
    expect(endpoint, '/batches');
    expect(requiresAuth, isTrue);
    if (unavailable) {
      throw const ApiException(
          code: 'ROUTE_NOT_FOUND', message: 'Missing', statusCode: 404);
    }
    saved = body as Map;
    return {
      'data': {'id': 42}
    };
  }
}

void main() {
  for (final width in [375.0, 1200.0]) {
    testWidgets('Validate, preview, retry and receive at $width',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 812);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _Api();
      await tester.pumpWidget(MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider(
              create: (_) => MedicineProvider(service: MedicineService(api))),
          ChangeNotifierProvider(
              create: (_) => SupplierProvider(service: SupplierService(api))),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: ReceiveStockScreen(),
          ),
        ),
      ));
      Finder key(String id) => find.byKey(Key(id));
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> enter(String id, String text) async {
        await tester.enterText(key(id), text);
        await tester.pump();
      }

      String value(String id) =>
          tester.widget<TextField>(key(id)).controller!.text;
      final form = tester.state<FormState>(find.byType(Form));
      expect(find.text('Fill with sample data'), findsNothing);
      await enter('batch_number', 'X' * 51);
      await enter('quantity', '0');
      await enter('purchase_price', '1.234');
      await tap(find.text('Save stock'));
      expect(find.textContaining('50 characters'), findsOneWidget);
      expect(find.textContaining('decimal places'), findsOneWidget);
      expect(find.textContaining('greater than zero'), findsOneWidget);
      final now = DateUtils.dateOnly(DateTime.now());
      final tomorrow = DateUtils.addDaysToDate(now, 1);
      final fields =
          tester.widgetList<MmDatePickerField>(find.byType(MmDatePickerField));
      final received = fields.singleWhere((w) => w.label == 'Received date');
      final expiry = fields.singleWhere((w) => w.label == 'Expiry date');
      expect(received.validator!(tomorrow), isNotNull);
      expect(received.validator!(now), isNull);
      expect(expiry.validator!(now), isNotNull);
      expect(expiry.validator!(tomorrow), isNull);
      await tap(find.text('Reset'));
      expect(tester.state<FormState>(find.byType(Form)), same(form));
      await tap(key('supplier_selector_trigger'));
      await tap(key('supplier_picker_item_1'));
      await tap(key('medicine_selector_trigger'));
      await tap(key('medicine_picker_item_2'));
      expect(value('selling_price'), '20.00');
      await enter('batch_number', 'B-123');
      await enter('quantity', '100');
      await enter('purchase_price', '12.5');
      await enter('selling_price', '25.75');
      expiry.onChanged!(tomorrow);
      await tester.pumpAndSettle();
      expect(find.text('Rs. 1,250.00'), findsOneWidget);
      await tap(find.text('Preview receipt'));
      expect(find.textContaining('Rs. 12.50'), findsOneWidget);
      await tap(find.text('Back to form'));
      await tap(find.text('Save stock'));
      expect(find.textContaining('unavailable on this server'), findsOneWidget);
      expect(value('batch_number'), 'B-123');
      api.unavailable = false;
      await tap(find.text('Save stock'));
      expect(api.saved?['selling_price'], '25.75');
      expect(api.saved?['purchase_price'], '12.50');
      expect(api.saved?['supplier_id'], 1);
      expect(api.saved?['medicine_id'], 2);
      expect(value('batch_number'), isEmpty);
    });
  }

  testWidgets('ReceiveStockScreen pre-selects initialMedicine and selling price',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 812);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _Api();
    var handledCount = 0;
    const preselected = MedicineModel(
      id: 2,
      categoryId: 1,
      categoryName: 'Antibiotics',
      name: 'Amoxicillin 250mg Cap',
      sellingPrice: 450.0,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider(
            create: (_) => MedicineProvider(service: MedicineService(api)),
          ),
          ChangeNotifierProvider(
            create: (_) => SupplierProvider(service: SupplierService(api)),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ReceiveStockScreen(
              initialMedicine: preselected,
              onInitialMedicineHandled: () => handledCount++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(handledCount, 1);
    expect(find.text('Amoxicillin 250mg Cap'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('selling_price')))
          .controller!
          .text,
      '450.00',
    );
  });
}
