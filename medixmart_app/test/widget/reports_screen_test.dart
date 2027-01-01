import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/models/api_exception.dart';
import 'package:medixmart_app/screens/reports/reports_screen.dart';
import 'package:medixmart_app/services/report_service.dart';

class FakeReports implements ReportService {
  int salesCalls = 0;
  int stockCalls = 0;
  bool fail = false;

  @override
  Future<ReportData> sales(DateTime from, DateTime to) async {
    salesCalls++;
    if (fail) {
      throw const ApiException(code: 'NETWORK_ERROR',
          message: 'Server unavailable', statusCode: 0);
    }
    return const ReportData(rows: [], totals: {
      'transactions': 0, 'total_amount': '0.00',
      'paid_amount': '0.00', 'credit_amount': '0.00',
    });
  }

  @override
  Future<ReportData> stock() async {
    stockCalls++;
    return const ReportData(rows: [
      {'name': 'Test medicine', 'category': 'Test category',
        'reorder_level': 5, 'total_stock': 9, 'sellable_stock': 5,
        'low_stock': true},
    ], totals: {
      'medicines': 1, 'total_stock': 9, 'sellable_stock': 5, 'low_stock': 1,
    });
  }
}

void main() {
  test('report data rejects malformed envelopes and formats calendar dates', () {
    expect(() => ReportData.fromResponse({'data': {'rows': []}}),
        throwsA(isA<ApiException>()));
    expect(() => ReportData.fromResponse({'data': {
      'rows': [123], 'totals': <String, dynamic>{},
    }}), throwsA(isA<ApiException>()));
    expect(ReportService.dateString(DateTime(2027, 1, 2)), '2027-01-02');
  });

  testWidgets('loads sales, switches to stock, and refreshes', (tester) async {
    final service = FakeReports();
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: ReportsScreen(service: service),
    )));
    await tester.pumpAndSettle();
    expect(service.salesCalls, 1);
    expect(find.text('No records for this report.'), findsOneWidget);
    await tester.tap(find.text('Stock'));
    await tester.pumpAndSettle();
    expect(service.stockCalls, 1);
    expect(find.text('Test medicine'), findsOneWidget);
    expect(find.text('Yes'), findsOneWidget);
    await tester.tap(find.byTooltip('Refresh report'));
    await tester.pumpAndSettle();
    expect(service.stockCalls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows error and retries without stale data', (tester) async {
    final service = FakeReports()..fail = true;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: ReportsScreen(service: service),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Server unavailable'), findsOneWidget);
    service.fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(service.salesCalls, 2);
    expect(find.text('Server unavailable'), findsNothing);
    expect(find.text('No records for this report.'), findsOneWidget);
  });
  testWidgets('CSV and Excel buttons pass correct bytes and file metadata', (tester) async {
    final service = FakeReports();
    final names = <String>[];
    final types = <String>[];
    final files = <Uint8List>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: ReportsScreen(service: service, fileSaver: (bytes, name, mime) async {
        files.add(bytes);
        names.add(name);
        types.add(mime);
        return name;
      }),
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Download CSV'));
    await tester.pumpAndSettle();
    expect(names.single, startsWith('sales-'));
    expect(names.single, endsWith('.csv'));
    expect(types.single, 'text/csv;charset=utf-8');
    expect(utf8.decode(files.single), contains('"Transactions",0'));

    await tester.tap(find.text('Stock'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download Excel'));
    await tester.pumpAndSettle();
    expect(names.last, startsWith('stock-'));
    expect(names.last, endsWith('.xlsx'));
    expect(types.last, 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    final zip = ZipDecoder().decodeBytes(files.last);
    final sheet = utf8.decode(zip.files.singleWhere(
      (f) => f.name == 'xl/worksheets/sheet1.xml',
    ).content);
    expect(sheet, contains('Test medicine'));
    expect(sheet, contains('Sellable units'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('export locks controls until saver completes and permits retry', (tester) async {
    final service = FakeReports();
    final pending = Completer<String>();
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: ReportsScreen(service: service, fileSaver: (bytes, name, mime) {
        attempts++;
        if (attempts == 1) return pending.future;
        return Future.value(name);
      }),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download CSV'));
    await tester.pump();
    expect(find.text('Preparing report file…'), findsOneWidget);
    final stockChip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Stock'),
    );
    expect(stockChip.onSelected, isNull);
    expect(tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == 'Refresh report',
      ),
    ).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Download Excel'),
    ).onPressed, isNull);

    pending.completeError(StateError('Simulated file save failure'));
    await tester.pumpAndSettle();
    expect(find.text('Report export failed. Please retry.'), findsOneWidget);
    expect(find.text('Preparing report file…'), findsNothing);
    await tester.tap(find.text('Download CSV'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(service.salesCalls, 1);
    expect(tester.takeException(), isNull);
  });

}
