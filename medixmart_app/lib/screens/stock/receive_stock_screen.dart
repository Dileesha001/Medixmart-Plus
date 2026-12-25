import 'package:flutter/material.dart';
import '../../config/app_theme.dart';
import '../../models/medicine_model.dart';
import '../../models/supplier_model.dart';
import '../../widgets/medicine_selector.dart';
import '../../widgets/supplier_selector.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/mm_date_picker_field.dart';
import '../../widgets/mm_input_field.dart';

class ReceiveStockScreen extends StatefulWidget {
  const ReceiveStockScreen(
      {super.key, required this.showMenuButton, required this.onOpenDrawer});
  final bool showMenuButton;
  final VoidCallback onOpenDrawer;
  @override
  State<ReceiveStockScreen> createState() => _ReceiveStockScreenState();
}

class _ReceiveStockScreenState extends State<ReceiveStockScreen> {
  var form = GlobalKey<FormState>();
  final batch = TextEditingController(),
      qty = TextEditingController(),
      cost = TextEditingController();
  MedicineModel? medicine;
  SupplierModel? supplier;
  DateTime? received = DateUtils.dateOnly(DateTime.now()), expiry;
  DateTime get today => DateUtils.dateOnly(DateTime.now());

  @override
  void dispose() {
    for (final field in [batch, qty, cost]) {
      field.dispose();
    }
    super.dispose();
  }

  int? get units {
    final raw = qty.text.trim();
    final n = int.tryParse(raw);
    return RegExp(r'^[0-9]+$').hasMatch(raw) &&
            n != null &&
            n > 0 &&
            n <= 2147483647
        ? n
        : null;
  }

  int? get cents {
    final raw = cost.text.trim();
    if (!RegExp(r'^[0-9]{1,8}(\.[0-9]{1,2})?$').hasMatch(raw)) return null;
    final parts = raw.split('.');
    return int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
  }

  String get total {
    if (units == null || cents == null) return '—';
    final digits =
        (BigInt.from(units!) * BigInt.from(cents!)).toString().padLeft(3, '0');
    return 'LKR ${digits.substring(0, digits.length - 2)}.${digits.substring(digits.length - 2)}';
  }

  void fill(bool sample) {
    setState(() {
      form = GlobalKey<FormState>();
      supplier = sample
          ? const SupplierModel(
              id: -1, name: 'Sample Distributors', phone: '0000000000')
          : null;
      medicine = sample
          ? const MedicineModel(
              id: -1, categoryId: -1, name: 'Sample tablet', sellingPrice: 15)
          : null;
      batch.text = sample ? 'DEMO-001' : '';
      qty.text = sample ? '100' : '';
      cost.text = sample ? '12.50' : '';
      received = today;
      expiry = sample ? DateUtils.addMonthsToMonthDate(today, 12) : null;
    });
  }

  void review() {
    FocusScope.of(context).unfocus();
    if (!form.currentState!.validate()) return;
    final dates = MaterialLocalizations.of(context);
    showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
              scrollable: true,
              title: const Text('Stock receipt preview'),
              content: Text(
                  '${supplier!.name}\n${medicine!.name}\nBatch ${batch.text.trim()}\n\nReceived: ${dates.formatMediumDate(received!)}\nExpires: ${dates.formatMediumDate(expiry!)}\n${units!} units × LKR ${cost.text.trim()}\nTotal: $total\n\nValidation passed. No stock was saved.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Back to form'))
              ],
            ));
  }

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    Widget pair(Widget a, Widget b) => LayoutBuilder(
        builder: (_, box) => box.maxWidth < 600
            ? Column(children: [a, const SizedBox(height: 18), b])
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: a),
                const SizedBox(width: 20),
                Expanded(child: b)
              ]));
    return ColoredBox(
        color: MmColors.bgCanvas,
        child: SafeArea(
            child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 910),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(children: [
                                if (widget.showMenuButton)
                                  IconButton(
                                      onPressed: widget.onOpenDrawer,
                                      icon: const Icon(Icons.menu),
                                      tooltip: 'Menu'),
                                Expanded(
                                    child: Text('Receive Stock',
                                        style: type.headlineSmall?.copyWith(
                                            fontWeight: FontWeight.w700)))
                              ]),
                              const SizedBox(height: 16),
                              Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                      color: MmColors.bgSurface,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                          color: MmColors.borderDefault)),
                                  child: Form(
                                      key: form,
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            Text('Delivery details',
                                                style: type.titleMedium),
                                            const SizedBox(height: 8),
                                            const Text(
                                                'Preview only. The batch API is not connected. Inventory will not change.',
                                                style: TextStyle(
                                                    color: MmColors
                                                        .textSecondary)),
                                            Align(
                                                alignment: Alignment.centerLeft,
                                                child: TextButton.icon(
                                                    onPressed: () => fill(true),
                                                    icon: const Icon(
                                                        Icons.science_outlined),
                                                    label: const Text(
                                                        'Fill with sample data'))),
                                            const SizedBox(height: 8),
                                            pair(
                                                SupplierSelector(
                                                    selectedSupplier: supplier,
                                                    allowQuickCreate: false,
                                                    onChanged: (s) => setState(
                                                        () => supplier = s),
                                                    validator: (_) =>
                                                        supplier == null
                                                            ? 'Select a supplier'
                                                            : null),
                                                MedicineSelector(
                                                    selectedMedicine: medicine,
                                                    allowQuickCreate: false,
                                                    onChanged: (m) => setState(
                                                        () => medicine = m),
                                                    validator: (_) =>
                                                        medicine == null
                                                            ? 'Select a medicine'
                                                            : null)),
                                            const SizedBox(height: 18),
                                            MmInputField(
                                                label: 'Batch number',
                                                controller: batch,
                                                hintText:
                                                    'As printed on the pack',
                                                validator: (_) => batch.text
                                                        .trim()
                                                        .isEmpty
                                                    ? 'Enter a batch number'
                                                    : batch.text.trim().length >
                                                            50
                                                        ? 'Use up to 50 characters'
                                                        : null),
                                            const SizedBox(height: 18),
                                            pair(
                                                MmInputField(
                                                    label: 'Quantity',
                                                    controller: qty,
                                                    hintText: 'Units received',
                                                    keyboardType:
                                                        TextInputType.number,
                                                    onChanged: (_) =>
                                                        setState(() {}),
                                                    validator: (_) => units ==
                                                            null
                                                        ? 'Enter a positive whole number'
                                                        : null),
                                                MmInputField(
                                                    label: 'Unit cost (LKR)',
                                                    controller: cost,
                                                    hintText: '0.00',
                                                    keyboardType:
                                                        const TextInputType
                                                            .numberWithOptions(
                                                            decimal: true),
                                                    onChanged: (_) =>
                                                        setState(() {}),
                                                    validator: (_) => cents ==
                                                            null
                                                        ? 'Enter 0–99999999.99, up to 2 decimals'
                                                        : null)),
                                            const SizedBox(height: 18),
                                            pair(
                                                MmDatePickerField(
                                                    label: 'Received date',
                                                    selectedDate: received,
                                                    lastDate: today,
                                                    onChanged: (d) => setState(
                                                        () => received = d),
                                                    validator: (_) => received ==
                                                                null ||
                                                            received!
                                                                .isAfter(today)
                                                        ? 'Select today or earlier'
                                                        : null),
                                                MmDatePickerField(
                                                    label: 'Expiry date',
                                                    selectedDate: expiry,
                                                    firstDate:
                                                        DateUtils.addDaysToDate(
                                                            today, 1),
                                                    onChanged: (d) => setState(
                                                        () => expiry = d),
                                                    validator: (_) => expiry == null ||
                                                            !expiry!.isAfter(today)
                                                        ? 'Select a future expiry date'
                                                        : null)),
                                            const SizedBox(height: 24),
                                            Container(
                                                padding:
                                                    const EdgeInsets.all(16),
                                                decoration: BoxDecoration(
                                                    color:
                                                        MmColors.bgBrandSubtle,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            12)),
                                                child: Wrap(
                                                    alignment: WrapAlignment
                                                        .spaceBetween,
                                                    children: [
                                                      const Text(
                                                          'Total purchase cost'),
                                                      Text(total,
                                                          style: type
                                                              .titleMedium
                                                              ?.copyWith(
                                                                  color: MmColors
                                                                      .textBrand,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold))
                                                    ])),
                                            const SizedBox(height: 18),
                                            Wrap(
                                                alignment: WrapAlignment.end,
                                                spacing: 12,
                                                runSpacing: 10,
                                                children: [
                                                  MmButton(
                                                      label: 'Reset',
                                                      variant: MmButtonVariant
                                                          .secondary,
                                                      onPressed: () =>
                                                          fill(false)),
                                                  MmButton(
                                                      label: 'Preview receipt',
                                                      onPressed: review)
                                                ])
                                          ])))
                            ]))))));
  }
}
