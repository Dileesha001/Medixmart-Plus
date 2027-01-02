import 'dart:async';
import '../../providers/alert_provider.dart';
import '../../providers/pos_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/app_theme.dart';
import '../../models/api_exception.dart';
import '../../models/medicine_model.dart';
import '../../models/supplier_model.dart';
import '../../providers/medicine_provider.dart';
import '../../providers/supplier_provider.dart';
import '../../providers/dashboard_provider.dart';
import '../../services/api_client.dart';
import '../../services/batch_service.dart';
import '../../utils/formatters.dart';
import '../../utils/keyboard_shortcuts.dart';
import '../../utils/validators.dart';
import '../../widgets/medicine_selector.dart';
import '../../widgets/supplier_selector.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/mm_date_picker_field.dart';
import '../../widgets/mm_feedback_states.dart';
import '../../widgets/mm_input_field.dart';

class ReceiveStockScreen extends StatefulWidget {
  const ReceiveStockScreen({
    super.key,
    this.showMenuButton = false,
    this.onOpenDrawer,
    this.initialMedicine,
    this.onInitialMedicineHandled,
  });
  final bool showMenuButton;
  final VoidCallback? onOpenDrawer;
  final MedicineModel? initialMedicine;
  final VoidCallback? onInitialMedicineHandled;
  @override
  State<ReceiveStockScreen> createState() => _ReceiveStockScreenState();
}

class _ReceiveStockScreenState extends State<ReceiveStockScreen> {
  final _formKey = GlobalKey<FormState>();
  final _batch = TextEditingController();
  final _quantity = TextEditingController();
  final _cost = TextEditingController();
  final _price = TextEditingController();
  MedicineModel? _medicine;
  SupplierModel? _supplier;
  DateTime? _received = DateUtils.dateOnly(DateTime.now());
  DateTime? _expiry;
  bool _saving = false;
  String? _error;
  MmShortcutController? _shortcutController;
  VoidCallback? _unregisterShortcuts;
  DateTime get _today => DateUtils.dateOnly(DateTime.now());

  @override
  void initState() {
    super.initState();
    _applyInitialMedicine(widget.initialMedicine);
  }

  @override
  void didUpdateWidget(covariant ReceiveStockScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialMedicine != null &&
        widget.initialMedicine?.id != oldWidget.initialMedicine?.id) {
      _applyInitialMedicine(widget.initialMedicine);
    }
  }

  void _applyInitialMedicine(MedicineModel? med) {
    if (med == null || _saving) return;
    _medicine = med;
    _price.text = med.sellingPrice.toStringAsFixed(2);
    _error = null;
    if (widget.onInitialMedicineHandled != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.onInitialMedicineHandled?.call();
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _unregisterShortcuts?.call();
    _shortcutController = MmShortcutScope.maybeOf(context);
    _unregisterShortcuts = _shortcutController?.register(
      MmWorkspaceShortcutRegistration(
        isMutationPending: () => _saving,
        onRefresh: () {
          if (_saving) return;
          unawaited(
            context
                .read<MedicineProvider?>()
                ?.ensureSelectableLoaded(forceRefresh: true),
          );
          unawaited(
            context
                .read<SupplierProvider?>()
                ?.ensureSelectableLoaded(forceRefresh: true),
          );
        },
        onSubmit: () {
          if (!_saving) _preview();
        },
      ),
    );
  }

  @override
  void dispose() {
    _saving = false;
    _unregisterShortcuts?.call();
    _shortcutController = null;
    for (final c in [_batch, _quantity, _cost, _price]) {
      c.dispose();
    }
    super.dispose();
  }

  void _setSaving(bool value) {
    if (mounted) {
      setState(() => _saving = value);
    } else {
      _saving = value;
    }
    _shortcutController?.refreshPendingMutation();
  }

  void _reset() {
    _formKey.currentState?.reset();
    setState(() {
      for (final c in [_batch, _quantity, _cost, _price]) {
        c.clear();
      }
      _error = null;
      _supplier = null;
      _medicine = null;
      _received = _today;
      _expiry = null;
    });
  }

  String? _moneyError(String? value, String label) =>
      MmValidators.currencyAmount(
        value,
        fieldName: label,
        allowZero: true,
        max: 99999999.99,
      );
  String? _quantityError(String? value) =>
      MmValidators.positiveInt(value, max: 2147483647);
  String _fixed(TextEditingController field) =>
      double.parse(field.text).toStringAsFixed(2);

  String get _total {
    if (_quantityError(_quantity.text) != null ||
        _moneyError(_cost.text, 'Unit cost') != null) {
      return '—';
    }
    final cents = BigInt.parse(_fixed(_cost).replaceAll('.', ''));
    return MmFormatters.currencyLkrFromCents(
      cents * BigInt.parse(_quantity.text),
    );
  }

  void _preview() {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Stock receipt preview'),
        content: Text(
            '${_supplier!.name}\n${_medicine!.name}\nBatch ${_batch.text.trim()}\n\n'
            'Received: ${MmFormatters.dayMonthYear(_received!)}\nExpires: ${MmFormatters.dayMonthYear(_expiry!)}\n'
            '${_quantity.text} units × ${MmFormatters.currencyLkr(double.parse(_cost.text))}\n'
            'Selling price: ${MmFormatters.currencyLkr(double.parse(_price.text))}\nTotal: $_total'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Back to form'),
          )
        ],
      ),
    );
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (_saving || !_formKey.currentState!.validate()) return;
    final medicines = context.read<MedicineProvider>();
    final alerts = context.read<AlertProvider?>();
    final pos = context.read<PosProvider?>();
    final dashboard = context.read<DashboardProvider?>();
    final service = BatchService(context.read<ApiClient>());
    setState(() {
      _saving = true;
      _error = null;
    });
    _shortcutController?.refreshPendingMutation();
    try {
      final id = await service.receive(
        medicineId: _medicine!.id,
        supplierId: _supplier!.id,
        batchNumber: _batch.text.trim(),
        quantity: int.parse(_quantity.text),
        purchasePrice: _fixed(_cost),
        sellingPrice: _fixed(_price),
        received: _received!,
        expiry: _expiry!,
      );
      dashboard?.markDirty();
      if (mounted) {
        _reset();
        showMmSnackBar(context, 'Stock saved. Batch ID #$id');
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _error = e.code == 'ROUTE_NOT_FOUND'
            ? 'Receiving is unavailable on this server. Your entries have been kept.'
            : e.message);
      }
      return;
    } catch (_) {
      if (mounted) {
        showMmSnackBar(
          context,
          'Save not confirmed. Check stock before retrying.',
          isError: true,
        );
      }
      return;
    } finally {
      _setSaving(false);
    }
    await Future.wait([
      medicines.refresh(),
      medicines.ensureSelectableLoaded(forceRefresh: true),
      if (alerts != null) alerts.refreshDashboardPreview(),
      if (pos != null && pos.hasLoadedCatalog) pos.refreshCatalog(),
    ]);
  }

  Widget _pair(Widget left, Widget right) => LayoutBuilder(
        builder: (_, box) => box.maxWidth < 600
            ? Column(children: [
                left,
                const SizedBox(height: MmSpacing.lg),
                right,
              ])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: left),
                  const SizedBox(width: MmSpacing.xl),
                  Expanded(child: right),
                ],
              ),
      );

  Widget _amount(String key, String label, TextEditingController controller) =>
      MmInputField(
        fieldKey: Key(key),
        label: label,
        controller: controller,
        hintText: '0.00',
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          TextInputFormatter.withFunction((old, next) =>
              RegExp(r'^\d*\.?\d*$').hasMatch(next.text) ? next : old),
        ],
        validator: (value) => _moneyError(value, label),
        onChanged: (_) => setState(() {}),
      );

  Widget _fields() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Delivery details', style: MmTypography.headingH3),
          const SizedBox(height: MmSpacing.lg),
          _pair(
            SupplierSelector(
              selectedSupplier: _supplier,
              onChanged: (s) => setState(() => _supplier = s),
              validator: (s) =>
                  MmValidators.requiredSelection(s, fieldName: 'a supplier'),
            ),
            MedicineSelector(
              selectedMedicine: _medicine,
              onChanged: (m) => setState(() {
                _medicine = m;
                _price.text = m?.sellingPrice.toStringAsFixed(2) ?? '';
              }),
              validator: (m) =>
                  MmValidators.requiredSelection(m, fieldName: 'a medicine'),
            ),
          ),
          const SizedBox(height: MmSpacing.lg),
          _pair(
            MmInputField(
              fieldKey: const Key('batch_number'),
              label: 'Batch number',
              controller: _batch,
              validator: (v) => MmValidators.requiredText(v,
                  fieldName: 'Batch number', maxLength: 50),
            ),
            MmInputField(
              fieldKey: const Key('quantity'),
              label: 'Quantity',
              controller: _quantity,
              keyboardType: TextInputType.number,
              inputFormatters: [
                TextInputFormatter.withFunction((old, next) =>
                    RegExp(r'^\d*$').hasMatch(next.text) ? next : old)
              ],
              validator: _quantityError,
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(height: MmSpacing.lg),
          _pair(
            _amount('purchase_price', 'Unit cost (Rs.)', _cost),
            _amount('selling_price', 'Selling price (Rs.)', _price),
          ),
          const SizedBox(height: MmSpacing.lg),
          _pair(
            MmDatePickerField(
              fieldKey: const Key('received_date'),
              label: 'Received date',
              selectedDate: _received,
              lastDate: _today,
              onChanged: (d) => setState(() => _received = d),
              validator: (d) => MmValidators.dateValue(d,
                  fieldName: 'Received date', mustNotBeFuture: true),
            ),
            MmDatePickerField(
              fieldKey: const Key('expiry_date'),
              label: 'Expiry date',
              selectedDate: _expiry,
              firstDate: DateUtils.addDaysToDate(_today, 1),
              onChanged: (d) => setState(() => _expiry = d),
              validator: (d) => MmValidators.dateValue(d,
                  fieldName: 'Expiry date',
                  mustBeFuture: true,
                  allowToday: false),
            ),
          ),
          const SizedBox(height: MmSpacing.xxl),
          Container(
            padding: const EdgeInsets.all(MmSpacing.lg),
            decoration: BoxDecoration(
              color: MmColors.bgBrandSubtle,
              borderRadius: BorderRadius.circular(MmRadius.lg),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: MmSpacing.md,
              runSpacing: MmSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Total purchase cost', style: MmTypography.bodyMedium),
                Text(_total,
                    style: MmTypography.headingH3
                        .copyWith(color: MmColors.textBrand)),
              ],
            ),
          ),
          const SizedBox(height: MmSpacing.lg),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: MmSpacing.md),
              child: Text(
                _error!,
                style: MmTypography.bodyMedium
                    .copyWith(color: MmColors.textDanger),
              ),
            ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: MmSpacing.md,
            runSpacing: MmSpacing.sm,
            children: [
              MmButton(
                label: 'Reset',
                variant: MmButtonVariant.secondary,
                onPressed: _saving ? null : _reset,
              ),
              MmButton(
                label: 'Preview receipt',
                variant: MmButtonVariant.secondary,
                onPressed: _saving ? null : _preview,
              ),
              MmButton(
                label: 'Save stock',
                isLoading: _saving,
                onPressed: _saving ? null : _save,
              ),
            ],
          ),
        ],
      );

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: MmColors.bgCanvas,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(MmSpacing.lg),
              decoration: const BoxDecoration(
                color: MmColors.bgSurface,
                border:
                    Border(bottom: BorderSide(color: MmColors.borderDefault)),
              ),
              child: Row(
                children: [
                  if (widget.showMenuButton)
                    IconButton(
                      key: const Key('dashboard_menu_button'),
                      onPressed: widget.onOpenDrawer,
                      tooltip: 'Open navigation menu',
                      icon: const Icon(Icons.menu),
                      style: IconButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                    ),
                  Expanded(
                    child: Text(
                      'Receive Batches',
                      style: MmTypography.headingH2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(MmSpacing.lg),
                child: Center(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 910),
                    padding: const EdgeInsets.all(MmSpacing.lg),
                    decoration: BoxDecoration(
                      color: MmColors.bgSurface,
                      borderRadius: BorderRadius.circular(MmRadius.lg),
                      border: Border.all(color: MmColors.borderDefault),
                    ),
                    child: AbsorbPointer(
                      absorbing: _saving,
                      child: Form(
                        key: _formKey,
                        child: _fields(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}
