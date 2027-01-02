import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../config/app_assets.dart';
import '../../config/app_theme.dart';
import '../../models/dashboard_models.dart';
import '../../models/medicine_model.dart';
import '../../utils/formatters.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/status_badge.dart';

/// Actions returned from [showMedicineDetailModal] for [MedicinesScreen] to
/// dispatch cleanly without stacking nested dialogs.
enum MedicineDetailAction {
  edit,
  deactivate,
  reactivate,
  receiveBatch,
}

/// Displays the responsive Medicine Detail & Stock/FEFO view matching Figma
/// `170:581` (Desktop Admin Dialog `170:584`, Pharmacist Read-Only `170:670`,
/// Graceful Stock Fallback `170:709`, and Mobile Bottom Sheet `170:726`).
Future<MedicineDetailAction?> showMedicineDetailModal(
  BuildContext context, {
  required MedicineModel medicine,
  required bool isAdmin,
  bool canReceiveBatch = false,
  DateTime? now,
}) {
  final isMobile = MediaQuery.sizeOf(context).width < 600;
  if (isMobile) {
    return showModalBottomSheet<MedicineDetailAction>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _MedicineDetailBottomSheet(
        medicine: medicine,
        isAdmin: isAdmin,
        canReceiveBatch: canReceiveBatch,
        now: now,
      ),
    );
  }

  return showDialog<MedicineDetailAction>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _MedicineDetailDialog(
      medicine: medicine,
      isAdmin: isAdmin,
      canReceiveBatch: canReceiveBatch,
      now: now,
    ),
  );
}

String _buildOperationalAlertText(
  MedicineModel medicine,
  MedicineStockSummary summary,
) {
  final batch = medicine.earliestBatchNumber?.trim();
  final expiry = medicine.earliestExpiryDate;

  switch (summary.state) {
    case MedicineStockState.expiredHold:
      final batchPhrase = batch != null && batch.isNotEmpty
          ? 'remaining batch $batch'
          : 'remaining stock';
      final datePhrase =
          expiry != null ? ' on ${MmFormatters.isoDate(expiry)}' : '';
      return 'Dispensing blocked — $batchPhrase expired$datePhrase. Receive fresh stock before selling at POS.';
    case MedicineStockState.outOfStock:
      return 'Out of stock — 0 sellable units remaining across active batches. Receive stock before dispensing at POS.';
    case MedicineStockState.lowStock:
      final qty = medicine.availableStock ?? 0;
      final unitLabel = qty == 1 ? 'unit' : 'units';
      final relation = qty < medicine.reorderLevel ? 'below' : 'at';
      return 'Low stock alert — $qty sellable $unitLabel remaining across active batches, $relation the reorder threshold of ${medicine.reorderLevel} units.';
    case MedicineStockState.expiringSoon:
      final batchPhrase = batch != null && batch.isNotEmpty
          ? 'earliest batch $batch'
          : 'earliest active stock';
      final datePhrase = expiry != null ? MmFormatters.isoDate(expiry) : 'soon';
      final days = summary.daysUntilExpiry;
      final daysPhrase =
          days != null ? ' ($days ${days == 1 ? 'day' : 'days'} remaining)' : '';
      return 'Return window — $batchPhrase expires on $datePhrase$daysPhrase.';
    case MedicineStockState.inactive:
    case MedicineStockState.stockUnknown:
    case MedicineStockState.inStock:
      return '';
  }
}

bool _isDangerAlert(MedicineStockSummary summary) {
  return summary.state == MedicineStockState.expiredHold ||
      summary.state == MedicineStockState.outOfStock;
}

class _MedicineDetailDialog extends StatelessWidget {
  final MedicineModel medicine;
  final bool isAdmin;
  final bool canReceiveBatch;
  final DateTime? now;

  const _MedicineDetailDialog({
    required this.medicine,
    required this.isAdmin,
    required this.canReceiveBatch,
    this.now,
  });

  @override
  Widget build(BuildContext context) {
    final summary = medicine.evaluateStock(now: now);
    final isDanger = _isDangerAlert(summary);
    final isExpiredHold = summary.state == MedicineStockState.expiredHold;
    final isStockUnknown =
        summary.state == MedicineStockState.stockUnknown ||
            (medicine.availableStock == null && !isExpiredHold);

    return Dialog(
      key: const Key('medicine_detail_dialog'),
      backgroundColor: MmColors.bgSurface,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.xl,
        vertical: MmSpacing.xxl,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MmRadius.lg),
        side: const BorderSide(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 560),
        decoration: BoxDecoration(
          color: MmColors.bgSurface,
          borderRadius: BorderRadius.circular(MmRadius.lg),
          boxShadow: MmElevation.md,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(MmSpacing.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(context, summary),
              if (summary.hasOperationalAlert) ...[
                const SizedBox(height: MmSpacing.xl),
                _OperationalAlertBanner(
                  message: _buildOperationalAlertText(medicine, summary),
                  isDanger: isDanger,
                ),
              ],
              const SizedBox(height: MmSpacing.xl),
              Text(
                'STOCK & FEFO ALLOCATION',
                style: MmTypography.labelSmall.copyWith(
                  color: MmColors.textMuted,
                ),
              ),
              const SizedBox(height: MmSpacing.md),
              _buildStockMetricsSection(
                summary: summary,
                isExpiredHold: isExpiredHold,
                isStockUnknown: isStockUnknown,
              ),
              const SizedBox(height: MmSpacing.xl),
              Text(
                'CATALOG & PRICING SPECIFICATION',
                style: MmTypography.labelSmall.copyWith(
                  color: MmColors.textMuted,
                ),
              ),
              const SizedBox(height: MmSpacing.md),
              _CatalogSpecCard(medicine: medicine),
              const SizedBox(height: MmSpacing.xl),
              const Divider(height: 1, color: MmColors.borderDefault),
              const SizedBox(height: MmSpacing.lg),
              _buildFooter(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, MedicineStockSummary summary) {
    final isExpiredHold = summary.state == MedicineStockState.expiredHold;
    final subtitle = medicine.subtitleSummary;
    final showSecondaryStockBadge =
        summary.state != MedicineStockState.stockUnknown &&
            summary.state != MedicineStockState.inactive;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isExpiredHold
                ? MmColors.bgDangerSubtle
                : MmColors.bgBrandSubtle,
            borderRadius: BorderRadius.circular(MmRadius.md),
            border: Border.all(
              color:
                  isExpiredHold ? MmColors.borderDanger : MmColors.borderBrand,
              width: MmElevation.strokeThin,
            ),
          ),
          child: SvgPicture.asset(
            AppAssets.navMedicines,
            width: 20,
            height: 20,
            colorFilter: ColorFilter.mode(
              isExpiredHold ? MmColors.textDanger : MmColors.iconBrand,
              BlendMode.srcIn,
            ),
          ),
        ),
        const SizedBox(width: MmSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(medicine.name, style: MmTypography.headingH3),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: MmSpacing.xs),
                Text(subtitle, style: MmTypography.bodySmall),
              ],
              const SizedBox(height: MmSpacing.sm),
              Wrap(
                spacing: MmSpacing.sm,
                runSpacing: MmSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (!isExpiredHold)
                    StatusBadge(
                      label: medicine.isActive ? 'Active' : 'Inactive',
                      tone: medicine.isActive
                          ? StatusTone.inStock
                          : StatusTone.expired,
                    ),
                  if (showSecondaryStockBadge)
                    StatusBadge(
                      label: summary.detailBadgeLabel,
                      tone: summary.badgeTone,
                    ),
                  if (!isAdmin)
                    const _DetailInfoPill(
                      key: Key('medicine_detail_readonly_pill'),
                      label: 'Pharmacist · Read-Only',
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: MmSpacing.xs),
        IconButton(
          key: const Key('medicine_detail_close'),
          tooltip: 'Close',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(
            Icons.close_rounded,
            size: 20,
            color: MmColors.textSecondary,
          ),
          style: IconButton.styleFrom(
            minimumSize: const Size(36, 36),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ],
    );
  }

  Widget _buildStockMetricsSection({
    required MedicineStockSummary summary,
    required bool isExpiredHold,
    required bool isStockUnknown,
  }) {
    if (isStockUnknown) {
      final isInactive = !medicine.isActive;
      return _ResponsiveMetricGrid(
        tiles: [
          _MedicineDetailMetricTile(
            label: 'AVAILABLE STOCK',
            value: '—',
            valueColor: MmColors.textMuted,
            helper: isInactive
                ? 'Inactive · Hidden from POS search'
                : 'Reorder threshold: ${medicine.reorderLevel} units',
          ),
          _MedicineDetailMetricTile(
            label: 'EARLIEST BATCH',
            value: isInactive
                ? 'Inactive'
                : (medicine.earliestBatchNumber ?? 'Auto FEFO'),
            valueColor: MmColors.textSecondary,
            helper: isInactive
                ? 'Reactivate medicine to resume dispensing'
                : 'Allocated automatically at checkout',
          ),
        ],
      );
    }

    if (isExpiredHold) {
      final batch = medicine.earliestBatchNumber ?? 'Expired Batch';
      final exp = medicine.earliestExpiryDate;
      return _ResponsiveMetricGrid(
        tiles: [
          const _MedicineDetailMetricTile(
            label: 'AVAILABLE SELLABLE STOCK',
            value: '00 Units',
            valueColor: MmColors.textDanger,
            helper: 'Expired batch excluded from POS',
          ),
          _MedicineDetailMetricTile(
            label: 'EXPIRED BATCH HELD',
            value: batch,
            valueColor: MmColors.textDanger,
            helper: exp != null
                ? 'Expired ${MmFormatters.isoDate(exp)} · Quarantine'
                : 'Expired stock · Quarantine',
          ),
        ],
      );
    }

    final qty = medicine.availableStock ?? 0;
    final stockValue =
        '${MmFormatters.twoDigitCount(qty)} ${qty == 1 ? 'Unit' : 'Units'}';
    final isLowOrOut = summary.state == MedicineStockState.lowStock ||
        summary.state == MedicineStockState.outOfStock;
    final stockHelper = qty <= 0
        ? 'Out of sellable stock'
        : qty < medicine.reorderLevel
            ? 'Below reorder threshold (${medicine.reorderLevel})'
            : qty == medicine.reorderLevel
                ? 'At reorder threshold (${medicine.reorderLevel})'
                : 'Above reorder threshold (${medicine.reorderLevel})';

    final exp = medicine.earliestExpiryDate;
    final days = summary.daysUntilExpiry;
    final expiryValue = exp != null ? MmFormatters.isoDate(exp) : '—';
    final expiryHelper = exp == null
        ? 'No batch expiry recorded'
        : summary.isExpiringWithinReturnWindow && days != null
            ? '$days ${days == 1 ? 'day' : 'days'} · Within 7M return window'
            : days != null
                ? '$days ${days == 1 ? 'day' : 'days'} remaining'
                : 'Earliest active batch expiry';

    return _ResponsiveMetricGrid(
      tiles: [
        _MedicineDetailMetricTile(
          label: 'AVAILABLE STOCK',
          value: stockValue,
          valueColor: isLowOrOut ? MmColors.textDanger : MmColors.textPrimary,
          helper: stockHelper,
        ),
        _MedicineDetailMetricTile(
          label: 'REORDER LEVEL',
          value:
              '${medicine.reorderLevel} ${medicine.reorderLevel == 1 ? 'Unit' : 'Units'}',
          valueColor: MmColors.textPrimary,
          helper: 'Triggers automated alert',
        ),
        _MedicineDetailMetricTile(
          label: 'EARLIEST BATCH',
          value: medicine.earliestBatchNumber ?? 'Auto FEFO',
          valueColor: MmColors.textPrimary,
          helper: 'Allocated first at POS checkout',
        ),
        _MedicineDetailMetricTile(
          label: 'EXPIRY DATE',
          value: expiryValue,
          valueColor: summary.isExpiringWithinReturnWindow
              ? MmColors.textWarning
              : MmColors.textPrimary,
          helper: expiryHelper,
        ),
      ],
    );
  }

  Widget _buildFooter(BuildContext context) {
    final showReceive = canReceiveBatch && medicine.isActive;
    final rightButtons = <Widget>[
      if (isAdmin) ...[
        if (medicine.isActive)
          MmButton(
            key: const Key('medicine_detail_deactivate'),
            label: 'Deactivate',
            variant: MmButtonVariant.danger,
            size: MmButtonSize.medium,
            onPressed: () =>
                Navigator.of(context).pop(MedicineDetailAction.deactivate),
          )
        else
          MmButton(
            key: const Key('medicine_detail_reactivate'),
            label: 'Reactivate',
            variant: MmButtonVariant.primary,
            size: MmButtonSize.medium,
            onPressed: () =>
                Navigator.of(context).pop(MedicineDetailAction.reactivate),
          ),
        MmButton(
          key: const Key('medicine_detail_edit'),
          label: 'Edit Medicine',
          variant: MmButtonVariant.primary,
          size: MmButtonSize.medium,
          onPressed: () => Navigator.of(context).pop(MedicineDetailAction.edit),
        ),
      ] else
        MmButton(
          key: const Key('medicine_detail_close_button'),
          label: 'Close',
          variant: MmButtonVariant.secondary,
          size: MmButtonSize.medium,
          onPressed: () => Navigator.of(context).pop(),
        ),
    ];

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: MmSpacing.md,
      runSpacing: MmSpacing.sm,
      children: [
        if (showReceive)
          MmButton(
            key: const Key('medicine_detail_receive_batch'),
            label: 'Receive Batch',
            leadingIconAsset: AppAssets.iconPackage,
            tintIcon: true,
            variant: MmButtonVariant.secondary,
            size: MmButtonSize.medium,
            onPressed: () =>
                Navigator.of(context).pop(MedicineDetailAction.receiveBatch),
          )
        else
          const SizedBox.shrink(),
        Wrap(
          spacing: MmSpacing.sm,
          runSpacing: MmSpacing.sm,
          children: rightButtons,
        ),
      ],
    );
  }
}

class _MedicineDetailBottomSheet extends StatelessWidget {
  final MedicineModel medicine;
  final bool isAdmin;
  final bool canReceiveBatch;
  final DateTime? now;

  const _MedicineDetailBottomSheet({
    required this.medicine,
    required this.isAdmin,
    required this.canReceiveBatch,
    this.now,
  });

  @override
  Widget build(BuildContext context) {
    final summary = medicine.evaluateStock(now: now);
    final isDanger = _isDangerAlert(summary);
    final isExpiredHold = summary.state == MedicineStockState.expiredHold;
    final showSecondaryStockBadge =
        summary.state != MedicineStockState.stockUnknown &&
            summary.state != MedicineStockState.inactive;
    final subtitle = medicine.subtitleSummary;
    final showReceive = canReceiveBatch && medicine.isActive;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Container(
          key: const Key('medicine_detail_sheet'),
          decoration: const BoxDecoration(
            color: MmColors.bgSurface,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(MmRadius.xl),
            ),
            border: Border(
              top: BorderSide(
                color: MmColors.borderDefault,
                width: MmElevation.strokeThin,
              ),
              left: BorderSide(
                color: MmColors.borderDefault,
                width: MmElevation.strokeThin,
              ),
              right: BorderSide(
                color: MmColors.borderDefault,
                width: MmElevation.strokeThin,
              ),
            ),
            boxShadow: MmElevation.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle
              Padding(
                padding: const EdgeInsets.only(top: MmSpacing.md),
                child: Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: MmColors.borderStrong,
                      borderRadius: BorderRadius.circular(MmRadius.full),
                    ),
                  ),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    MmSpacing.lg,
                    MmSpacing.md,
                    MmSpacing.lg,
                    MmSpacing.lg,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Sheet header
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  medicine.name,
                                  style: MmTypography.headingH3,
                                ),
                                if (subtitle.isNotEmpty) ...[
                                  const SizedBox(height: MmSpacing.xs),
                                  Text(subtitle, style: MmTypography.bodySmall),
                                ],
                              ],
                            ),
                          ),
                          IconButton(
                            key: const Key('medicine_detail_close'),
                            tooltip: 'Close',
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: MmColors.textSecondary,
                            ),
                            style: IconButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              padding: EdgeInsets.zero,
                              tapTargetSize: MaterialTapTargetSize.padded,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: MmSpacing.sm),
                      Wrap(
                        spacing: MmSpacing.sm,
                        runSpacing: MmSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (!isExpiredHold)
                            StatusBadge(
                              label: medicine.isActive ? 'Active' : 'Inactive',
                              tone: medicine.isActive
                                  ? StatusTone.inStock
                                  : StatusTone.expired,
                            ),
                          if (showSecondaryStockBadge)
                            StatusBadge(
                              label: summary.detailBadgeLabel,
                              tone: summary.badgeTone,
                            ),
                          if (!isAdmin)
                            const _DetailInfoPill(
                              key: Key('medicine_detail_readonly_pill'),
                              label: 'Pharmacist · Read-Only',
                            ),
                        ],
                      ),
                      if (summary.hasOperationalAlert) ...[
                        const SizedBox(height: MmSpacing.md),
                        _OperationalAlertBanner(
                          message:
                              _buildOperationalAlertText(medicine, summary),
                          isDanger: isDanger,
                        ),
                      ],
                      const SizedBox(height: MmSpacing.lg),
                      _buildCompactMetrics(summary),
                      const SizedBox(height: MmSpacing.lg),
                      _CompactSpecList(medicine: medicine),
                    ],
                  ),
                ),
              ),
              // Sticky 48dp touch-target action bar
              Container(
                padding: const EdgeInsets.fromLTRB(
                  MmSpacing.lg,
                  MmSpacing.md,
                  MmSpacing.lg,
                  MmSpacing.lg,
                ),
                decoration: const BoxDecoration(
                  color: MmColors.bgSurface,
                  border: Border(
                    top: BorderSide(
                      color: MmColors.borderDefault,
                      width: MmElevation.strokeThin,
                    ),
                  ),
                ),
                child: _buildMobileActionBar(
                  context,
                  showReceive: showReceive,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompactMetrics(MedicineStockSummary summary) {
    final isExpiredHold = summary.state == MedicineStockState.expiredHold;
    final isStockUnknown = summary.state == MedicineStockState.stockUnknown;
    final qty = medicine.availableStock;
    final exp = medicine.earliestExpiryDate;

    final String stockValue;
    final Color stockColor;
    final String stockHelper;

    if (isExpiredHold) {
      stockValue = '00 Units';
      stockColor = MmColors.textDanger;
      stockHelper = 'Expired hold';
    } else if (isStockUnknown || qty == null) {
      stockValue = '—';
      stockColor = MmColors.textMuted;
      stockHelper = 'Reorder ≤ ${medicine.reorderLevel}';
    } else {
      stockValue =
          '${MmFormatters.twoDigitCount(qty)} ${qty == 1 ? 'Unit' : 'Units'}';
      stockColor = (summary.state == MedicineStockState.lowStock ||
              summary.state == MedicineStockState.outOfStock)
          ? MmColors.textDanger
          : MmColors.textPrimary;
      stockHelper = 'Reorder ≤ ${medicine.reorderLevel}';
    }

    final batchValue = medicine.earliestBatchNumber ?? 'Auto FEFO';
    final batchHelper = exp != null
        ? (isExpiredHold
            ? 'Exp ${MmFormatters.yearMonth(exp)} (Expired)'
            : 'Exp ${MmFormatters.yearMonth(exp)}')
        : 'Allocated at POS';

    return _ResponsiveMetricGrid(
      compactBreakpoint: 300,
      tiles: [
        _MedicineDetailMetricTile(
          label: 'AVAILABLE STOCK',
          value: stockValue,
          valueColor: stockColor,
          helper: stockHelper,
        ),
        _MedicineDetailMetricTile(
          label: isExpiredHold ? 'EXPIRED BATCH' : 'FEFO BATCH',
          value: batchValue,
          valueColor:
              isExpiredHold ? MmColors.textDanger : MmColors.textPrimary,
          helper: batchHelper,
        ),
      ],
    );
  }

  Widget _buildMobileActionBar(
    BuildContext context, {
    required bool showReceive,
  }) {
    final buttons = <Widget>[
      if (showReceive)
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: MmButton(
            key: const Key('medicine_detail_receive_batch'),
            label: 'Receive Batch',
            variant: MmButtonVariant.secondary,
            size: MmButtonSize.large,
            onPressed: () =>
                Navigator.of(context).pop(MedicineDetailAction.receiveBatch),
          ),
        ),
      if (isAdmin) ...[
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: MmButton(
            key: const Key('medicine_detail_edit'),
            label: 'Edit Medicine',
            variant: MmButtonVariant.primary,
            size: MmButtonSize.large,
            onPressed: () =>
                Navigator.of(context).pop(MedicineDetailAction.edit),
          ),
        ),
      ] else
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: MmButton(
            key: const Key('medicine_detail_close_button'),
            label: 'Close',
            variant: MmButtonVariant.secondary,
            size: MmButtonSize.large,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
    ];

    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final stackButtons = textScale >= 1.5;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (stackButtons)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < buttons.length; i++) ...[
                if (i > 0) const SizedBox(height: MmSpacing.sm),
                buttons[i],
              ],
            ],
          )
        else
          Row(
            children: [
              for (var i = 0; i < buttons.length; i++) ...[
                if (i > 0) const SizedBox(width: MmSpacing.sm),
                Expanded(child: buttons[i]),
              ],
            ],
          ),
        if (isAdmin) ...[
          const SizedBox(height: MmSpacing.sm),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: medicine.isActive
                ? MmButton(
                    key: const Key('medicine_detail_deactivate'),
                    label: 'Deactivate Medicine',
                    variant: MmButtonVariant.danger,
                    size: MmButtonSize.large,
                    onPressed: () => Navigator.of(context)
                        .pop(MedicineDetailAction.deactivate),
                  )
                : MmButton(
                    key: const Key('medicine_detail_reactivate'),
                    label: 'Reactivate Medicine',
                    variant: MmButtonVariant.secondary,
                    size: MmButtonSize.large,
                    onPressed: () => Navigator.of(context)
                        .pop(MedicineDetailAction.reactivate),
                  ),
          ),
        ],
      ],
    );
  }
}

class _OperationalAlertBanner extends StatelessWidget {
  final String message;
  final bool isDanger;

  const _OperationalAlertBanner({
    required this.message,
    required this.isDanger,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('medicine_detail_alert_banner'),
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.md,
        vertical: MmSpacing.sm + 2,
      ),
      decoration: BoxDecoration(
        color: isDanger ? MmColors.bgDangerSubtle : MmColors.bgWarningSubtle,
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: Border.all(
          color: isDanger ? MmColors.borderDanger : MmColors.borderWarning,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: SvgPicture.asset(
              AppAssets.iconAlertTriangle,
              width: 18,
              height: 18,
              colorFilter: ColorFilter.mode(
                isDanger ? MmColors.textDanger : MmColors.textWarning,
                BlendMode.srcIn,
              ),
            ),
          ),
          const SizedBox(width: MmSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: MmTypography.bodySmall.copyWith(
                color: isDanger ? MmColors.textDanger : MmColors.textWarning,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResponsiveMetricGrid extends StatelessWidget {
  final List<_MedicineDetailMetricTile> tiles;
  final double compactBreakpoint;

  const _ResponsiveMetricGrid({
    required this.tiles,
    this.compactBreakpoint = 380,
  });

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (context, constraints) {
        final useSingleCol = constraints.maxWidth < compactBreakpoint ||
            (textScale >= 1.5 && constraints.maxWidth < 480);
        if (useSingleCol) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < tiles.length; i++) ...[
                if (i > 0) const SizedBox(height: MmSpacing.sm),
                tiles[i],
              ],
            ],
          );
        }

        final rows = <Widget>[];
        for (var i = 0; i < tiles.length; i += 2) {
          final hasSecond = i + 1 < tiles.length;
          if (i > 0) rows.add(const SizedBox(height: MmSpacing.sm + 2));
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: tiles[i]),
                  const SizedBox(width: MmSpacing.sm + 2),
                  Expanded(
                    child: hasSecond ? tiles[i + 1] : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }
}

class _MedicineDetailMetricTile extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;
  final String helper;

  const _MedicineDetailMetricTile({
    required this.label,
    required this.value,
    required this.valueColor,
    required this.helper,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.md + 2,
        vertical: MmSpacing.md,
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
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: MmTypography.labelSmall.copyWith(color: MmColors.textMuted),
          ),
          const SizedBox(height: MmSpacing.xs),
          Text(
            value,
            style: MmTypography.headingH3.copyWith(color: valueColor),
          ),
          const SizedBox(height: MmSpacing.xs),
          Text(
            helper,
            style: MmTypography.bodySmall.copyWith(
              color: MmColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _CatalogSpecCard extends StatelessWidget {
  final MedicineModel medicine;

  const _CatalogSpecCard({required this.medicine});

  @override
  Widget build(BuildContext context) {
    final margin = medicine.unitMargin;
    final marginPct = medicine.marginPercent;
    final marginLabel = marginPct != null
        ? '${MmFormatters.currencyLkr(margin)} (${marginPct.toStringAsFixed(1)}%)'
        : '—';
    final marginColor = marginPct == null
        ? MmColors.textMuted
        : margin >= 0
            ? MmColors.textBrand
            : MmColors.textDanger;
    final updatedLabel = medicine.updatedAt != null
        ? MmFormatters.shortDateTime(medicine.updatedAt!)
        : '—';

    final pairs = [
      (
        left: _SpecEntry(
          label: 'CATEGORY',
          value: medicine.categoryName ?? 'Uncategorized',
        ),
        right: _SpecEntry(
          label: 'DOSAGE FORM & STRENGTH',
          value: medicine.formAndStrength,
        ),
      ),
      (
        left: _SpecEntry(
          label: 'SELLING PRICE',
          value: MmFormatters.currencyLkr(medicine.sellingPrice),
          isMono: true,
        ),
        right: _SpecEntry(
          label: 'COST PRICE',
          value: MmFormatters.currencyLkr(medicine.costPrice),
          isMono: true,
          valueColor: MmColors.textSecondary,
        ),
      ),
      (
        left: _SpecEntry(
          label: 'UNIT MARGIN',
          value: marginLabel,
          isMono: true,
          valueColor: marginColor,
        ),
        right: _SpecEntry(
          label: 'LAST UPDATED',
          value: updatedLabel,
          valueColor: MmColors.textSecondary,
        ),
      ),
    ];

    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.lg,
        vertical: MmSpacing.md + 2,
      ),
      decoration: BoxDecoration(
        color: MmColors.bgCanvas,
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final singleColumn =
              constraints.maxWidth < 360 || textScale >= 1.75;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < pairs.length; i++) ...[
                if (i > 0) const SizedBox(height: MmSpacing.md),
                if (singleColumn) ...[
                  _SpecField(entry: pairs[i].left),
                  const SizedBox(height: MmSpacing.sm),
                  _SpecField(entry: pairs[i].right),
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _SpecField(entry: pairs[i].left)),
                      const SizedBox(width: MmSpacing.lg),
                      Expanded(child: _SpecField(entry: pairs[i].right)),
                    ],
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _CompactSpecList extends StatelessWidget {
  final MedicineModel medicine;

  const _CompactSpecList({required this.medicine});

  @override
  Widget build(BuildContext context) {
    final margin = medicine.unitMargin;
    final marginPct = medicine.marginPercent;
    final marginLabel = marginPct != null
        ? '${MmFormatters.currencyLkr(margin)} (${marginPct.toStringAsFixed(1)}%)'
        : '—';

    final rows = <(String, String, bool, Color?)>[
      ('Category', medicine.categoryName ?? 'Uncategorized', false, null),
      ('Form & Strength', medicine.formAndStrength, false, null),
      (
        'Selling Price',
        MmFormatters.currencyLkr(medicine.sellingPrice),
        true,
        null,
      ),
      (
        'Cost Price',
        MmFormatters.currencyLkr(medicine.costPrice),
        true,
        MmColors.textSecondary,
      ),
      (
        'Unit Margin',
        marginLabel,
        true,
        marginPct == null
            ? MmColors.textMuted
            : (margin >= 0 ? MmColors.textBrand : MmColors.textDanger),
      ),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.md,
        vertical: MmSpacing.sm + 2,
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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: MmSpacing.sm),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: MmSpacing.sm,
              runSpacing: MmSpacing.xxs,
              children: [
                Text(
                  rows[i].$1,
                  style: MmTypography.bodySmall.copyWith(
                    color: MmColors.textSecondary,
                  ),
                ),
                Text(
                  rows[i].$2,
                  style: (rows[i].$3
                          ? MmTypography.codeMono
                          : MmTypography.labelMedium)
                      .copyWith(color: rows[i].$4 ?? MmColors.textPrimary),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SpecEntry {
  final String label;
  final String value;
  final bool isMono;
  final Color? valueColor;

  const _SpecEntry({
    required this.label,
    required this.value,
    this.isMono = false,
    this.valueColor,
  });
}

class _SpecField extends StatelessWidget {
  final _SpecEntry entry;

  const _SpecField({required this.entry});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          entry.label,
          style: MmTypography.labelSmall.copyWith(color: MmColors.textMuted),
        ),
        const SizedBox(height: MmSpacing.xxs),
        Text(
          entry.value,
          style: (entry.isMono
                  ? MmTypography.codeMono
                  : MmTypography.bodyMedium)
              .copyWith(color: entry.valueColor ?? MmColors.textPrimary),
        ),
      ],
    );
  }
}

class _DetailInfoPill extends StatelessWidget {
  final String label;

  const _DetailInfoPill({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.sm,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: MmColors.bgInfoSubtle,
        borderRadius: BorderRadius.circular(MmRadius.full),
        border: Border.all(
          color: MmColors.borderInfo,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Text(
        label,
        style: MmTypography.labelSmall.copyWith(color: MmColors.textInfo),
      ),
    );
  }
}
