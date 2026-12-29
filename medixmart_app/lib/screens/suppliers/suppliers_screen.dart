import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/app_assets.dart';
import '../../config/app_theme.dart';
import '../../models/api_exception.dart';
import '../../models/dashboard_models.dart';
import '../../models/supplier_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/supplier_provider.dart';
import '../../utils/keyboard_shortcuts.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/mm_feedback_states.dart';
import '../../widgets/pos_search_bar.dart';
import '../../widgets/status_badge.dart';
import 'supplier_form_dialog.dart';

abstract final class _SuppliersBreakpoints {
  static const double headerSingleRow = 880.0;
  static const double compactPadding = 760.0;
  static const double desktopTable = 900.0;
  static const double tableMinWidth = 920.0;
}

class _SupplierSortOption {
  final String id;
  final String label;
  final SupplierSortField field;
  final bool ascending;

  const _SupplierSortOption({
    required this.id,
    required this.label,
    required this.field,
    required this.ascending,
  });
}

const List<_SupplierSortOption> _kSortOptions = [
  _SupplierSortOption(
    id: 'name_asc',
    label: 'Name (A–Z)',
    field: SupplierSortField.name,
    ascending: true,
  ),
  _SupplierSortOption(
    id: 'name_desc',
    label: 'Name (Z–A)',
    field: SupplierSortField.name,
    ascending: false,
  ),
  _SupplierSortOption(
    id: 'newest_desc',
    label: 'Newest First',
    field: SupplierSortField.createdAt,
    ascending: false,
  ),
];

/// Responsive Suppliers Management screen.
///
/// Renders a desktop 5-column data table (`>= 900px`) and stacked mobile cards
/// (`< 900px`), with live debounced search, status filter, sorting, pagination,
/// and Admin-only create/edit/status-toggle controls.
class SuppliersScreen extends StatefulWidget {
  final bool showMenuButton;
  final VoidCallback? onOpenDrawer;

  const SuppliersScreen({
    super.key,
    this.showMenuButton = false,
    this.onOpenDrawer,
  });

  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen> {
  late final TextEditingController _searchController;
  final FocusNode _searchFocusNode = FocusNode();
  VoidCallback? _unregisterShortcuts;

  @override
  void initState() {
    super.initState();
    final initialQuery = context.read<SupplierProvider>().searchQuery;
    _searchController = TextEditingController(text: initialQuery);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await context.read<SupplierProvider>().ensureLoaded();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _unregisterShortcuts?.call();
    _unregisterShortcuts = MmShortcutScope.maybeOf(context)?.register(
      MmWorkspaceShortcutRegistration(
        resolveSearchFocusNode: () => _searchFocusNode,
        onRefresh: () => unawaited(context.read<SupplierProvider>().refresh()),
      ),
    );
  }

  @override
  void dispose() {
    _unregisterShortcuts?.call();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    showMmSnackBar(context, message, isError: isError);
  }

  Future<void> _openSupplierForm({SupplierModel? supplier}) async {
    final saved = await showSupplierFormDialog(
      context,
      initialSupplier: supplier,
    );
    if (saved != null && mounted) {
      _showSnackBar(
        supplier == null
            ? "Supplier '${saved.name}' added."
            : "Supplier '${saved.name}' updated.",
      );
    }
  }

  Future<void> _handleToggleStatus(SupplierModel supplier) async {
    final nextActive = !supplier.isActive;
    final confirmed = await showMmConfirmDialog(
      context,
      title: nextActive ? 'Activate Supplier' : 'Deactivate Supplier',
      message: nextActive
          ? "Activating '${supplier.name}' makes it selectable again in Receive Stock and Supplier Returns pickers."
          : "Deactivating '${supplier.name}' hides it from active Receive Stock pickers while preserving all historical batch and return records.",
      confirmLabel: nextActive ? 'Activate' : 'Deactivate',
      confirmVariant:
          nextActive ? MmButtonVariant.primary : MmButtonVariant.danger,
    );
    if (!confirmed || !mounted) return;

    try {
      final provider = context.read<SupplierProvider>();
      await provider.setSupplierActive(supplier, isActive: nextActive);
      final verb = nextActive ? 'activated' : 'deactivated';
      if (provider.errorMessage != null) {
        _showSnackBar(
          "Supplier '${supplier.name}' $verb, but directory refresh failed. Tap Retry to reload.",
          isError: true,
        );
      } else {
        _showSnackBar("Supplier '${supplier.name}' $verb.");
      }
    } on ApiException catch (e) {
      _showSnackBar(e.message, isError: true);
    } catch (_) {
      _showSnackBar(
        nextActive
            ? 'Unable to activate supplier.'
            : 'Unable to deactivate supplier.',
        isError: true,
      );
    }
  }

  String _currentSortOptionId(SupplierProvider provider) {
    for (final opt in _kSortOptions) {
      if (opt.field == provider.sortField &&
          opt.ascending == provider.sortAscending) {
        return opt.id;
      }
    }
    return _kSortOptions.first.id;
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SupplierProvider>();
    final authUser = context.watch<AuthProvider?>()?.user;
    final isAdmin = authUser?.isAdmin ?? false;

    return LayoutBuilder(
      builder: (context, constraints) {
        final areaWidth = constraints.maxWidth;
        final isCompact = areaWidth < _SuppliersBreakpoints.compactPadding;
        final horizontalPadding = isCompact ? MmSpacing.lg : MmSpacing.xxxl;
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final singleRowHeader = areaWidth >=
            _SuppliersBreakpoints.headerSingleRow *
                (textScale > 1.0 ? textScale : 1.0);
        final bodyContentWidth =
            math.max(0.0, areaWidth - (horizontalPadding * 2));

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top Header
            Container(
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
              child: singleRowHeader
                  ? _buildSingleRowHeader(provider, isAdmin: isAdmin)
                  : _buildStackedHeader(provider, isAdmin: isAdmin),
            ),

            // Scrollable Body
            Expanded(
              child: RefreshIndicator(
                key: const Key('suppliers_refresh_indicator'),
                color: MmColors.bgBrand,
                backgroundColor: MmColors.bgSurface,
                onRefresh: () => provider.refresh(),
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: isCompact ? MmSpacing.lg : MmSpacing.xxl,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildFilterToolbar(provider),
                      const SizedBox(height: MmSpacing.lg),
                      _buildDirectorySurface(
                        provider: provider,
                        isAdmin: isAdmin,
                        availableWidth: bodyContentWidth,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMenuButton() {
    return Padding(
      padding: const EdgeInsets.only(right: MmSpacing.xs),
      child: IconButton(
        key: const Key('dashboard_menu_button'),
        tooltip: 'Open navigation menu',
        onPressed: widget.onOpenDrawer,
        icon: const Icon(
          Icons.menu_rounded,
          size: 22,
          color: MmColors.iconPrimary,
        ),
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
    );
  }

  Widget _buildTitleGroup(SupplierProvider provider) {
    final total = provider.pagination.totalRecords;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            'Suppliers',
            style: MmTypography.headingH2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: MmSpacing.sm),
        Container(
          key: const Key('suppliers_count_pill'),
          padding: const EdgeInsets.symmetric(
            horizontal: MmSpacing.sm,
            vertical: MmSpacing.xxs,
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
            '$total ${total == 1 ? 'supplier' : 'suppliers'}',
            style: MmTypography.labelSmall.copyWith(
              color: MmColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderActions(
    SupplierProvider provider, {
    required bool isAdmin,
  }) {
    return Wrap(
      spacing: MmSpacing.sm,
      runSpacing: MmSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IconButton(
          key: const Key('suppliers_refresh_button'),
          tooltip: 'Refresh suppliers',
          onPressed: provider.isLoading || provider.isRefreshing
              ? null
              : () => provider.refresh(),
          icon: const Icon(
            Icons.refresh_rounded,
            size: 20,
            color: MmColors.iconPrimary,
          ),
          style: IconButton.styleFrom(
            minimumSize: widget.showMenuButton
                ? const Size(48, 48)
                : const Size(36, 36),
            tapTargetSize: widget.showMenuButton
                ? MaterialTapTargetSize.padded
                : MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MmRadius.md),
              side: const BorderSide(
                color: MmColors.borderDefault,
                width: MmElevation.strokeThin,
              ),
            ),
          ),
        ),
        if (isAdmin)
          MmButton(
            key: const Key('suppliers_add_button'),
            label: 'Add Supplier',
            leadingIconAsset: AppAssets.iconPlusMd,
            variant: MmButtonVariant.primary,
            size: MmButtonSize.medium,
            onPressed: () => _openSupplierForm(),
          ),
      ],
    );
  }

  Widget _buildSingleRowHeader(
    SupplierProvider provider, {
    required bool isAdmin,
  }) {
    return Row(
      children: [
        if (widget.showMenuButton) _buildMenuButton(),
        Expanded(child: _buildTitleGroup(provider)),
        const SizedBox(width: MmSpacing.md),
        Flexible(
          flex: 2,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: PosSearchBar(
                    key: const Key('suppliers_search_bar'),
                    width: double.infinity,
                    placeholder: 'Search supplier, contact, phone, or email...',
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    showShortcutHint: !widget.showMenuButton,
                    onChanged: provider.setSearchQuery,
                  ),
                ),
              ),
              const SizedBox(width: MmSpacing.md),
              _buildHeaderActions(provider, isAdmin: isAdmin),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStackedHeader(
    SupplierProvider provider, {
    required bool isAdmin,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (widget.showMenuButton) _buildMenuButton(),
            Expanded(child: _buildTitleGroup(provider)),
          ],
        ),
        const SizedBox(height: MmSpacing.md),
        PosSearchBar(
          key: const Key('suppliers_search_bar'),
          width: double.infinity,
          placeholder: 'Search supplier, contact, phone, or email...',
          controller: _searchController,
          focusNode: _searchFocusNode,
          showShortcutHint: !widget.showMenuButton,
          onChanged: provider.setSearchQuery,
        ),
        const SizedBox(height: MmSpacing.md),
        _buildHeaderActions(provider, isAdmin: isAdmin),
      ],
    );
  }

  Widget _buildFilterToolbar(SupplierProvider provider) {
    return Wrap(
      spacing: MmSpacing.md,
      runSpacing: MmSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        // Active / Inactive / All segmented filter
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: MmColors.bgSurface,
            borderRadius: BorderRadius.circular(MmRadius.md),
            border: Border.all(
              color: MmColors.borderDefault,
              width: MmElevation.strokeThin,
            ),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _SupplierStatusSegment(
                  key: const Key('suppliers_status_active'),
                  label: 'Active',
                  isSelected:
                      provider.statusFilter == SupplierStatusFilter.active,
                  onTap: () =>
                      provider.setStatusFilter(SupplierStatusFilter.active),
                ),
                _SupplierStatusSegment(
                  key: const Key('suppliers_status_inactive'),
                  label: 'Inactive',
                  isSelected:
                      provider.statusFilter == SupplierStatusFilter.inactive,
                  onTap: () =>
                      provider.setStatusFilter(SupplierStatusFilter.inactive),
                ),
                _SupplierStatusSegment(
                  key: const Key('suppliers_status_all'),
                  label: 'All',
                  isSelected: provider.statusFilter == SupplierStatusFilter.all,
                  onTap: () =>
                      provider.setStatusFilter(SupplierStatusFilter.all),
                ),
              ],
            ),
          ),
        ),

        // Sort dropdown
        SizedBox(
          width: 190,
          child: InputDecorator(
            decoration: _toolbarDropdownDecoration(),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: const Key('suppliers_sort_dropdown'),
                value: _currentSortOptionId(provider),
                isExpanded: true,
                isDense: true,
                items: [
                  for (final opt in _kSortOptions)
                    DropdownMenuItem<String>(
                      value: opt.id,
                      child: Text(
                        opt.label,
                        style: MmTypography.bodyMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (id) {
                  if (id == null) return;
                  final opt = _kSortOptions.firstWhere((o) => o.id == id);
                  provider.setSort(opt.field, ascending: opt.ascending);
                },
              ),
            ),
          ),
        ),

        if (provider.hasActiveFilters)
          TextButton.icon(
            key: const Key('suppliers_clear_filters'),
            onPressed: () {
              _searchController.clear();
              provider.clearFilters();
            },
            icon: const Icon(Icons.close_rounded, size: 16),
            label: const Text('Reset filters'),
            style: TextButton.styleFrom(
              foregroundColor: MmColors.textSecondary,
              textStyle: MmTypography.labelMedium,
            ),
          ),
      ],
    );
  }

  Widget _buildDirectorySurface({
    required SupplierProvider provider,
    required bool isAdmin,
    required double availableWidth,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        borderRadius: BorderRadius.circular(MmRadius.lg),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
        boxShadow: MmElevation.xs,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (provider.isRefreshing)
            const LinearProgressIndicator(
              minHeight: 2,
              backgroundColor: MmColors.bgBrandSubtle,
              valueColor: AlwaysStoppedAnimation<Color>(MmColors.bgBrand),
            ),

          if (provider.errorMessage != null && provider.suppliers.isNotEmpty)
            Container(
              key: const Key('suppliers_inline_error_banner'),
              padding: const EdgeInsets.symmetric(
                horizontal: MmSpacing.lg,
                vertical: MmSpacing.md,
              ),
              decoration: const BoxDecoration(
                color: MmColors.bgDangerSubtle,
                border: Border(
                  bottom: BorderSide(
                    color: MmColors.borderDanger,
                    width: MmElevation.strokeThin,
                  ),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 18,
                    color: MmColors.textDanger,
                  ),
                  const SizedBox(width: MmSpacing.sm),
                  Expanded(
                    child: Text(
                      provider.errorMessage!,
                      style: MmTypography.bodySmall.copyWith(
                        color: MmColors.textDanger,
                      ),
                    ),
                  ),
                  const SizedBox(width: MmSpacing.md),
                  MmButton(
                    key: const Key('suppliers_inline_error_retry'),
                    label: 'Retry',
                    variant: MmButtonVariant.secondary,
                    size: MmButtonSize.small,
                    onPressed:
                        provider.isRefreshing ? null : () => provider.refresh(),
                  ),
                ],
              ),
            ),

          if (provider.isLoading && provider.suppliers.isEmpty)
            const MmLoadingView(message: 'Loading suppliers...')
          else if (provider.errorMessage != null && provider.suppliers.isEmpty)
            MmErrorState(
              title: 'Could not load suppliers',
              message: provider.errorMessage!,
              onRetry: () => provider.refresh(),
            )
          else if (provider.suppliers.isEmpty)
            MmEmptyState(
              icon: Icons.local_shipping_outlined,
              title: provider.hasActiveFilters
                  ? 'No matching suppliers'
                  : 'No suppliers registered yet',
              message: provider.hasActiveFilters
                  ? 'Adjust your search query or status filter to view suppliers.'
                  : 'Add your first pharmaceutical distributor to receive batches and manage returns.',
              actionLabel: provider.hasActiveFilters
                  ? 'Clear Filters'
                  : (isAdmin ? 'Add Supplier' : null),
              onAction: provider.hasActiveFilters
                  ? () {
                      _searchController.clear();
                      provider.clearFilters();
                    }
                  : (isAdmin ? () => _openSupplierForm() : null),
            )
          else ...[
            if (availableWidth >= _SuppliersBreakpoints.desktopTable)
              _buildDesktopTable(
                suppliers: provider.suppliers,
                isAdmin: isAdmin,
              )
            else
              _buildMobileCardList(
                suppliers: provider.suppliers,
                isAdmin: isAdmin,
              ),
            _buildPaginationFooter(provider),
          ],
        ],
      ),
    );
  }

  Widget _buildDesktopTable({
    required List<SupplierModel> suppliers,
    required bool isAdmin,
  }) {
    return LayoutBuilder(
      builder: (context, tableConstraints) {
        final tableWidth = math.max(
          tableConstraints.maxWidth,
          _SuppliersBreakpoints.tableMinWidth,
        );
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: tableWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _SupplierTableHeader(showActions: isAdmin),
                for (final supplier in suppliers)
                  _SupplierTableRow(
                    supplier: supplier,
                    showActions: isAdmin,
                    onEdit: () => _openSupplierForm(supplier: supplier),
                    onToggleStatus: () => _handleToggleStatus(supplier),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMobileCardList({
    required List<SupplierModel> suppliers,
    required bool isAdmin,
  }) {
    return Padding(
      padding: const EdgeInsets.all(MmSpacing.md),
      child: Column(
        children: [
          for (var i = 0; i < suppliers.length; i++) ...[
            if (i > 0) const SizedBox(height: MmSpacing.md),
            _SupplierMobileCard(
              supplier: suppliers[i],
              showActions: isAdmin,
              onEdit: () => _openSupplierForm(supplier: suppliers[i]),
              onToggleStatus: () => _handleToggleStatus(suppliers[i]),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPaginationFooter(SupplierProvider provider) {
    final p = provider.pagination;
    final start = p.totalRecords == 0 ? 0 : ((p.page - 1) * p.limit) + 1;
    final end = math.min(p.page * p.limit, p.totalRecords);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.lg,
        vertical: MmSpacing.md,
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
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: MmSpacing.md,
        runSpacing: MmSpacing.sm,
        children: [
          Text(
            'Showing $start–$end of ${p.totalRecords} suppliers',
            style: MmTypography.bodySmall,
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: MmSpacing.sm,
            runSpacing: MmSpacing.xs,
            children: [
              MmButton(
                key: const Key('suppliers_prev_page'),
                label: 'Previous',
                variant: MmButtonVariant.secondary,
                size: MmButtonSize.small,
                onPressed: p.hasPrevPage && !provider.isRefreshing
                    ? () => provider.goToPage(p.page - 1)
                    : null,
              ),
              Text(
                'Page ${p.page} of ${p.totalPages}',
                style: MmTypography.labelMedium.copyWith(
                  color: MmColors.textSecondary,
                ),
              ),
              MmButton(
                key: const Key('suppliers_next_page'),
                label: 'Next',
                variant: MmButtonVariant.secondary,
                size: MmButtonSize.small,
                onPressed: p.hasNextPage && !provider.isRefreshing
                    ? () => provider.goToPage(p.page + 1)
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  InputDecoration _toolbarDropdownDecoration() {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(MmRadius.md),
      borderSide: const BorderSide(
        color: MmColors.borderDefault,
        width: MmElevation.strokeThin,
      ),
    );
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: MmColors.bgSurface,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.md,
        vertical: 10,
      ),
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(MmRadius.md),
        borderSide: const BorderSide(
          color: MmColors.borderBrand,
          width: 1.5,
        ),
      ),
    );
  }
}

class _SupplierStatusSegment extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _SupplierStatusSegment({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isSelected ? MmColors.bgBrandSubtle : Colors.transparent,
      borderRadius: BorderRadius.circular(MmRadius.sm),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(MmRadius.sm),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MmSpacing.md,
            vertical: 6,
          ),
          child: Text(
            label,
            style: MmTypography.labelMedium.copyWith(
              color: isSelected ? MmColors.textBrand : MmColors.textSecondary,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

abstract final class _SupplierColFlex {
  static const int supplier = 290;
  static const int contactPerson = 164;
  static const int phoneEmail = 240;
  static const int status = 108;
  static const int actions = 215;
}

class _SupplierTableHeader extends StatelessWidget {
  final bool showActions;

  const _SupplierTableHeader({required this.showActions});

  @override
  Widget build(BuildContext context) {
    final headerStyle = MmTypography.labelSmall.copyWith(
      color: MmColors.textSecondary,
    );

    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: MmSpacing.lg),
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
          Expanded(
            flex: _SupplierColFlex.supplier,
            child: Text('SUPPLIER', style: headerStyle),
          ),
          const SizedBox(width: MmSpacing.sm),
          Expanded(
            flex: _SupplierColFlex.contactPerson,
            child: Text('CONTACT PERSON', style: headerStyle),
          ),
          const SizedBox(width: MmSpacing.sm),
          Expanded(
            flex: _SupplierColFlex.phoneEmail,
            child: Text('PHONE & EMAIL', style: headerStyle),
          ),
          const SizedBox(width: MmSpacing.sm),
          Expanded(
            flex: _SupplierColFlex.status,
            child: Text('STATUS', style: headerStyle),
          ),
          if (showActions) ...[
            const SizedBox(width: MmSpacing.sm),
            Expanded(
              flex: _SupplierColFlex.actions,
              child: Align(
                alignment: Alignment.centerRight,
                child: Text('ACTIONS', style: headerStyle),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SupplierTableRow extends StatelessWidget {
  final SupplierModel supplier;
  final bool showActions;
  final VoidCallback onEdit;
  final VoidCallback onToggleStatus;

  const _SupplierTableRow({
    required this.supplier,
    required this.showActions,
    required this.onEdit,
    required this.onToggleStatus,
  });

  @override
  Widget build(BuildContext context) {
    final rowBg = supplier.isActive ? MmColors.bgSurface : MmColors.bgSubtle;

    return Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.lg,
        vertical: MmSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: rowBg,
        border: const Border(
          bottom: BorderSide(
            color: MmColors.borderDefault,
            width: MmElevation.strokeThin,
          ),
        ),
      ),
      child: Row(
        children: [
          // Supplier Name + Address
          Expanded(
            flex: _SupplierColFlex.supplier,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  supplier.name,
                  style: MmTypography.labelLarge.copyWith(
                    color: supplier.isActive
                        ? MmColors.textPrimary
                        : MmColors.textSecondary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                if (supplier.hasAddress) ...[
                  const SizedBox(height: MmSpacing.xxs),
                  Text(
                    supplier.address!,
                    style: MmTypography.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: MmSpacing.sm),

          // Contact Person
          Expanded(
            flex: _SupplierColFlex.contactPerson,
            child: Text(
              supplier.hasContactPerson ? supplier.contactPerson! : '—',
              style: MmTypography.bodyMedium.copyWith(
                color: MmColors.textSecondary,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: MmSpacing.sm),

          // Phone & Email
          Expanded(
            flex: _SupplierColFlex.phoneEmail,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  supplier.phone,
                  style: MmTypography.codeMono.copyWith(
                    color: supplier.isActive
                        ? MmColors.textPrimary
                        : MmColors.textSecondary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                if (supplier.hasEmail) ...[
                  const SizedBox(height: MmSpacing.xxs),
                  Text(
                    supplier.email!,
                    style: MmTypography.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: MmSpacing.sm),

          // Status badge
          Expanded(
            flex: _SupplierColFlex.status,
            child: Align(
              alignment: Alignment.centerLeft,
              child: StatusBadge(
                label: supplier.isActive ? 'Active' : 'Inactive',
                tone: supplier.isActive
                    ? StatusTone.inStock
                    : StatusTone.expired,
              ),
            ),
          ),

          // Admin Actions
          if (showActions) ...[
            const SizedBox(width: MmSpacing.sm),
            Expanded(
              flex: _SupplierColFlex.actions,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: MmSpacing.sm,
                runSpacing: MmSpacing.xs,
                children: [
                  MmButton(
                    key: Key('supplier_edit_${supplier.id}'),
                    label: 'Edit',
                    variant: MmButtonVariant.secondary,
                    size: MmButtonSize.small,
                    onPressed: onEdit,
                  ),
                  if (supplier.isActive)
                    MmButton(
                      key: Key('supplier_deactivate_${supplier.id}'),
                      label: 'Deactivate',
                      variant: MmButtonVariant.danger,
                      size: MmButtonSize.small,
                      onPressed: onToggleStatus,
                    )
                  else
                    MmButton(
                      key: Key('supplier_activate_${supplier.id}'),
                      label: 'Activate',
                      variant: MmButtonVariant.primary,
                      size: MmButtonSize.small,
                      onPressed: onToggleStatus,
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SupplierMobileCard extends StatelessWidget {
  final SupplierModel supplier;
  final bool showActions;
  final VoidCallback onEdit;
  final VoidCallback onToggleStatus;

  const _SupplierMobileCard({
    required this.supplier,
    required this.showActions,
    required this.onEdit,
    required this.onToggleStatus,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(MmSpacing.lg),
      decoration: BoxDecoration(
        color: supplier.isActive ? MmColors.bgSurface : MmColors.bgSubtle,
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
                child: Text(
                  supplier.name,
                  style: MmTypography.headingH4.copyWith(
                    color: supplier.isActive
                        ? MmColors.textPrimary
                        : MmColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: MmSpacing.sm),
              StatusBadge(
                label: supplier.isActive ? 'Active' : 'Inactive',
                tone: supplier.isActive
                    ? StatusTone.inStock
                    : StatusTone.expired,
              ),
            ],
          ),
          const SizedBox(height: MmSpacing.md),
          if (supplier.hasContactPerson) ...[
            _MobileDetailRow(
              icon: Icons.person_outline_rounded,
              value: supplier.contactPerson!,
            ),
            const SizedBox(height: MmSpacing.xs),
          ],
          _MobileDetailRow(
            icon: Icons.phone_outlined,
            value: supplier.phone,
            isMono: true,
          ),
          if (supplier.hasEmail) ...[
            const SizedBox(height: MmSpacing.xs),
            _MobileDetailRow(
              icon: Icons.mail_outline_rounded,
              value: supplier.email!,
            ),
          ],
          if (supplier.hasAddress) ...[
            const SizedBox(height: MmSpacing.xs),
            _MobileDetailRow(
              icon: Icons.location_on_outlined,
              value: supplier.address!,
              maxLines: 2,
            ),
          ],
          if (showActions) ...[
            const SizedBox(height: MmSpacing.md),
            const Divider(height: 1, color: MmColors.borderDefault),
            const SizedBox(height: MmSpacing.sm),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: MmSpacing.sm,
              runSpacing: MmSpacing.sm,
              children: [
                MmButton(
                  key: Key('supplier_edit_${supplier.id}'),
                  label: 'Edit',
                  variant: MmButtonVariant.secondary,
                  size: MmButtonSize.small,
                  onPressed: onEdit,
                ),
                if (supplier.isActive)
                  MmButton(
                    key: Key('supplier_deactivate_${supplier.id}'),
                    label: 'Deactivate',
                    variant: MmButtonVariant.danger,
                    size: MmButtonSize.small,
                    onPressed: onToggleStatus,
                  )
                else
                  MmButton(
                    key: Key('supplier_activate_${supplier.id}'),
                    label: 'Activate',
                    variant: MmButtonVariant.primary,
                    size: MmButtonSize.small,
                    onPressed: onToggleStatus,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _MobileDetailRow extends StatelessWidget {
  final IconData icon;
  final String value;
  final bool isMono;
  final int maxLines;

  const _MobileDetailRow({
    required this.icon,
    required this.value,
    this.isMono = false,
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment:
          maxLines > 1 ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Padding(
          padding: EdgeInsets.only(top: maxLines > 1 ? 2 : 0),
          child: Icon(
            icon,
            size: 15,
            color: MmColors.textMuted,
          ),
        ),
        const SizedBox(width: MmSpacing.sm),
        Expanded(
          child: Text(
            value,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: isMono
                ? MmTypography.codeMono.copyWith(color: MmColors.textPrimary)
                : MmTypography.bodySmall.copyWith(
                    color: MmColors.textSecondary,
                  ),
          ),
        ),
      ],
    );
  }
}
