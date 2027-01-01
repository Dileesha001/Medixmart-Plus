import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/dashboard_provider.dart';
import '../../services/api_client.dart';
import '../../services/customer_service.dart';
import '../../utils/keyboard_shortcuts.dart';
import '../credit/outstanding_credit_screen.dart';

class CustomersScreen extends StatefulWidget {
  final bool showMenuButton;
  final VoidCallback? onOpenDrawer;
  final CustomerService? service;

  const CustomersScreen({super.key, this.showMenuButton = false, this.onOpenDrawer, this.service});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  late final CustomerService _service;
  ApiClient? _ownedFallbackClient;
  final _search = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  VoidCallback? _unregisterShortcuts;
  List<Customer> _customers = [];
  bool _loading = true;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    final provided = widget.service ?? context.read<CustomerService?>();
    if (provided != null) {
      _service = provided;
    } else {
      final sharedClient = context.read<ApiClient?>();
      if (sharedClient != null) {
        _service = CustomerService(sharedClient);
      } else {
        _ownedFallbackClient = ApiClient();
        _service = CustomerService(_ownedFallbackClient!);
      }
    }
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _unregisterShortcuts?.call();
    _unregisterShortcuts = MmShortcutScope.maybeOf(context)?.register(
      MmWorkspaceShortcutRegistration(
        resolveSearchFocusNode: () => _searchFocusNode,
        onRefresh: () => unawaited(_load()),
      ),
    );
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() { _loading = true; _error = null; });
    try {
      final customers = await _service.list(search: _search.text.trim());
      if (!mounted || request != _request) return;
      setState(() => _customers = customers);
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _edit([Customer? customer]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _CustomerForm(service: _service, customer: customer),
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _showCredit() async {
    var paymentRecorded = false;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => OutstandingCreditScreen(
        service: _service,
        onPaymentRecorded: () {
          paymentRecorded = true;
          context.read<DashboardProvider?>()?.markDirty();
        },
      ),
    ));
    if (paymentRecorded && mounted) {
      await _load();
    }
  }

  void _showBirthdays() {
    final future = _service.birthdaysToday();
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Today’s birthdays'),
        content: SizedBox(
          width: 360,
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.hasError) return Text(snapshot.error.toString());
              if (!snapshot.hasData) return const LinearProgressIndicator();
              final rows = snapshot.data!;
              if (rows.isEmpty) return const Text('No birthdays today.');
              return SingleChildScrollView(child: Column(
                mainAxisSize: MainAxisSize.min,
                children: rows.map((c) => ListTile(
                  title: Text(c['name'] as String),
                  subtitle: Text(c['phone'] as String),
                )).toList(),
              ));
            },
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
      ),
    );
  }

  @override
  void dispose() {
    _unregisterShortcuts?.call();
    _searchFocusNode.dispose();
    _search.dispose();
    _ownedFallbackClient?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              if (widget.showMenuButton)
                IconButton(onPressed: widget.onOpenDrawer, icon: const Icon(Icons.menu)),
              Text('Customers', style: Theme.of(context).textTheme.headlineMedium),
              FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.person_add), label: const Text('Add customer')),
              OutlinedButton(onPressed: _showCredit, child: const Text('Outstanding credit')),
              OutlinedButton(onPressed: _showBirthdays, child: const Text('Today’s birthdays')),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _search,
            focusNode: _searchFocusNode,
            onSubmitted: (_) => _load(),
            decoration: InputDecoration(
              labelText: 'Search by name or phone',
              suffixIcon: IconButton(onPressed: _load, icon: const Icon(Icons.search)),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error!), TextButton(onPressed: _load, child: const Text('Retry')),
                      ]))
                    : _customers.isEmpty
                        ? const Center(child: Text('No customers found.'))
                        : ListView.builder(
                            itemCount: _customers.length,
                            itemBuilder: (context, index) {
                              final customer = _customers[index];
                              return Card(
                                child: ListTile(
                                  title: Text(customer.name),
                                  subtitle: Text('${customer.phone}\nBalance: Rs. ${customer.balance.toStringAsFixed(2)}'),
                                  isThreeLine: true,
                                  trailing: IconButton(
                                    tooltip: 'Edit customer',
                                    onPressed: () => _edit(customer),
                                    icon: const Icon(Icons.edit),
                                  ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}

class _CustomerForm extends StatefulWidget {
  final CustomerService service;
  final Customer? customer;
  const _CustomerForm({required this.service, this.customer});

  @override
  State<_CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends State<_CustomerForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _limit;
  String? _dob;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final customer = widget.customer;
    _name = TextEditingController(text: customer?.name ?? '');
    _phone = TextEditingController(text: customer?.phone ?? '');
    _limit = TextEditingController(text: (customer?.creditLimit ?? 5000).toStringAsFixed(2));
    _dob = customer?.dateOfBirth;
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _limit.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_dob ?? '') ?? DateTime(1990),
      firstDate: DateTime(1900),
      lastDate: today,
    );
    if (date != null && mounted) {
      final value = '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
      setState(() => _dob = value);
    }
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() { _saving = true; _error = null; });
    try {
      await widget.service.save(id: widget.customer?.id, data: {
        'name': _name.text.trim(),
        'phone': _phone.text.trim(),
        'date_of_birth': _dob,
        'credit_limit': double.parse(_limit.text.trim()),
      });
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) setState(() { _error = error.toString(); _saving = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.customer == null ? 'Add customer' : 'Edit customer'),
      content: SizedBox(
        width: 360,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Name'),
                validator: (v) => v == null || v.trim().isEmpty || v.trim().length > 100 ? 'Enter a name up to 100 characters' : null,
              ),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone'),
                validator: (v) => v == null || !RegExp(r'^\+?[0-9][0-9 ()-]{5,18}[0-9]$').hasMatch(v.trim()) || v.trim().length > 20 ? 'Enter a valid phone number' : null,
              ),
              TextFormField(
                controller: _limit,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Credit limit'),
                validator: (v) {
                  final amount = double.tryParse(v?.trim() ?? '');
                  return amount == null || !amount.isFinite || amount < 0 || amount > 99999999.99 ? 'Enter a valid amount' : null;
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_dob ?? 'Date of birth (optional)'),
                trailing: _dob == null ? null : IconButton(onPressed: () => setState(() => _dob = null), icon: const Icon(Icons.clear)),
                onTap: _pickDate,
              ),
              if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save')),
      ],
    );
  }
}
