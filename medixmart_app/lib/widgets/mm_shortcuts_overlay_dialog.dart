import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../config/app_assets.dart';
import '../config/app_theme.dart';
import '../utils/keyboard_shortcuts.dart';
import 'mm_button.dart';
import 'mm_shortcut_widgets.dart';
import 'pos_search_bar.dart';

/// Opens the Desktop Keyboard Shortcuts Overlay modal matching Figma `155:16`
/// (Default Admin), `155:219` (Filtered & Pharmacist RBAC), and `156:189`
/// (centered over a 42% `#0F172A` scrim).
Future<void> showMmShortcutsOverlayDialog(
  BuildContext context, {
  required bool isAdmin,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: const Color(0x6B0F172A),
    builder: (dialogContext) => MmShortcutsOverlayDialog(isAdmin: isAdmin),
  );
}

/// Interactive Keyboard Shortcuts Overlay modal (`F1`).
class MmShortcutsOverlayDialog extends StatefulWidget {
  final bool isAdmin;

  const MmShortcutsOverlayDialog({
    super.key,
    required this.isAdmin,
  });

  @override
  State<MmShortcutsOverlayDialog> createState() =>
      _MmShortcutsOverlayDialogState();
}

class _MmShortcutsOverlayDialogState extends State<MmShortcutsOverlayDialog> {
  final TextEditingController _filterController = TextEditingController();
  final FocusNode _filterFocusNode = FocusNode();
  int _highlightedMatchIndex = 0;

  String get _query => _filterController.text.trim();
  bool get _isFiltered => _query.isNotEmpty;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    _filterController.dispose();
    _filterFocusNode.dispose();
    super.dispose();
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return false;

    if (event.logicalKey == LogicalKeyboardKey.f1) {
      Navigator.of(context).pop();
      return true;
    }

    if (_isFiltered) {
      final matches = MmShortcutCatalog.filter(
        _query,
        isAdmin: widget.isAdmin,
      );
      if (matches.isNotEmpty) {
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          setState(() {
            _highlightedMatchIndex =
                (_highlightedMatchIndex + 1) % matches.length;
          });
          return true;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          setState(() {
            _highlightedMatchIndex =
                (_highlightedMatchIndex - 1 + matches.length) % matches.length;
          });
          return true;
        }
      }
    }

    return false;
  }

  void _handleQueryChanged(String _) {
    setState(() {
      _highlightedMatchIndex = 0;
    });
  }

  void _clearFilter() {
    _filterController.clear();
    setState(() {
      _highlightedMatchIndex = 0;
    });
    _filterFocusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final visibleAll = MmShortcutCatalog.visibleForRole(isAdmin: widget.isAdmin);
    final matches = MmShortcutCatalog.filter(_query, isAdmin: widget.isAdmin);
    final safeHighlightIndex = matches.isEmpty
        ? 0
        : _highlightedMatchIndex.clamp(0, matches.length - 1);

    final screenSize = MediaQuery.sizeOf(context);
    final maxDialogHeight = (screenSize.height - 48).clamp(320.0, 760.0);

    return Actions(
      actions: <Type, Action<Intent>>{
        DismissIntent: CallbackAction<DismissIntent>(
          onInvoke: (_) {
            if (_isFiltered) {
              _clearFilter();
              return null;
            }
            Navigator.of(context).pop();
            return null;
          },
        ),
      },
      child: Dialog(
        key: const Key('shortcuts_overlay_dialog'),
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        elevation: 0,
        child: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 740,
              maxHeight: maxDialogHeight,
            ),
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: MmColors.bgSurface,
                borderRadius: BorderRadius.circular(MmRadius.xl),
                border: Border.all(
                  color: MmColors.borderDefault,
                  width: MmElevation.strokeThin,
                ),
                boxShadow: MmElevation.md,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(context),
                  _buildFilterRow(
                    totalCount: visibleAll.length,
                    matchCount: matches.length,
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        MmSpacing.xxl,
                        0,
                        MmSpacing.xxl,
                        MmSpacing.xl,
                      ),
                      child: _isFiltered
                          ? _buildFilteredBody(
                              matches: matches,
                              highlightedIndex: safeHighlightIndex,
                            )
                          : _buildCategorizedBody(),
                    ),
                  ),
                  _buildFooter(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MmSpacing.xxl,
        MmSpacing.xxl,
        MmSpacing.xxl,
        MmSpacing.lg,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: MmColors.bgBrandSubtle,
              borderRadius: BorderRadius.circular(MmRadius.md),
            ),
            child: SvgPicture.asset(
              AppAssets.iconKeyboard,
              width: 20,
              height: 20,
            ),
          ),
          const SizedBox(width: MmSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: MmSpacing.sm,
                  runSpacing: MmSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Keyboard Shortcuts',
                      style: MmTypography.headingH3,
                    ),
                    if (!widget.isAdmin)
                      Container(
                        key: const Key('shortcuts_pharmacist_badge'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: MmSpacing.sm,
                          vertical: MmSpacing.xxs,
                        ),
                        decoration: BoxDecoration(
                          color: MmColors.bgInfoSubtle,
                          borderRadius: BorderRadius.circular(MmRadius.full),
                          border: Border.all(
                            color: MmColors.borderInfo,
                            width: MmElevation.strokeThin,
                          ),
                        ),
                        child: Text(
                          'Pharmacist View',
                          style: MmTypography.labelSmall.copyWith(
                            color: MmColors.textInfo,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: MmSpacing.xxs),
                Text(
                  'Quick keyboard navigation and counter actions for Windows desktop.',
                  style: MmTypography.bodySmall.copyWith(
                    color: MmColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: MmSpacing.md),
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: const Key('shortcuts_overlay_close_icon'),
              onTap: () => Navigator.of(context).pop(),
              borderRadius: BorderRadius.circular(MmRadius.md),
              child: Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: MmColors.bgSubtle,
                  borderRadius: BorderRadius.circular(MmRadius.md),
                ),
                child: const Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: MmColors.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterRow({
    required int totalCount,
    required int matchCount,
  }) {
    final badgeLabel = _isFiltered
        ? '$matchCount of $totalCount matches'
        : '$totalCount shortcuts';

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MmSpacing.xxl,
        0,
        MmSpacing.xxl,
        MmSpacing.lg,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 460;
          final searchWidget = PosSearchBar(
            fieldKey: const Key('shortcuts_filter_input'),
            width: null,
            controller: _filterController,
            focusNode: _filterFocusNode,
            autofocus: true,
            showShortcutHint: true,
            interceptEscape: false,
            placeholder: 'Filter shortcuts by action or key...',
            onChanged: _handleQueryChanged,
            onClear: _clearFilter,
          );
          final countPill = Container(
            key: const Key('shortcuts_count_badge'),
            padding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 6,
            ),
            decoration: BoxDecoration(
              color: _isFiltered ? MmColors.bgBrandSubtle : MmColors.bgSubtle,
              borderRadius: BorderRadius.circular(MmRadius.md),
              border: Border.all(
                color: _isFiltered
                    ? MmColors.borderBrand
                    : MmColors.borderDefault,
                width: MmElevation.strokeThin,
              ),
            ),
            child: Text(
              badgeLabel,
              style: MmTypography.labelMedium.copyWith(
                color: _isFiltered
                    ? MmColors.textBrand
                    : MmColors.textSecondary,
              ),
              maxLines: 1,
              softWrap: false,
            ),
          );

          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                searchWidget,
                const SizedBox(height: MmSpacing.sm),
                Align(alignment: Alignment.centerRight, child: countPill),
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: searchWidget),
              const SizedBox(width: MmSpacing.md),
              countPill,
            ],
          );
        },
      ),
    );
  }

  Widget _buildCategorizedBody() {
    final globalItems = MmShortcutCatalog.byCategory(
      MmShortcutCategory.globalAndSearch,
      isAdmin: widget.isAdmin,
    );
    final formItems = MmShortcutCatalog.byCategory(
      MmShortcutCategory.formsAndDialogs,
      isAdmin: widget.isAdmin,
    );
    final navItems = MmShortcutCatalog.byCategory(
      MmShortcutCategory.workspaceNavigation,
      isAdmin: widget.isAdmin,
    );
    final posItems = MmShortcutCatalog.byCategory(
      MmShortcutCategory.posCheckout,
      isAdmin: widget.isAdmin,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final twoColumn = constraints.maxWidth >= 560;
            final leftColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _ShortcutGroupCard(
                  header: MmShortcutCategory.globalAndSearch.headerLabel,
                  items: globalItems,
                ),
                const SizedBox(height: MmSpacing.lg),
                _ShortcutGroupCard(
                  header: MmShortcutCategory.formsAndDialogs.headerLabel,
                  items: formItems,
                ),
              ],
            );
            final rightColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _ShortcutGroupCard(
                  header: MmShortcutCategory.workspaceNavigation.headerLabel,
                  items: navItems,
                ),
                const SizedBox(height: MmSpacing.lg),
                _ShortcutGroupCard(
                  header: MmShortcutCategory.posCheckout.headerLabel,
                  items: posItems,
                ),
              ],
            );

            if (!twoColumn) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  leftColumn,
                  const SizedBox(height: MmSpacing.lg),
                  rightColumn,
                ],
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: leftColumn),
                const SizedBox(width: MmSpacing.lg),
                Expanded(child: rightColumn),
              ],
            );
          },
        ),
        if (!widget.isAdmin) ...[
          const SizedBox(height: MmSpacing.lg),
          const _PharmacistRbacNoticeBanner(),
        ],
      ],
    );
  }

  Widget _buildFilteredBody({
    required List<MmShortcutDefinition> matches,
    required int highlightedIndex,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (matches.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: MmSpacing.xl,
              vertical: MmSpacing.xxl,
            ),
            decoration: BoxDecoration(
              color: MmColors.bgCanvas,
              borderRadius: BorderRadius.circular(MmRadius.lg),
              border: Border.all(
                color: MmColors.borderDefault,
                width: MmElevation.strokeThin,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'No matching shortcuts for "$_query"',
                  style: MmTypography.headingH4,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: MmSpacing.xs),
                Text(
                  'Try searching by action name (e.g. search, checkout) or key (e.g. Alt+2, F5).',
                  style: MmTypography.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          )
        else
          _ShortcutGroupCard(
            header: 'MATCHING SHORTCUTS',
            items: matches,
            highlightedIndex: highlightedIndex,
          ),
        if (!widget.isAdmin) ...[
          const SizedBox(height: MmSpacing.lg),
          const _PharmacistRbacNoticeBanner(),
        ],
      ],
    );
  }

  Widget _buildFooter(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.xxl,
        vertical: 14,
      ),
      decoration: const BoxDecoration(
        color: MmColors.bgCanvas,
        border: Border(
          top: BorderSide(
            color: MmColors.borderDefault,
            width: MmElevation.strokeThin,
          ),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hintContent = _isFiltered
              ? Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Press', style: MmTypography.bodySmall),
                    const MmKeycapBadge(label: 'Esc'),
                    Text(
                      'to clear filter first, then again to close',
                      style: MmTypography.bodySmall,
                    ),
                  ],
                )
              : Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Press', style: MmTypography.bodySmall),
                    const MmKeycapBadge(label: 'Esc'),
                    Text('or', style: MmTypography.bodySmall),
                    const MmKeycapBadge(label: 'F1'),
                    Text(
                      'to close • Navigation paused during pending saves',
                      style: MmTypography.bodySmall,
                    ),
                  ],
                );

          final actions = _isFiltered
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MmButton(
                      key: const Key('shortcuts_clear_filter_button'),
                      label: 'Clear Filter',
                      size: MmButtonSize.small,
                      variant: MmButtonVariant.secondary,
                      onPressed: _clearFilter,
                    ),
                    const SizedBox(width: MmSpacing.sm),
                    MmButton(
                      key: const Key('shortcuts_done_button'),
                      label: 'Done',
                      size: MmButtonSize.small,
                      variant: MmButtonVariant.primary,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                )
              : MmButton(
                  key: const Key('shortcuts_close_button'),
                  label: 'Close',
                  size: MmButtonSize.small,
                  variant: MmButtonVariant.secondary,
                  onPressed: () => Navigator.of(context).pop(),
                );

          if (constraints.maxWidth < 520) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                hintContent,
                const SizedBox(height: MmSpacing.md),
                Align(alignment: Alignment.centerRight, child: actions),
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: hintContent),
              const SizedBox(width: MmSpacing.lg),
              actions,
            ],
          );
        },
      ),
    );
  }
}

class _ShortcutGroupCard extends StatelessWidget {
  final String header;
  final List<MmShortcutDefinition> items;
  final int? highlightedIndex;

  const _ShortcutGroupCard({
    required this.header,
    required this.items,
    this.highlightedIndex,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
      decoration: BoxDecoration(
        color: MmColors.bgCanvas,
        borderRadius: BorderRadius.circular(MmRadius.lg),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    header,
                    style: MmTypography.labelSmall.copyWith(
                      color: MmColors.textMuted,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: MmColors.bgSubtle,
                    borderRadius: BorderRadius.circular(MmRadius.full),
                  ),
                  child: Text(
                    '${items.length}',
                    style: MmTypography.labelSmall.copyWith(
                      color: MmColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 2),
            MmShortcutRow(
              key: Key('shortcut_row_${items[i].id}'),
              shortcut: items[i],
              isHighlighted: highlightedIndex == i,
            ),
          ],
        ],
      ),
    );
  }
}

class _PharmacistRbacNoticeBanner extends StatelessWidget {
  const _PharmacistRbacNoticeBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('shortcuts_pharmacist_rbac_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: MmColors.bgInfoSubtle,
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: Border.all(
          color: MmColors.borderInfo,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Row(
        children: [
          SvgPicture.asset(
            AppAssets.iconShieldCheck,
            width: 16,
            height: 16,
            colorFilter: const ColorFilter.mode(
              MmColors.textInfo,
              BlendMode.srcIn,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              MmShortcutCatalog.pharmacistRbacNotice,
              style: MmTypography.bodySmall.copyWith(
                color: MmColors.textInfo,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
