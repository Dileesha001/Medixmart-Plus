import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/dashboard_provider.dart';
import '../../services/customer_service.dart';
import '../../widgets/mm_server_status_banner.dart';

class OutstandingCreditScreen extends StatefulWidget {
  final CustomerService service;
  final VoidCallback? onPaymentRecorded;
  const OutstandingCreditScreen({
    super.key,
    required this.service,
    this.onPaymentRecorded,
  });
  @override
  State<OutstandingCreditScreen> createState() => _OutstandingCreditScreenState();
}

class _OutstandingCreditScreenState extends State<OutstandingCreditScreen> {
  final _search = TextEditingController();
  CreditReport? _report;
  String? _error;
  bool _loading = true;
  int _request = 0;

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _search.dispose(); super.dispose(); }

  Future<void> _load() async {
    final request = ++_request;
    setState(() { _loading = true; _error = null; });
    try {
      final report = await widget.service.outstandingCredit(search: _search.text.trim());
      if (mounted && request == _request) setState(() => _report = report);
    } catch (error) {
      if (mounted && request == _request) setState(() => _error = error.toString());
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _record(CreditCustomer customer) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PaymentDialog(service: widget.service, customer: customer),
    );
    if (saved == true && mounted) {
      widget.onPaymentRecorded?.call();
      context.read<DashboardProvider?>()?.markDirty();
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Outstanding credit')),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MmServerStatusBanner(onReconnected: () => unawaited(_load())),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                controller: _search,
                onSubmitted: (_) => _load(),
                decoration: InputDecoration(
                  labelText: 'Search name or phone',
                  suffixIcon: IconButton(onPressed: _load, icon: const Icon(Icons.search)),
                ),
              ),
              const SizedBox(height: 12),
              if (_report != null)
                Text('Total: Rs. ${_report!.total.toStringAsFixed(2)}',
                    style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              Expanded(child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(_error!), TextButton(onPressed: _load, child: const Text('Retry')),
                        ]))
                      : (_report?.customers.isEmpty ?? true)
                          ? const Center(child: Text('No outstanding credit found.'))
                          : ListView.builder(
                              itemCount: _report!.customers.length,
                              itemBuilder: (context, index) {
                                final c = _report!.customers[index];
                                final date = c.lastPayment?.split('T').first ?? 'None';
                                return Card(child: ListTile(
                                  title: Text(c.name),
                                  subtitle: Text('${c.phone}\nRs. ${c.balance.toStringAsFixed(2)} · Last payment: $date'),
                                  isThreeLine: true,
                                  trailing: TextButton(onPressed: () => _record(c), child: const Text('Record payment')),
                                ));
                              },
                            )),
            ]),
          ),
        ),
      ],
    ),
  );
}

class _PaymentDialog extends StatefulWidget {
  final CustomerService service;
  final CreditCustomer customer;
  const _PaymentDialog({required this.service, required this.customer});
  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  final _amount = TextEditingController();
  String _method = 'cash';
  String? _error;
  bool _saving = false;
  @override
  void dispose() { _amount.dispose(); super.dispose(); }

  Future<void> _save() async {
    final text = _amount.text.trim();
    final amount = double.tryParse(text);
    if (!RegExp(r'^\d{1,8}(\.\d{1,2})?$').hasMatch(text) ||
        amount == null || amount <= 0 || amount > widget.customer.balance) {
      setState(() => _error = 'Enter an amount within the outstanding balance.');
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await widget.service.recordPayment(widget.customer.id, text, _method);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) setState(() { _saving = false; _error = error.toString(); });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text('Record payment · ${widget.customer.name}'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Outstanding: Rs. ${widget.customer.balance.toStringAsFixed(2)}'),
        TextField(controller: _amount, keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Amount')),
        DropdownButton<String>(
          value: _method,
          items: const [
            DropdownMenuItem(value: 'cash', child: Text('Cash')),
            DropdownMenuItem(value: 'card', child: Text('Card')),
            DropdownMenuItem(value: 'bank_transfer', child: Text('Bank transfer')),
          ],
          onChanged: _saving ? null : (v) => setState(() => _method = v!),
        ),
        if (_error != null) Text(_error!),
      ])),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save')),
      ],
    ),
  );
}
