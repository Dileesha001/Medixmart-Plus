import 'api_client.dart';

class Customer {
  final int id;
  final String name;
  final String phone;
  final String? dateOfBirth;
  final double creditLimit;
  final double balance;

  const Customer({
    required this.id,
    required this.name,
    required this.phone,
    required this.dateOfBirth,
    required this.creditLimit,
    required this.balance,
  });

  factory Customer.fromJson(Map<String, dynamic> json) => Customer(
    id: (json['id'] as num).toInt(),
    name: json['name'] as String,
    phone: json['phone'] as String,
    dateOfBirth: (json['date_of_birth'] as String?)?.split('T').first,
    creditLimit: double.tryParse('${json['credit_limit']}') ?? 0,
    balance: double.tryParse('${json['current_balance']}') ?? 0,
  );
}

class CustomerService {
  final ApiClient client;
  CustomerService(this.client);

  Future<List<Customer>> list({String search = ''}) async {
    final customers = <Customer>[];
    var page = 1;
    var hasNext = true;
    while (hasNext) {
      final response = await client.get('/customers', queryParameters: {
        'search': search, 'page': page, 'limit': 100,
      });
      customers.addAll((response['data'] as List<dynamic>)
          .map((item) => Customer.fromJson(item as Map<String, dynamic>)));
      hasNext = (response['meta'] as Map<String, dynamic>?)?['hasNextPage'] == true;
      page++;
    }
    return customers;
  }

  Future<Customer> save({int? id, required Map<String, dynamic> data}) async {
    final response = id == null
        ? await client.post('/customers', body: data)
        : await client.put('/customers/$id', body: data);
    return Customer.fromJson(response['data'] as Map<String, dynamic>);
  }

  Future<CreditReport> outstandingCredit({String search = ''}) async {
    final response = await client.get('/customers/outstanding-credit',
        queryParameters: {'search': search});
    final rows = (response['data'] as List<dynamic>)
        .map((row) => CreditCustomer.fromJson(row as Map<String, dynamic>))
        .toList();
    final total = (response['meta'] as Map<String, dynamic>)['total'] as num;
    return CreditReport(rows, total.toDouble());
  }

  Future<void> recordPayment(int id, String amount, String method) async {
    await client.post('/customers/$id/payments', body: {
      'amount': amount,
      'payment_method': method,
    });
  }

  Future<List<Map<String, dynamic>>> birthdaysToday() async {
    final response = await client.get('/customers/birthdays-today');
    return (response['data'] as List<dynamic>).cast<Map<String, dynamic>>();
  }
}

class CreditCustomer {
  final int id;
  final String name;
  final String phone;
  final double balance;
  final String? lastPayment;
  const CreditCustomer(this.id, this.name, this.phone, this.balance, this.lastPayment);

  factory CreditCustomer.fromJson(Map<String, dynamic> json) => CreditCustomer(
    (json['id'] as num).toInt(),
    json['name'] as String,
    json['phone'] as String,
    double.parse(json['current_balance'].toString()),
    json['last_payment_date'] as String?,
  );
}

class CreditReport {
  final List<CreditCustomer> customers;
  final double total;
  const CreditReport(this.customers, this.total);
}
