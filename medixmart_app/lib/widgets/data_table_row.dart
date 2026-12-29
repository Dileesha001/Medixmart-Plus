import 'package:flutter/material.dart';
import '../config/app_theme.dart';
import '../models/dashboard_models.dart';
import 'status_badge.dart';

/// Column width proportions matching the Figma 920px `Data Table Row` (`10:49` & `10:107`).
abstract final class _WatchlistColFlex {
  static const int medicineName = 220;
  static const int category = 130;
  static const int earliestBatch = 190;
  static const int totalStock = 110;
  static const int unitPrice = 110;
  static const int status = 130;
}

/// Standardized table header row (`10:49`) for the Inventory Watchlist table.
class DataTableHeaderRow extends StatelessWidget {
  const DataTableHeaderRow({super.key});

  @override
  Widget build(BuildContext context) {
    final headerStyle = MmTypography.labelSmall.copyWith(
      color: MmColors.textSecondary,
    );

    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.lg,
        vertical: MmSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: MmColors.bgSubtle,
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            flex: _WatchlistColFlex.medicineName,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'MEDICINE NAME',
                style: headerStyle,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: MmSpacing.sm),
          Expanded(
            flex: _WatchlistColFlex.category,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'CATEGORY',
                style: headerStyle,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: MmSpacing.sm),
          Expanded(
            flex: _WatchlistColFlex.earliestBatch,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'EARLIEST BATCH (FEFO)',
                style: headerStyle,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: MmSpacing.sm),
          Expanded(
            flex: _WatchlistColFlex.totalStock,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'TOTAL STOCK',
                style: headerStyle,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: MmSpacing.sm),
          Expanded(
            flex: _WatchlistColFlex.unitPrice,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'UNIT PRICE',
                style: headerStyle,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: MmSpacing.sm),
          Expanded(
            flex: _WatchlistColFlex.status,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'STATUS',
                style: headerStyle,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Standardized responsive data table row for Medicine Inventory, Batch
/// Tracking, Supplier Returns, and Customer Credit (`10:107`).
class InventoryWatchlistRow extends StatelessWidget {
  final InventoryWatchlistItemData item;
  final VoidCallback? onTap;

  const InventoryWatchlistRow({
    super.key,
    required this.item,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: MmSpacing.lg,
            vertical: MmSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: item.rowSurface.backgroundColor,
            border: Border.all(
              color: MmColors.borderDefault,
              width: MmElevation.strokeThin,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                flex: _WatchlistColFlex.medicineName,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    item.medicineName,
                    style: MmTypography.bodyMedium.copyWith(
                      color: MmColors.textPrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: MmSpacing.sm),
              Expanded(
                flex: _WatchlistColFlex.category,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    item.category,
                    style: MmTypography.bodyMedium.copyWith(
                      color: MmColors.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: MmSpacing.sm),
              Expanded(
                flex: _WatchlistColFlex.earliestBatch,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    item.earliestBatchFefo,
                    style: MmTypography.codeMono.copyWith(
                      color: MmColors.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: MmSpacing.sm),
              Expanded(
                flex: _WatchlistColFlex.totalStock,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    item.totalStock,
                    style: MmTypography.bodyMedium.copyWith(
                      color: MmColors.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: MmSpacing.sm),
              Expanded(
                flex: _WatchlistColFlex.unitPrice,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    item.unitPrice,
                    style: MmTypography.codeMono.copyWith(
                      color: MmColors.textPrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: MmSpacing.sm),
              Expanded(
                flex: _WatchlistColFlex.status,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: StatusBadge(
                    label: item.statusLabel,
                    tone: item.statusTone,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Mobile-adaptive stacked card variant of [InventoryWatchlistRow] used below
/// tablet breakpoints (`< 760px`) so phone staff do not need to scroll a wide
/// desktop table horizontally.
class InventoryWatchlistMobileCard extends StatelessWidget {
  final InventoryWatchlistItemData item;
  final VoidCallback? onTap;

  const InventoryWatchlistMobileCard({
    super.key,
    required this.item,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: item.rowSurface.backgroundColor,
      borderRadius: BorderRadius.circular(MmRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(MmRadius.md),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          width: double.infinity,
          padding: const EdgeInsets.all(MmSpacing.md),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(MmRadius.md),
            border: Border.all(
              color: MmColors.borderDefault,
              width: MmElevation.strokeThin,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final textScale =
                      MediaQuery.textScalerOf(context).scale(14) / 14;
                  final stackBadge =
                      constraints.maxWidth < 280 * (textScale > 1.0 ? textScale : 1.0);
                  final titleColumn = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.medicineName,
                        style: MmTypography.headingH4.copyWith(
                          color: MmColors.textPrimary,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: MmSpacing.xxs),
                      Text(
                        item.category,
                        style: MmTypography.bodySmall.copyWith(
                          color: MmColors.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  );
                  final badge = StatusBadge(
                    label: item.statusLabel,
                    tone: item.statusTone,
                  );

                  if (stackBadge) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        titleColumn,
                        const SizedBox(height: MmSpacing.xs),
                        badge,
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: titleColumn),
                      const SizedBox(width: MmSpacing.sm),
                      badge,
                    ],
                  );
                },
              ),
              const SizedBox(height: MmSpacing.sm),
              const Divider(height: 1, color: MmColors.borderDefault),
              const SizedBox(height: MmSpacing.sm),
              Wrap(
                spacing: MmSpacing.lg,
                runSpacing: MmSpacing.xs,
                children: [
                  _WatchlistMobileMetric(
                    label: 'FEFO Batch',
                    value: item.earliestBatchFefo,
                    isMono: true,
                  ),
                  _WatchlistMobileMetric(
                    label: 'Stock',
                    value: item.totalStock,
                  ),
                  _WatchlistMobileMetric(
                    label: 'Unit Price',
                    value: item.unitPrice,
                    isMono: true,
                    emphasize: true,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WatchlistMobileMetric extends StatelessWidget {
  final String label;
  final String value;
  final bool isMono;
  final bool emphasize;

  const _WatchlistMobileMetric({
    required this.label,
    required this.value,
    this.isMono = false,
    this.emphasize = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: MmTypography.labelSmall.copyWith(
            color: MmColors.textMuted,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: (isMono ? MmTypography.codeMono : MmTypography.bodySmall)
              .copyWith(
            color: emphasize ? MmColors.textPrimary : MmColors.textSecondary,
          ),
        ),
      ],
    );
  }
}
