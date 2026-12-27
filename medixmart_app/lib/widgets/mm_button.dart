import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../config/app_theme.dart';
import 'mm_shortcut_widgets.dart';

enum MmButtonVariant { primary, secondary, danger }

enum MmButtonSize { small, medium, large }

/// Medixmart Plus Button component set (`6:114`).
/// Supports Small/Medium/Large sizes, Primary/Secondary/Danger styles, and
/// visible `Elevation/Focus-Brand` keyboard focus rings (`156:493`).
class MmButton extends StatefulWidget {
  final String label;
  final String? leadingIconAsset;
  final MmButtonVariant variant;
  final MmButtonSize size;
  final VoidCallback? onPressed;
  final bool isLoading;
  final bool tintIcon;
  final FocusNode? focusNode;

  const MmButton({
    super.key,
    required this.label,
    this.leadingIconAsset,
    this.variant = MmButtonVariant.primary,
    this.size = MmButtonSize.medium,
    this.onPressed,
    this.isLoading = false,
    this.tintIcon = false,
    this.focusNode,
  });

  @override
  State<MmButton> createState() => _MmButtonState();
}

class _MmButtonState extends State<MmButton> {
  bool _isFocused = false;

  Color get _backgroundColor {
    switch (widget.variant) {
      case MmButtonVariant.primary:
        return MmColors.bgBrand;
      case MmButtonVariant.secondary:
        return MmColors.bgSurface;
      case MmButtonVariant.danger:
        return MmColors.bgDanger;
    }
  }

  Color get _textColor {
    switch (widget.variant) {
      case MmButtonVariant.primary:
      case MmButtonVariant.danger:
        return MmColors.textOnBrand;
      case MmButtonVariant.secondary:
        return MmColors.textPrimary;
    }
  }

  Border? get _border {
    if (widget.variant == MmButtonVariant.secondary) {
      return Border.all(
        color: MmColors.borderDefault,
        width: MmElevation.strokeThin,
      );
    }
    return null;
  }

  EdgeInsetsGeometry get _padding {
    switch (widget.size) {
      case MmButtonSize.small:
        return const EdgeInsets.symmetric(
          horizontal: MmSpacing.md,
          vertical: MmSpacing.xs,
        );
      case MmButtonSize.medium:
        return const EdgeInsets.symmetric(
          horizontal: MmSpacing.lg,
          vertical: MmSpacing.sm,
        );
      case MmButtonSize.large:
        return const EdgeInsets.symmetric(
          horizontal: MmSpacing.xl,
          vertical: MmSpacing.md,
        );
    }
  }

  double get _iconSize {
    switch (widget.size) {
      case MmButtonSize.small:
        return 14.0;
      case MmButtonSize.medium:
        return 16.0;
      case MmButtonSize.large:
        return 18.0;
    }
  }

  double get _gap {
    switch (widget.size) {
      case MmButtonSize.small:
        return MmSpacing.xs;
      case MmButtonSize.medium:
      case MmButtonSize.large:
        return MmSpacing.sm;
    }
  }

  TextStyle get _textStyle {
    switch (widget.size) {
      case MmButtonSize.small:
        return MmTypography.labelSmall.copyWith(color: _textColor);
      case MmButtonSize.medium:
        return MmTypography.labelMedium.copyWith(color: _textColor);
      case MmButtonSize.large:
        return MmTypography.labelLarge.copyWith(color: _textColor);
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveOnPressed = widget.isLoading ? null : widget.onPressed;
    final isFilled = widget.variant != MmButtonVariant.secondary;

    return MmKeyboardHighlightBuilder(
      builder: (context, isKeyboardMode) {
        final showRing =
            effectiveOnPressed != null && _isFocused && isKeyboardMode;
        return MmFocusRingDecoration(
          showFocusRing: showRing,
          borderRadius: MmRadius.md,
          ringBorderColor:
              isFilled ? MmColors.bgSurface : MmColors.borderBrand,
          ringBorderWidth: isFilled ? 1.5 : MmElevation.strokeThick,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              focusNode: widget.focusNode,
              onTap: effectiveOnPressed,
              onFocusChange: (focused) {
                if (_isFocused != focused) {
                  setState(() => _isFocused = focused);
                }
              },
              focusColor: Colors.transparent,
              borderRadius: BorderRadius.circular(MmRadius.md),
              child: Opacity(
                opacity: effectiveOnPressed == null ? 0.65 : 1.0,
                child: Container(
                  padding: _padding,
                  decoration: BoxDecoration(
                    color: _backgroundColor,
                    borderRadius: BorderRadius.circular(MmRadius.md),
                    border: _border,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (widget.isLoading) ...[
                        SizedBox(
                          width: _iconSize,
                          height: _iconSize,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(_textColor),
                          ),
                        ),
                        SizedBox(width: _gap),
                      ] else if (widget.leadingIconAsset != null) ...[
                        SizedBox(
                          width: _iconSize,
                          height: _iconSize,
                          child: SvgPicture.asset(
                            widget.leadingIconAsset!,
                            width: _iconSize,
                            height: _iconSize,
                            colorFilter: widget.tintIcon
                                ? ColorFilter.mode(_textColor, BlendMode.srcIn)
                                : null,
                          ),
                        ),
                        SizedBox(width: _gap),
                      ],
                      Flexible(
                        child: Text(
                          widget.label,
                          style: _textStyle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
