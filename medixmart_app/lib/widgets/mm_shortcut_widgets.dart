import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import '../config/app_assets.dart';
import '../config/app_theme.dart';
import '../utils/keyboard_shortcuts.dart';

/// Visual tone for [MmKeycapBadge] matching Figma `Keycap Badge` (`154:12`).
enum MmKeycapTone { neutral, brand }

/// Tactile monospace keyboard keycap badge (`Roboto Mono` Medium 11px) matching
/// Figma `Keycap Badge` (`154:12`).
class MmKeycapBadge extends StatelessWidget {
  final String label;
  final MmKeycapTone tone;

  const MmKeycapBadge({
    super.key,
    required this.label,
    this.tone = MmKeycapTone.neutral,
  });

  @override
  Widget build(BuildContext context) {
    final isBrand = tone == MmKeycapTone.brand;
    final bgColor = isBrand ? MmColors.bgBrandSubtle : MmColors.bgSurface;
    final borderColor = isBrand ? MmColors.borderBrand : MmColors.borderStrong;
    final textColor = isBrand ? MmColors.textBrand : MmColors.textPrimary;

    return Container(
      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(MmRadius.sm),
        border: Border.all(
          color: borderColor,
          width: MmElevation.strokeThin,
        ),
        boxShadow: [
          BoxShadow(
            color: borderColor,
            offset: const Offset(0, 1.25),
            blurRadius: 0,
            spreadRadius: 0,
          ),
          const BoxShadow(
            color: Color(0x0F0F1729),
            offset: Offset(0, 1),
            blurRadius: 1,
            spreadRadius: 0,
          ),
        ],
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          label,
          style: GoogleFonts.robotoMono(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            height: 16 / 11,
            letterSpacing: 0.2,
            color: textColor,
          ),
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );
  }
}

/// Renders an optional modifier keycap, `+` separator, and primary keycap.
class MmKeyCombo extends StatelessWidget {
  final String? modifierKey;
  final String primaryKey;
  final MmKeycapTone tone;

  const MmKeyCombo({
    super.key,
    this.modifierKey,
    required this.primaryKey,
    this.tone = MmKeycapTone.neutral,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (modifierKey != null) ...[
          MmKeycapBadge(label: modifierKey!, tone: tone),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: MmSpacing.xs),
            child: Text(
              '+',
              style: MmTypography.labelSmall.copyWith(
                color: MmColors.textMuted,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
        MmKeycapBadge(label: primaryKey, tone: tone),
      ],
    );
  }
}

/// Single keyboard shortcut row matching Figma `Shortcut Row` (`154:54`).
class MmShortcutRow extends StatelessWidget {
  final MmShortcutDefinition shortcut;
  final bool isHighlighted;

  const MmShortcutRow({
    super.key,
    required this.shortcut,
    this.isHighlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final tone = isHighlighted ? MmKeycapTone.brand : MmKeycapTone.neutral;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: isHighlighted ? MmColors.bgBrandSubtle : Colors.transparent,
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: isHighlighted
            ? Border.all(
                color: MmColors.borderBrand,
                width: MmElevation.strokeThin,
              )
            : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              shortcut.action,
              style: MmTypography.bodyMedium.copyWith(
                color: MmColors.textPrimary,
              ),
              softWrap: true,
            ),
          ),
          const SizedBox(width: MmSpacing.md),
          MmKeyCombo(
            modifierKey: shortcut.modifierKey,
            primaryKey: shortcut.primaryKey,
            tone: tone,
          ),
        ],
      ),
    );
  }
}

/// Compact desktop sidebar footer trigger matching Figma `Sidebar Shortcuts Trigger`
/// (`154:29`) with Default and Keyboard-Focused (`Elevation/Focus-Brand`) states.
class MmSidebarShortcutsTrigger extends StatefulWidget {
  final VoidCallback onPressed;
  final bool isOverlayOpen;

  const MmSidebarShortcutsTrigger({
    super.key,
    required this.onPressed,
    this.isOverlayOpen = false,
  });

  @override
  State<MmSidebarShortcutsTrigger> createState() =>
      _MmSidebarShortcutsTriggerState();
}

class _MmSidebarShortcutsTriggerState extends State<MmSidebarShortcutsTrigger> {
  bool _isFocused = false;
  bool _isHovered = false;
  FocusHighlightMode _highlightMode = FocusManager.instance.highlightMode;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_handleHighlightModeChanged);
  }

  @override
  void dispose() {
    FocusManager.instance
        .removeHighlightModeListener(_handleHighlightModeChanged);
    super.dispose();
  }

  void _handleHighlightModeChanged(FocusHighlightMode mode) {
    if (!mounted) return;
    setState(() => _highlightMode = mode);
  }

  bool get _showFocusedVisual =>
      widget.isOverlayOpen ||
      (_isFocused && _highlightMode == FocusHighlightMode.traditional);

  @override
  Widget build(BuildContext context) {
    final active = _showFocusedVisual;
    final bgColor = active
        ? MmColors.bgBrandSubtle
        : _isHovered
            ? MmColors.bgCanvas
            : MmColors.bgSubtle;
    final borderColor =
        active ? MmColors.borderBrand : MmColors.borderDefault;
    final borderWidth =
        active ? MmElevation.strokeThick : MmElevation.strokeThin;
    final labelColor = active ? MmColors.textBrand : MmColors.textSecondary;
    final iconColor = active ? MmColors.iconBrand : MmColors.textSecondary;

    return Semantics(
      button: true,
      label: 'Keyboard Shortcuts, F1',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const Key('sidebar_shortcuts_trigger'),
          onTap: widget.onPressed,
          onHover: (hovered) => setState(() => _isHovered = hovered),
          onFocusChange: (focused) => setState(() => _isFocused = focused),
          borderRadius: BorderRadius.circular(MmRadius.md),
          focusColor: Colors.transparent,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(MmRadius.md),
              border: Border.all(
                color: borderColor,
                width: borderWidth,
              ),
              boxShadow: active ? MmElevation.focusBrand : const [],
            ),
            child: Row(
              children: [
                SvgPicture.asset(
                  AppAssets.iconKeyboard,
                  width: 16,
                  height: 16,
                  colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn),
                ),
                const SizedBox(width: MmSpacing.sm),
                Expanded(
                  child: Text(
                    'Keyboard Shortcuts',
                    style: MmTypography.labelMedium.copyWith(color: labelColor),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: MmSpacing.xs),
                MmKeycapBadge(
                  label: 'F1',
                  tone: active ? MmKeycapTone.brand : MmKeycapTone.neutral,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Applies Medixmart Plus `Elevation/Focus-Brand` + `2px` brand outline around
/// interactive widgets during keyboard (`traditional`) focus traversal without
/// introducing layout shift.
class MmFocusRingDecoration extends StatelessWidget {
  final bool showFocusRing;
  final double borderRadius;
  final Color ringBorderColor;
  final double ringBorderWidth;
  final Widget child;

  const MmFocusRingDecoration({
    super.key,
    required this.showFocusRing,
    this.borderRadius = MmRadius.md,
    this.ringBorderColor = MmColors.borderBrand,
    this.ringBorderWidth = MmElevation.strokeThick,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 110),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: showFocusRing ? MmElevation.focusBrand : const [],
      ),
      foregroundDecoration: showFocusRing
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(borderRadius),
              border: Border.all(
                color: ringBorderColor,
                width: ringBorderWidth,
              ),
            )
          : null,
      child: child,
    );
  }
}

/// Helper builder that tracks [FocusManager.instance.highlightMode] so focus
/// rings react immediately when switching between pointer and keyboard input.
class MmKeyboardHighlightBuilder extends StatefulWidget {
  final Widget Function(BuildContext context, bool isKeyboardMode) builder;

  const MmKeyboardHighlightBuilder({
    super.key,
    required this.builder,
  });

  @override
  State<MmKeyboardHighlightBuilder> createState() =>
      _MmKeyboardHighlightBuilderState();
}

class _MmKeyboardHighlightBuilderState
    extends State<MmKeyboardHighlightBuilder> {
  FocusHighlightMode _mode = FocusManager.instance.highlightMode;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_handleModeChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_handleModeChanged);
    super.dispose();
  }

  void _handleModeChanged(FocusHighlightMode mode) {
    if (!mounted) return;
    setState(() => _mode = mode);
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, _mode == FocusHighlightMode.traditional);
  }
}

/// Wraps a form or dialog body in a [FocusTraversalGroup] and binds
/// `Ctrl+Enter` to [onSubmit] when provided.
class MmFormShortcutWrapper extends StatelessWidget {
  final VoidCallback? onSubmit;
  final Widget child;

  const MmFormShortcutWrapper({
    super.key,
    this.onSubmit,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          if (onSubmit != null) ...{
            const SingleActivator(LogicalKeyboardKey.enter, control: true):
                onSubmit!,
            const SingleActivator(LogicalKeyboardKey.numpadEnter,
                control: true): onSubmit!,
          },
        },
        child: child,
      ),
    );
  }
}
