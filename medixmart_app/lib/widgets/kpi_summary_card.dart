import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../config/app_assets.dart';
import '../config/app_theme.dart';
import '../models/dashboard_models.dart';
import 'mm_shortcut_widgets.dart';

/// Dashboard summary card for Today Sales, Low Stock count, Expiring Within
/// 7 Months count, and Outstanding Customer Credit (`9:43`).
class KpiSummaryCard extends StatefulWidget {
  final KpiMetricType metric;
  final String title;
  final String value;
  final String subtitle;
  final String? iconAssetOverride;
  final VoidCallback? onTap;

  const KpiSummaryCard({
    super.key,
    this.metric = KpiMetricType.todaySales,
    this.title = 'Outstanding Credit',
    this.value = 'Rs. 19,400.00',
    this.subtitle = '6 active customer accounts',
    this.iconAssetOverride,
    this.onTap,
  });

  factory KpiSummaryCard.fromData(KpiCardData data, {VoidCallback? onTap}) {
    return KpiSummaryCard(
      metric: data.metric,
      title: data.title,
      value: data.value,
      subtitle: data.subtitle,
      onTap: onTap,
    );
  }

  @override
  State<KpiSummaryCard> createState() => _KpiSummaryCardState();
}

class _KpiSummaryCardState extends State<KpiSummaryCard> {
  bool _isFocused = false;

  Color get _iconBoxColor {
    switch (widget.metric) {
      case KpiMetricType.todaySales:
        return MmColors.bgBrandSubtle;
      case KpiMetricType.lowStock:
        return MmColors.bgWarningSubtle;
      case KpiMetricType.expiring7M:
        return MmColors.bgDangerSubtle;
      case KpiMetricType.creditDue:
        return MmColors.bgInfoSubtle;
    }
  }

  String get _iconAsset {
    switch (widget.metric) {
      case KpiMetricType.todaySales:
        return AppAssets.iconCart;
      case KpiMetricType.lowStock:
        return AppAssets.iconAlertTriangle;
      case KpiMetricType.expiring7M:
        return AppAssets.iconClock;
      case KpiMetricType.creditDue:
        return AppAssets.iconCreditCard;
    }
  }

  Color get _subtitleColor {
    switch (widget.metric) {
      case KpiMetricType.todaySales:
        return MmColors.textBrand;
      case KpiMetricType.lowStock:
        return MmColors.textWarning;
      case KpiMetricType.expiring7M:
        return MmColors.textDanger;
      case KpiMetricType.creditDue:
        return MmColors.textInfo;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MmKeyboardHighlightBuilder(
      builder: (context, isKeyboardMode) {
        final showRing =
            widget.onTap != null && _isFocused && isKeyboardMode;
        return MmFocusRingDecoration(
          showFocusRing: showRing,
          borderRadius: MmRadius.lg,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: widget.onTap,
              onFocusChange: (focused) {
                if (_isFocused != focused) {
                  setState(() => _isFocused = focused);
                }
              },
              focusColor: Colors.transparent,
              borderRadius: BorderRadius.circular(MmRadius.lg),
              child: Container(
                padding: const EdgeInsets.all(MmSpacing.xl),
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            widget.title,
                            style: MmTypography.labelMedium.copyWith(
                              color: MmColors.textSecondary,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: MmSpacing.sm),
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: _iconBoxColor,
                            borderRadius: BorderRadius.circular(MmRadius.md),
                          ),
                          alignment: Alignment.center,
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: SvgPicture.asset(
                              widget.iconAssetOverride ?? _iconAsset,
                              width: 18,
                              height: 18,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: MmSpacing.md),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        widget.value,
                        style: MmTypography.headingH1,
                      ),
                    ),
                    const SizedBox(height: MmSpacing.md),
                    Text(
                      widget.subtitle,
                      style: MmTypography.bodySmall.copyWith(
                        color: _subtitleColor,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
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
