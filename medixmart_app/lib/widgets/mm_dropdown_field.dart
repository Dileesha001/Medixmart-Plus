import 'package:flutter/material.dart';
import '../config/app_theme.dart';
import 'mm_input_field.dart';

/// Standardized Medixmart Plus dropdown form field matching [MmInputField]
/// tokens (`7:70`).
///
/// Supports Medium & Large sizing, Default / Focused / Error / Disabled states
/// with brand and danger focus rings, optional label trailing actions (such as
/// `+ New Category`), leading icons, and inline helper or validation messages.
class MmDropdownField<T> extends StatefulWidget {
  final Key? fieldKey;
  final GlobalKey<FormFieldState<T>>? formFieldKey;
  final String label;
  final Widget? labelTrailing;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final Widget? leadingIcon;
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final String? Function(T?)? validator;
  final bool enabled;
  final bool isExpanded;
  final MmInputSize size;
  final FocusNode? focusNode;

  const MmDropdownField({
    super.key,
    this.fieldKey,
    this.formFieldKey,
    required this.label,
    this.labelTrailing,
    this.hintText,
    this.helperText,
    this.errorText,
    this.leadingIcon,
    this.value,
    required this.items,
    this.onChanged,
    this.validator,
    this.enabled = true,
    this.isExpanded = true,
    this.size = MmInputSize.medium,
    this.focusNode,
  });

  @override
  State<MmDropdownField<T>> createState() => _MmDropdownFieldState<T>();
}

class _MmDropdownFieldState<T> extends State<MmDropdownField<T>> {
  FocusNode? _internalFocusNode;
  bool _isFocused = false;

  FocusNode get _effectiveFocusNode =>
      widget.focusNode ?? (_internalFocusNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _effectiveFocusNode.addListener(_handleFocusChange);
    _isFocused = _effectiveFocusNode.hasFocus;
  }

  @override
  void didUpdateWidget(covariant MmDropdownField<T> oldWidget) {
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

  T? _resolveSafeValue() {
    final current = widget.value;
    if (current == null) return null;
    final matchCount =
        widget.items.where((item) => item.value == current).length;
    if (matchCount == 1) return widget.value;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final safeValue = _resolveSafeValue();

    return FormField<T>(
      key: widget.formFieldKey,
      initialValue: safeValue,
      enabled: widget.enabled,
      validator: (_) => widget.validator?.call(safeValue),
      builder: (fieldState) {
        final activeError = (widget.errorText != null &&
                widget.errorText!.trim().isNotEmpty)
            ? widget.errorText!.trim()
            : fieldState.errorText;
        final hasError = widget.enabled && activeError != null;
        final isFocused = widget.enabled && _isFocused;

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
              key: const Key('mm_dropdown_box'),
              duration: const Duration(milliseconds: 120),
              padding: _padding,
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(MmRadius.md),
                border: Border.all(
                  color: borderColor,
                  width: borderWidth,
                ),
                boxShadow: shadows,
              ),
              child: Row(
                children: [
                  if (widget.leadingIcon != null) ...[
                    widget.leadingIcon!,
                    const SizedBox(width: MmSpacing.sm),
                  ],
                  Expanded(
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<T>(
                        key: widget.fieldKey,
                        focusNode: _effectiveFocusNode,
                        value: safeValue,
                        items: widget.items,
                        isExpanded: widget.isExpanded,
                        isDense: true,
                        dropdownColor: MmColors.bgSurface,
                        borderRadius: BorderRadius.circular(MmRadius.md),
                        style:
                            MmTypography.bodyMedium.copyWith(color: textColor),
                        icon: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 20,
                          color: widget.enabled
                              ? MmColors.textSecondary
                              : MmColors.textMuted,
                        ),
                        hint: widget.hintText != null
                            ? Text(
                                widget.hintText!,
                                style: MmTypography.bodyMedium.copyWith(
                                  color: MmColors.textMuted,
                                ),
                                overflow: TextOverflow.ellipsis,
                              )
                            : null,
                        disabledHint: safeValue == null &&
                                widget.hintText != null
                            ? Text(
                                widget.hintText!,
                                style: MmTypography.bodyMedium.copyWith(
                                  color: MmColors.textMuted,
                                ),
                                overflow: TextOverflow.ellipsis,
                              )
                            : null,
                        onChanged: widget.enabled && widget.onChanged != null
                            ? (nextValue) {
                                fieldState.didChange(nextValue);
                                widget.onChanged?.call(nextValue);
                              }
                            : null,
                      ),
                    ),
                  ),
                ],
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
