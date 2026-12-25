import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:medixmart_app/providers/medicine_provider.dart';
import 'package:medixmart_app/providers/supplier_provider.dart';
import 'package:medixmart_app/services/medicine_service.dart';
import 'package:medixmart_app/services/supplier_service.dart';
import 'package:medixmart_app/screens/stock/receive_stock_screen.dart';

class _Medicines extends Fake implements MedicineService {}

class _Suppliers extends Fake implements SupplierService {}

void main() {
  for (final width in [375.0, 1200.0]) {
    testWidgets('Receive stock at $width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider(
                create: (_) => MedicineProvider(service: _Medicines())),
            ChangeNotifierProvider(
                create: (_) => SupplierProvider(service: _Suppliers())),
          ],
          child: MaterialApp(
              home: Scaffold(
                  body: ReceiveStockScreen(
                      showMenuButton: width < 600, onOpenDrawer: () {})))));
      Future<void> press(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await press('Preview receipt');
      expect(find.text('Enter a batch number'), findsOneWidget);
      await press('Fill with sample data');
      expect(find.text('LKR 1250.00'), findsOneWidget);
      await tester.enterText(find.byType(EditableText).at(1), '-1');
      await press('Preview receipt');
      expect(find.text('Enter a positive whole number'), findsOneWidget);
      await press('Fill with sample data');
      await press('Preview receipt');
      expect(find.text('Stock receipt preview'), findsOneWidget);
      await press('Back to form');
      await press('Reset');
      expect(find.text('DEMO-001'), findsNothing);
    });
  }
}
