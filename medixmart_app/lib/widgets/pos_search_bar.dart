import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../config/app_assets.dart';
import '../config/app_theme.dart';
import 'mm_shortcut_widgets.dart';

/// POS and Inventory search bar matching Figma `POS Search Bar` (`7:87`) and
/// `Search Bar — Shortcut Hint` (`154:53`).
///
/// When [showShortcutHint] is enabled (desktop viewports `>= 1024px`), shows a
/// right-aligned `Ctrl + K` keycap hint while idle, and transitions to a `2px`
/// brand focus ring (`MmElevation.focusBrand`) with clear (`×`) + `Esc` keycap
/// chip when focused.
class PosSearchBar extends StatefulWidget {
  final Key? fieldKey;
  final String placeholder;
  final double? width;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final bool showShortcutHint;
  final bool autofocus;
  final bool interceptEscape;

  const PosSearchBar({
    super.key,
    this.fieldKey,
    this.placeholder = 'Search medicine by name, category, or scan barcode...',
    this.width = 520.0,
    this.controller,
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.showShortcutHint = false,
    this.autofocus = false,
    this.interceptEscape = true,
  });

  @override
  State<PosSearchBar> createState() => _PosSearchBarState();
}

class _PosSearchBarState extends State<PosSearchBar> {
  FocusNode? _internalFocusNode;
  TextEditingController? _internalController;
  bool _isFocused = false;

  FocusNode get _effectiveFocusNode =>
      widget.focusNode ?? (_internalFocusNode ??= FocusNode());

  TextEditingController get _effectiveController =>
      widget.controller ?? (_internalController ??= TextEditingController());

  @override
  void initState() {
    super.initState();
    _effectiveFocusNode.addListener(_handleFocusChanged);
    _effectiveController.addListener(_handleTextChanged);
    _isFocused = _effectiveFocusNode.hasFocus;
  }

  @override
  void didUpdateWidget(covariant PosSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _internalFocusNode)
          ?.removeListener(_handleFocusChanged);
      _effectiveFocusNode.addListener(_handleFocusChanged);
      _isFocused = _effectiveFocusNode.hasFocus;
    }
    if (oldWidget.controller != widget.controller) {
      (oldWidget.controller ?? _internalController)
          ?.removeListener(_handleTextChanged);
      _effectiveController.addListener(_handleTextChanged);
    }
  }

  @override
  void dispose() {
    _effectiveFocusNode.removeListener(_handleFocusChanged);
    _effectiveController.removeListener(_handleTextChanged);
    _internalFocusNode?.dispose();
    _internalController?.dispose();
    super.dispose();
  }

  void _handleFocusChanged() {
    if (!mounted) return;
    setState(() {
      _isFocused = _effectiveFocusNode.hasFocus;
    });
  }

  void _handleTextChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _clearQuery() {
    _effectiveController.clear();
    widget.onChanged?.call('');
    widget.onClear?.call();
  }

  KeyEventResult _handleEscape(FocusNode node, KeyEvent event) {
    if (!widget.interceptEscape ||
        event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (_effectiveController.text.isNotEmpty) {
      _clearQuery();
      return KeyEventResult.handled;
    }
    if (_effectiveFocusNode.hasFocus) {
      _effectiveFocusNode.unfocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final hasText = _effectiveController.text.isNotEmpty;

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _handleEscape,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: widget.width,
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.only(
          left: MmSpacing.md,
          right: MmSpacing.md,
          top: MmSpacing.sm,
          bottom: MmSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: MmColors.bgSurface,
          borderRadius: BorderRadius.circular(MmRadius.md),
          border: Border.all(
            color: _isFocused ? MmColors.borderBrand : MmColors.borderDefault,
            width: _isFocused ? MmElevation.strokeThick : MmElevation.strokeThin,
          ),
          boxShadow: _isFocused ? MmElevation.focusBrand : const [],
        ),
        child: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: SvgPicture.asset(
                AppAssets.iconSearch,
                width: 16,
                height: 16,
              ),
            ),
            const SizedBox(width: MmSpacing.sm),
            Expanded(
              child: TextField(
                key: widget.fieldKey,
                controller: _effectiveController,
                focusNode: _effectiveFocusNode,
                autofocus: widget.autofocus,
                onChanged: widget.onChanged,
                onSubmitted: widget.onSubmitted,
                style: MmTypography.bodyMedium,
                cursorColor: MmColors.bgBrand,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                  border: InputBorder.none,
                  hintText: widget.placeholder,
                  hintStyle: MmTypography.bodyMedium.copyWith(
                    color: MmColors.textMuted,
                  ),
                ),
              ),
            ),
            if (widget.showShortcutHint) ...[
              const SizedBox(width: MmSpacing.sm),
              if (_isFocused) ...[
                if (hasText) ...[
                  InkWell(
                    key: const Key('pos_search_clear_button'),
                    onTap: _clearQuery,
                    borderRadius: BorderRadius.circular(MmRadius.sm),
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: MmColors.textMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: MmSpacing.xs),
                ],
                const MmKeycapBadge(label: 'Esc'),
              ] else if (!hasText) ...[
                const MmKeyCombo(modifierKey: 'Ctrl', primaryKey: 'K'),
              ] else ...[
                InkWell(
                  key: const Key('pos_search_clear_button'),
                  onTap: _clearQuery,
                  borderRadius: BorderRadius.circular(MmRadius.sm),
                  child: const Padding(
                    padding: EdgeInsets.all(2),
                    child: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: MmColors.textMuted,
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
