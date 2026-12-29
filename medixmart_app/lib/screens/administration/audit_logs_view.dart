import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/app_theme.dart';
import '../../models/admin_models.dart';
import '../../models/dashboard_models.dart';
import '../../providers/admin_workspace_provider.dart';
import '../../utils/keyboard_shortcuts.dart';
import '../../widgets/mm_feedback_states.dart';
import '../../widgets/pos_search_bar.dart';
import '../../widgets/status_badge.dart';

/// Read-only Administrative Audit Logs view matching refined Figma `92:600`
/// (Desktop) and `92:817` (Mobile).
class AuditLogsView extends StatefulWidget {
  final double areaWidth;

  const AuditLogsView({
    super.key,
    required this.areaWidth,
  });

  @override
  State<AuditLogsView> createState() => _AuditLogsViewState();
}

class _AuditLogsViewState extends State<AuditLogsView> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  VoidCallback? _unregisterShortcuts;
  bool _loadQueued = false;

  static const List<({String code, String label})> _filterOptions = [
    (code: 'ALL', label: 'All'),
    (code: 'USER_CREATED', label: 'Created'),
    (code: 'USER_UPDATED', label: 'Updated'),
    (code: 'USER_DISABLED', label: 'Disabled'),
    (code: 'SETTINGS_UPDATED', label: 'Settings'),
  ];

  @override
  void initState() {
    super.initState();
    _scheduleLoad();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleLoad();
    _unregisterShortcuts?.call();
    _unregisterShortcuts = MmShortcutScope.maybeOf(context)?.register(
      MmWorkspaceShortcutRegistration(
        resolveSearchFocusNode: () => _searchFocusNode,
        onRefresh: () => unawaited(
          context.read<AdminWorkspaceProvider?>()?.refreshAuditLogs(),
        ),
      ),
    );
  }

  void _scheduleLoad() {
    if (_loadQueued) return;
    final provider = context.read<AdminWorkspaceProvider?>();
    if (provider == null ||
        provider.isLoadingAuditLogs ||
        provider.isRefreshingAuditLogs) {
      return;
    }
    _loadQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadQueued = false;
      if (!mounted) return;
      context.read<AdminWorkspaceProvider?>()?.ensureAuditLogsLoaded();
    });
  }

  @override
  void dispose() {
    _unregisterShortcuts?.call();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  StatusTone _toneForAction(String action) {
    switch (action) {
      case 'USER_CREATED':
        return StatusTone.inStock;
      case 'USER_UPDATED':
        return StatusTone.fefoBatch;
      case 'USER_DISABLED':
        return StatusTone.expired;
      case 'SETTINGS_UPDATED':
        return StatusTone.lowStock;
      default:
        return StatusTone.fefoBatch;
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AdminWorkspaceProvider?>();
    final isCompact = widget.areaWidth < 760;
    final useTableLayout = widget.areaWidth >= 900;

    if (provider == null) {
      return const MmEmptyState(
        icon: Icons.description_outlined,
        title: 'Audit logs unavailable',
        message: 'Connect to the pharmacy server as an Administrator to view audit logs.',
      );
    }

    final filtered = provider.filteredAuditLogs;

    if (isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PosSearchBar(
            key: const Key('audit_search_bar'),
            placeholder: 'Search audit events...',
            width: null,
            controller: _searchController,
            focusNode: _searchFocusNode,
            showShortcutHint: widget.areaWidth >= 900,
            onChanged: provider.setAuditSearchQuery,
          ),
          const SizedBox(height: MmSpacing.md),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < _filterOptions.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  _AuditFilterChip(
                    key: Key('audit_filter_${_filterOptions[i].code}'),
                    label: _filterOptions[i].label,
                    selected: provider.actionFilter == _filterOptions[i].code,
                    onTap: () => provider.setActionFilter(_filterOptions[i].code),
                  ),
                ],
                const SizedBox(width: MmSpacing.sm),
                _buildLimitDropdown(provider),
              ],
            ),
          ),
          if (provider.isRefreshingAuditLogs) ...[
            const SizedBox(height: MmSpacing.sm),
            const ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(MmRadius.full)),
              child: LinearProgressIndicator(
                minHeight: 2,
                color: MmColors.bgBrand,
                backgroundColor: MmColors.bgBrandSubtle,
              ),
            ),
          ],
          const SizedBox(height: MmSpacing.md),
          _buildContentBody(
            provider: provider,
            filtered: filtered,
            useTableLayout: false,
          ),
        ],
      );
    }

    return Container(
      key: const Key('audit_logs_card'),
      padding: const EdgeInsets.all(MmSpacing.xl),
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        borderRadius: BorderRadius.circular(MmRadius.lg),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
        boxShadow: MmElevation.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header Row matching refined Figma 92:600 (no extra blue notice bar)
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: MmColors.bgInfoSubtle,
                  borderRadius: BorderRadius.circular(MmRadius.md),
                ),
                child: const Icon(
                  Icons.description_outlined,
                  size: 20,
                  color: MmColors.textInfo,
                ),
              ),
              const SizedBox(width: MmSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: MmSpacing.sm,
                      runSpacing: MmSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Administrative Audit Logs',
                          style: MmTypography.headingH3,
                        ),
                        const StatusBadge(
                          label: 'Read-Only',
                          tone: StatusTone.fefoBatch,
                          showDot: false,
                        ),
                        const StatusBadge(
                          label: 'Admin Only',
                          tone: StatusTone.inStock,
                          showDot: false,
                        ),
                      ],
                    ),
                    const SizedBox(height: MmSpacing.xxs),
                    Text(
                      'Chronological record of user management & pharmacy settings mutations.',
                      style: MmTypography.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: MmSpacing.md),
              Text(
                'Showing ${filtered.length} of ${provider.auditLogs.length} events',
                style: MmTypography.bodySmall.copyWith(
                  color: MmColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: MmSpacing.lg),

          // Toolbar: Search + Action Filter Chips + Limit Dropdown
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final singleRow = constraints.maxWidth >=
                  820 * (textScale > 1.0 ? textScale : 1.0);
              final search = PosSearchBar(
                key: const Key('audit_search_bar'),
                placeholder: 'Search by actor, target, or event details...',
                width: null,
                controller: _searchController,
                focusNode: _searchFocusNode,
                showShortcutHint: widget.areaWidth >= 900,
                onChanged: provider.setAuditSearchQuery,
              );
              final filters = Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final opt in _filterOptions)
                    _AuditFilterChip(
                      key: Key('audit_filter_${opt.code}'),
                      label: opt.label,
                      selected: provider.actionFilter == opt.code,
                      onTap: () => provider.setActionFilter(opt.code),
                    ),
                  const SizedBox(width: 4),
                  _buildLimitDropdown(provider),
                ],
              );

              if (singleRow) {
                return Row(
                  children: [
                    Expanded(child: search),
                    const SizedBox(width: MmSpacing.md),
                    filters,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  search,
                  const SizedBox(height: MmSpacing.sm),
                  filters,
                ],
              );
            },
          ),

          if (provider.isRefreshingAuditLogs) ...[
            const SizedBox(height: MmSpacing.md),
            const ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(MmRadius.full)),
              child: LinearProgressIndicator(
                minHeight: 2,
                color: MmColors.bgBrand,
                backgroundColor: MmColors.bgBrandSubtle,
              ),
            ),
          ],
          const SizedBox(height: MmSpacing.lg),

          _buildContentBody(
            provider: provider,
            filtered: filtered,
            useTableLayout: useTableLayout,
          ),
        ],
      ),
    );
  }

  Widget _buildLimitDropdown(AdminWorkspaceProvider provider) {
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: MmSpacing.md),
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          key: const Key('audit_limit_dropdown'),
          value: provider.auditLimit,
          isDense: true,
          style: MmTypography.labelMedium.copyWith(color: MmColors.textPrimary),
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 16,
            color: MmColors.textSecondary,
          ),
          items: AdminWorkspaceProvider.allowedAuditLimits
              .map(
                (limit) => DropdownMenuItem<int>(
                  value: limit,
                  child: Text('Limit: $limit'),
                ),
              )
              .toList(growable: false),
          onChanged: (next) {
            if (next != null) {
              provider.setAuditLimit(next);
            }
          },
        ),
      ),
    );
  }

  Widget _buildContentBody({
    required AdminWorkspaceProvider provider,
    required List<AdminAuditLogModel> filtered,
    required bool useTableLayout,
  }) {
    if (provider.isLoadingAuditLogs && !provider.hasLoadedAuditLogs) {
      return const MmLoadingView(message: 'Loading audit logs...');
    }

    if (provider.auditLogsError != null && provider.auditLogs.isEmpty) {
      return MmErrorState(
        title: 'Unable to load audit logs',
        message: provider.auditLogsError!,
        onRetry: () => provider.refreshAuditLogs(),
      );
    }

    if (filtered.isEmpty) {
      final hasFilter = provider.actionFilter != 'ALL' ||
          provider.auditSearchQuery.trim().isNotEmpty;
      return MmEmptyState(
        icon: Icons.description_outlined,
        title: hasFilter ? 'No audit events match your filters' : 'No audit events recorded yet',
        message: hasFilter
            ? 'Try clearing your search query or switching the action filter.'
            : 'Administrative changes to staff accounts and pharmacy settings will appear here.',
        actionLabel: hasFilter ? 'Clear Filters' : null,
        onAction: hasFilter
            ? () {
                _searchController.clear();
                provider.setAuditSearchQuery('');
                provider.setActionFilter('ALL');
              }
            : null,
      );
    }

    if (!useTableLayout) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < filtered.length; i++) ...[
            if (i > 0) const SizedBox(height: MmSpacing.md),
            _AuditMobileCard(
              log: filtered[i],
              tone: _toneForAction(filtered[i].action),
            ),
          ],
        ],
      );
    }

    // Desktop 6-column table matching Figma 92:600
    return Container(
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(MmRadius.md - 1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: MmSpacing.lg,
                vertical: 10,
              ),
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
                  SizedBox(
                    width: 140,
                    child: Text(
                      'TIMESTAMP',
                      style: MmTypography.labelSmall.copyWith(
                        color: MmColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: MmSpacing.md),
                  SizedBox(
                    width: 108,
                    child: Text(
                      'ACTOR',
                      style: MmTypography.labelSmall.copyWith(
                        color: MmColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: MmSpacing.md),
                  SizedBox(
                    width: 152,
                    child: Text(
                      'ACTION',
                      style: MmTypography.labelSmall.copyWith(
                        color: MmColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: MmSpacing.md),
                  SizedBox(
                    width: 168,
                    child: Text(
                      'TARGET',
                      style: MmTypography.labelSmall.copyWith(
                        color: MmColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: MmSpacing.md),
                  Expanded(
                    child: Text(
                      'DETAILS (SANITIZED)',
                      style: MmTypography.labelSmall.copyWith(
                        color: MmColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: MmSpacing.md),
                  SizedBox(
                    width: 110,
                    child: Text(
                      'IP ADDRESS',
                      textAlign: TextAlign.right,
                      style: MmTypography.labelSmall.copyWith(
                        color: MmColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            for (var i = 0; i < filtered.length; i++)
              _AuditTableRow(
                log: filtered[i],
                tone: _toneForAction(filtered[i].action),
                showBottomBorder: i < filtered.length - 1,
              ),
          ],
        ),
      ),
    );
  }
}

class _AuditFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _AuditFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(MmRadius.full),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: MmSpacing.md,
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: selected ? MmColors.bgBrandSubtle : MmColors.bgSubtle,
            borderRadius: BorderRadius.circular(MmRadius.full),
            border: Border.all(
              color: selected ? MmColors.borderBrand : MmColors.borderDefault,
              width: MmElevation.strokeThin,
            ),
          ),
          child: Text(
            label,
            style: MmTypography.labelMedium.copyWith(
              color: selected ? MmColors.textBrand : MmColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _AuditTableRow extends StatelessWidget {
  final AdminAuditLogModel log;
  final StatusTone tone;
  final bool showBottomBorder;

  const _AuditTableRow({
    required this.log,
    required this.tone,
    required this.showBottomBorder,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: Key('audit_row_${log.id}'),
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.lg,
        vertical: MmSpacing.md,
      ),
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        border: showBottomBorder
            ? const Border(
                bottom: BorderSide(
                  color: MmColors.borderDefault,
                  width: MmElevation.strokeThin,
                ),
              )
            : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              log.formattedTimestamp,
              style: MmTypography.codeMono,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: MmSpacing.md),
          SizedBox(
            width: 108,
            child: Text(
              log.actorUsername,
              style: MmTypography.labelMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: MmSpacing.md),
          SizedBox(
            width: 152,
            child: Align(
              alignment: Alignment.centerLeft,
              child: StatusBadge(
                label: log.action,
                tone: tone,
                showDot: true,
              ),
            ),
          ),
          const SizedBox(width: MmSpacing.md),
          SizedBox(
            width: 168,
            child: Text(
              log.targetLabel,
              style: MmTypography.codeMono.copyWith(
                color: MmColors.textPrimary,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: MmSpacing.md),
          Expanded(
            child: Text(
              log.detailsSummary,
              style: MmTypography.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: MmSpacing.md),
          SizedBox(
            width: 110,
            child: Text(
              log.ipAddress.isNotEmpty ? log.ipAddress : '—',
              textAlign: TextAlign.right,
              style: MmTypography.codeMono.copyWith(color: MmColors.textMuted),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _AuditMobileCard extends StatelessWidget {
  final AdminAuditLogModel log;
  final StatusTone tone;

  const _AuditMobileCard({
    required this.log,
    required this.tone,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: Key('audit_mobile_card_${log.id}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
        boxShadow: MmElevation.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: MmSpacing.sm,
              runSpacing: MmSpacing.xs,
              children: [
                StatusBadge(label: log.action, tone: tone, showDot: true),
                Text(
                  log.formattedTimestamp,
                  style: MmTypography.codeMono.copyWith(
                    color: MmColors.textMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: MmSpacing.sm),
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                log.actorUsername,
                style: MmTypography.labelMedium,
              ),
              Text(
                '→',
                style: MmTypography.bodySmall.copyWith(
                  color: MmColors.textMuted,
                ),
              ),
              Text(
                log.targetLabel,
                style: MmTypography.codeMono.copyWith(
                  color: MmColors.textBrand,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            log.detailsSummary,
            style: MmTypography.bodySmall,
          ),
          if (log.ipAddress.isNotEmpty) ...[
            const SizedBox(height: MmSpacing.sm),
            Text(
              'IP: ${log.ipAddress}',
              style: MmTypography.codeMono.copyWith(
                color: MmColors.textMuted,
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
