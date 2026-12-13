import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import '../config/app_assets.dart';
import '../config/app_theme.dart';
import '../models/dashboard_models.dart';
import '../models/medicine_model.dart';
import '../providers/auth_provider.dart';
import '../providers/medicine_provider.dart';
import '../screens/medicines/medicine_form_dialog.dart';
import '../utils/formatters.dart';
import 'mm_button.dart';
import 'mm_feedback_states.dart';
import 'pos_search_bar.dart';
import 'status_badge.dart';

/// Reusable, form-compatible searchable medicine selector widget.
///
/// Backed by [MedicineProvider.selectableMedicines] so any medicine added via
/// `MedicinesScreen` or via the inline `+ New Medicine` button becomes
/// immediately selectable in Receive Stock, Supplier Returns, and report forms.
class MedicineSelector extends StatefulWidget {
  final Key? fieldKey;
  final String label;
  final String hintText;
  final String? helperText;
  final String? errorText;
  final MedicineModel? selectedMedicine;
  final int? selectedMedicineId;
  final ValueChanged<MedicineModel?>? onChanged;
  final String? Function(MedicineModel?)? validator;
  final bool enabled;
  final bool allowClear;
  final bool allowQuickCreate;
  final bool showStockBadge;
  final FocusNode? focusNode;

  const MedicineSelector({
    super.key,
    this.fieldKey,
    this.label = 'Medicine',
    this.hintText = 'Select medicine...',
    this.helperText,
    this.errorText,
    this.selectedMedicine,
    this.selectedMedicineId,
    this.onChanged,
    this.validator,
    this.enabled = true,
    this.allowClear = true,
    this.allowQuickCreate = true,
    this.showStockBadge = true,
    this.focusNode,
  });

  @override
  State<MedicineSelector> createState() => _MedicineSelectorState();
}

class _MedicineSelectorState extends State<MedicineSelector> {
  final GlobalKey<FormFieldState<MedicineModel>> _formFieldKey =
      GlobalKey<FormFieldState<MedicineModel>>();
  FocusNode? _internalFocusNode;
  bool _isFocused = false;
  bool _isPickerOpen = false;

  FocusNode get _effectiveFocusNode =>
      widget.focusNode ?? (_internalFocusNode ??= FocusNode());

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
    _effectiveFocusNode.addListener(_handleFocusChange);
    _isFocused = _effectiveFocusNode.hasFocus;
    if (widget.selectedMedicine == null && widget.selectedMedicineId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<MedicineProvider>().ensureSelectableLoaded();
      });
    }
  }

  @override
  void didUpdateWidget(covariant MedicineSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _internalFocusNode)
          ?.removeListener(_handleFocusChange);
      _effectiveFocusNode.addListener(_handleFocusChange);
      _isFocused = _effectiveFocusNode.hasFocus;
    }
    if (widget.selectedMedicine == null &&
        widget.selectedMedicineId != null &&
        widget.selectedMedicineId != oldWidget.selectedMedicineId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<MedicineProvider>().ensureSelectableLoaded();
      });
    }
  }

  @override
  void dispose() {
    _effectiveFocusNode.removeListener(_handleFocusChange);
    _internalFocusNode?.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    if (!mounted) return;
    setState(() {
      _isFocused = _effectiveFocusNode.hasFocus;
    });
  }

  MedicineModel? _resolveMedicine(MedicineProvider provider) {
    if (widget.selectedMedicine != null) return widget.selectedMedicine;
    return provider.findById(widget.selectedMedicineId);
  }

  Future<void> _openPicker(
    FormFieldState<MedicineModel> fieldState,
    MedicineModel? currentMedicine,
  ) async {
    if (!widget.enabled || _isPickerOpen) return;
    setState(() => _isPickerOpen = true);
    try {
      final isAdmin = context.read<AuthProvider?>()?.user?.isAdmin ?? false;
      final picked = await showDialog<MedicineModel>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) {
          return _MedicinePickerDialog(
            selectedMedicineId:
                currentMedicine?.id ?? widget.selectedMedicineId,
            allowQuickCreate: widget.allowQuickCreate && isAdmin,
            showStockBadge: widget.showStockBadge,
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

  void _handleClear(FormFieldState<MedicineModel> fieldState) {
    if (!widget.enabled) return;
    fieldState.didChange(null);
    widget.onChanged?.call(null);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<MedicineProvider>();
    final resolvedMedicine = _resolveMedicine(provider);

    return FormField<MedicineModel>(
      key: _formFieldKey,
      initialValue: resolvedMedicine,
      enabled: widget.enabled,
      validator: (_) {
        final current = _resolveMedicine(context.read<MedicineProvider>());
        return widget.validator?.call(current);
      },
      builder: (fieldState) {
        final activeError = (widget.errorText != null &&
                widget.errorText!.trim().isNotEmpty)
            ? widget.errorText!.trim()
            : fieldState.errorText;
        final hasError = widget.enabled && activeError != null;
        final isFocused = widget.enabled && (_isFocused || _isPickerOpen);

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
        final isResolvingById = resolvedMedicine == null &&
            widget.selectedMedicineId != null &&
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
              key: const Key('medicine_selector_box'),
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
                  key: widget.fieldKey ?? const Key('medicine_selector_trigger'),
                  focusNode: _effectiveFocusNode,
                  onTap: widget.enabled
                      ? () => _openPicker(fieldState, resolvedMedicine)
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
                            AppAssets.navMedicines,
                            width: 18,
                            height: 18,
                            colorFilter: ColorFilter.mode(
                              iconColor,
                              BlendMode.srcIn,
                            ),
                          ),
                          const SizedBox(width: MmSpacing.sm),
                          Expanded(
                            child: resolvedMedicine != null
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        resolvedMedicine.name,
                                        style: MmTypography.labelLarge.copyWith(
                                          color: widget.enabled
                                              ? MmColors.textPrimary
                                              : MmColors.textMuted,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (resolvedMedicine
                                          .selectorSubtitle.isNotEmpty)
                                        Text(
                                          resolvedMedicine.selectorSubtitle,
                                          style: MmTypography.bodySmall,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                    ],
                                  )
                                : Text(
                                    isResolvingById
                                        ? 'Loading medicine...'
                                        : widget.hintText,
                                    style: MmTypography.bodyMedium.copyWith(
                                      color: MmColors.textMuted,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                          ),
                          if (resolvedMedicine != null &&
                              widget.allowClear &&
                              widget.enabled) ...[
                            const SizedBox(width: MmSpacing.xs),
                            IconButton(
                              key: const Key('medicine_selector_clear'),
                              tooltip: 'Clear medicine',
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

class _MedicinePickerDialog extends StatefulWidget {
  final int? selectedMedicineId;
  final bool allowQuickCreate;
  final bool showStockBadge;

  const _MedicinePickerDialog({
    this.selectedMedicineId,
    required this.allowQuickCreate,
    required this.showStockBadge,
  });

  @override
  State<_MedicinePickerDialog> createState() => _MedicinePickerDialogState();
}

class _MedicinePickerDialogState extends State<_MedicinePickerDialog> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<MedicineProvider>().ensureSelectableLoaded();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<MedicineModel> _filterMedicines(List<MedicineModel> medicines) {
    final normalized = _query.trim().toLowerCase();
    if (normalized.isEmpty) return medicines;
    return medicines.where((medicine) {
      return medicine.name.toLowerCase().contains(normalized) ||
          (medicine.genericName?.toLowerCase().contains(normalized) ?? false) ||
          (medicine.brand?.toLowerCase().contains(normalized) ?? false) ||
          (medicine.categoryName?.toLowerCase().contains(normalized) ??
              false) ||
          medicine.dosageForm.toLowerCase().contains(normalized) ||
          (medicine.strength?.toLowerCase().contains(normalized) ?? false);
    }).toList(growable: false);
  }

  Future<void> _handleInlineCreate() async {
    final created = await showMedicineFormDialog(context);
    if (created != null && mounted) {
      Navigator.of(context).pop(created);
    }
  }

  Widget? _buildStockBadge(MedicineModel medicine) {
    if (!widget.showStockBadge || medicine.availableStock == null) {
      return null;
    }
    final stock = medicine.availableStock!;
    if (stock <= 0) {
      return const StatusBadge(
        label: 'Out of Stock',
        tone: StatusTone.expired,
      );
    }
    if (stock <= medicine.reorderLevel) {
      return StatusBadge(
        label: '$stock left',
        tone: StatusTone.lowStock,
      );
    }
    return StatusBadge(
      label: '$stock in stock',
      tone: StatusTone.inStock,
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<MedicineProvider>();
    final filtered = _filterMedicines(provider.selectableMedicines);
    final isSearching = _query.trim().isNotEmpty;

    return Dialog(
      key: const Key('medicine_picker_dialog'),
      backgroundColor: MmColors.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MmRadius.lg),
        side: const BorderSide(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 580),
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
                        Text('Select Medicine', style: MmTypography.headingH3),
                        const SizedBox(height: MmSpacing.xxs),
                        Text(
                          'Choose an active medicine from the pharmacy catalog.',
                          style: MmTypography.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('medicine_picker_refresh'),
                    tooltip: 'Refresh medicines',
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
                key: const Key('medicine_picker_search'),
                width: double.infinity,
                placeholder: 'Search by medicine, generic, brand, or category...',
                controller: _searchController,
                onChanged: (value) {
                  setState(() => _query = value);
                },
              ),
              const SizedBox(height: MmSpacing.md),

              if (provider.isSelectorLoading &&
                  provider.selectableMedicines.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: MmSpacing.sm),
                  child: LinearProgressIndicator(
                    minHeight: 2,
                    backgroundColor: MmColors.bgBrandSubtle,
                    valueColor: AlwaysStoppedAnimation<Color>(MmColors.bgBrand),
                  ),
                ),

              if (provider.selectorError != null &&
                  provider.selectableMedicines.isNotEmpty)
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
                      key: const Key('medicine_picker_new_medicine'),
                      label: '+ New Medicine',
                      variant: MmButtonVariant.primary,
                      size: MmButtonSize.medium,
                      onPressed: _handleInlineCreate,
                    )
                  else
                    const SizedBox.shrink(),
                  MmButton(
                    key: const Key('medicine_picker_cancel'),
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
    required MedicineProvider provider,
    required List<MedicineModel> filtered,
    required bool isSearching,
  }) {
    if (provider.isSelectorLoading && provider.selectableMedicines.isEmpty) {
      return const MmLoadingView(message: 'Loading active medicines...');
    }

    if (provider.selectorError != null &&
        provider.selectableMedicines.isEmpty) {
      return SingleChildScrollView(
        child: MmErrorState(
          title: 'Could not load medicines',
          message: provider.selectorError!,
          onRetry: () => provider.ensureSelectableLoaded(forceRefresh: true),
        ),
      );
    }

    if (filtered.isEmpty) {
      return SingleChildScrollView(
        child: MmEmptyState(
          icon: Icons.medication_outlined,
          title: isSearching ? 'No matching medicines' : 'No active medicines',
          message: isSearching
              ? 'Try another medicine name, generic name, brand, or category.'
              : 'Create a medicine in the catalog to select it here.',
          actionLabel: isSearching
              ? 'Clear Search'
              : (widget.allowQuickCreate ? '+ New Medicine' : null),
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
        final medicine = filtered[index];
        final isSelected = medicine.id == widget.selectedMedicineId;
        final stockBadge = _buildStockBadge(medicine);

        return Material(
          color: isSelected ? MmColors.bgBrandSubtle : MmColors.bgSurface,
          borderRadius: BorderRadius.circular(MmRadius.md),
          child: InkWell(
            key: Key('medicine_picker_item_${medicine.id}'),
            onTap: () => Navigator.of(context).pop(medicine),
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
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                medicine.name,
                                style: MmTypography.labelLarge.copyWith(
                                  color: isSelected
                                      ? MmColors.textBrand
                                      : MmColors.textPrimary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (stockBadge != null) ...[
                              const SizedBox(width: MmSpacing.sm),
                              stockBadge,
                            ],
                          ],
                        ),
                        if (medicine.selectorSubtitle.isNotEmpty) ...[
                          const SizedBox(height: MmSpacing.xxs),
                          Text(
                            medicine.selectorSubtitle,
                            style: MmTypography.bodySmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: MmSpacing.sm),
                  Text(
                    MmFormatters.currencyLkr(medicine.sellingPrice),
                    style: MmTypography.labelMedium.copyWith(
                      color: MmColors.textSecondary,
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
