import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../config/app_assets.dart';
import '../../config/app_theme.dart';
import '../../models/dashboard_models.dart';
import '../../models/sale_model.dart';
import '../../utils/formatters.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/status_badge.dart';

/// Displays the Invoice Receipt modal matching Figma `80:683` (`GET /api/sales/:id`).
///
/// Returns `true` when the user taps **New Sale**, or `false` / `null` when dismissed.
Future<bool> showInvoiceReceiptDialog(
  BuildContext context, {
  required SaleDetailModel detail,
  bool isJustCompleted = true,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) => InvoiceReceiptDialog(
      detail: detail,
      isJustCompleted: isJustCompleted,
    ),
  );
  return result ?? false;
}

class InvoiceReceiptDialog extends StatelessWidget {
  final SaleDetailModel detail;
  final bool isJustCompleted;

  const InvoiceReceiptDialog({
    super.key,
    required this.detail,
    this.isJustCompleted = true,
  });

  StatusTone _statusTone(SalePaymentStatus status) {
    switch (status) {
      case SalePaymentStatus.paid:
        return StatusTone.inStock;
      case SalePaymentStatus.partial:
        return StatusTone.lowStock;
      case SalePaymentStatus.unpaid:
        return StatusTone.creditDue;
    }
  }

  String _buildPlainTextReceipt() {
    final sale = detail.sale;
    final buffer = StringBuffer()
      ..writeln('MEDIXMART PLUS PHARMACY')
      ..writeln('Invoice: ${sale.invoiceNumber}')
      ..writeln('Date: ${MmFormatters.shortDateTime(sale.createdAt)}')
      ..writeln('Cashier: ${sale.displayCashier}')
      ..writeln('Customer: ${sale.displayCustomerWithId}')
      ..writeln('Payment: ${sale.paymentTypeDetailLabel} (${sale.paymentStatus.label})')
      ..writeln('----------------------------------------');
    for (final item in detail.items) {
      final exp = item.formattedExpiryYearMonth != null
          ? ' Exp ${item.formattedExpiryYearMonth}'
          : '';
      buffer
        ..writeln(item.displayMedicineName)
        ..writeln(
          '  Batch ${item.displayBatchNumber}$exp | '
          '${item.quantity} x ${MmFormatters.currencyLkr(item.unitPrice)} = '
          '${MmFormatters.currencyLkr(item.subtotal)}',
        );
    }
    buffer
      ..writeln('----------------------------------------')
      ..writeln('Subtotal: ${MmFormatters.currencyLkr(sale.subtotal)}');
    if (sale.discountAmount > 0) {
      buffer.writeln(
        'Discount: -${MmFormatters.currencyLkr(sale.discountAmount)}',
      );
    }
    buffer
      ..writeln('Total: ${MmFormatters.currencyLkr(sale.totalAmount)}')
      ..writeln('Paid Now: ${MmFormatters.currencyLkr(sale.paidAmount)}');
    if (sale.creditAmount > 0) {
      buffer.writeln(
        'Added to Credit: ${MmFormatters.currencyLkr(sale.creditAmount)}',
      );
    }
    return buffer.toString();
  }

  Future<void> _handlePrintReceipt(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: _buildPlainTextReceipt()));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Receipt ${detail.sale.invoiceNumber} copied to clipboard for printing.',
            style: MmTypography.bodyMedium.copyWith(color: MmColors.textOnBrand),
          ),
          backgroundColor: MmColors.textPrimary,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final sale = detail.sale;

    return Dialog(
      key: const Key('invoice_receipt_dialog'),
      backgroundColor: MmColors.bgSurface,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.lg,
        vertical: MmSpacing.xxl,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MmRadius.lg),
        side: const BorderSide(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(MmRadius.lg),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Receipt Success Header
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: MmSpacing.xxl,
                    vertical: MmSpacing.lg,
                  ),
                  decoration: const BoxDecoration(
                    color: MmColors.bgBrandSubtle,
                    border: Border(
                      bottom: BorderSide(
                        color: MmColors.borderDefault,
                        width: MmElevation.strokeThin,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: MmColors.bgSurface,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: MmColors.borderBrand,
                            width: 1.5,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: SvgPicture.asset(
                          AppAssets.iconCheckPrimary,
                          width: 18,
                          height: 18,
                        ),
                      ),
                      const SizedBox(width: MmSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isJustCompleted
                                  ? 'Sale Completed'
                                  : 'Invoice Receipt',
                              style: MmTypography.headingH4,
                            ),
                            const SizedBox(height: MmSpacing.xxs),
                            Text(
                              sale.invoiceNumber,
                              style: MmTypography.codeMono.copyWith(
                                color: MmColors.textBrand,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: MmSpacing.sm),
                      StatusBadge(
                        label: sale.paymentStatus.label,
                        tone: _statusTone(sale.paymentStatus),
                        showDot: true,
                      ),
                    ],
                  ),
                ),

                // Receipt Body
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    MmSpacing.xxl,
                    MmSpacing.lg,
                    MmSpacing.xxl,
                    MmSpacing.xl,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 2x2 Metadata Grid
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
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: _MetaCell(
                                    label: 'DATE & TIME',
                                    value: MmFormatters.shortDateTime(
                                      sale.createdAt,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: MmSpacing.lg),
                                Expanded(
                                  child: _MetaCell(
                                    label: 'CASHIER',
                                    value: sale.displayCashier,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: MmSpacing.sm),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: _MetaCell(
                                    label: 'CUSTOMER',
                                    value: sale.displayCustomerWithId,
                                  ),
                                ),
                                const SizedBox(width: MmSpacing.lg),
                                Expanded(
                                  child: _MetaCell(
                                    label: 'PAYMENT TYPE',
                                    value: sale.paymentTypeDetailLabel,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: MmSpacing.lg),

                      // Dispensed FEFO Line Items
                      Text(
                        'DISPENSED ITEMS (FEFO BATCH BREAKDOWN)',
                        style: MmTypography.labelSmall.copyWith(
                          color: MmColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: MmSpacing.xs),
                      if (detail.items.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: MmSpacing.md,
                          ),
                          child: Text(
                            'No line items recorded.',
                            style: MmTypography.bodySmall,
                          ),
                        )
                      else
                        ...detail.items.map(
                          (item) => _ReceiptLineRow(item: item),
                        ),

                      const SizedBox(height: MmSpacing.lg),

                      // Totals Breakdown
                      _ReceiptTotalRow(
                        label: 'Subtotal',
                        value: MmFormatters.currencyLkr(sale.subtotal),
                        labelStyle: MmTypography.bodyMedium.copyWith(
                          color: MmColors.textSecondary,
                        ),
                        valueStyle: MmTypography.codeMono.copyWith(
                          color: MmColors.textPrimary,
                        ),
                      ),
                      if (sale.discountAmount > 0) ...[
                        const SizedBox(height: MmSpacing.xs),
                        _ReceiptTotalRow(
                          label: 'Discount',
                          value:
                              '− ${MmFormatters.currencyLkr(sale.discountAmount)}',
                          labelStyle: MmTypography.bodyMedium.copyWith(
                            color: MmColors.textSecondary,
                          ),
                          valueStyle: MmTypography.codeMono.copyWith(
                            color: MmColors.textBrand,
                          ),
                        ),
                      ],
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: MmSpacing.sm),
                        child: Divider(
                          height: 1,
                          thickness: 1,
                          color: MmColors.borderDefault,
                        ),
                      ),
                      _ReceiptTotalRow(
                        label: 'Total Amount',
                        value: MmFormatters.currencyLkr(sale.totalAmount),
                        labelStyle: MmTypography.headingH4,
                        valueStyle: MmTypography.headingH4,
                      ),
                      const SizedBox(height: MmSpacing.xs),
                      _ReceiptTotalRow(
                        label: 'Paid Now',
                        value: MmFormatters.currencyLkr(sale.paidAmount),
                        labelStyle: MmTypography.labelMedium.copyWith(
                          color: MmColors.textBrand,
                        ),
                        valueStyle: MmTypography.codeMono.copyWith(
                          color: MmColors.textBrand,
                        ),
                      ),
                      if (sale.creditAmount > 0) ...[
                        const SizedBox(height: MmSpacing.xs),
                        _ReceiptTotalRow(
                          label: 'Added to Credit Balance',
                          value: MmFormatters.currencyLkr(sale.creditAmount),
                          labelStyle: MmTypography.labelMedium.copyWith(
                            color: MmColors.textDanger,
                          ),
                          valueStyle: MmTypography.codeMono.copyWith(
                            color: MmColors.textDanger,
                          ),
                        ),
                      ],
                      const SizedBox(height: MmSpacing.lg),

                      // Footer Actions
                      Row(
                        children: [
                          Expanded(
                            child: MmButton(
                              key: const Key('receipt_print_button'),
                              label: 'Print Receipt',
                              leadingIconAsset: AppAssets.iconPrinter,
                              variant: MmButtonVariant.secondary,
                              size: MmButtonSize.medium,
                              onPressed: () => _handlePrintReceipt(context),
                            ),
                          ),
                          const SizedBox(width: MmSpacing.md),
                          Expanded(
                            child: MmButton(
                              key: const Key('receipt_new_sale_button'),
                              label: isJustCompleted ? 'New Sale' : 'Close',
                              leadingIconAsset:
                                  isJustCompleted ? AppAssets.iconPlusMd : null,
                              variant: MmButtonVariant.primary,
                              size: MmButtonSize.medium,
                              onPressed: () =>
                                  Navigator.of(context).pop(isJustCompleted),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MetaCell extends StatelessWidget {
  final String label;
  final String value;

  const _MetaCell({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: MmTypography.labelSmall.copyWith(color: MmColors.textMuted),
        ),
        const SizedBox(height: MmSpacing.xxs),
        Text(
          value,
          style: MmTypography.labelMedium.copyWith(color: MmColors.textPrimary),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class _ReceiptLineRow extends StatelessWidget {
  final SaleLineItemModel item;

  const _ReceiptLineRow({required this.item});

  String get _batchDetail {
    final exp = item.formattedExpiryYearMonth;
    final expSegment = exp != null ? ' · Exp $exp' : '';
    return 'Batch ${item.displayBatchNumber}$expSegment · '
        '${item.quantity} × ${MmFormatters.currencyLkr(item.unitPrice)}';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: MmSpacing.sm),
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: MmColors.borderDefault,
            width: MmElevation.strokeThin,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.displayMedicineName,
                  style: MmTypography.labelLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: MmSpacing.xxs),
                Text(
                  _batchDetail,
                  style: MmTypography.bodySmall.copyWith(
                    color: MmColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: MmSpacing.md),
          Text(
            MmFormatters.currencyLkr(item.subtotal),
            style: MmTypography.codeMono.copyWith(color: MmColors.textPrimary),
          ),
        ],
      ),
    );
  }
}

class _ReceiptTotalRow extends StatelessWidget {
  final String label;
  final String value;
  final TextStyle labelStyle;
  final TextStyle valueStyle;

  const _ReceiptTotalRow({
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
