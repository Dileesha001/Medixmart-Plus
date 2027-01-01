import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/api_client.dart';
import '../../services/customer_service.dart';

Future<Customer?> showCustomerPicker(
  BuildContext context, {
  CustomerService? service,
}) {
  final providedService = service ?? context.read<CustomerService?>();
  final sharedClient =
      providedService == null ? context.read<ApiClient?>() : null;
  return showDialog<Customer>(
    context: context,
    builder: (_) => _CustomerPicker(
      service: providedService ??
          (sharedClient != null ? CustomerService(sharedClient) : null),
    ),
  );
}

class _CustomerPicker extends StatefulWidget {
  final CustomerService? service;
  const _CustomerPicker({this.service});
  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> {
  late final CustomerService _service;
  ApiClient? _ownedFallbackClient;
  final _search = TextEditingController();
  List<Customer> _rows = [];
  String? _error;
  bool _loading = false;
  int _request = 0;
  @override
  void initState() {
    super.initState();
    if (widget.service != null) {
      _service = widget.service!;
    } else {
      _ownedFallbackClient = ApiClient();
      _service = CustomerService(_ownedFallbackClient!);
    }
    _load();
  }
  @override
  void dispose() {
    _search.dispose();
    _ownedFallbackClient?.close();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() { _loading = true; _error = null; });
    try {
      final rows = await _service.list(search: _search.text.trim());
      if (mounted && request == _request) setState(() => _rows = rows);
    } catch (error) {
      if (mounted && request == _request) setState(() => _error = error.toString());
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Select registered customer'),
    content: SizedBox(width: 400, height: 360, child: Column(children: [
      TextField(controller: _search, onSubmitted: (_) => _load(),
        decoration: InputDecoration(labelText: 'Name or phone',
          suffixIcon: IconButton(onPressed: _load, icon: const Icon(Icons.search)))),
      Expanded(child: _loading ? const Center(child: CircularProgressIndicator())
          : _error != null ? Center(child: Text(_error!))
          : _rows.isEmpty ? const Center(child: Text('No customers found.'))
          : ListView.builder(itemCount: _rows.length, itemBuilder: (context, index) {
              final c = _rows[index];
              return ListTile(title: Text(c.name),
                subtitle: Text('${c.phone} · Rs. ${c.balance.toStringAsFixed(2)}'),
                onTap: () => Navigator.of(context).pop(c));
            })),
    ])),
    actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel'))],
  );
}
