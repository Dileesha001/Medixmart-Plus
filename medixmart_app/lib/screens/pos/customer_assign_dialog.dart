import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../config/app_assets.dart';
import '../../config/app_theme.dart';
import '../../models/sale_model.dart';
import '../../utils/formatters.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/mm_input_field.dart';
import '../../widgets/mm_shortcut_widgets.dart';
import '../customers/customer_picker_dialog.dart';

/// Result returned from [showCustomerAssignDialog].
class CustomerAssignResult {
  final bool cleared;
  final PosCustomerSelection? customer;

  const CustomerAssignResult.assigned(this.customer) : cleared = false;
  const CustomerAssignResult.cleared()
      : cleared = true,
        customer = null;
}

/// Dialog for assigning a registered customer to the current POS bill.
Future<CustomerAssignResult?> showCustomerAssignDialog(
  BuildContext context, {
  PosCustomerSelection? initialCustomer,
  List<PosCustomerSelection> recentCustomers = const [],
}) {
  return showDialog<CustomerAssignResult>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) => _CustomerAssignDialog(
      initialCustomer: initialCustomer,
      recentCustomers: recentCustomers,
    ),
  );
}

class _CustomerAssignDialog extends StatefulWidget {
  final PosCustomerSelection? initialCustomer;
  final List<PosCustomerSelection> recentCustomers;

  const _CustomerAssignDialog({
    this.initialCustomer,
    this.recentCustomers = const [],
  });

  @override
  State<_CustomerAssignDialog> createState() => _CustomerAssignDialogState();
}

class _CustomerAssignDialogState extends State<_CustomerAssignDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _idController;
  late final TextEditingController _nameController;
  late final TextEditingController _balanceController;
  late final TextEditingController _limitController;

  @override
  void initState() {
    super.initState();
    final c = widget.initialCustomer;
    _idController = TextEditingController(text: c != null ? '${c.id}' : '');
    _nameController = TextEditingController(text: c?.name ?? '');
    _balanceController = TextEditingController(
      text: c?.currentBalance != null
          ? c!.currentBalance!.toStringAsFixed(2)
          : '',
    );
    _limitController = TextEditingController(
      text: c?.creditLimit != null ? c!.creditLimit!.toStringAsFixed(2) : '',
    );
  }

  @override
  void dispose() {
    _idController.dispose();
    _nameController.dispose();
    _balanceController.dispose();
    _limitController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final id = int.parse(_idController.text.trim());
    final rawName = _nameController.text.trim();
    final rawBalance = _balanceController.text.trim().replaceAll(',', '');
    final rawLimit = _limitController.text.trim().replaceAll(',', '');

    final balance = rawBalance.isEmpty ? null : double.tryParse(rawBalance);
    final limit = rawLimit.isEmpty ? null : double.tryParse(rawLimit);

    Navigator.of(context).pop(
      CustomerAssignResult.assigned(
        PosCustomerSelection(
          id: id,
          name: rawName.isEmpty ? 'Customer #$id' : rawName,
          currentBalance: balance,
          creditLimit: limit,
        ),
      ),
    );
  }

  Future<void> _findCustomer() async {
    final customer = await showCustomerPicker(context);
    if (customer == null || !mounted) return;
    setState(() {
      _idController.text = customer.id.toString();
      _nameController.text = customer.name;
      _balanceController.text = customer.balance.toStringAsFixed(2);
      _limitController.text = customer.creditLimit.toStringAsFixed(2);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      key: const Key('pos_customer_assign_dialog'),
      backgroundColor: MmColors.bgSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MmRadius.lg),
        side: const BorderSide(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: MmFormShortcutWrapper(
          onSubmit: _submit,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(MmSpacing.xxl),
            child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: MmColors.bgBrandSubtle,
                        borderRadius: BorderRadius.circular(MmRadius.md),
                      ),
                      alignment: Alignment.center,
                      child: SvgPicture.asset(
                        AppAssets.iconUser,
                        width: 18,
                        height: 18,
                      ),
                    ),
                    const SizedBox(width: MmSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Assign Customer', style: MmTypography.headingH3),
                          Text(
                            'Required for Credit and Split checkout transactions.',
                            style: MmTypography.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (widget.recentCustomers.isNotEmpty) ...[
                  const SizedBox(height: MmSpacing.lg),
                  Text(
                    'RECENTLY ASSIGNED',
                    style: MmTypography.labelSmall.copyWith(
                      color: MmColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: MmSpacing.sm),
                  Wrap(
                    spacing: MmSpacing.sm,
                    runSpacing: MmSpacing.sm,
                    children: widget.recentCustomers.map((customer) {
                      return InkWell(
                        onTap: () => Navigator.of(context)
                            .pop(CustomerAssignResult.assigned(customer)),
                        borderRadius: BorderRadius.circular(MmRadius.full),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: MmSpacing.md,
                            vertical: MmSpacing.xs,
                          ),
                          decoration: BoxDecoration(
                            color: MmColors.bgSubtle,
                            borderRadius: BorderRadius.circular(MmRadius.full),
                            border: Border.all(
                              color: MmColors.borderDefault,
                              width: MmElevation.strokeThin,
                            ),
                          ),
                          child: Text(
                            customer.hasCreditProfile
                                ? '${customer.displayLabel} · '
                                    '${MmFormatters.currencyLkr(customer.currentBalance!)}'
                                : customer.displayLabel,
                            style: MmTypography.labelMedium.copyWith(
                              color: MmColors.textPrimary,
                            ),
                          ),
                        ),
                      );
                    }).toList(growable: false),
                  ),
                ],
                const SizedBox(height: MmSpacing.lg),
                OutlinedButton.icon(
                  onPressed: _findCustomer,
                  icon: const Icon(Icons.search),
                  label: const Text('Find registered customer'),
                ),
                MmInputField(
                  fieldKey: const Key('assign_customer_id_field'),
                  label: 'Customer ID',
                  hintText: 'e.g. 14',
                  controller: _idController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  validator: (value) {
                    final parsed = int.tryParse((value ?? '').trim());
                    if (parsed == null || parsed <= 0) {
                      return 'Enter a valid registered customer ID.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: MmSpacing.md),
                MmInputField(
                  fieldKey: const Key('assign_customer_name_field'),
                  label: 'Customer Name (Optional)',
                  hintText: 'e.g. Kamal Perera',
                  controller: _nameController,
                ),
                const SizedBox(height: MmSpacing.md),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: MmInputField(
                        fieldKey: const Key('assign_customer_balance_field'),
                        label: 'Current Balance (LKR)',
                        hintText: 'Optional',
                        controller: _balanceController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: MmSpacing.md),
                    Expanded(
                      child: MmInputField(
                        fieldKey: const Key('assign_customer_limit_field'),
                        label: 'Credit Limit (LKR)',
                        hintText: 'Optional',
                        controller: _limitController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: MmSpacing.xxl),
                Row(
                  children: [
                    if (widget.initialCustomer != null)
                      MmButton(
                        key: const Key('assign_customer_clear_button'),
                        label: 'Walk-in',
                        variant: MmButtonVariant.secondary,
                        size: MmButtonSize.medium,
                        onPressed: () => Navigator.of(context)
                            .pop(const CustomerAssignResult.cleared()),
                      ),
                    const Spacer(),
                    MmButton(
                      label: 'Cancel',
                      variant: MmButtonVariant.secondary,
                      size: MmButtonSize.medium,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: MmSpacing.sm),
                    MmButton(
                      key: const Key('assign_customer_confirm_button'),
                      label: 'Assign Customer',
                      variant: MmButtonVariant.primary,
                      size: MmButtonSize.medium,
                      onPressed: _submit,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }
}
