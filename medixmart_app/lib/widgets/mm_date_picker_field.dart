import 'package:flutter/material.dart';
import '../config/app_theme.dart';
import '../utils/formatters.dart';
import 'mm_input_field.dart';

/// Standardized Medixmart Plus date-picker form field matching [MmInputField]
/// tokens (`7:70`).
///
/// Always normalizes picked dates to local date-only (`YYYY-MM-DD`, midnight)
/// to preserve pharmacy expiry and reporting boundary rules. Suitable for
/// batch expiry dates, stock received dates, customer birthdays, and report
/// date filters.
class MmDatePickerField extends StatefulWidget {
  final Key? fieldKey;
  final String label;
  final Widget? labelTrailing;
  final String hintText;
  final String? helperText;
  final String? errorText;
  final DateTime? selectedDate;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final DateTime? initialDate;
  final String? pickerHelpText;
  final String Function(DateTime date)? dateFormatter;
  final ValueChanged<DateTime?>? onChanged;
  final String? Function(DateTime?)? validator;
  final bool enabled;
  final bool allowClear;
  final MmInputSize size;
  final FocusNode? focusNode;

  const MmDatePickerField({
    super.key,
    this.fieldKey,
    required this.label,
    this.labelTrailing,
    this.hintText = 'Select date...',
    this.helperText,
    this.errorText,
    this.selectedDate,
    this.firstDate,
    this.lastDate,
    this.initialDate,
    this.pickerHelpText,
    this.dateFormatter,
    this.onChanged,
    this.validator,
    this.enabled = true,
    this.allowClear = true,
    this.size = MmInputSize.medium,
    this.focusNode,
  });

  @override
  State<MmDatePickerField> createState() => _MmDatePickerFieldState();
}

class _MmDatePickerFieldState extends State<MmDatePickerField> {
  FocusNode? _internalFocusNode;
  bool _isFocused = false;
  bool _isPickerOpen = false;

  FocusNode get _effectiveFocusNode =>
      widget.focusNode ?? (_internalFocusNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _effectiveFocusNode.addListener(_handleFocusChange);
    _isFocused = _effectiveFocusNode.hasFocus;
  }

  @override
  void didUpdateWidget(covariant MmDatePickerField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _internalFocusNode)
          ?.removeListener(_handleFocusChange);
      _effectiveFocusNode.addListener(_handleFocusChange);
      _isFocused = _effectiveFocusNode.hasFocus;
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

  EdgeInsetsGeometry get _padding {
    switch (widget.size) {
      case MmInputSize.medium:
        return const EdgeInsets.symmetric(
          horizontal: MmSpacing.md,
          vertical: MmSpacing.sm,
        );
      case MmInputSize.large:
        return const EdgeInsets.all(MmSpacing.md);
    }
  }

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

  static DateTime _dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  DateTime _clampDate(DateTime date, DateTime minDate, DateTime maxDate) {
    if (date.isBefore(minDate)) return minDate;
    if (date.isAfter(maxDate)) return maxDate;
    return date;
  }

  Future<void> _openPicker(FormFieldState<DateTime> fieldState) async {
    if (!widget.enabled || _isPickerOpen) return;

    final firstDate = _dateOnly(widget.firstDate ?? DateTime(1900, 1, 1));
    final rawLast = _dateOnly(widget.lastDate ?? DateTime(2100, 12, 31));
    final lastDate = rawLast.isBefore(firstDate) ? firstDate : rawLast;
    final candidateInitial = _dateOnly(
      widget.selectedDate ?? widget.initialDate ?? DateTime.now(),
    );
    final initialDate = _clampDate(candidateInitial, firstDate, lastDate);

    setState(() => _isPickerOpen = true);
    try {
      final picked = await showDatePicker(
        context: context,
        initialDate: initialDate,
        firstDate: firstDate,
        lastDate: lastDate,
        helpText: widget.pickerHelpText ?? widget.label,
        builder: (dialogContext, child) {
          final baseTheme = Theme.of(dialogContext);
          return Theme(
            data: baseTheme.copyWith(
              colorScheme: baseTheme.colorScheme.copyWith(
                primary: MmColors.bgBrand,
                onPrimary: MmColors.textOnBrand,
                surface: MmColors.bgSurface,
                onSurface: MmColors.textPrimary,
              ),
              dialogTheme: DialogThemeData(
                backgroundColor: MmColors.bgSurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(MmRadius.lg),
                  side: const BorderSide(
                    color: MmColors.borderDefault,
                    width: MmElevation.strokeThin,
                  ),
                ),
              ),
            ),
            child: child!,
          );
        },
      );

      if (picked != null && mounted) {
        final normalized = _dateOnly(picked);
        fieldState.didChange(normalized);
        widget.onChanged?.call(normalized);
      }
    } finally {
      if (mounted) {
        setState(() => _isPickerOpen = false);
      }
    }
  }

  void _handleClear(FormFieldState<DateTime> fieldState) {
    if (!widget.enabled) return;
    fieldState.didChange(null);
    widget.onChanged?.call(null);
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selectedDate;
    final formatter = widget.dateFormatter ?? MmFormatters.dayMonthYear;

    return FormField<DateTime>(
      initialValue: selected,
      enabled: widget.enabled,
      validator: (_) => widget.validator?.call(widget.selectedDate),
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
        final textColor =
            widget.enabled ? MmColors.textPrimary : MmColors.textMuted;
        final iconColor =
            widget.enabled ? MmColors.iconPrimary : MmColors.textMuted;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    widget.label,
                    style: MmTypography.labelMedium.copyWith(color: labelColor),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (widget.labelTrailing != null) ...[
                  const SizedBox(width: MmSpacing.sm),
                  widget.labelTrailing!,
                ],
              ],
            ),
            const SizedBox(height: 6),
            AnimatedContainer(
              key: const Key('mm_date_picker_box'),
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
                  key: widget.fieldKey ?? const Key('mm_date_picker_trigger'),
                  focusNode: _effectiveFocusNode,
                  onTap: widget.enabled ? () => _openPicker(fieldState) : null,
                  borderRadius: BorderRadius.circular(MmRadius.md),
                  child: Padding(
                    padding: _padding,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 20),
                      child: Row(
                        children: [
                          Icon(
                            Icons.calendar_today_rounded,
                            size: 16,
                            color: iconColor,
                          ),
                          const SizedBox(width: MmSpacing.sm),
                          Expanded(
                            child: Text(
                              selected != null
                                  ? formatter(selected)
                                  : widget.hintText,
                              style: MmTypography.bodyMedium.copyWith(
                                color: selected != null
                                    ? textColor
                                    : MmColors.textMuted,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (selected != null &&
                              widget.allowClear &&
                              widget.enabled) ...[
                            const SizedBox(width: MmSpacing.xs),
                            IconButton(
                              key: const Key('mm_date_picker_clear'),
                              tooltip: 'Clear date',
                              onPressed: () => _handleClear(fieldState),
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: MmColors.textSecondary,
                              ),
                              style: IconButton.styleFrom(
                                minimumSize: const Size(24, 24),
                                padding: EdgeInsets.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                          ],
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
