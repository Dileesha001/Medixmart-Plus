import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../config/app_theme.dart';
import 'mm_shortcut_widgets.dart';

/// Navigation item for the desktop sidebar and tablet drawer with active state,
/// optional unread alert count badge (`10:48`), and keyboard focus ring.
class SidebarNavItem extends StatefulWidget {
  final String label;
  final String iconAsset;
  final bool isActive;
  final int? badgeCount;
  final VoidCallback? onTap;

  const SidebarNavItem({
    super.key,
    required this.label,
    required this.iconAsset,
    this.isActive = false,
    this.badgeCount,
    this.onTap,
  });

  @override
  State<SidebarNavItem> createState() => _SidebarNavItemState();
}

class _SidebarNavItemState extends State<SidebarNavItem> {
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    return MmKeyboardHighlightBuilder(
      builder: (context, isKeyboardMode) {
        final showRing =
            widget.onTap != null && _isFocused && isKeyboardMode;
        return MmFocusRingDecoration(
          showFocusRing: showRing,
          borderRadius: MmRadius.md,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: widget.onTap,
              onFocusChange: (focused) {
                if (_isFocused != focused) {
                  setState(() => _isFocused = focused);
                }
              },
              focusColor: Colors.transparent,
              borderRadius: BorderRadius.circular(MmRadius.md),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: MmSpacing.md,
                  vertical: MmSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: widget.isActive
                      ? MmColors.bgBrandSubtle
                      : MmColors.bgSurface,
                  borderRadius: BorderRadius.circular(MmRadius.md),
                  border: widget.isActive
                      ? Border.all(
                          color: MmColors.borderBrand,
                          width: MmElevation.strokeThin,
                        )
                      : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: SvgPicture.asset(
                              widget.iconAsset,
                              width: 18,
                              height: 18,
                            ),
                          ),
                          const SizedBox(width: MmSpacing.md),
                          Expanded(
                            child: Text(
                              widget.label,
                              style: MmTypography.labelLarge.copyWith(
                                color: widget.isActive
                                    ? MmColors.textBrand
                                    : MmColors.textPrimary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.badgeCount != null &&
                        widget.badgeCount! > 0) ...[
                      const SizedBox(width: MmSpacing.xs),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: MmSpacing.xs,
                          vertical: MmSpacing.xxs,
                        ),
                        decoration: BoxDecoration(
                          color: MmColors.bgDanger,
                          borderRadius: BorderRadius.circular(MmRadius.full),
                        ),
                        child: Text(
                          '${widget.badgeCount}',
                          style: MmTypography.labelSmall.copyWith(
                            color: MmColors.textOnBrand,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
