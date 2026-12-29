import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import '../../config/app_assets.dart';
import '../../config/app_theme.dart';
import '../../models/api_exception.dart';
import '../../models/dashboard_models.dart';
import '../../models/sale_model.dart';
import '../../providers/pos_provider.dart';
import '../../utils/formatters.dart';
import '../../utils/keyboard_shortcuts.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/mm_feedback_states.dart';
import '../../widgets/pos_medicine_card.dart';
import '../../widgets/pos_search_bar.dart';
import '../../widgets/status_badge.dart';
import 'customer_assign_dialog.dart';
import 'invoice_receipt_dialog.dart';
import 'pos_cart_panel.dart';
import 'pos_sales_history_view.dart';

abstract final class _PosBreakpoints {
  static const double desktopSplit = 960.0;
  static const double catalogTwoCol = 600.0;
  static const double compactPadding = 760.0;
}

/// Responsive POS Checkout & Sales History screen matching Figma page `77:2`
/// (`78:69` Checkout Desktop, `79:318` Sales History Desktop, `80:574` Mobile 390px,
/// and `80:681` Receipt Modal, Split/Credit Payment, and Atomic Rollback states).
class PosScreen extends StatefulWidget {
  final bool showMenuButton;
  final VoidCallback? onOpenDrawer;

  const PosScreen({
    super.key,
    this.showMenuButton = false,
    this.onOpenDrawer,
  });

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  late final TextEditingController _catalogSearchController;
  final FocusNode _catalogSearchFocusNode = FocusNode();
  final FocusNode _historySearchFocusNode = FocusNode();
  bool _isDesktopLayout = false;
  VoidCallback? _unregisterShortcuts;

  @override
  void initState() {
    super.initState();
    final initialQuery = context.read<PosProvider>().catalogSearchQuery;
    _catalogSearchController = TextEditingController(text: initialQuery);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<PosProvider>().ensureLoaded();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _unregisterShortcuts?.call();
    _unregisterShortcuts = MmShortcutScope.maybeOf(context)?.register(
      MmWorkspaceShortcutRegistration(
        resolveSearchFocusNode: () {
          final provider = context.read<PosProvider>();
          if (_isDesktopLayout) {
            return provider.activeTab == PosWorkspaceTab.history
                ? _historySearchFocusNode
                : _catalogSearchFocusNode;
          }
          switch (provider.mobileTab) {
            case PosMobileTab.catalog:
              return _catalogSearchFocusNode;
            case PosMobileTab.history:
              return _historySearchFocusNode;
            case PosMobileTab.cart:
              return null;
          }
        },
        onRefresh: () {
          final provider = context.read<PosProvider>();
          if (provider.activeTab == PosWorkspaceTab.history) {
            unawaited(provider.refreshHistory());
          } else {
            unawaited(provider.refreshCatalog());
          }
        },
        onTogglePosTab: () {
          final provider = context.read<PosProvider>();
          final next = provider.activeTab == PosWorkspaceTab.checkout
              ? PosWorkspaceTab.history
              : PosWorkspaceTab.checkout;
          provider.setActiveTab(next);
        },
        onSubmit: () {
          final provider = context.read<PosProvider>();
          final isCheckoutVisible = _isDesktopLayout
              ? provider.activeTab == PosWorkspaceTab.checkout
              : provider.mobileTab == PosMobileTab.cart;
          if (isCheckoutVisible &&
              !provider.isCartEmpty &&
              !provider.isSubmittingSale) {
            unawaited(_handleCompleteSale());
          }
        },
      ),
    );
  }

  @override
  void dispose() {
    _unregisterShortcuts?.call();
    _catalogSearchController.dispose();
    _catalogSearchFocusNode.dispose();
    _historySearchFocusNode.dispose();
    super.dispose();
  }

  String _formattedToday() =>
      MmFormatters.weekdayDayMonthYear(DateTime.now());

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    showMmSnackBar(context, message, isError: isError);
  }

  Future<void> _handleAssignCustomer() async {
    final provider = context.read<PosProvider>();
    final result = await showCustomerAssignDialog(
      context,
      initialCustomer: provider.selectedCustomer,
      recentCustomers: provider.recentCustomers,
    );
    if (!mounted || result == null) return;
    if (result.cleared) {
      provider.clearCustomer();
    } else if (result.customer != null) {
      provider.assignCustomer(result.customer!);
    }
  }

  Future<void> _handleCompleteSale() async {
    final provider = context.read<PosProvider>();
    try {
      final receipt = await provider.completeSale();
      if (!mounted) return;
      final startNewSale = await showInvoiceReceiptDialog(
        context,
        detail: receipt,
        isJustCompleted: true,
      );
      if (!mounted) return;
      if (startNewSale) {
        provider.setMobileTab(PosMobileTab.catalog);
      }
    } on ApiException {
      // Inline atomic rollback error banner inside PosCartPanel displays the
      // exact backend status, code, and message (matching Figma 80:681).
    } catch (_) {
      _showSnackBar('Unable to complete sale. Please try again.', isError: true);
    }
  }

  Future<void> _handleViewHistoricalReceipt(SaleSummaryModel sale) async {
    final provider = context.read<PosProvider>();
    try {
      final detail = await provider.fetchReceiptDetail(sale.id);
      if (!mounted) return;
      await showInvoiceReceiptDialog(
        context,
        detail: detail,
        isJustCompleted: false,
      );
    } on ApiException catch (e) {
      _showSnackBar(e.message, isError: true);
    } catch (_) {
      _showSnackBar('Unable to load invoice receipt.', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<PosProvider>();

    return LayoutBuilder(
      builder: (context, constraints) {
        final areaWidth = constraints.maxWidth;
        final isDesktop = areaWidth >= _PosBreakpoints.desktopSplit;
        _isDesktopLayout = isDesktop;

        if (!isDesktop) {
          return _buildMobileLayout(provider, areaWidth);
        }

        final horizontalPadding = areaWidth < _PosBreakpoints.compactPadding
            ? MmSpacing.lg
            : MmSpacing.xxxl;
        final bodyContentWidth =
            math.max(0.0, areaWidth - (horizontalPadding * 2));

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Desktop Top Header (78:69 / 79:318)
            _buildDesktopHeader(provider, horizontalPadding),

            // Workspace Body
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: horizontalPadding,
                  vertical: MmSpacing.xxl,
                ),
                child: provider.activeTab == PosWorkspaceTab.checkout
                    ? _buildDesktopCheckoutWorkspace(provider, bodyContentWidth)
                    : PosSalesHistoryView(
                        provider: provider,
                        contentWidth: bodyContentWidth,
                        searchFocusNode: _historySearchFocusNode,
                        showShortcutHint: !widget.showMenuButton,
                        onViewReceipt: _handleViewHistoricalReceipt,
                        onNewSale: () =>
                            provider.setActiveTab(PosWorkspaceTab.checkout),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }

  // ===========================================================================
  // DESKTOP HEADER & WORKSPACE (78:69 & 79:318)
  // ===========================================================================

  Widget _buildDesktopHeader(PosProvider provider, double horizontalPadding) {
    final isCheckout = provider.activeTab == PosWorkspaceTab.checkout;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: horizontalPadding,
        vertical: MmSpacing.lg,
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
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: MmSpacing.md,
        runSpacing: MmSpacing.sm,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: MmSpacing.lg,
            runSpacing: MmSpacing.xs,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.showMenuButton) ...[
                    _MenuButton(onPressed: widget.onOpenDrawer),
                    const SizedBox(width: MmSpacing.md),
                  ],
                  Text(
                    isCheckout ? 'POS Checkout' : 'Sales History',
                    style: MmTypography.headingH2,
                  ),
                ],
              ),
              _DesktopModeSwitcher(
                activeTab: provider.activeTab,
                onSelect: provider.setActiveTab,
              ),
              if (isCheckout)
                Text(
                  _formattedToday(),
                  style: MmTypography.bodySmall.copyWith(
                    color: MmColors.textMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
          if (isCheckout)
            MmButton(
              key: const Key('pos_header_history_button'),
              label: 'Sales History',
              leadingIconAsset: AppAssets.iconClock,
              variant: MmButtonVariant.secondary,
              size: MmButtonSize.medium,
              onPressed: () => provider.setActiveTab(PosWorkspaceTab.history),
            )
          else
            Wrap(
              spacing: MmSpacing.md,
              runSpacing: MmSpacing.xs,
              children: [
                MmButton(
                  key: const Key('sales_history_refresh_button'),
                  label: 'Refresh',
                  leadingIconAsset: AppAssets.iconRefresh,
                  variant: MmButtonVariant.secondary,
                  size: MmButtonSize.medium,
                  isLoading: provider.isHistoryRefreshing,
                  onPressed: provider.refreshHistory,
                ),
                MmButton(
                  key: const Key('sales_history_new_sale_button'),
                  label: 'New Sale',
                  leadingIconAsset: AppAssets.iconPlusMd,
                  variant: MmButtonVariant.primary,
                  size: MmButtonSize.medium,
                  onPressed: () =>
                      provider.setActiveTab(PosWorkspaceTab.checkout),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildDesktopCheckoutWorkspace(
    PosProvider provider,
    double bodyContentWidth,
  ) {
    const cartWidth = 388.0;
    const colGap = MmSpacing.xl;
    final catalogWidth = math.max(0.0, bodyContentWidth - cartWidth - colGap);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _buildCatalogColumn(
            provider,
            catalogWidth: catalogWidth,
            isCompact: false,
          ),
        ),
        const SizedBox(width: colGap),
        SizedBox(
          width: cartWidth,
          child: PosCartPanel(
            provider: provider,
            onAssignCustomer: _handleAssignCustomer,
            onCompleteSale: _handleCompleteSale,
          ),
        ),
      ],
    );
  }

  Widget _buildCatalogColumn(
    PosProvider provider, {
    required double catalogWidth,
    required bool isCompact,
  }) {
    final medicines = provider.catalogMedicines;
    final twoCols = !isCompact && catalogWidth >= _PosBreakpoints.catalogTwoCol;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Search & Category Filter Card
        Container(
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
              Row(
                children: [
                  Expanded(
                    child: PosSearchBar(
                      key: const Key('pos_catalog_search_bar'),
                      width: null,
                      controller: _catalogSearchController,
                      focusNode: _catalogSearchFocusNode,
                      showShortcutHint: !widget.showMenuButton,
                      placeholder:
                          'Search medicine by name, strength, or scan barcode...',
                      onChanged: provider.updateCatalogSearch,
                    ),
                  ),
                  const SizedBox(width: MmSpacing.md),
                  MmButton(
                    key: const Key('pos_catalog_refresh_button'),
                    label: 'Refresh',
                    leadingIconAsset: AppAssets.iconRefresh,
                    variant: MmButtonVariant.secondary,
                    size: MmButtonSize.small,
                    isLoading: provider.isCatalogRefreshing,
                    onPressed: provider.refreshCatalog,
                  ),
                ],
              ),
              const SizedBox(height: MmSpacing.md),
              _buildCategoryChips(provider, scrollable: false),
            ],
          ),
        ),
        const SizedBox(height: MmSpacing.lg),

        // Clean Medicine Catalog Heading (refined 78:69 — no subtitle clutter)
        Text('Medicine Catalog', style: MmTypography.headingH4),
        const SizedBox(height: MmSpacing.md),

        // Catalog Grid States
        if (provider.isCatalogLoading && !provider.hasLoadedCatalog)
          const MmLoadingView(message: 'Loading medicine catalog...')
        else if (provider.catalogError != null && medicines.isEmpty)
          MmErrorState(
            title: 'Could not load catalog',
            message: provider.catalogError!,
            onRetry: provider.refreshCatalog,
          )
        else if (medicines.isEmpty)
          MmEmptyState(
            icon: Icons.medication_outlined,
            title: 'No medicines found',
            message:
                'Adjust your search or category filter to browse available medicines.',
            actionLabel: provider.selectedCategoryId != null ||
                    provider.catalogSearchQuery.isNotEmpty
                ? 'Show All Medicines'
                : null,
            onAction: () {
              _catalogSearchController.clear();
              provider.updateCatalogSearch('');
              provider.selectCategory(null);
            },
          )
        else if (twoCols)
          _buildTwoColumnMedicineGrid(provider, medicines)
        else
          Column(
            children: [
              for (var i = 0; i < medicines.length; i++) ...[
                PosMedicineCard(
                  medicine: medicines[i],
                  quantityInCart: provider.quantityInCart(medicines[i].id),
                  onTap: () => provider.addMedicine(medicines[i]),
                ),
                if (i < medicines.length - 1)
                  const SizedBox(height: MmSpacing.md),
              ],
            ],
          ),
      ],
    );
  }

  Widget _buildTwoColumnMedicineGrid(
    PosProvider provider,
    List<dynamic> medicines,
  ) {
    final rows = <Widget>[];
    for (var i = 0; i < medicines.length; i += 2) {
      final first = medicines[i];
      final second = i + 1 < medicines.length ? medicines[i + 1] : null;
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: PosMedicineCard(
                medicine: first,
                quantityInCart: provider.quantityInCart(first.id),
                onTap: () => provider.addMedicine(first),
              ),
            ),
            const SizedBox(width: MmSpacing.md),
            Expanded(
              child: second != null
                  ? PosMedicineCard(
                      medicine: second,
                      quantityInCart: provider.quantityInCart(second.id),
                      onTap: () => provider.addMedicine(second),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      );
      if (i + 2 < medicines.length) {
        rows.add(const SizedBox(height: MmSpacing.md));
      }
    }
    return Column(children: rows);
  }

  Widget _buildCategoryChips(
    PosProvider provider, {
    required bool scrollable,
  }) {
    final allCount = provider.catalogTotalCount > 0
        ? provider.catalogTotalCount
        : provider.catalogMedicines.length;

    final chips = <Widget>[
      _CategoryChip(
        key: const Key('pos_category_all'),
        label: scrollable ? 'All ($allCount)' : 'All Medicines ($allCount)',
        active: provider.selectedCategoryId == null,
        onTap: () => provider.selectCategory(null),
      ),
      for (final cat in provider.categories)
        _CategoryChip(
          key: Key('pos_category_${cat.id}'),
          label: cat.name,
          active: provider.selectedCategoryId == cat.id,
          onTap: () => provider.selectCategory(cat.id),
        ),
    ];

    if (scrollable) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < chips.length; i++) ...[
              chips[i],
              if (i < chips.length - 1) const SizedBox(width: MmSpacing.sm),
            ],
          ],
        ),
      );
    }

    return Wrap(
      spacing: MmSpacing.sm,
      runSpacing: MmSpacing.sm,
      children: chips,
    );
  }

  // ===========================================================================
  // MOBILE LAYOUT (< 960px, verified at 390px matching refined Figma 80:574)
  // ===========================================================================

  Widget _buildMobileLayout(PosProvider provider, double areaWidth) {
    final bodyWidth = math.max(0.0, areaWidth - (MmSpacing.lg * 2));
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final stackTopBar =
        areaWidth < 380 * (textScale > 1.0 ? textScale : 1.0);
    final canPullToRefresh = provider.mobileTab != PosMobileTab.cart;

    final titleRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.showMenuButton) ...[
          _MenuButton(onPressed: widget.onOpenDrawer),
          const SizedBox(width: MmSpacing.xs),
        ],
        Flexible(
          child: Text(
            provider.mobileTab == PosMobileTab.history
                ? 'Sales History'
                : 'POS Checkout',
            style: MmTypography.headingH4,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );

    final cartPill = InkWell(
      key: const Key('pos_mobile_cart_pill'),
      onTap: () => provider.setMobileTab(PosMobileTab.cart),
      borderRadius: BorderRadius.circular(MmRadius.full),
      child: StatusBadge(
        label:
            '${provider.cartLineCount} ${provider.cartLineCount == 1 ? 'Item' : 'Items'} · ${MmFormatters.currencyLkr(provider.totalDue)}',
        tone: StatusTone.inStock,
        showDot: false,
      ),
    );

    final mobileScrollBody = SingleChildScrollView(
      physics: canPullToRefresh
          ? const AlwaysScrollableScrollPhysics()
          : null,
      padding: const EdgeInsets.fromLTRB(
        MmSpacing.lg,
        MmSpacing.lg,
        MmSpacing.lg,
        MmSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 3-way Mobile Segmented Tabs (Catalog | Cart (N) | History)
          _MobileModeTabs(
            activeTab: provider.mobileTab,
            cartCount: provider.cartLineCount,
            onSelect: provider.setMobileTab,
          ),
          const SizedBox(height: MmSpacing.lg),

          if (provider.mobileTab == PosMobileTab.catalog)
            _buildMobileCatalogTab(provider)
          else if (provider.mobileTab == PosMobileTab.cart)
            PosCartPanel(
              provider: provider,
              onAssignCustomer: _handleAssignCustomer,
              onCompleteSale: _handleCompleteSale,
            )
          else
            PosSalesHistoryView(
              provider: provider,
              contentWidth: bodyWidth,
              searchFocusNode: _historySearchFocusNode,
              onViewReceipt: _handleViewHistoricalReceipt,
              onNewSale: () =>
                  provider.setMobileTab(PosMobileTab.catalog),
            ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Mobile Top Bar (80:575)
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: MmSpacing.lg,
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
          child: stackTopBar
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    titleRow,
                    const SizedBox(height: MmSpacing.xs),
                    cartPill,
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: titleRow),
                    const SizedBox(width: MmSpacing.sm),
                    Flexible(child: cartPill),
                  ],
                ),
        ),

        // Mobile Scrollable Body
        Expanded(
          child: canPullToRefresh
              ? RefreshIndicator(
                  key: const Key('pos_refresh_indicator'),
                  color: MmColors.bgBrand,
                  backgroundColor: MmColors.bgSurface,
                  onRefresh: () => provider.mobileTab == PosMobileTab.history
                      ? provider.refreshHistory()
                      : provider.refreshCatalog(),
                  child: mobileScrollBody,
                )
              : mobileScrollBody,
        ),
      ],
    );
  }

  Widget _buildMobileCatalogTab(PosProvider provider) {
    final medicines = provider.catalogMedicines;
    final recentSales = provider.sales.take(2).toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PosSearchBar(
          key: const Key('pos_mobile_search_bar'),
          width: null,
          controller: _catalogSearchController,
          focusNode: _catalogSearchFocusNode,
          placeholder: 'Search medicine or scan...',
          onChanged: provider.updateCatalogSearch,
        ),
        const SizedBox(height: MmSpacing.md),
        _buildCategoryChips(provider, scrollable: true),
        const SizedBox(height: MmSpacing.lg),

        if (provider.isCatalogLoading && !provider.hasLoadedCatalog)
          const MmLoadingView(message: 'Loading catalog...')
        else if (provider.catalogError != null && medicines.isEmpty)
          MmErrorState(
            title: 'Could not load catalog',
            message: provider.catalogError!,
            onRetry: provider.refreshCatalog,
          )
        else if (medicines.isEmpty)
          const MmEmptyState(
            icon: Icons.medication_outlined,
            title: 'No medicines found',
            message: 'Try adjusting your search or category filter.',
          )
        else
          Column(
            children: [
              for (var i = 0; i < medicines.length; i++) ...[
                PosMedicineCard(
                  medicine: medicines[i],
                  quantityInCart: provider.quantityInCart(medicines[i].id),
                  onTap: () => provider.addMedicine(medicines[i]),
                ),
                if (i < medicines.length - 1)
                  const SizedBox(height: MmSpacing.md),
              ],
            ],
          ),

        const SizedBox(height: MmSpacing.lg),

        // Sticky Mobile Checkout Summary Card (refined 80:574 — clean, no FEFO pill)
        Container(
          key: const Key('pos_mobile_sticky_summary'),
          padding: const EdgeInsets.symmetric(
            horizontal: MmSpacing.lg,
            vertical: MmSpacing.md,
          ),
          decoration: BoxDecoration(
            color: MmColors.bgSurface,
            borderRadius: BorderRadius.circular(MmRadius.lg),
            border: Border.all(
              color: MmColors.borderBrand,
              width: MmElevation.strokeThin,
            ),
            boxShadow: MmElevation.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Current Bill (${provider.cartLineCount} ${provider.cartLineCount == 1 ? 'item' : 'items'} · ${provider.paymentType.label})',
                style: MmTypography.bodySmall.copyWith(
                  color: MmColors.textSecondary,
                ),
              ),
              const SizedBox(height: MmSpacing.xxs),
              Text(
                MmFormatters.currencyLkr(provider.totalDue),
                style: MmTypography.headingH3,
              ),
              const SizedBox(height: MmSpacing.md),
              MmButton(
                key: const Key('pos_mobile_review_button'),
                label: 'Review & Complete Sale',
                leadingIconAsset: AppAssets.iconCheckOnBrand,
                variant: MmButtonVariant.primary,
                size: MmButtonSize.medium,
                onPressed: () => provider.setMobileTab(PosMobileTab.cart),
              ),
            ],
          ),
        ),

        // Recent Sales History Preview (80:574)
        if (recentSales.isNotEmpty) ...[
          const SizedBox(height: MmSpacing.xl),
          Row(
            children: [
              Expanded(
                child: Text(
                  'RECENT SALES HISTORY',
                  style: MmTypography.labelSmall.copyWith(
                    color: MmColors.textMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: MmSpacing.sm),
              InkWell(
                key: const Key('pos_mobile_view_all_history'),
                onTap: () => provider.setMobileTab(PosMobileTab.history),
                child: Text(
                  'View all (${provider.historyPagination.totalRecords > 0 ? provider.historyPagination.totalRecords : provider.sales.length})',
                  style: MmTypography.labelMedium.copyWith(
                    color: MmColors.textBrand,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: MmSpacing.md),
          for (var i = 0; i < recentSales.length; i++) ...[
            SalesHistoryMobileCard(
              sale: recentSales[i],
              isLoadingReceipt:
                  provider.loadingReceiptSaleId == recentSales[i].id,
              onViewReceipt: () => _handleViewHistoricalReceipt(recentSales[i]),
            ),
            if (i < recentSales.length - 1) const SizedBox(height: MmSpacing.md),
          ],
        ],
      ],
    );
  }
}

class _MenuButton extends StatelessWidget {
  final VoidCallback? onPressed;

  const _MenuButton({this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Open navigation menu',
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: 'Open navigation menu',
        child: InkWell(
          key: const Key('pos_menu_button'),
          onTap: onPressed,
          borderRadius: BorderRadius.circular(MmRadius.md),
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: SvgPicture.asset(
                AppAssets.iconMenu,
                width: 20,
                height: 20,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DesktopModeSwitcher extends StatelessWidget {
  final PosWorkspaceTab activeTab;
  final ValueChanged<PosWorkspaceTab> onSelect;

  const _DesktopModeSwitcher({
    required this.activeTab,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(MmSpacing.xs),
      decoration: BoxDecoration(
        color: MmColors.bgSubtle,
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SegTab(
            key: const Key('pos_tab_checkout'),
            label: 'POS Checkout',
            active: activeTab == PosWorkspaceTab.checkout,
            onTap: () => onSelect(PosWorkspaceTab.checkout),
          ),
          const SizedBox(width: MmSpacing.xs),
          _SegTab(
            key: const Key('pos_tab_history'),
            label: 'Sales History',
            active: activeTab == PosWorkspaceTab.history,
            onTap: () => onSelect(PosWorkspaceTab.history),
          ),
        ],
      ),
    );
  }
}

class _SegTab extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _SegTab({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(MmRadius.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: MmSpacing.md,
          vertical: MmSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: active ? MmColors.bgSurface : Colors.transparent,
          borderRadius: BorderRadius.circular(MmRadius.sm),
          boxShadow: active ? MmElevation.xs : const [],
        ),
        child: Text(
          label,
          style: MmTypography.labelMedium.copyWith(
            color: active ? MmColors.textBrand : MmColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _MobileModeTabs extends StatelessWidget {
  final PosMobileTab activeTab;
  final int cartCount;
  final ValueChanged<PosMobileTab> onSelect;

  const _MobileModeTabs({
    required this.activeTab,
    required this.cartCount,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(MmSpacing.xs),
      decoration: BoxDecoration(
        color: MmColors.bgSubtle,
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: _MobileSegTab(
              key: const Key('pos_mobile_tab_catalog'),
              label: 'Catalog',
              active: activeTab == PosMobileTab.catalog,
              onTap: () => onSelect(PosMobileTab.catalog),
            ),
          ),
          const SizedBox(width: MmSpacing.xs),
          Expanded(
            child: _MobileSegTab(
              key: const Key('pos_mobile_tab_cart'),
              label: 'Cart ($cartCount)',
              active: activeTab == PosMobileTab.cart,
              onTap: () => onSelect(PosMobileTab.cart),
            ),
          ),
          const SizedBox(width: MmSpacing.xs),
          Expanded(
            child: _MobileSegTab(
              key: const Key('pos_mobile_tab_history'),
              label: 'History',
              active: activeTab == PosMobileTab.history,
              onTap: () => onSelect(PosMobileTab.history),
            ),
          ),
        ],
      ),
    );
  }
}

class _MobileSegTab extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _MobileSegTab({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(MmRadius.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: MmSpacing.sm,
          vertical: MmSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: active ? MmColors.bgSurface : Colors.transparent,
          borderRadius: BorderRadius.circular(MmRadius.sm),
          boxShadow: active ? MmElevation.xs : const [],
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: MmTypography.labelMedium.copyWith(
            color: active ? MmColors.textBrand : MmColors.textSecondary,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _CategoryChip({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(MmRadius.full),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: MmSpacing.md,
          vertical: MmSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: active ? MmColors.bgBrandSubtle : MmColors.bgSubtle,
          borderRadius: BorderRadius.circular(MmRadius.full),
          border: Border.all(
            color: active ? MmColors.borderBrand : MmColors.borderDefault,
            width: MmElevation.strokeThin,
          ),
        ),
        child: Text(
          label,
          style: MmTypography.labelMedium.copyWith(
            color: active ? MmColors.textBrand : MmColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
