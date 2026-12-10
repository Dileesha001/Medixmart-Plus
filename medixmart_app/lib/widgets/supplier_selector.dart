import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import '../config/app_assets.dart';
import '../config/app_theme.dart';
import '../models/supplier_model.dart';
import '../providers/auth_provider.dart';
import '../providers/supplier_provider.dart';
import '../screens/suppliers/supplier_form_dialog.dart';
import 'mm_button.dart';
import 'mm_feedback_states.dart';
import 'pos_search_bar.dart';

/// Reusable, form-compatible searchable supplier selector widget.
///
/// Backed by [SupplierProvider.selectableSuppliers] so any supplier added via
/// `SuppliersScreen` or via the inline `+ New Supplier` button becomes
/// immediately selectable in Receive Stock and Supplier Returns forms.
class SupplierSelector extends StatefulWidget {
  final Key? fieldKey;
  final String label;
  final String hintText;
  final String? helperText;
  final String? errorText;
  final SupplierModel? selectedSupplier;
  final int? selectedSupplierId;
  final ValueChanged<SupplierModel?>? onChanged;
  final String? Function(SupplierModel?)? validator;
  final bool enabled;
  final bool allowClear;
  final bool allowQuickCreate;

  const SupplierSelector({
    super.key,
    this.fieldKey,
    this.label = 'Supplier',
    this.hintText = 'Select supplier...',
    this.helperText,
    this.errorText,
    this.selectedSupplier,
    this.selectedSupplierId,
    this.onChanged,
    this.validator,
    this.enabled = true,
    this.allowClear = true,
    this.allowQuickCreate = true,
  });

  @override
  State<SupplierSelector> createState() => _SupplierSelectorState();
}

class _SupplierSelectorState extends State<SupplierSelector> {
  final GlobalKey<FormFieldState<SupplierModel>> _formFieldKey =
      GlobalKey<FormFieldState<SupplierModel>>();
  bool _isPickerOpen = false;

  static const List<BoxShadow> _brandFocusRing = [
    BoxShadow(
      color: Color(0x3849944F),
      offset: Offset.zero,
      blurRadius: 0,
      spreadRadius: 3,
    ),
    BoxShadow(
      color: Color(0x0F0F1729),
      offset: Offset(0, 2),
      blurRadius: 4,
      spreadRadius: 0,
    ),
  ];

  static const List<BoxShadow> _dangerFocusRing = [
    BoxShadow(
      color: Color(0x38EE4655),
      offset: Offset.zero,
      blurRadius: 0,
      spreadRadius: 3,
    ),
    BoxShadow(
      color: Color(0x0F0F1729),
      offset: Offset(0, 2),
      blurRadius: 4,
      spreadRadius: 0,
    ),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.selectedSupplier == null && widget.selectedSupplierId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<SupplierProvider>().ensureSelectableLoaded();
      });
    }
  }

  @override
  void didUpdateWidget(covariant SupplierSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedSupplier == null &&
        widget.selectedSupplierId != null &&
        widget.selectedSupplierId != oldWidget.selectedSupplierId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<SupplierProvider>().ensureSelectableLoaded();
      });
    }
  }

  SupplierModel? _resolveSupplier(SupplierProvider provider) {
    if (widget.selectedSupplier != null) return widget.selectedSupplier;
    return provider.findById(widget.selectedSupplierId);
  }

  Future<void> _openPicker(
    FormFieldState<SupplierModel> fieldState,
    SupplierModel? currentSupplier,
  ) async {
    if (!widget.enabled || _isPickerOpen) return;
    setState(() => _isPickerOpen = true);
    try {
      final isAdmin = context.read<AuthProvider?>()?.user?.isAdmin ?? false;
      final picked = await showDialog<SupplierModel>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) {
          return _SupplierPickerDialog(
            selectedSupplierId:
                currentSupplier?.id ?? widget.selectedSupplierId,
            allowQuickCreate: widget.allowQuickCreate && isAdmin,
          );
        },
      );
      if (picked != null && mounted) {
        fieldState.didChange(picked);
        widget.onChanged?.call(picked);
      }
    } finally {
      if (mounted) {
        setState(() => _isPickerOpen = false);
      }
    }
  }

  void _handleClear(FormFieldState<SupplierModel> fieldState) {
    if (!widget.enabled) return;
    fieldState.didChange(null);
    widget.onChanged?.call(null);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SupplierProvider>();
    final resolvedSupplier = _resolveSupplier(provider);

    return FormField<SupplierModel>(
      key: _formFieldKey,
      initialValue: resolvedSupplier,
      enabled: widget.enabled,
      validator: (_) {
        final current = _resolveSupplier(context.read<SupplierProvider>());
        return widget.validator?.call(current);
      },
      builder: (fieldState) {
        final activeError = (widget.errorText != null &&
                widget.errorText!.trim().isNotEmpty)
            ? widget.errorText!.trim()
            : fieldState.errorText;
        final hasError = widget.enabled && activeError != null;
        final isFocused = widget.enabled && _isPickerOpen;

        final backgroundColor =
            widget.enabled ? MmColors.bgSurface : MmColors.bgSubtle;
        final borderColor = !widget.enabled
            ? MmColors.borderDefault
            : hasError
                ? MmColors.borderDanger
                : isFocused
                    ? MmColors.borderBrand
                    : MmColors.borderDefault;
        final borderWidth =
            widget.enabled && (hasError || isFocused) ? 1.5 : 1.0;
        final shadows = !widget.enabled
            ? const <BoxShadow>[]
            : hasError
                ? _dangerFocusRing
                : isFocused
                    ? _brandFocusRing
                    : const <BoxShadow>[];

        final labelColor =
            widget.enabled ? MmColors.textPrimary : MmColors.textMuted;
        final iconColor =
            widget.enabled ? MmColors.iconPrimary : MmColors.textMuted;
        final isResolvingById = resolvedSupplier == null &&
            widget.selectedSupplierId != null &&
            provider.isSelectorLoading;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.label,
              style: MmTypography.labelMedium.copyWith(color: labelColor),
            ),
            const SizedBox(height: 6),
            AnimatedContainer(
              key: const Key('supplier_selector_box'),
              duration: const Duration(milliseconds: 120),
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(MmRadius.md),
                border: Border.all(
                  color: borderColor,
                  width: borderWidth,
                ),
                boxShadow: shadows,
              ),
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(MmRadius.md),
                child: InkWell(
                  key: widget.fieldKey ?? const Key('supplier_selector_trigger'),
                  onTap: widget.enabled
                      ? () => _openPicker(fieldState, resolvedSupplier)
                      : null,
                  borderRadius: BorderRadius.circular(MmRadius.md),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: MmSpacing.md,
                      vertical: MmSpacing.sm,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 28),
                      child: Row(
                        children: [
                          SvgPicture.asset(
                            AppAssets.navSuppliers,
                            width: 18,
                            height: 18,
                            colorFilter: ColorFilter.mode(
                              iconColor,
                              BlendMode.srcIn,
                            ),
                          ),
                          const SizedBox(width: MmSpacing.sm),
                          Expanded(
                            child: resolvedSupplier != null
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        resolvedSupplier.name,
                                        style: MmTypography.labelLarge.copyWith(
                                          color: widget.enabled
                                              ? MmColors.textPrimary
                                              : MmColors.textMuted,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (resolvedSupplier
                                          .selectorSubtitle.isNotEmpty)
                                        Text(
                                          resolvedSupplier.selectorSubtitle,
                                          style: MmTypography.bodySmall,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                    ],
                                  )
                                : Text(
                                    isResolvingById
                                        ? 'Loading supplier...'
                                        : widget.hintText,
                                    style: MmTypography.bodyMedium.copyWith(
                                      color: MmColors.textMuted,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                          ),
                          if (resolvedSupplier != null &&
                              widget.allowClear &&
                              widget.enabled) ...[
                            const SizedBox(width: MmSpacing.xs),
                            IconButton(
                              key: const Key('supplier_selector_clear'),
                              tooltip: 'Clear supplier',
                              onPressed: () => _handleClear(fieldState),
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: MmColors.textSecondary,
                              ),
                              style: IconButton.styleFrom(
                                minimumSize: const Size(26, 26),
                                padding: EdgeInsets.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                          ],
                          const SizedBox(width: MmSpacing.xs),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 20,
                            color: widget.enabled
                                ? MmColors.textSecondary
                                : MmColors.textMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (hasError) ...[
              const SizedBox(height: 6),
              Text(
                activeError,
                style: MmTypography.bodySmall.copyWith(
                  color: MmColors.textDanger,
                ),
              ),
            ] else if (widget.helperText != null &&
                widget.helperText!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                widget.helperText!,
                style: MmTypography.bodySmall.copyWith(
                  color: MmColors.textSecondary,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _SupplierPickerDialog extends StatefulWidget {
  final int? selectedSupplierId;
  final bool allowQuickCreate;

  const _SupplierPickerDialog({
    this.selectedSupplierId,
    required this.allowQuickCreate,
  });

  @override
  State<_SupplierPickerDialog> createState() => _SupplierPickerDialogState();
}

class _SupplierPickerDialogState extends State<_SupplierPickerDialog> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<SupplierProvider>().ensureSelectableLoaded();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<SupplierModel> _filterSuppliers(List<SupplierModel> suppliers) {
    final normalized = _query.trim().toLowerCase();
    if (normalized.isEmpty) return suppliers;
    return suppliers.where((supplier) {
      return supplier.name.toLowerCase().contains(normalized) ||
          (supplier.contactPerson?.toLowerCase().contains(normalized) ??
              false) ||
          supplier.phone.toLowerCase().contains(normalized) ||
          (supplier.email?.toLowerCase().contains(normalized) ?? false);
    }).toList(growable: false);
  }

  Future<void> _handleInlineCreate() async {
    final created = await showSupplierFormDialog(context);
    if (created != null && mounted) {
      Navigator.of(context).pop(created);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SupplierProvider>();
    final filtered = _filterSuppliers(provider.selectableSuppliers);
    final isSearching = _query.trim().isNotEmpty;

    return Dialog(
      key: const Key('supplier_picker_dialog'),
      backgroundColor: MmColors.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MmRadius.lg),
        side: const BorderSide(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.all(MmSpacing.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Select Supplier', style: MmTypography.headingH3),
                        const SizedBox(height: MmSpacing.xxs),
                        Text(
                          'Choose an active supplier for this transaction.',
                          style: MmTypography.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('supplier_picker_refresh'),
                    tooltip: 'Refresh suppliers',
                    onPressed: provider.isSelectorLoading
                        ? null
                        : () => provider.ensureSelectableLoaded(
                              forceRefresh: true,
                            ),
                    icon: const Icon(
                      Icons.refresh_rounded,
                      size: 18,
                      color: MmColors.iconPrimary,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(null),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: MmColors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: MmSpacing.md),

              // Search bar
              PosSearchBar(
                key: const Key('supplier_picker_search'),
                width: double.infinity,
                placeholder: 'Search by supplier, contact, or phone...',
                controller: _searchController,
                onChanged: (value) {
                  setState(() => _query = value);
                },
              ),
              const SizedBox(height: MmSpacing.md),

              if (provider.isSelectorLoading &&
                  provider.selectableSuppliers.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: MmSpacing.sm),
                  child: LinearProgressIndicator(
                    minHeight: 2,
                    backgroundColor: MmColors.bgBrandSubtle,
                    valueColor: AlwaysStoppedAnimation<Color>(MmColors.bgBrand),
                  ),
                ),

              if (provider.selectorError != null &&
                  provider.selectableSuppliers.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: MmSpacing.sm),
                  padding: const EdgeInsets.symmetric(
                    horizontal: MmSpacing.md,
                    vertical: MmSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: MmColors.bgDangerSubtle,
                    borderRadius: BorderRadius.circular(MmRadius.md),
                    border: Border.all(
                      color: MmColors.borderDanger,
                      width: MmElevation.strokeThin,
                    ),
                  ),
                  child: Text(
                    provider.selectorError!,
                    style: MmTypography.bodySmall.copyWith(
                      color: MmColors.textDanger,
                    ),
                  ),
                ),

              // Picker Body
              Flexible(
                child: Container(
                  decoration: BoxDecoration(
                    color: MmColors.bgCanvas,
                    borderRadius: BorderRadius.circular(MmRadius.md),
                    border: Border.all(
                      color: MmColors.borderDefault,
                      width: MmElevation.strokeThin,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _buildBody(
                    provider: provider,
                    filtered: filtered,
                    isSearching: isSearching,
                  ),
                ),
              ),
              const SizedBox(height: MmSpacing.lg),

              // Footer
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: MmSpacing.sm,
                runSpacing: MmSpacing.sm,
                children: [
                  if (widget.allowQuickCreate)
                    MmButton(
                      key: const Key('supplier_picker_new_supplier'),
                      label: '+ New Supplier',
                      variant: MmButtonVariant.primary,
                      size: MmButtonSize.medium,
                      onPressed: _handleInlineCreate,
                    )
                  else
                    const SizedBox.shrink(),
                  MmButton(
                    key: const Key('supplier_picker_cancel'),
                    label: 'Cancel',
                    variant: MmButtonVariant.secondary,
                    size: MmButtonSize.medium,
                    onPressed: () => Navigator.of(context).pop(null),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody({
    required SupplierProvider provider,
    required List<SupplierModel> filtered,
    required bool isSearching,
  }) {
    if (provider.isSelectorLoading && provider.selectableSuppliers.isEmpty) {
      return const MmLoadingView(message: 'Loading active suppliers...');
    }

    if (provider.selectorError != null &&
        provider.selectableSuppliers.isEmpty) {
      return SingleChildScrollView(
        child: MmErrorState(
          title: 'Could not load suppliers',
          message: provider.selectorError!,
          onRetry: () => provider.ensureSelectableLoaded(forceRefresh: true),
        ),
      );
    }

    if (filtered.isEmpty) {
      return SingleChildScrollView(
        child: MmEmptyState(
          icon: Icons.local_shipping_outlined,
          title: isSearching ? 'No matching suppliers' : 'No active suppliers',
          message: isSearching
              ? 'Try another supplier name, contact person, or phone number.'
              : 'Create a supplier to select it here.',
          actionLabel: isSearching
              ? 'Clear Search'
              : (widget.allowQuickCreate ? '+ New Supplier' : null),
          onAction: isSearching
              ? () {
                  _searchController.clear();
                  setState(() => _query = '');
                }
              : (widget.allowQuickCreate ? _handleInlineCreate : null),
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.all(MmSpacing.sm),
      itemCount: filtered.length,
      separatorBuilder: (_, __) => const SizedBox(height: MmSpacing.xs),
      itemBuilder: (context, index) {
        final supplier = filtered[index];
        final isSelected = supplier.id == widget.selectedSupplierId;

        return Material(
          color: isSelected ? MmColors.bgBrandSubtle : MmColors.bgSurface,
          borderRadius: BorderRadius.circular(MmRadius.md),
          child: InkWell(
            key: Key('supplier_picker_item_${supplier.id}'),
            onTap: () => Navigator.of(context).pop(supplier),
            borderRadius: BorderRadius.circular(MmRadius.md),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: MmSpacing.md,
                vertical: MmSpacing.sm,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(MmRadius.md),
                border: Border.all(
                  color: isSelected
                      ? MmColors.borderBrand
                      : MmColors.borderDefault,
                  width: MmElevation.strokeThin,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          supplier.name,
                          style: MmTypography.labelLarge.copyWith(
                            color: isSelected
                                ? MmColors.textBrand
                                : MmColors.textPrimary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (supplier.selectorSubtitle.isNotEmpty) ...[
                          const SizedBox(height: MmSpacing.xxs),
                          Text(
                            supplier.selectorSubtitle,
                            style: MmTypography.bodySmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (isSelected) ...[
                    const SizedBox(width: MmSpacing.sm),
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 18,
                      color: MmColors.iconBrand,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
