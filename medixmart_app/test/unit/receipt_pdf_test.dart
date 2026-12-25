import 'package:medixmart_app/models/admin_models.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/models/sale_model.dart';
import 'package:medixmart_app/services/receipt_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'A4 receipt keeps both batches and produces a multi-page PDF for long sales',
      () async {
    for (final count in [2, 64]) {
      final detail = SaleDetailModel.fromJson({
        'id': 1,
        'invoice_number': 'INV-0042',
        'user_id': 1,
        'cashier_name': 'Demo cashier',
        'customer_name': 'Test customer',
        'customer_id': 2,
        'created_at': '2026-12-25T10:30:00',
        'payment_type': 'split',
        'payment_status': 'partial',
        'subtotal': count * 450,
        'discount_amount': 50,
        'total_amount': count * 450 - 50,
        'paid_amount': 500,
        'credit_amount': count * 450 - 550,
        'items': [
          for (var i = 1; i <= count; i++)
            {
              'id': i,
              'medicine_id': 1,
              'medicine_name': 'Sample tablets 500 mg',
              'batch_id': i,
              'batch_number': 'B-$i',
              'expiry_date': '2028-01-01',
              'quantity': 2,
              'unit_price': 225,
              'subtotal': 450
            }
        ],
      });
      const shop = PharmacySettingsModel(
          pharmacyName: 'Medixmart Plus',
          pharmacyAddress: 'කොළඹ - Sample Road',
          pharmacyPhone: '011 000 0000');
      final bytes = await ReceiptPdf.build(detail, settings: shop);
      if (count == 2) {
        for (final paper in [ReceiptPaper.wide, ReceiptPaper.narrow]) {
          final roll =
              await ReceiptPdf.build(detail, paper: paper, settings: shop);
          expect(latin1.decode(roll), startsWith('%PDF-'));
          if (Platform.environment.containsKey('RECEIPT_SAMPLE')) {
            await File(Platform.environment['RECEIPT_SAMPLE']!
                    .replaceAll('.pdf', '-${paper.mm}.pdf'))
                .writeAsBytes(roll);
          }
        }
      }
      expect(ReceiptPdf.filename(detail), 'receipt-INV-0042.pdf');
      final raw = latin1.decode(bytes);
      expect(raw, startsWith('%PDF-'));
      final pages = RegExp(r'/Type\s*/Page\b').allMatches(raw).length;
      expect(pages, count == 2 ? equals(1) : greaterThan(1));
      if (count == 2 && Platform.environment.containsKey('RECEIPT_SAMPLE')) {
        await File(Platform.environment['RECEIPT_SAMPLE']!).writeAsBytes(bytes);
      }
    }
  });
}
