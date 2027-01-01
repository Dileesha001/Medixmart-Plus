import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/providers/dashboard_provider.dart';
import 'package:medixmart_app/screens/credit/outstanding_credit_screen.dart';
import 'package:medixmart_app/screens/customers/customers_screen.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/customer_service.dart';
import 'package:provider/provider.dart';

class _FakeCustomers extends CustomerService {
  _FakeCustomers() : super(ApiClient());
  final rows = <Customer>[
    const Customer(id: 1, name: 'Test Customer', phone: '0771234567',
      dateOfBirth: null, creditLimit: 5000, balance: 100),
  ];
  String lastAmount = '';

  @override
  Future<List<Customer>> list({String search = ''}) async =>
      rows.where((c) => c.name.toLowerCase().contains(search.toLowerCase())).toList();

  @override
  Future<Customer> save({int? id, required Map<String, dynamic> data}) async {
    final customer = Customer(id: id ?? rows.length + 1,
      name: data['name'] as String, phone: data['phone'] as String,
      dateOfBirth: data['date_of_birth'] as String?,
      creditLimit: (data['credit_limit'] as num).toDouble(), balance: 0);
    if (id == null) {
      rows.add(customer);
    } else {
      rows[rows.indexWhere((c) => c.id == id)] = customer;
    }
    return customer;
  }

  @override
  Future<CreditReport> outstandingCredit({String search = ''}) async =>
      CreditReport([CreditCustomer(1, 'Test Customer', '0771234567',
        lastAmount.isEmpty ? 100 : 75, null)], lastAmount.isEmpty ? 100 : 75);

  @override
  Future<void> recordPayment(int id, String amount, String method) async {
    lastAmount = amount;
    final idx = rows.indexWhere((c) => c.id == id);
    if (idx != -1) {
      final current = rows[idx];
      rows[idx] = Customer(
        id: current.id,
        name: current.name,
        phone: current.phone,
        dateOfBirth: current.dateOfBirth,
        creditLimit: current.creditLimit,
        balance: current.balance - double.parse(amount),
      );
    }
  }

  @override
  Future<List<Map<String, dynamic>>> birthdaysToday() async => [];
}

class _DelayedPayment extends _FakeCustomers {
  final completion = Completer<void>();
  int payments = 0;
  int reports = 0;

  @override
  Future<CreditReport> outstandingCredit({String search = ''}) async {
    reports++;
    return super.outstandingCredit(search: search);
  }

  @override
  Future<void> recordPayment(int id, String amount, String method) async {
    payments++;
    await completion.future;
    await super.recordPayment(id, amount, method);
  }
}

void main() {
  testWidgets('customer directory searches and adds a customer', (tester) async {
    final service = _FakeCustomers();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CustomersScreen(service: service))));
    await tester.pumpAndSettle();
    expect(find.text('Test Customer'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'missing');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('No customers found.'), findsOneWidget);
    await tester.tap(find.text('Add customer'));
    await tester.pumpAndSettle();
    final fields = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextFormField));
    await tester.enterText(fields.at(0), 'New Customer');
    await tester.enterText(fields.at(1), '0777654321');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(service.rows.length, 2);
  });

  testWidgets('outstanding credit records a payment', (tester) async {
    final service = _FakeCustomers();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CustomersScreen(service: service))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Outstanding credit'));
    await tester.pumpAndSettle();
    expect(find.text('Total: Rs. 100.00'), findsOneWidget);
    await tester.tap(find.text('Record payment'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '25');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(service.lastAmount, '25');
    expect(find.text('Total: Rs. 75.00'), findsOneWidget);
  });

  testWidgets('Back keeps a pending payment open until the report refreshes', (tester) async {
    final service = _DelayedPayment();
    await tester.pumpWidget(MaterialApp(home: OutstandingCreditScreen(service: service)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record payment'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '25');
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(service.payments, 1);
    expect(service.reports, 1);
    service.completion.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Total: Rs. 75.00'), findsOneWidget);
    expect(service.payments, 1);
    expect(service.reports, 2);
  });

  testWidgets(
      'recording a payment marks DashboardProvider dirty and refreshes CustomersScreen on return',
      (tester) async {
    final service = _FakeCustomers();
    final dashboardProvider = DashboardProvider(
      customerService: service,
      autoRefreshInterval: null,
    );
    addTearDown(dashboardProvider.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<CustomerService>.value(value: service),
          ChangeNotifierProvider<DashboardProvider>.value(
            value: dashboardProvider,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: CustomersScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Balance: Rs. 100.00'), findsOneWidget);
    expect(dashboardProvider.isDirty, isFalse);

    await tester.tap(find.text('Outstanding credit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record payment'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '25');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(dashboardProvider.isDirty, isTrue);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.textContaining('Balance: Rs. 75.00'), findsOneWidget);
  });
}
