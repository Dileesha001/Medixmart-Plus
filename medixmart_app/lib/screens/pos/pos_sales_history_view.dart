import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../config/app_assets.dart';
import '../../config/app_theme.dart';
import '../../models/dashboard_models.dart';
import '../../models/sale_model.dart';
import '../../providers/pos_provider.dart';
import '../../utils/formatters.dart';
import '../../widgets/kpi_summary_card.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/mm_feedback_states.dart';
import '../../widgets/pos_search_bar.dart';
import '../../widgets/status_badge.dart';

/// Responsive Sales History workspace matching refined Figma `79:318` and `80:574`.
class PosSalesHistoryView extends StatefulWidget {
  final PosProvider provider;
  final double contentWidth;
  final FocusNode? searchFocusNode;
  final bool showShortcutHint;
  final ValueChanged<SaleSummaryModel> onViewReceipt;
  final VoidCallback onNewSale;

  const PosSalesHistoryView({
    super.key,
    required this.provider,
    required this.contentWidth,
    this.searchFocusNode,
    this.showShortcutHint = false,
    required this.onViewReceipt,
    required this.onNewSale,
  });

  @override
  State<PosSalesHistoryView> createState() => _PosSalesHistoryViewState();
}

class _PosSalesHistoryViewState extends State<PosSalesHistoryView> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController =
        TextEditingController(text: widget.provider.historySearchQuery);
  }

  @override
  void didUpdateWidget(covariant PosSalesHistoryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.provider.historySearchQuery.isEmpty &&
        _searchController.text.isNotEmpty) {
      _searchController.clear();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final initialRange =
        widget.provider.dateFrom != null && widget.provider.dateTo != null
            ? DateTimeRange(
                start: widget.provider.dateFrom!,
                end: widget.provider.dateTo!,
              )
            : DateTimeRange(
                start: DateTime(now.year, now.month, 1),
                end: now,
              );

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime(now.year + 2, 12, 31),
      initialDateRange: initialRange,
      builder: (context, child) {
        return Theme(
          data: AppTheme.lightTheme,
          child: child ?? const SizedBox.shrink(),
        );
      },
    );

    if (picked != null && mounted) {
      await widget.provider.setDateRange(from: picked.start, to: picked.end);
    }
  }

  String _dateRangeLabel() {
    final from = widget.provider.dateFrom;
    final to = widget.provider.dateTo;
    if (from == null && to == null) return 'All Dates';
    if (from != null && to != null) {
      return '${MmFormatters.dayMonth(from)} – ${MmFormatters.dayMonthYear(to)}';
    }
    if (from != null) return 'From ${MmFormatters.dayMonthYear(from)}';
    return 'Until ${MmFormatters.dayMonthYear(to!)}';
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.provider;
    final kpi = provider.historyKpiSummary;
    final sales = provider.filteredSales;
    final isDesktopTable = widget.contentWidth >= 900.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. KPI Summary Cards Row (4 cards matching Figma 79:318)
        _buildKpiGrid(kpi, widget.contentWidth),
        const SizedBox(height: MmSpacing.xl),

        // 2. Search & Filter Card
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: MmSpacing.xl,
            vertical: MmSpacing.lg,
          ),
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
            children: [
              // Search bar + Date range filter
              if (widget.contentWidth >= 640)
                Row(
                  children: [
                    Expanded(
                      child: PosSearchBar(
                        key: const Key('sales_history_search_bar'),
                        width: null,
                        controller: _searchController,
                        focusNode: widget.searchFocusNode,
                        showShortcutHint: widget.showShortcutHint,
                        placeholder:
                            'Search by invoice number, customer, or cashier...',
                        onChanged: provider.updateHistorySearch,
                      ),
                    ),
                    const SizedBox(width: MmSpacing.md),
                    _DateRangePill(
                      label: _dateRangeLabel(),
                      hasRange:
                          provider.dateFrom != null || provider.dateTo != null,
                      onTap: _pickDateRange,
                      onClear: () =>
                          provider.setDateRange(from: null, to: null),
                    ),
                  ],
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PosSearchBar(
                      key: const Key('sales_history_search_bar'),
                      width: null,
                      controller: _searchController,
                      focusNode: widget.searchFocusNode,
                      showShortcutHint: widget.showShortcutHint,
                      placeholder:
                          'Search by invoice number, customer, or cashier...',
                      onChanged: provider.updateHistorySearch,
                    ),
                    const SizedBox(height: MmSpacing.sm),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: _DateRangePill(
                        label: _dateRangeLabel(),
                        hasRange: provider.dateFrom != null ||
                            provider.dateTo != null,
                        onTap: _pickDateRange,
                        onClear: () =>
                            provider.setDateRange(from: null, to: null),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: MmSpacing.md),

              // Payment Type & Status Chip Filters
              Wrap(
                spacing: MmSpacing.xl,
                runSpacing: MmSpacing.sm,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _ChipFilterGroup<SalePaymentType?>(
                    label: 'PAYMENT:',
                    selected: provider.paymentTypeFilter,
                    onSelect: (val) => provider.setPaymentTypeFilter(val),
                    options: const [
                      _ChipOption(value: null, label: 'All', keySuffix: 'pay_all'),
                      _ChipOption(
                        value: SalePaymentType.cash,
                        label: 'Cash',
                        keySuffix: 'pay_cash',
                      ),
                      _ChipOption(
                        value: SalePaymentType.card,
                        label: 'Card',
                        keySuffix: 'pay_card',
                      ),
                      _ChipOption(
                        value: SalePaymentType.credit,
                        label: 'Credit',
                        keySuffix: 'pay_credit',
                      ),
                      _ChipOption(
                        value: SalePaymentType.split,
                        label: 'Split',
                        keySuffix: 'pay_split',
                      ),
                    ],
                  ),
                  _ChipFilterGroup<SalePaymentStatus?>(
                    label: 'STATUS:',
                    selected: provider.paymentStatusFilter,
                    onSelect: (val) => provider.setPaymentStatusFilter(val),
                    options: const [
                      _ChipOption(
                        value: null,
                        label: 'All',
                        keySuffix: 'status_all',
                      ),
                      _ChipOption(
                        value: SalePaymentStatus.paid,
                        label: 'Paid',
                        keySuffix: 'status_paid',
                      ),
                      _ChipOption(
                        value: SalePaymentStatus.partial,
                        label: 'Partial',
                        keySuffix: 'status_partial',
                      ),
                      _ChipOption(
                        value: SalePaymentStatus.unpaid,
                        label: 'Unpaid',
                        keySuffix: 'status_unpaid',
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: MmSpacing.xl),

        // 3. Sales Data Table / Mobile List Card
        if (provider.isHistoryLoading && !provider.hasLoadedHistory)
          const MmLoadingView(message: 'Loading sales history...')
        else if (provider.historyError != null && provider.sales.isEmpty)
          MmErrorState(
            title: 'Could not load sales history',
            message: provider.historyError!,
            onRetry: provider.refreshHistory,
          )
        else if (sales.isEmpty)
          MmEmptyState(
            icon: Icons.receipt_long_outlined,
            title: provider.hasHistoryFilters
                ? 'No matching invoices'
                : 'No sales recorded yet',
            message: provider.hasHistoryFilters
                ? 'Try clearing your search or payment filters to view all invoices.'
                : 'Completed POS checkout transactions will appear here with FEFO receipts.',
            actionLabel:
                provider.hasHistoryFilters ? 'Clear Filters' : 'New Sale',
            onAction: provider.hasHistoryFilters
                ? provider.clearHistoryFilters
                : widget.onNewSale,
          )
        else if (isDesktopTable)
          _buildDesktopTableCard(provider, sales)
        else
          _buildMobileList(provider, sales),
      ],
    );
  }

  Widget _buildKpiGrid(SalesHistoryKpiSummary kpi, double width) {
    final cards = [
      KpiSummaryCard(
        metric: KpiMetricType.todaySales,
        title: "Today's Revenue",
        value: MmFormatters.currencyLkr(kpi.totalRevenue),
        subtitle:
            '${kpi.totalBills} ${kpi.totalBills == 1 ? 'bill' : 'bills'} recorded',
      ),
      KpiSummaryCard(
        metric: KpiMetricType.creditDue,
        title: 'Cash & Card Sales',
        value: MmFormatters.currencyLkr(kpi.cashAndCardTotal),
        subtitle: '${kpi.settledInvoices} settled invoices',
      ),
      KpiSummaryCard(
        metric: KpiMetricType.lowStock,
        title: 'Partial Split Bills',
        value: '${MmFormatters.twoDigitCount(kpi.partialSplitBills)} Invoices',
        subtitle:
            '${MmFormatters.currencyLkr(kpi.partialUpfrontTotal)} collected upfront',
      ),
      KpiSummaryCard(
        metric: KpiMetricType.expiring7M,
        title: 'Credit Issued Today',
        value: MmFormatters.currencyLkr(kpi.creditIssuedTotal),
        subtitle: '${kpi.creditTransactions} credit / split transactions',
      ),
    ];

    if (width >= 960) {
      return Row(
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            Expanded(child: cards[i]),
            if (i < cards.length - 1) const SizedBox(width: MmSpacing.lg),
          ],
        ],
      );
    }

    if (width >= 520) {
      return Column(
        children: [
          Row(
            children: [
              Expanded(child: cards[0]),
              const SizedBox(width: MmSpacing.md),
              Expanded(child: cards[1]),
            ],
          ),
          const SizedBox(height: MmSpacing.md),
          Row(
            children: [
              Expanded(child: cards[2]),
              const SizedBox(width: MmSpacing.md),
              Expanded(child: cards[3]),
            ],
          ),
        ],
      );
    }

    return Column(
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          cards[i],
          if (i < cards.length - 1) const SizedBox(height: MmSpacing.md),
        ],
      ],
    );
  }

  Widget _buildDesktopTableCard(
    PosProvider provider,
    List<SaleSummaryModel> sales,
  ) {
    final pag = provider.historyPagination;
    final startIdx =
        sales.isEmpty ? 0 : ((pag.page - 1) * pag.limit) + 1;
    final endIdx = math.min(startIdx + sales.length - 1, pag.totalRecords);

    return Container(
      key: const Key('sales_history_table_card'),
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        borderRadius: BorderRadius.circular(MmRadius.lg),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
        boxShadow: MmElevation.xs,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(MmRadius.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (provider.isHistoryRefreshing)
              const LinearProgressIndicator(
                minHeight: 2,
                color: MmColors.bgBrand,
                backgroundColor: MmColors.bgBrandSubtle,
              ),
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale =
                    MediaQuery.textScalerOf(context).scale(14) / 14;
                final tableWidth = math.max(
                  constraints.maxWidth,
                  960.0 * (textScale > 1.0 ? textScale : 1.0),
                );
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: tableWidth,
                    child: Column(
                      children: [
                        // Header Row
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: MmSpacing.xl,
                            vertical: MmSpacing.md,
                          ),
                          decoration: const BoxDecoration(
                            color: MmColors.bgSubtle,
                            border: Border(
                              bottom: BorderSide(
                                color: MmColors.borderDefault,
                                width: MmElevation.strokeThin,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              _hdrCell('INVOICE #', flex: 17),
                              _hdrCell('DATE & TIME', flex: 15),
                              _hdrCell('CASHIER', flex: 12),
                              _hdrCell('CUSTOMER', flex: 16),
                              _hdrCell('PAYMENT', flex: 9),
                              _hdrCell('TOTAL (LKR)',
                                  flex: 13, align: TextAlign.right),
                              _hdrCell('STATUS',
                                  flex: 10, align: TextAlign.center),
                              _hdrCell('ACTION',
                                  flex: 10, align: TextAlign.right),
                            ],
                          ),
                        ),
                        // Data Rows
                        for (final sale in sales)
                          _SalesTableRow(
                            sale: sale,
                            isLoadingReceipt:
                                provider.loadingReceiptSaleId == sale.id,
                            onViewReceipt: () => widget.onViewReceipt(sale),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
            // Pagination Footer
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MmSpacing.xl,
                vertical: MmSpacing.md,
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: MmSpacing.md,
                runSpacing: MmSpacing.sm,
                children: [
                  Text(
                    'Showing $startIdx–$endIdx of ${pag.totalRecords} invoices · Page ${pag.page} of ${pag.totalPages}',
                    style: MmTypography.bodySmall.copyWith(
                      color: MmColors.textSecondary,
                    ),
                  ),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: MmSpacing.sm,
                    runSpacing: MmSpacing.xs,
                    children: [
                      MmButton(
                        key: const Key('sales_history_prev_page'),
                        label: 'Previous',
                        variant: MmButtonVariant.secondary,
                        size: MmButtonSize.small,
                        onPressed: pag.hasPrevPage
                            ? () => provider.goToHistoryPage(pag.page - 1)
                            : null,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: MmSpacing.xs,
                        ),
                        child: Text(
                          '${pag.page} / ${pag.totalPages}',
                          style: MmTypography.codeMono.copyWith(
                            color: MmColors.textPrimary,
                          ),
                        ),
                      ),
                      MmButton(
                        key: const Key('sales_history_next_page'),
                        label: 'Next',
                        variant: MmButtonVariant.secondary,
                        size: MmButtonSize.small,
                        onPressed: pag.hasNextPage
                            ? () => provider.goToHistoryPage(pag.page + 1)
                            : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileList(
    PosProvider provider,
    List<SaleSummaryModel> sales,
  ) {
    final pag = provider.historyPagination;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < sales.length; i++) ...[
          SalesHistoryMobileCard(
            sale: sales[i],
            isLoadingReceipt: provider.loadingReceiptSaleId == sales[i].id,
            onViewReceipt: () => widget.onViewReceipt(sales[i]),
          ),
          if (i < sales.length - 1) const SizedBox(height: MmSpacing.md),
        ],
        if (pag.totalPages > 1) ...[
          const SizedBox(height: MmSpacing.lg),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: MmSpacing.sm,
            runSpacing: MmSpacing.sm,
            children: [
              MmButton(
                label: 'Previous',
                variant: MmButtonVariant.secondary,
                size: MmButtonSize.small,
                onPressed: pag.hasPrevPage
                    ? () => provider.goToHistoryPage(pag.page - 1)
                    : null,
              ),
              Text(
                'Page ${pag.page} of ${pag.totalPages}',
                style: MmTypography.codeMono,
              ),
              MmButton(
                label: 'Next',
                variant: MmButtonVariant.secondary,
                size: MmButtonSize.small,
                onPressed: pag.hasNextPage
                    ? () => provider.goToHistoryPage(pag.page + 1)
                    : null,
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _hdrCell(
    String text, {
    required int flex,
    TextAlign align = TextAlign.left,
  }) {
    return Expanded(
      flex: flex,
      child: Text(
        text,
        textAlign: align,
        style: MmTypography.labelSmall.copyWith(color: MmColors.textMuted),
      ),
    );
  }
}

class _SalesTableRow extends StatelessWidget {
  final SaleSummaryModel sale;
  final bool isLoadingReceipt;
  final VoidCallback onViewReceipt;

  const _SalesTableRow({
    required this.sale,
    required this.isLoadingReceipt,
    required this.onViewReceipt,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: Key('sales_row_${sale.id}'),
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.xl,
        vertical: MmSpacing.md,
      ),
      decoration: const BoxDecoration(
        color: MmColors.bgSurface,
        border: Border(
          bottom: BorderSide(
            color: MmColors.borderDefault,
            width: MmElevation.strokeThin,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 17,
            child: Text(
              sale.invoiceNumber,
              style: MmTypography.codeMono.copyWith(
                color: MmColors.textPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 15,
            child: Text(
              MmFormatters.shortDateTime(sale.createdAt),
              style: MmTypography.bodySmall.copyWith(
                color: MmColors.textSecondary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 12,
            child: Text(
              sale.displayCashier,
              style: MmTypography.bodyMedium.copyWith(
                color: MmColors.textSecondary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 16,
            child: Text(
              sale.displayCustomer,
              style: MmTypography.labelLarge,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 9,
            child: Text(
              sale.paymentType.label,
              style: MmTypography.bodyMedium.copyWith(
                color: MmColors.textSecondary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 13,
            child: Text(
              MmFormatters.currencyLkr(sale.totalAmount),
              textAlign: TextAlign.right,
              style: MmTypography.codeMono.copyWith(
                color: MmColors.textPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 10,
            child: Center(
              child: StatusBadge(
                label: sale.paymentStatus.label,
                tone: paymentStatusTone(sale.paymentStatus),
                showDot: true,
              ),
            ),
          ),
          Expanded(
            flex: 10,
            child: Align(
              alignment: Alignment.centerRight,
              child: MmButton(
                key: Key('sales_receipt_btn_${sale.id}'),
                label: 'Receipt',
                variant: MmButtonVariant.secondary,
                size: MmButtonSize.small,
                isLoading: isLoadingReceipt,
                onPressed: onViewReceipt,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact mobile sales history card matching Figma `77:37`.
class SalesHistoryMobileCard extends StatelessWidget {
  final SaleSummaryModel sale;
  final bool isLoadingReceipt;
  final VoidCallback onViewReceipt;

  const SalesHistoryMobileCard({
    super.key,
    required this.sale,
    this.isLoadingReceipt = false,
    required this.onViewReceipt,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: Key('sales_mobile_card_${sale.id}'),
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
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: MmSpacing.sm,
            runSpacing: MmSpacing.xs,
            children: [
              Text(
                sale.invoiceNumber,
                style: MmTypography.codeMono.copyWith(
                  color: MmColors.textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              StatusBadge(
                label: sale.paymentStatus.label,
                tone: paymentStatusTone(sale.paymentStatus),
                showDot: true,
              ),
            ],
          ),
          const SizedBox(height: MmSpacing.sm),
          Text(
            '${sale.displayCustomer} · ${sale.paymentType.label} · ${MmFormatters.shortDateTime(sale.createdAt)}',
            style: MmTypography.bodySmall.copyWith(
              color: MmColors.textSecondary,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: MmSpacing.sm),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: MmSpacing.sm,
            runSpacing: MmSpacing.xs,
            children: [
              Text(
                MmFormatters.currencyLkr(sale.totalAmount),
                style: MmTypography.headingH4,
              ),
              MmButton(
                key: Key('sales_mobile_receipt_btn_${sale.id}'),
                label: 'Receipt',
                leadingIconAsset: AppAssets.iconPrinter,
                variant: MmButtonVariant.secondary,
                size: MmButtonSize.small,
                isLoading: isLoadingReceipt,
                onPressed: onViewReceipt,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

StatusTone paymentStatusTone(SalePaymentStatus status) {
  switch (status) {
    case SalePaymentStatus.paid:
      return StatusTone.inStock;
    case SalePaymentStatus.partial:
      return StatusTone.lowStock;
    case SalePaymentStatus.unpaid:
      return StatusTone.creditDue;
  }
}

class _DateRangePill extends StatelessWidget {
  final String label;
  final bool hasRange;
  final VoidCallback onTap;
  final VoidCallback onClear;

  const _DateRangePill({
    required this.label,
    required this.hasRange,
    required this.onTap,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('sales_history_date_filter'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(MmRadius.md),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: MmSpacing.md,
            vertical: MmSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: hasRange ? MmColors.bgBrandSubtle : MmColors.bgSubtle,
            borderRadius: BorderRadius.circular(MmRadius.md),
            border: Border.all(
              color: hasRange ? MmColors.borderBrand : MmColors.borderDefault,
              width: MmElevation.strokeThin,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SvgPicture.asset(AppAssets.iconClock, width: 16, height: 16),
              const SizedBox(width: MmSpacing.sm),
              Text(
                label,
                style: MmTypography.labelMedium.copyWith(
                  color: hasRange ? MmColors.textBrand : MmColors.textPrimary,
                ),
              ),
              if (hasRange) ...[
                const SizedBox(width: MmSpacing.xs),
                InkWell(
                  key: const Key('sales_history_clear_date'),
                  onTap: onClear,
                  child: const Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: MmColors.textBrand,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ChipOption<T> {
  final T value;
  final String label;
  final String keySuffix;

  const _ChipOption({
    required this.value,
    required this.label,
    required this.keySuffix,
  });
}

class _ChipFilterGroup<T> extends StatelessWidget {
  final String label;
  final T selected;
  final List<_ChipOption<T>> options;
  final ValueChanged<T> onSelect;

  const _ChipFilterGroup({
    required this.label,
    required this.selected,
    required this.options,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: MmSpacing.sm,
      runSpacing: MmSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          label,
          style: MmTypography.labelSmall.copyWith(color: MmColors.textMuted),
        ),
        for (final opt in options)
          InkWell(
            key: Key('sales_filter_${opt.keySuffix}'),
            onTap: () => onSelect(opt.value),
            borderRadius: BorderRadius.circular(MmRadius.full),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: MmSpacing.md,
                vertical: MmSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: selected == opt.value
                    ? MmColors.bgBrandSubtle
                    : MmColors.bgSubtle,
                borderRadius: BorderRadius.circular(MmRadius.full),
                border: Border.all(
                  color: selected == opt.value
                      ? MmColors.borderBrand
                      : MmColors.borderDefault,
                  width: MmElevation.strokeThin,
                ),
              ),
              child: Text(
                opt.label,
                style: MmTypography.labelMedium.copyWith(
                  color: selected == opt.value
                      ? MmColors.textBrand
                      : MmColors.textSecondary,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
