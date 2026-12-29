import 'package:flutter/material.dart';
import '../config/app_theme.dart';
import '../models/dashboard_models.dart';
import '../models/medicine_model.dart';
import '../utils/formatters.dart';
import 'mm_shortcut_widgets.dart';
import 'status_badge.dart';

/// Visual stock status variants matching Figma `POS Medicine Card` (`9:77`).
enum PosMedicineStockState { available, lowStock, expiredHold }

/// Medixmart Plus POS Medicine Card (`9:77`).
///
/// Displays medicine title, stock status badge, category/stock summary,
/// earliest FEFO batch preview (when available), and LKR selling price.
class PosMedicineCard extends StatefulWidget {
  final MedicineModel medicine;
  final int quantityInCart;
  final VoidCallback? onTap;

  const PosMedicineCard({
    super.key,
    required this.medicine,
    this.quantityInCart = 0,
    this.onTap,
  });

  PosMedicineStockState get stockState {
    if (medicine.isExpiredHold || !medicine.isActive) {
      return PosMedicineStockState.expiredHold;
    }
    final stock = medicine.availableStock;
    if (stock != null && stock <= medicine.reorderLevel) {
      return PosMedicineStockState.lowStock;
    }
    return PosMedicineStockState.available;
  }

  @override
  State<PosMedicineCard> createState() => _PosMedicineCardState();
}

class _PosMedicineCardState extends State<PosMedicineCard> {
  bool _isFocused = false;

  MedicineModel get medicine => widget.medicine;
  int get quantityInCart => widget.quantityInCart;
  PosMedicineStockState get stockState => widget.stockState;

  Color get _borderColor {
    if (quantityInCart > 0 && stockState != PosMedicineStockState.expiredHold) {
      return MmColors.borderBrand;
    }
    switch (stockState) {
      case PosMedicineStockState.available:
        return MmColors.borderDefault;
      case PosMedicineStockState.lowStock:
        return MmColors.borderWarning;
      case PosMedicineStockState.expiredHold:
        return MmColors.borderDanger;
    }
  }

  StatusTone get _badgeTone {
    switch (stockState) {
      case PosMedicineStockState.available:
        return StatusTone.inStock;
      case PosMedicineStockState.lowStock:
        return StatusTone.lowStock;
      case PosMedicineStockState.expiredHold:
        return StatusTone.expired;
    }
  }

  String get _badgeLabel {
    switch (stockState) {
      case PosMedicineStockState.available:
        return 'In Stock';
      case PosMedicineStockState.lowStock:
        return 'Low Stock';
      case PosMedicineStockState.expiredHold:
        return 'Expired Hold';
    }
  }

  String get _displayName {
    final strength = medicine.strength?.trim();
    if (strength == null || strength.isEmpty) return medicine.name;
    if (medicine.name.toLowerCase().contains(strength.toLowerCase())) {
      return medicine.name;
    }
    return '${medicine.name} $strength';
  }

  String get _categorySummary {
    final category = medicine.categoryName ?? 'General';
    if (stockState == PosMedicineStockState.expiredHold) {
      return '$category · Blocked from POS dispense';
    }
    final stock = medicine.availableStock;
    if (stock != null) {
      if (stockState == PosMedicineStockState.lowStock) {
        return '$category · $stock left (Reorder ${medicine.reorderLevel})';
      }
      return '$category · $stock packs in stock';
    }
    return '$category · ${medicine.formAndStrength}';
  }

  String get _batchFooterText {
    final batch = medicine.earliestBatchNumber?.trim();
    final expiry = medicine.earliestExpiryDate;
    if (batch != null && batch.isNotEmpty) {
      final cleanBatch = batch.startsWith('#') ? batch.substring(1) : batch;
      if (expiry != null) {
        return '$cleanBatch · Exp ${MmFormatters.yearMonth(expiry)}';
      }
      return cleanBatch;
    }
    if (medicine.brand != null && medicine.brand!.isNotEmpty) {
      return 'FEFO Auto · ${medicine.brand}';
    }
    return 'FEFO Auto · ${medicine.dosageForm}';
  }

  @override
  Widget build(BuildContext context) {
    final isBlocked = stockState == PosMedicineStockState.expiredHold;

    return MmKeyboardHighlightBuilder(
      builder: (context, isKeyboardMode) {
        final showRing =
            !isBlocked && widget.onTap != null && _isFocused && isKeyboardMode;
        return MmFocusRingDecoration(
          showFocusRing: showRing,
          borderRadius: MmRadius.lg,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: Key('pos_med_card_${medicine.id}'),
              onTap: isBlocked ? null : widget.onTap,
              onFocusChange: (focused) {
                if (_isFocused != focused) {
                  setState(() => _isFocused = focused);
                }
              },
              focusColor: Colors.transparent,
              borderRadius: BorderRadius.circular(MmRadius.lg),
              child: Container(
          padding: const EdgeInsets.all(MmSpacing.lg),
          decoration: BoxDecoration(
            color: MmColors.bgSurface,
            borderRadius: BorderRadius.circular(MmRadius.lg),
            border: Border.all(
              color: _borderColor,
              width: quantityInCart > 0 && !isBlocked
                  ? 1.5
                  : MmElevation.strokeThin,
            ),
            boxShadow: MmElevation.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              LayoutBuilder(
                builder: (context, headerBox) {
                  final textScale =
                      MediaQuery.textScalerOf(context).scale(14) / 14;
                  final stackBadge = headerBox.maxWidth <
                      280 * (textScale > 1.0 ? textScale : 1.0);
                  final badges = Wrap(
                    spacing: MmSpacing.xs,
                    runSpacing: MmSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (quantityInCart > 0 && !isBlocked)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: MmSpacing.sm,
                            vertical: MmSpacing.xxs,
                          ),
                          decoration: BoxDecoration(
                            color: MmColors.bgBrand,
                            borderRadius: BorderRadius.circular(MmRadius.full),
                          ),
                          child: Text(
                            '×$quantityInCart',
                            style: MmTypography.labelSmall.copyWith(
                              color: MmColors.textOnBrand,
                            ),
                          ),
                        ),
                      StatusBadge(
                        label: _badgeLabel,
                        tone: _badgeTone,
                        showDot: true,
                      ),
                    ],
                  );
                  if (stackBadge) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _displayName,
                          style: MmTypography.headingH4,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: MmSpacing.xs),
                        badges,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          _displayName,
                          style: MmTypography.headingH4,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: MmSpacing.sm),
                      badges,
                    ],
                  );
                },
              ),
              const SizedBox(height: MmSpacing.xs),
              Text(
                _categorySummary,
                style: MmTypography.bodySmall.copyWith(
                  color: MmColors.textSecondary,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: MmSpacing.md),
              const Divider(
                height: 1,
                thickness: 1,
                color: MmColors.borderDefault,
              ),
              const SizedBox(height: MmSpacing.md),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: MmSpacing.sm,
                runSpacing: MmSpacing.xs,
                children: [
                  Text(
                    _batchFooterText,
                    style: MmTypography.codeMono.copyWith(
                      color: MmColors.textMuted,
                      fontSize: 12,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    MmFormatters.currencyLkr(medicine.sellingPrice),
                    style: MmTypography.headingH4.copyWith(
                      color: MmColors.textBrand,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
            ),
          ),
        );
      },
    );
  }
}
