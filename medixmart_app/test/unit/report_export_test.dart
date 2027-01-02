import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/services/report_export.dart';
import 'package:medixmart_app/services/report_service.dart';

void main() {
  const stock = ReportData(rows: [
    {'name': '=HYPERLINK("example")', 'category': 'A, B & C',
      'reorder_level': 5, 'total_stock': 9, 'sellable_stock': 5,
      'low_stock': true},
    {'name': 'Second medicine', 'category': 'Other',
      'reorder_level': 1, 'total_stock': 4, 'sellable_stock': 4,
      'low_stock': false},
  ], totals: {'medicines': 2, 'total_stock': 13,
    'sellable_stock': 9, 'low_stock': 1});

  test('CSV includes every row, escaped text, and summary totals', () {
    final csv = utf8.decode(ReportExport.fromReport(stock, sales: false).csv());
    expect(csv, contains("'=HYPERLINK("));
    expect(csv, contains('"A, B & C"'));
    expect(csv, contains('""example""'));
    expect(csv, contains('"Second medicine"'));
    expect(csv, contains('"Physical units",13'));
    expect(csv, contains('"Sellable units",9'));
    expect(csv, contains('"Low-stock items",1'));
  });

  test('XLSX is a ZIP workbook containing numeric cells and literal strings', () {
    final bytes = ReportExport.fromReport(stock, sales: false).xlsx();
    final zip = ZipDecoder().decodeBytes(bytes);
    final files = {for (final f in zip.files) f.name: f};
    expect(files.keys, containsAll([
      '[Content_Types].xml', '_rels/.rels', 'xl/workbook.xml',
      'xl/_rels/workbook.xml.rels', 'xl/worksheets/sheet1.xml',
    ]));
    final sheet = utf8.decode(files['xl/worksheets/sheet1.xml']!.content);
    expect(sheet, contains('<c r="D3"><v>9</v></c>'));
    expect(sheet, contains('<c r="E3"><v>5</v></c>'));
    expect(sheet, contains('A, B &amp; C'));
    expect(sheet, contains('=HYPERLINK(&quot;example&quot;)'));
    expect(sheet, isNot(contains('<f>')));
    expect(sheet, contains('Low-stock items'));
  });

  test('empty sales exports preserve dates and zero summary', () {
    const sales = ReportData(rows: [], totals: {'transactions': 0,
      'total_amount': '0.00', 'paid_amount': '0.00', 'credit_amount': '0.00'});
    final csv = utf8.decode(ReportExport.fromReport(sales, sales: true,
      from: DateTime(2027, 1, 1), to: DateTime(2027, 1, 2)).csv());
    expect(csv, contains('"From","2027-01-01","To","2027-01-02"'));
    expect(csv, contains('"Transactions",0'));
    expect(csv, contains('"Sales (LKR)",0'));
  });

  test('XLSX strips disallowed XML control chars while preserving valid Unicode and entities', () {
    const tricky = ReportData(rows: [
      {
        'name': 'Tab\tLF\nCR\rBad\x00\x08\x1F <A&B> "Q" කොළඹ 💊',
        'category': 'Plain',
        'reorder_level': 2,
        'total_stock': 5,
        'sellable_stock': 5,
        'low_stock': false,
      },
    ], totals: {
      'medicines': 1,
      'total_stock': 5,
      'sellable_stock': 5,
      'low_stock': 0,
    });
    final bytes = ReportExport.fromReport(tricky, sales: false).xlsx();
    final zip = ZipDecoder().decodeBytes(bytes);
    final sheet = utf8.decode(
      zip.files.firstWhere((f) => f.name == 'xl/worksheets/sheet1.xml').content,
    );
    expect(
      sheet,
      contains('Tab\tLF\nCR\rBad &lt;A&amp;B&gt; &quot;Q&quot; කොළඹ 💊'),
    );
    expect(sheet.contains('\x00'), isFalse);
    expect(sheet.contains('\x08'), isFalse);
    expect(sheet.contains('\x1F'), isFalse);
  });
}
