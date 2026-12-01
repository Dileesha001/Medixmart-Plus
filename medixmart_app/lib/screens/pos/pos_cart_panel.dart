import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../config/app_assets.dart';
import '../../config/app_theme.dart';
import '../../models/api_exception.dart';
import '../../models/dashboard_models.dart';
import '../../models/sale_model.dart';
import '../../providers/pos_provider.dart';
import '../../utils/formatters.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/mm_input_field.dart';
import '../../widgets/status_badge.dart';

/// Active Cart & Checkout Panel matching Figma `78:280` and Split/Credit & Rollback states `80:681`.
class PosCartPanel extends StatefulWidget {
  final PosProvider provider;
  final VoidCallback onAssignCustomer;
  final Future<void> Function() onCompleteSale;

  const PosCartPanel({
    super.key,
    required this.provider,
    required this.onAssignCustomer,
    required this.onCompleteSale,
  });

  @override
  State<PosCartPanel> createState() => _PosCartPanelState();
}

class _PosCartPanelState extends State<PosCartPanel> {
  late final TextEditingController _discountController;
  late final TextEditingController _cashTenderedController;
  late final TextEditingController _paidNowController;

  @override
  void initState() {
    super.initState();
    _discountController = TextEditingController(
      text: _formatInputAmount(widget.provider.discountAmount),
    );
    _cashTenderedController = TextEditingController(
      text: _formatInputAmount(widget.provider.cashTendered),
    );
    _paidNowController = TextEditingController(
      text: _formatInputAmount(widget.provider.paidNowAmount),
    );
  }

  @override
  void didUpdateWidget(covariant PosCartPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Sync controllers when provider resets cart after Clear All or Complete Sale
    if (widget.provider.discountAmount == 0.0 &&
        _parseAmount(_discountController.text) != 0.0) {
      _discountController.clear();
    }
    if (widget.provider.cashTendered == 0.0 &&
        _parseAmount(_cashTenderedController.text) != 0.0) {
      _cashTenderedController.clear();
    }
    if (widget.provider.paidNowAmount == 0.0 &&
        _parseAmount(_paidNowController.text) != 0.0) {
      _paidNowController.clear();
    }
  }

  @override
  void dispose() {
    _discountController.dispose();
    _cashTenderedController.dispose();
    _paidNowController.dispose();
    super.dispose();
  }

  String _formatInputAmount(double amount) {
    if (amount <= 0) return '';
    return amount.toStringAsFixed(2);
  }

  double _parseAmount(String raw) {
    final cleaned = raw.trim().replaceAll(',', '');
    if (cleaned.isEmpty) return 0.0;
    return double.tryParse(cleaned) ?? 0.0;
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.provider;
    final items = provider.cartItems;
    final customer = provider.selectedCustomer;
    final isCreditOrSplit = provider.paymentType.requiresCustomer;

    return Container(
      key: const Key('pos_cart_panel'),
      padding: const EdgeInsets.all(MmSpacing.lg),
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        borderRadius: BorderRadius.circular(MmRadius.lg),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
        boxShadow: MmElevation.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Cart Header
          Row(
            children: [
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'Current Bill',
                        style: MmTypography.headingH3,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: MmSpacing.sm),
                    StatusBadge(
                      label:
                          '${provider.cartLineCount} ${provider.cartLineCount == 1 ? 'Item' : 'Items'}',
                      tone: StatusTone.inStock,
                      showDot: false,
                    ),
                  ],
                ),
              ),
              if (items.isNotEmpty) ...[
                const SizedBox(width: MmSpacing.sm),
                InkWell(
                  key: const Key('pos_clear_cart_button'),
                  onTap: provider.isSubmittingSale ? null : provider.clearCart,
                  borderRadius: BorderRadius.circular(MmRadius.sm),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: MmSpacing.xs,
                      vertical: MmSpacing.xxs,
                    ),
                    child: Text(
                      'Clear All',
                      style: MmTypography.labelMedium.copyWith(
                        color: MmColors.textDanger,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: MmSpacing.lg),

          // Cart Line Items
          if (items.isEmpty)
            Container(
              key: const Key('pos_empty_cart_box'),
              padding: const EdgeInsets.symmetric(
                horizontal: MmSpacing.lg,
                vertical: MmSpacing.xxl,
              ),
              decoration: BoxDecoration(
                color: MmColors.bgCanvas,
                borderRadius: BorderRadius.circular(MmRadius.md),
                border: Border.all(
                  color: MmColors.borderDefault,
                  width: MmElevation.strokeThin,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SvgPicture.asset(
                    AppAssets.iconCart,
                    width: 24,
                    height: 24,
                  ),
                  const SizedBox(height: MmSpacing.sm),
                  Text(
                    'No medicines in bill',
                    style: MmTypography.labelLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: MmSpacing.xxs),
                  Text(
                    'Select any available medicine from the catalog to add it to this sale.',
                    style: MmTypography.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          else
            Column(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  _PosCartLineCard(
                    item: items[i],
                    enabled: !provider.isSubmittingSale,
                    onIncrement: () =>
                        provider.incrementItem(items[i].medicine.id),
                    onDecrement: () =>
                        provider.decrementItem(items[i].medicine.id),
                    onRemove: () => provider.removeItem(items[i].medicine.id),
                  ),
                  if (i < items.length - 1) const SizedBox(height: MmSpacing.sm),
                ],
              ],
            ),

          const SizedBox(height: MmSpacing.lg),
          const Divider(height: 1, thickness: 1, color: MmColors.borderDefault),
          const SizedBox(height: MmSpacing.lg),

          // Customer Assignment Row / Credit Limit Meter
          if (isCreditOrSplit && customer != null)
            _CustomerCreditLimitCard(
              customer: customer,
              additionalCredit: provider.creditAmountToAdd,
              onChangeCustomer:
                  provider.isSubmittingSale ? null : widget.onAssignCustomer,
            )
          else
            _CustomerAssignmentRow(
              customer: customer,
              isRequired: isCreditOrSplit,
              onAssign:
                  provider.isSubmittingSale ? null : widget.onAssignCustomer,
            ),

          const SizedBox(height: MmSpacing.lg),

          // Payment Method Selector (Cash | Card | Credit | Split)
          Text(
            'Payment Method',
            style: MmTypography.labelMedium.copyWith(
              color: MmColors.textSecondary,
            ),
          ),
          const SizedBox(height: MmSpacing.sm),
          Row(
            children: [
              for (var i = 0; i < SalePaymentType.values.length; i++) ...[
                Expanded(
                  child: _PaymentTypePill(
                    key: Key('pos_pay_${SalePaymentType.values[i].apiValue}'),
                    label: SalePaymentType.values[i].label,
                    selected:
                        provider.paymentType == SalePaymentType.values[i],
                    onTap: provider.isSubmittingSale
                        ? null
                        : () =>
                            provider.setPaymentType(SalePaymentType.values[i]),
                  ),
                ),
                if (i < SalePaymentType.values.length - 1)
                  const SizedBox(width: MmSpacing.sm),
              ],
            ],
          ),

          const SizedBox(height: MmSpacing.lg),

          // Dynamic Financial Inputs per Payment Method
          if (provider.paymentType == SalePaymentType.cash)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _buildAmountInput(
                    fieldKey: const Key('pos_discount_field'),
                    label: 'Discount (LKR)',
                    hintText: '0.00',
                    controller: _discountController,
                    enabled: !provider.isSubmittingSale,
                    onChanged: (v) =>
                        provider.setDiscountAmount(_parseAmount(v)),
                  ),
                ),
                const SizedBox(width: MmSpacing.md),
                Expanded(
                  child: _buildAmountInput(
                    fieldKey: const Key('pos_cash_tendered_field'),
                    label: 'Cash Tendered (LKR)',
                    hintText: provider.totalDue.toStringAsFixed(2),
                    controller: _cashTenderedController,
                    enabled: !provider.isSubmittingSale,
                    onChanged: (v) =>
                        provider.setCashTendered(_parseAmount(v)),
                  ),
                ),
              ],
            )
          else if (provider.paymentType == SalePaymentType.split)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildAmountInput(
                  fieldKey: const Key('pos_discount_field'),
                  label: 'Discount (LKR)',
                  hintText: '0.00',
                  controller: _discountController,
                  enabled: !provider.isSubmittingSale,
                  onChanged: (v) => provider.setDiscountAmount(_parseAmount(v)),
                ),
                const SizedBox(height: MmSpacing.md),
                _buildAmountInput(
                  fieldKey: const Key('pos_paid_now_field'),
                  label: 'Paid Now (LKR)',
                  hintText: '0.00',
                  helperText:
                      'Remaining ${MmFormatters.currencyLkr(provider.creditAmountToAdd)} will be added to customer credit balance',
                  controller: _paidNowController,
                  enabled: !provider.isSubmittingSale,
                  onChanged: (v) => provider.setPaidNowAmount(_parseAmount(v)),
                ),
              ],
            )
          else
            _buildAmountInput(
              fieldKey: const Key('pos_discount_field'),
              label: 'Discount (LKR)',
              hintText: '0.00',
              controller: _discountController,
              enabled: !provider.isSubmittingSale,
              onChanged: (v) => provider.setDiscountAmount(_parseAmount(v)),
            ),

          // Atomic Rollback Error Banner (matching Figma 80:797 / 80:804)
          if (provider.checkoutError != null) ...[
            const SizedBox(height: MmSpacing.md),
            _CheckoutErrorBanner(
              error: provider.checkoutError!,
              onDismiss: provider.clearCheckoutError,
            ),
          ],

          const SizedBox(height: MmSpacing.lg),

          // Financial Summary Box
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: MmSpacing.lg,
              vertical: MmSpacing.md,
            ),
            decoration: BoxDecoration(
              color: MmColors.bgSubtle,
              borderRadius: BorderRadius.circular(MmRadius.md),
              border: Border.all(
                color: MmColors.borderDefault,
                width: MmElevation.strokeThin,
              ),
            ),
            child: Column(
              children: [
                _SummaryLine(
                  label:
                      'Subtotal (${provider.totalUnits} ${provider.totalUnits == 1 ? 'unit' : 'units'})',
                  value: MmFormatters.currencyLkr(provider.subtotal),
                  labelStyle: MmTypography.bodyMedium.copyWith(
                    color: MmColors.textSecondary,
                  ),
                  valueStyle: MmTypography.codeMono.copyWith(
                    color: MmColors.textPrimary,
                  ),
                ),
                const SizedBox(height: MmSpacing.sm),
                _SummaryLine(
                  label: 'Discount',
                  value: provider.effectiveDiscount > 0
                      ? '− ${MmFormatters.currencyLkr(provider.effectiveDiscount)}'
                      : MmFormatters.currencyLkr(0),
                  labelStyle: MmTypography.bodyMedium.copyWith(
                    color: MmColors.textSecondary,
                  ),
                  valueStyle: MmTypography.codeMono.copyWith(
                    color: MmColors.textBrand,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: MmSpacing.sm),
                  child: Divider(
                    height: 1,
                    thickness: 1,
                    color: MmColors.borderDefault,
                  ),
                ),
                _SummaryLine(
                  label: 'Total Due',
                  value: MmFormatters.currencyLkr(provider.totalDue),
                  labelStyle: MmTypography.headingH4,
                  valueStyle: MmTypography.headingH3,
                ),
                if (provider.paymentType == SalePaymentType.cash) ...[
                  const SizedBox(height: MmSpacing.sm),
                  _SummaryLine(
                    label: 'Change Due',
                    value: MmFormatters.currencyLkr(provider.changeDue),
                    labelStyle: MmTypography.labelMedium.copyWith(
                      color: MmColors.textBrand,
                    ),
                    valueStyle: MmTypography.codeMono.copyWith(
                      color: MmColors.textBrand,
                    ),
                  ),
                ] else if (provider.creditAmountToAdd > 0) ...[
                  const SizedBox(height: MmSpacing.sm),
                  _SummaryLine(
                    label: 'Added to Credit',
                    value:
                        MmFormatters.currencyLkr(provider.creditAmountToAdd),
                    labelStyle: MmTypography.labelMedium.copyWith(
                      color: MmColors.textDanger,
                    ),
                    valueStyle: MmTypography.codeMono.copyWith(
                      color: MmColors.textDanger,
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: MmSpacing.lg),

          // Primary Complete Sale CTA
          SizedBox(
            width: double.infinity,
            child: MmButton(
              key: const Key('pos_complete_sale_button'),
              label:
                  'Complete Sale · ${MmFormatters.currencyLkr(provider.totalDue)}',
              leadingIconAsset: AppAssets.iconCheckOnBrand,
              variant: MmButtonVariant.primary,
              size: MmButtonSize.large,
              isLoading: provider.isSubmittingSale,
              onPressed: items.isEmpty ? null : () => widget.onCompleteSale(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAmountInput({
    required Key fieldKey,
    required String label,
    required String hintText,
    String? helperText,
    required TextEditingController controller,
    required bool enabled,
    required ValueChanged<String> onChanged,
  }) {
    return MmInputField(
      fieldKey: fieldKey,
      label: label,
      hintText: hintText,
      helperText: helperText,
      controller: controller,
      enabled: enabled,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
      ],
      leadingIcon: SvgPicture.asset(
        AppAssets.iconCreditCard,
        width: 16,
        height: 16,
      ),
      onChanged: onChanged,
    );
  }
}

class _PosCartLineCard extends StatelessWidget {
  final PosCartItem item;
  final bool enabled;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onRemove;

  const _PosCartLineCard({
    required this.item,
    required this.enabled,
    required this.onIncrement,
    required this.onDecrement,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: Key('pos_cart_item_${item.medicine.id}'),
      padding: const EdgeInsets.all(MmSpacing.md),
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.displayName,
                      style: MmTypography.labelLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: MmSpacing.xs),
                    Wrap(
                      spacing: MmSpacing.sm,
                      runSpacing: MmSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusBadge(
                          label: item.batchBadgeLabel,
                          tone: StatusTone.fefoBatch,
                          showDot: false,
                        ),
                        Text(
                          '${MmFormatters.currencyLkr(item.unitPrice)} / pack',
                          style: MmTypography.bodySmall.copyWith(
                            color: MmColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: MmSpacing.sm),
              InkWell(
                key: Key('pos_cart_remove_${item.medicine.id}'),
                onTap: enabled ? onRemove : null,
                borderRadius: BorderRadius.circular(MmRadius.sm),
                child: Padding(
                  padding: const EdgeInsets.all(MmSpacing.xs),
                  child: SvgPicture.asset(
                    AppAssets.iconTrash,
                    width: 16,
                    height: 16,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: MmSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Quantity Stepper
              Container(
                decoration: BoxDecoration(
                  color: MmColors.bgSubtle,
                  borderRadius: BorderRadius.circular(MmRadius.sm),
                  border: Border.all(
                    color: MmColors.borderDefault,
                    width: MmElevation.strokeThin,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _StepperButton(
                      key: Key('pos_cart_dec_${item.medicine.id}'),
                      symbol: '−',
                      color: MmColors.textSecondary,
                      onTap: enabled ? onDecrement : null,
                    ),
                    Container(
                      width: 36,
                      height: 28,
                      color: MmColors.bgSurface,
                      alignment: Alignment.center,
                      child: Text(
                        '${item.quantity}',
                        key: Key('pos_cart_qty_${item.medicine.id}'),
                        style: MmTypography.codeMono.copyWith(
                          color: MmColors.textPrimary,
                        ),
                      ),
                    ),
                    _StepperButton(
                      key: Key('pos_cart_inc_${item.medicine.id}'),
                      symbol: '+',
                      color: MmColors.textBrand,
                      onTap: enabled ? onIncrement : null,
                    ),
                  ],
                ),
              ),
              Text(
                MmFormatters.currencyLkr(item.lineSubtotal),
                style: MmTypography.codeMono.copyWith(
                  color: MmColors.textPrimary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  final String symbol;
  final Color color;
  final VoidCallback? onTap;

  const _StepperButton({
    super.key,
    required this.symbol,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(MmRadius.sm),
      child: SizedBox(
        width: 28,
        height: 28,
        child: Center(
          child: Text(
            symbol,
            style: MmTypography.labelLarge.copyWith(color: color),
          ),
        ),
      ),
    );
  }
}

class _CustomerAssignmentRow extends StatelessWidget {
  final PosCustomerSelection? customer;
  final bool isRequired;
  final VoidCallback? onAssign;

  const _CustomerAssignmentRow({
    required this.customer,
    required this.isRequired,
    this.onAssign,
  });

  @override
  Widget build(BuildContext context) {
    final needsAttention = isRequired && customer == null;
    return Container(
      padding: const EdgeInsets.all(MmSpacing.md),
      decoration: BoxDecoration(
        color: needsAttention ? MmColors.bgWarningSubtle : MmColors.bgSubtle,
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: Border.all(
          color: needsAttention ? MmColors.borderWarning : MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Row(
        children: [
          SvgPicture.asset(AppAssets.iconUser, width: 18, height: 18),
          const SizedBox(width: MmSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  customer != null ? customer!.displayLabel : 'Walk-in Customer',
                  style: MmTypography.labelLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: MmSpacing.xxs),
                Text(
                  needsAttention
                      ? 'Assign a customer to complete Credit or Split sale'
                      : 'Required only for Credit or Split sales',
                  style: MmTypography.bodySmall.copyWith(
                    color: needsAttention
                        ? MmColors.textWarning
                        : MmColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: MmSpacing.sm),
          InkWell(
            key: const Key('pos_assign_customer_button'),
            onTap: onAssign,
            borderRadius: BorderRadius.circular(MmRadius.sm),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MmSpacing.xs,
                vertical: MmSpacing.xxs,
              ),
              child: Text(
                customer != null ? 'Change' : 'Assign',
                style: MmTypography.labelMedium.copyWith(
                  color: MmColors.textBrand,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomerCreditLimitCard extends StatelessWidget {
  final PosCustomerSelection customer;
  final double additionalCredit;
  final VoidCallback? onChangeCustomer;

  const _CustomerCreditLimitCard({
    required this.customer,
    required this.additionalCredit,
    this.onChangeCustomer,
  });

  @override
  Widget build(BuildContext context) {
    final hasProfile = customer.hasCreditProfile;
    final exceeds = customer.exceedsLimit(additionalCredit);
    final proposed = customer.proposedBalance(additionalCredit);
    final remaining = customer.remainingCreditAfter(additionalCredit);

    return Container(
      key: const Key('pos_credit_limit_card'),
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.lg,
        vertical: MmSpacing.md,
      ),
      decoration: BoxDecoration(
        color: exceeds ? MmColors.bgDangerSubtle : MmColors.bgSubtle,
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: Border.all(
          color: exceeds ? MmColors.borderDanger : MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SvgPicture.asset(AppAssets.iconUser, width: 16, height: 16),
              const SizedBox(width: MmSpacing.sm),
              Expanded(
                child: Text(
                  customer.displayLabel,
                  style: MmTypography.labelLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (customer.currentBalance != null) ...[
                StatusBadge(
                  label:
                      '${MmFormatters.currencyLkr(customer.currentBalance!)} Due',
                  tone: StatusTone.creditDue,
                  showDot: true,
                ),
                const SizedBox(width: MmSpacing.sm),
              ],
              InkWell(
                key: const Key('pos_assign_customer_button'),
                onTap: onChangeCustomer,
                borderRadius: BorderRadius.circular(MmRadius.sm),
                child: Text(
                  'Change',
                  style: MmTypography.labelMedium.copyWith(
                    color: MmColors.textBrand,
                  ),
                ),
              ),
            ],
          ),
          if (hasProfile) ...[
            const SizedBox(height: MmSpacing.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(MmRadius.full),
              child: LinearProgressIndicator(
                value: customer.usageRatio(additionalCredit),
                minHeight: 8,
                backgroundColor: MmColors.borderDefault,
                valueColor: AlwaysStoppedAnimation<Color>(
                  exceeds ? MmColors.bgDanger : MmColors.bgBrand,
                ),
              ),
            ),
            const SizedBox(height: MmSpacing.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    'Proposed: ${MmFormatters.currencyLkr(proposed)} / ${MmFormatters.currencyLkr(customer.creditLimit!)} limit',
                    style: MmTypography.bodySmall.copyWith(
                      color: MmColors.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: MmSpacing.sm),
                Text(
                  exceeds
                      ? 'Over by ${MmFormatters.currencyLkr(remaining.abs())}'
                      : '${MmFormatters.currencyLkr(remaining)} left',
                  style: MmTypography.labelMedium.copyWith(
                    color: exceeds ? MmColors.textDanger : MmColors.textBrand,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PaymentTypePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  const _PaymentTypePill({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(MmRadius.md),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: MmSpacing.sm,
            vertical: MmSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: selected ? MmColors.bgBrandSubtle : MmColors.bgSurface,
            borderRadius: BorderRadius.circular(MmRadius.md),
            border: Border.all(
              color: selected ? MmColors.borderBrand : MmColors.borderDefault,
              width: selected ? 1.5 : MmElevation.strokeThin,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: MmTypography.labelMedium.copyWith(
              color: selected ? MmColors.textBrand : MmColors.textSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

class _CheckoutErrorBanner extends StatelessWidget {
  final ApiException error;
  final VoidCallback onDismiss;

  const _CheckoutErrorBanner({
    required this.error,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final statusPrefix = error.statusCode > 0 ? '${error.statusCode} · ' : '';
    final rolledBackSuffix =
        error.statusCode >= 400 ? ' (Transaction Rolled Back)' : '';

    return Container(
      key: const Key('pos_checkout_error_banner'),
      padding: const EdgeInsets.all(MmSpacing.md),
      decoration: BoxDecoration(
        color: MmColors.bgDangerSubtle,
        borderRadius: BorderRadius.circular(MmRadius.lg),
        border: Border.all(
          color: MmColors.borderDanger,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SvgPicture.asset(AppAssets.iconAlertTriangle, width: 20, height: 20),
          const SizedBox(width: MmSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$statusPrefix${error.code}$rolledBackSuffix',
                  style: MmTypography.labelLarge.copyWith(
                    color: MmColors.textDanger,
                  ),
                ),
                const SizedBox(height: MmSpacing.xs),
                Text(
                  error.message,
                  style: MmTypography.bodySmall.copyWith(
                    color: MmColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          InkWell(
            onTap: onDismiss,
            borderRadius: BorderRadius.circular(MmRadius.sm),
            child: const Padding(
              padding: EdgeInsets.all(MmSpacing.xxs),
              child: Icon(
                Icons.close_rounded,
                size: 16,
                color: MmColors.textDanger,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryLine extends StatelessWidget {
  final String label;
  final String value;
  final TextStyle labelStyle;
  final TextStyle valueStyle;

  const _SummaryLine({
    required this.label,
    required this.value,
    required this.labelStyle,
    required this.valueStyle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(child: Text(label, style: labelStyle)),
        const SizedBox(width: MmSpacing.md),
        Text(value, style: valueStyle),
      ],
    );
  }
}
