import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import '../../config/app_assets.dart';
import '../../config/app_theme.dart';
import '../../models/admin_models.dart';
import '../../models/api_exception.dart';
import '../../models/dashboard_models.dart';
import '../../providers/admin_workspace_provider.dart';
import '../../utils/formatters.dart';
import '../../utils/keyboard_shortcuts.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/mm_feedback_states.dart';
import '../../widgets/pos_search_bar.dart';
import '../../widgets/status_badge.dart';

/// Responsive Admin Scheduled Jobs & Maintenance view matching Figma
/// `163:822` (Desktop 1440px) and `163:1438` (Mobile 390px).
///
/// Displays live scheduler overview counters, registered background jobs
/// (`GET /api/jobs/status`) with on-demand Expiry Check and Low-Stock Scan
/// maintenance controls, and searchable/filterable execution history.
class ScheduledJobsView extends StatefulWidget {
  final double areaWidth;
  final ValueChanged<String> onSuccessMessage;
  final ValueChanged<String> onErrorMessage;

  const ScheduledJobsView({
    super.key,
    required this.areaWidth,
    required this.onSuccessMessage,
    required this.onErrorMessage,
  });

  @override
  State<ScheduledJobsView> createState() => _ScheduledJobsViewState();
}

class _ScheduledJobsViewState extends State<ScheduledJobsView> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  AdminWorkspaceProvider? _observedProvider;
  VoidCallback? _unregisterShortcuts;
  bool _loadQueued = false;

  static const List<({String code, String label})> _statusFilters = [
    (code: 'ALL', label: 'All'),
    (code: 'success', label: 'Success'),
    (code: 'failed', label: 'Failed'),
    (code: 'running', label: 'Running'),
    (code: 'skipped', label: 'Skipped'),
  ];

  @override
  void initState() {
    super.initState();
    final initialQuery =
        context.read<AdminWorkspaceProvider?>()?.jobSearchQuery ?? '';
    if (initialQuery.isNotEmpty) {
      _searchController.text = initialQuery;
    }
    _scheduleLoad();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provider = context.read<AdminWorkspaceProvider?>();
    if (_observedProvider != provider) {
      _observedProvider?.removeListener(_handleProviderChanged);
      _observedProvider = provider;
      _observedProvider?.addListener(_handleProviderChanged);
      _syncSearchController(provider?.jobSearchQuery ?? '');
    }
    _scheduleLoad();
    _unregisterShortcuts?.call();
    _unregisterShortcuts = MmShortcutScope.maybeOf(context)?.register(
      MmWorkspaceShortcutRegistration(
        resolveSearchFocusNode: () => _searchFocusNode,
        onRefresh: () {
          final ws = context.read<AdminWorkspaceProvider?>();
          if (ws != null && !ws.isRunningJobAction) {
            unawaited(ws.refreshJobsStatus());
          }
        },
      ),
    );
  }

  void _handleProviderChanged() {
    if (!mounted) return;
    _syncSearchController(_observedProvider?.jobSearchQuery ?? '');
  }

  void _syncSearchController(String query) {
    if (_searchController.text != query &&
        (query.isEmpty || !_searchFocusNode.hasFocus)) {
      _searchController.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
  }

  void _scheduleLoad() {
    if (_loadQueued) return;
    final provider = context.read<AdminWorkspaceProvider?>();
    if (provider == null ||
        provider.hasLoadedJobs ||
        provider.isLoadingJobs ||
        provider.isRefreshingJobs ||
        provider.jobsError != null) {
      return;
    }
    _loadQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadQueued = false;
      if (!mounted) return;
      context.read<AdminWorkspaceProvider?>()?.ensureJobsStatusLoaded();
    });
  }

  @override
  void dispose() {
    _observedProvider?.removeListener(_handleProviderChanged);
    _unregisterShortcuts?.call();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _handleRunExpiryCheck() async {
    final provider = context.read<AdminWorkspaceProvider?>();
    if (provider == null || provider.isRunningJobAction) return;

    try {
      final result = await provider.runManualExpiryCheck();
      if (!mounted) return;
      if (provider.jobsError != null) {
        widget.onErrorMessage(
          'Expiry check complete, but scheduler status refresh failed. Tap Retry to reload.',
        );
      } else if (result.totalChanges == 0) {
        widget.onSuccessMessage('Expiry check complete — no new alerts.');
      } else {
        widget.onSuccessMessage(
          'Expiry check complete: ${result.expiredAlertsCreated} expired, '
          '${result.warningAlertsCreated} return-window alerts created, '
          '${result.alertsAutoResolved} auto-resolved.',
        );
      }
    } on ApiException catch (e) {
      if (!mounted || e.isSessionRevoked) return;
      widget.onErrorMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      widget.onErrorMessage('Unable to run expiry check. Please try again.');
    }
  }

  Future<void> _handleRunLowStockScan() async {
    final provider = context.read<AdminWorkspaceProvider?>();
    if (provider == null || provider.isRunningJobAction) return;

    try {
      final result = await provider.runManualLowStockScan();
      if (!mounted) return;
      if (provider.jobsError != null) {
        widget.onErrorMessage(
          'Low-stock scan complete, but scheduler status refresh failed. Tap Retry to reload.',
        );
      } else if (result.totalChanges == 0) {
        widget.onSuccessMessage(
          'Low-stock scan complete: ${result.medicinesChecked} medicines checked — no alert changes.',
        );
      } else {
        final alertWord = result.alertsCreated == 1 ? 'alert' : 'alerts';
        widget.onSuccessMessage(
          'Low-stock scan complete: ${result.medicinesChecked} medicines checked, '
          '${result.alertsCreated} $alertWord created, '
          '${result.alertsResolved} resolved.',
        );
      }
    } on ApiException catch (e) {
      if (!mounted || e.isSessionRevoked) return;
      widget.onErrorMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      widget.onErrorMessage('Unable to run low-stock scan. Please try again.');
    }
  }

  String _formatLatestRunHeadline(DateTime? dt, {required DateTime now}) {
    if (dt == null) return 'Not run yet';
    final local = dt.toLocal();
    final nowLocal = now.toLocal();
    final isToday = local.year == nowLocal.year &&
        local.month == nowLocal.month &&
        local.day == nowLocal.day;
    if (isToday) {
      return 'Today, ${MmFormatters.time24(local)}';
    }
    if (local.year != nowLocal.year) {
      return '${MmFormatters.dayMonthYear(local)}, ${MmFormatters.time24(local)}';
    }
    return '${MmFormatters.dayMonth(local)}, ${MmFormatters.time24(local)}';
  }

  StatusTone _toneForLogStatus(String status) {
    switch (status) {
      case 'success':
        return StatusTone.inStock;
      case 'failed':
        return StatusTone.expired;
      case 'running':
        return StatusTone.fefoBatch;
      case 'skipped':
        return StatusTone.lowStock;
      default:
        return StatusTone.fefoBatch;
    }
  }

  StatusTone _toneForTrigger(String triggerSource) {
    switch (triggerSource) {
      case 'cron':
        return StatusTone.fefoBatch;
      case 'manual':
        return StatusTone.inStock;
      case 'startup_catchup':
        return StatusTone.lowStock;
      default:
        return StatusTone.fefoBatch;
    }
  }

  Color _mobileTriggerColor(JobExecutionLogModel log) {
    if (log.isFailed) return MmColors.textDanger;
    if (log.isSkipped) return MmColors.textWarning;
    if (log.isRunning) return MmColors.textInfo;
    return MmColors.textBrand;
  }

  StatusTone _toneForJobStatus(RegisteredJobStatusModel job) {
    if (job.isRunning) return StatusTone.fefoBatch;
    if (job.isScheduled) return StatusTone.inStock;
    return StatusTone.lowStock;
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AdminWorkspaceProvider?>();
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final effectiveScale = textScale > 1.0 ? textScale : 1.0;
    final isCompact = widget.areaWidth < 760 * effectiveScale;
    final useTwoColCards = widget.areaWidth >= 960 * effectiveScale;
    final useTableLayout = widget.areaWidth >= 900 * effectiveScale;

    if (provider == null) {
      return const MmEmptyState(
        icon: Icons.schedule_outlined,
        title: 'Scheduled jobs unavailable',
        message:
            'Connect to the pharmacy server as an Administrator to view scheduled jobs.',
      );
    }

    if (provider.isLoadingJobs && !provider.hasLoadedJobs) {
      return const MmLoadingView(message: 'Loading scheduled jobs...');
    }

    if (provider.jobsError != null && provider.jobsReport == null) {
      return MmErrorState(
        title: 'Unable to load scheduled jobs',
        message: provider.jobsError!,
        onRetry: () => provider.refreshJobsStatus(),
      );
    }

    final report = provider.jobsReport ??
        const JobsObservabilityReportModel(
          activeCount: 0,
          anyRunning: false,
        );
    final filteredLogs = provider.filteredJobLogs;

    return Column(
      key: const Key('scheduled_jobs_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (provider.isRefreshingJobs) ...[
          const ClipRRect(
            borderRadius: BorderRadius.all(Radius.circular(MmRadius.full)),
            child: LinearProgressIndicator(
              minHeight: 2,
              color: MmColors.bgBrand,
              backgroundColor: MmColors.bgBrandSubtle,
            ),
          ),
          const SizedBox(height: MmSpacing.md),
        ],

        if (provider.jobsError != null && provider.jobsReport != null) ...[
          _buildInlineRefreshErrorBanner(
            provider: provider,
            message: provider.jobsError!,
            isCompact: isCompact,
          ),
          const SizedBox(height: MmSpacing.md),
        ],

        // Section 1: Scheduler Overview Strip
        if (isCompact)
          _buildMobileSummaryStrip(report)
        else
          _buildDesktopSummaryStrip(
            report,
            now: provider.currentTime,
            effectiveScale: effectiveScale,
          ),

        SizedBox(height: isCompact ? MmSpacing.md : MmSpacing.lg),

        // Section 2: Registered Jobs & Maintenance Engines
        _buildJobsAndMaintenanceSection(
          provider: provider,
          report: report,
          isCompact: isCompact,
          useTwoColCards: useTwoColCards,
        ),

        SizedBox(height: isCompact ? MmSpacing.lg : MmSpacing.lg),

        // Section 3: Job Execution History
        if (isCompact)
          _buildMobileHistorySection(
            provider: provider,
            report: report,
            filteredLogs: filteredLogs,
          )
        else
          _buildDesktopHistoryCard(
            provider: provider,
            report: report,
            filteredLogs: filteredLogs,
            useTableLayout: useTableLayout,
          ),
      ],
    );
  }

  Widget _buildInlineRefreshErrorBanner({
    required AdminWorkspaceProvider provider,
    required String message,
    required bool isCompact,
  }) {
    final retryDisabled =
        provider.isRunningJobAction || provider.isRefreshingJobs;
    final retryButton = MmButton(
      key: const Key('jobs_refresh_error_retry_button'),
      label: 'Retry',
      variant: MmButtonVariant.secondary,
      size: MmButtonSize.small,
      onPressed: retryDisabled ? null : () => provider.refreshJobsStatus(),
    );

    return Container(
      key: const Key('jobs_refresh_error_banner'),
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.lg,
        vertical: MmSpacing.md,
      ),
      decoration: BoxDecoration(
        color: MmColors.bgDangerSubtle,
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: Border.all(
          color: MmColors.borderDanger,
          width: MmElevation.strokeThin,
        ),
      ),
      child: isCompact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.error_outline_rounded,
                        size: 18,
                        color: MmColors.textDanger,
                      ),
                    ),
                    const SizedBox(width: MmSpacing.sm),
                    Expanded(
                      child: Text(
                        'Showing last loaded status — refresh failed: $message',
                        style: MmTypography.bodySmall.copyWith(
                          color: MmColors.textDanger,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: MmSpacing.sm),
                Align(
                  alignment: Alignment.centerRight,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: retryButton,
                  ),
                ),
              ],
            )
          : Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 18,
                  color: MmColors.textDanger,
                ),
                const SizedBox(width: MmSpacing.sm),
                Expanded(
                  child: Text(
                    'Showing last loaded status — refresh failed: $message',
                    style: MmTypography.bodySmall.copyWith(
                      color: MmColors.textDanger,
                    ),
                  ),
                ),
                const SizedBox(width: MmSpacing.md),
                retryButton,
              ],
            ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 1: Overview Summary Strips
  // ---------------------------------------------------------------------------

  Widget _buildDesktopSummaryStrip(
    JobsObservabilityReportModel report, {
    required DateTime now,
    required double effectiveScale,
  }) {
    final runningCount = report.runningJobCount;
    final totalLogs = report.recentLogs.length;
    final recentHeading = totalLogs > 0
        ? 'RECENT EXECUTIONS ($totalLogs)'
        : 'RECENT EXECUTIONS';
    final recentValue = totalLogs > 0
        ? '${report.succeededLogCount} / $totalLogs Succeeded'
        : 'No runs yet';
    final recentSubtitle = totalLogs > 0
        ? '${report.failedLogCount} failed · ${report.skippedLogCount} skipped'
        : 'Awaiting first execution';

    final cards = [
      _SchedulerSummaryCard(
        key: const Key('jobs_kpi_active_schedulers'),
        iconAsset: AppAssets.iconClock,
        iconBgColor: MmColors.bgBrandSubtle,
        iconColor: MmColors.iconBrand,
        label: 'ACTIVE SCHEDULERS',
        value: '${MmFormatters.twoDigitCount(report.activeCount)} Registered',
        subtitle: '$runningCount running now',
      ),
      _SchedulerSummaryCard(
        key: const Key('jobs_kpi_last_run'),
        iconAsset: AppAssets.iconCheckKpi,
        iconBgColor: MmColors.bgInfoSubtle,
        iconColor: MmColors.textInfo,
        label: 'LAST SCHEDULED RUN',
        value: _formatLatestRunHeadline(report.latestRunTime, now: now),
        subtitle: report.latestRunStatusLabel,
      ),
      _SchedulerSummaryCard(
        key: const Key('jobs_kpi_recent_executions'),
        iconAsset: AppAssets.iconAlertTriangle,
        iconBgColor: MmColors.bgWarningSubtle,
        iconColor: MmColors.textWarning,
        label: recentHeading,
        value: recentValue,
        subtitle: recentSubtitle,
      ),
    ];

    final singleRow = widget.areaWidth >= 900 * effectiveScale;
    if (singleRow) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(width: MmSpacing.lg),
            Expanded(child: cards[i]),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          if (i > 0) const SizedBox(height: MmSpacing.md),
          cards[i],
        ],
      ],
    );
  }

  Widget _buildMobileSummaryStrip(JobsObservabilityReportModel report) {
    final runningCount = report.runningJobCount;
    final schedulersValue = runningCount > 0
        ? '${MmFormatters.twoDigitCount(report.activeCount)} Active · $runningCount Running'
        : '${MmFormatters.twoDigitCount(report.activeCount)} Active';
    final totalLogs = report.recentLogs.length;
    final runsLabel = totalLogs > 0 ? 'LAST $totalLogs RUNS' : 'RECENT RUNS';
    final runsValue = totalLogs > 0
        ? '${report.succeededLogCount} OK · ${report.failedLogCount} Failed'
        : 'No runs yet';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _CompactMobileMetricTile(
            key: const Key('jobs_mobile_kpi_schedulers'),
            label: 'SCHEDULERS',
            value: schedulersValue,
            valueColor: MmColors.textBrand,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _CompactMobileMetricTile(
            key: const Key('jobs_mobile_kpi_runs'),
            label: runsLabel,
            value: runsValue,
            valueColor: MmColors.textPrimary,
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section 2: Registered Jobs & Maintenance Cards
  // ---------------------------------------------------------------------------

  Widget _buildJobsAndMaintenanceSection({
    required AdminWorkspaceProvider provider,
    required JobsObservabilityReportModel report,
    required bool isCompact,
    required bool useTwoColCards,
  }) {
    final cards = <Widget>[];
    final hasExpiryJob = report.jobs.any((job) => job.isExpiryJob);

    for (final job in report.jobs) {
      cards.add(
        _buildRegisteredJobCard(
          provider: provider,
          report: report,
          job: job,
          isCompact: isCompact,
        ),
      );
    }

    if (!hasExpiryJob) {
      cards.insert(
        0,
        _buildExpiryFallbackCard(
          provider: provider,
          isCompact: isCompact,
        ),
      );
    }

    cards.add(
      _buildLowStockEngineCard(
        provider: provider,
        isCompact: isCompact,
      ),
    );

    if (!useTwoColCards) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) SizedBox(height: isCompact ? MmSpacing.md : MmSpacing.lg),
            cards[i],
          ],
        ],
      );
    }

    // Pair cards in balanced 2-column rows on desktop
    final rows = <Widget>[];
    for (var i = 0; i < cards.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: MmSpacing.lg));
      final first = cards[i];
      final second = i + 1 < cards.length ? cards[i + 1] : null;
      if (second != null) {
        rows.add(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: first),
                const SizedBox(width: MmSpacing.lg),
                Expanded(child: second),
              ],
            ),
          ),
        );
      } else {
        rows.add(first);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  Widget _buildRegisteredJobCard({
    required AdminWorkspaceProvider provider,
    required JobsObservabilityReportModel report,
    required RegisteredJobStatusModel job,
    required bool isCompact,
  }) {
    final manualExpiry = job.isExpiryJob ? provider.lastManualExpiryRun : null;
    final latestMatchingLog = report.latestLogForJob(job.name);
    final logTime = latestMatchingLog?.effectiveTimestamp;
    final jobTime = job.lastRunTime;

    // Pair live job status and persisted execution log only when they describe
    // the same run. Otherwise pick whichever source is newer so timestamp,
    // duration, status, and output/error always belong to one execution.
    final isLogMatchingLiveJob = latestMatchingLog != null &&
        jobTime != null &&
        logTime != null &&
        !latestMatchingLog.isFailed &&
        latestMatchingLog.status == job.lastRunStatus &&
        logTime.difference(jobTime).abs() <= const Duration(seconds: 5);
    final logIsNewerThanJob = latestMatchingLog != null &&
        !isLogMatchingLiveJob &&
        (jobTime == null ||
            (logTime != null && logTime.isAfter(jobTime)) ||
            (latestMatchingLog.isFailed &&
                job.lastRunStatus == 'failed' &&
                logTime != null &&
                !logTime.isBefore(jobTime)));
    final latestServerTime = logIsNewerThanJob ? logTime : (jobTime ?? logTime);
    final useManualExpiry = manualExpiry != null &&
        (latestServerTime == null ||
            manualExpiry.completedAt.isAfter(latestServerTime));

    final lastRunText = useManualExpiry
        ? manualExpiry.formattedCompletedAt
        : logIsNewerThanJob
            ? latestMatchingLog.formattedEffectiveTimestamp
            : job.lastRunTime != null
                ? job.formattedLastRunTime
                : '—';

    final matchingDurationMs = (logIsNewerThanJob || isLogMatchingLiveJob)
        ? latestMatchingLog.durationMs
        : null;
    final durationText = useManualExpiry
        ? '${manualExpiry.durationMs} ms · Success'
        : matchingDurationMs != null
            ? '$matchingDurationMs ms · ${latestMatchingLog!.statusLabel}'
            : '—';

    final windowMonths = job.expiryWindowMonths;
    final metric3Label = windowMonths != null ? 'WINDOW' : 'STATUS';
    final metric3Value = windowMonths != null
        ? '$windowMonths ${windowMonths == 1 ? 'Month' : 'Months'}'
        : logIsNewerThanJob
            ? latestMatchingLog.statusLabel
            : job.formattedLastRunStatus;

    final desktopOutput = useManualExpiry
        ? 'Last output: ${manualExpiry.desktopSummary}'
        : logIsNewerThanJob
            ? 'Last output: ${latestMatchingLog.summaryOrError}'
            : (job.lastRunStats.isNotEmpty && job.lastRunStatus != 'failed')
                ? 'Last output: ${job.formattedStatsSummary}'
                : (isLogMatchingLiveJob
                    ? 'Last output: ${latestMatchingLog.summaryOrError}'
                    : 'No execution output recorded yet.');

    final compactMetaLine1 = useManualExpiry
        ? 'Last run: ${manualExpiry.formattedCompletedAt} (${manualExpiry.durationMs} ms)'
        : matchingDurationMs != null
            ? 'Last run: $lastRunText ($matchingDurationMs ms)'
            : 'Last run: $lastRunText';

    final compactMetaLine2 = useManualExpiry
        ? manualExpiry.compactSummary
        : logIsNewerThanJob
            ? latestMatchingLog.summaryOrError
            : (job.lastRunStats.isNotEmpty && job.lastRunStatus != 'failed')
                ? job.formattedStatsSummary
                : (isLogMatchingLiveJob
                    ? latestMatchingLog.summaryOrError
                    : 'No execution output recorded yet.');

    final canRunExpiry = job.isExpiryJob && provider.canTriggerManualSweeps;

    if (isCompact) {
      return _MobileJobActionCard(
        key: Key('jobs_card_${job.name}'),
        iconAsset: AppAssets.iconClock,
        iconBgColor: MmColors.bgBrandSubtle,
        iconColor: MmColors.iconBrand,
        title: job.displayTitle,
        subtitle: job.mobileScheduleLine,
        badgeLabel: job.compactStatusBadgeLabel,
        badgeTone: _toneForJobStatus(job),
        metaLine1: compactMetaLine1,
        metaLine2: compactMetaLine2,
        actionButton: canRunExpiry
            ? SizedBox(
                width: double.infinity,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: MmButton(
                    key: const Key('jobs_run_expiry_button'),
                    label: provider.isRunningExpiryCheck
                        ? 'Running Expiry Check...'
                        : 'Run Expiry Check',
                    leadingIconAsset: AppAssets.iconRefresh,
                    tintIcon: true,
                    variant: MmButtonVariant.primary,
                    size: MmButtonSize.medium,
                    isLoading: provider.isRunningExpiryCheck,
                    onPressed: provider.isRunningJobAction
                        ? null
                        : _handleRunExpiryCheck,
                  ),
                ),
              )
            : null,
      );
    }

    return _DesktopJobActionCard(
      key: Key('jobs_card_${job.name}'),
      iconAsset: AppAssets.iconClock,
      iconBgColor: MmColors.bgBrandSubtle,
      iconColor: MmColors.iconBrand,
      title: job.displayTitle,
      scheduleLine: job.desktopScheduleLine,
      badgeLabel: job.statusBadgeLabel,
      badgeTone: _toneForJobStatus(job),
      metric1Label: 'LAST RUN',
      metric1Value: lastRunText,
      metric1Mono: true,
      metric2Label: 'DURATION',
      metric2Value: durationText,
      metric3Label: metric3Label,
      metric3Value: metric3Value,
      outputLine: desktopOutput,
      footerNote: job.isExpiryJob
          ? (job.isScheduled
              ? 'Startup catch-up enabled · Scheduler concurrency locked'
              : 'Scheduler not registered · Manual sweep available')
          : 'Managed by background scheduler',
      actionButton: canRunExpiry
          ? MmButton(
              key: const Key('jobs_run_expiry_button'),
              label: provider.isRunningExpiryCheck
                  ? 'Running...'
                  : 'Run Expiry Check',
              leadingIconAsset: AppAssets.iconRefresh,
              tintIcon: true,
              variant: MmButtonVariant.primary,
              size: MmButtonSize.small,
              isLoading: provider.isRunningExpiryCheck,
              onPressed:
                  provider.isRunningJobAction ? null : _handleRunExpiryCheck,
            )
          : null,
    );
  }

  Widget _buildExpiryFallbackCard({
    required AdminWorkspaceProvider provider,
    required bool isCompact,
  }) {
    const fallbackJob = RegisteredJobStatusModel(
      name: 'expiryJob',
      isScheduled: false,
      cronExpression: 'Not registered',
    );
    return _buildRegisteredJobCard(
      provider: provider,
      report: provider.jobsReport ??
          const JobsObservabilityReportModel(activeCount: 0, anyRunning: false),
      job: fallbackJob,
      isCompact: isCompact,
    );
  }

  Widget _buildLowStockEngineCard({
    required AdminWorkspaceProvider provider,
    required bool isCompact,
  }) {
    final manual = provider.lastManualLowStockRun;
    final lastSweep = manual?.formattedCompletedAt ?? 'Ready';
    final coverage = manual?.medicinesChecked != null
        ? '${manual!.medicinesChecked} Medicines'
        : 'Active Catalog';
    final outputDesktop = manual != null
        ? 'Last sweep: ${manual.desktopSummary}'
        : 'Runs automatically on sales & batch receipts. Trigger a full catalog sweep anytime.';
    final compactLine1 = manual != null
        ? 'Last sweep: ${manual.formattedCompletedAt} (${manual.durationMs} ms)'
        : 'Trigger: Post-Sale + Batch Receipt';
    final compactLine2 = manual != null
        ? manual.compactSummary
        : 'Tap below to run a full catalog low-stock audit.';

    if (isCompact) {
      return _MobileJobActionCard(
        key: const Key('jobs_card_lowStockScan'),
        iconAsset: AppAssets.iconPackage,
        iconBgColor: MmColors.bgInfoSubtle,
        iconColor: MmColors.textInfo,
        title: 'Low-Stock Engine',
        subtitle: 'Post-Sale Trigger + Manual',
        badgeLabel: 'Active',
        badgeTone: StatusTone.fefoBatch,
        metaLine1: compactLine1,
        metaLine2: compactLine2,
        actionButton: provider.canTriggerManualSweeps
            ? SizedBox(
                width: double.infinity,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: MmButton(
                    key: const Key('jobs_run_low_stock_button'),
                    label: provider.isRunningLowStockScan
                        ? 'Scanning Low Stock...'
                        : 'Run Low-Stock Scan',
                    leadingIconAsset: AppAssets.iconRefresh,
                    tintIcon: true,
                    variant: MmButtonVariant.secondary,
                    size: MmButtonSize.medium,
                    isLoading: provider.isRunningLowStockScan,
                    onPressed: provider.isRunningJobAction
                        ? null
                        : _handleRunLowStockScan,
                  ),
                ),
              )
            : null,
      );
    }

    return _DesktopJobActionCard(
      key: const Key('jobs_card_lowStockScan'),
      iconAsset: AppAssets.iconPackage,
      iconBgColor: MmColors.bgInfoSubtle,
      iconColor: MmColors.textInfo,
      title: 'Low-Stock Threshold Engine',
      scheduleLine: 'lowStockScan · Post-Sale Trigger + Manual',
      badgeLabel: 'Trigger Active',
      badgeTone: StatusTone.fefoBatch,
      metric1Label: 'LAST SWEEP',
      metric1Value: lastSweep,
      metric1Mono: manual != null,
      metric2Label: 'COVERAGE',
      metric2Value: coverage,
      metric3Label: 'TRIGGER',
      metric3Value: 'Post-Sale + Manual',
      outputLine: outputDesktop,
      footerNote: 'Auto-runs on every sale & batch receipt',
      actionButton: provider.canTriggerManualSweeps
          ? MmButton(
              key: const Key('jobs_run_low_stock_button'),
              label: provider.isRunningLowStockScan
                  ? 'Scanning...'
                  : 'Run Low-Stock Scan',
              leadingIconAsset: AppAssets.iconRefresh,
              tintIcon: true,
              variant: MmButtonVariant.secondary,
              size: MmButtonSize.small,
              isLoading: provider.isRunningLowStockScan,
              onPressed:
                  provider.isRunningJobAction ? null : _handleRunLowStockScan,
            )
          : null,
    );
  }

  // ---------------------------------------------------------------------------
  // Section 3: Job Execution History (Desktop & Mobile)
  // ---------------------------------------------------------------------------

  Widget _buildDesktopHistoryCard({
    required AdminWorkspaceProvider provider,
    required JobsObservabilityReportModel report,
    required List<JobExecutionLogModel> filteredLogs,
    required bool useTableLayout,
  }) {
    final totalLogs = report.recentLogs.length;

    return Container(
      key: const Key('jobs_history_card'),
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
          // Header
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
                  Icons.dns_outlined,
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
                          'Job Execution History',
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
                      'Recent persisted scheduler executions (cron & startup catch-ups). On-demand sweeps update card telemetry for this session.',
                      style: MmTypography.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: MmSpacing.md),
              Text(
                'Showing ${filteredLogs.length} of $totalLogs runs',
                style: MmTypography.bodySmall.copyWith(
                  color: MmColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: MmSpacing.lg),

          // Toolbar: Search + Status Chips + Job Name Dropdown
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final singleRow = constraints.maxWidth >=
                  860 * (textScale > 1.0 ? textScale : 1.0);
              final search = PosSearchBar(
                key: const Key('jobs_search_bar'),
                placeholder: 'Search by job name, trigger, or summary...',
                width: null,
                controller: _searchController,
                focusNode: _searchFocusNode,
                showShortcutHint: widget.areaWidth >= 900,
                onChanged: provider.setJobSearchQuery,
              );
              final filters = Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final opt in _statusFilters)
                    _JobFilterChip(
                      key: Key('jobs_status_filter_${opt.code}'),
                      label: opt.label,
                      selected: provider.jobStatusFilter == opt.code,
                      onTap: () => provider.setJobStatusFilter(opt.code),
                    ),
                  const SizedBox(width: 4),
                  _buildJobNameDropdown(provider),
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
          const SizedBox(height: MmSpacing.lg),

          _buildHistoryContent(
            provider: provider,
            filteredLogs: filteredLogs,
            useTableLayout: useTableLayout,
          ),
        ],
      ),
    );
  }

  Widget _buildMobileHistorySection({
    required AdminWorkspaceProvider provider,
    required JobsObservabilityReportModel report,
    required List<JobExecutionLogModel> filteredLogs,
  }) {
    final totalLogs = report.recentLogs.length;

    return Column(
      key: const Key('jobs_mobile_history_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Execution History',
                style: MmTypography.headingH4,
              ),
            ),
            Text(
              '${filteredLogs.length} of $totalLogs runs',
              style: MmTypography.bodySmall.copyWith(
                color: MmColors.textMuted,
              ),
            ),
          ],
        ),
        const SizedBox(height: MmSpacing.md),
        PosSearchBar(
          key: const Key('jobs_search_bar'),
          placeholder: 'Search job runs...',
          width: null,
          controller: _searchController,
          focusNode: _searchFocusNode,
          showShortcutHint: false,
          onChanged: provider.setJobSearchQuery,
        ),
        const SizedBox(height: MmSpacing.md),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < _statusFilters.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                _JobFilterChip(
                  key: Key('jobs_status_filter_${_statusFilters[i].code}'),
                  label: _statusFilters[i].label,
                  selected: provider.jobStatusFilter == _statusFilters[i].code,
                  isMobileTouchTarget: true,
                  onTap: () =>
                      provider.setJobStatusFilter(_statusFilters[i].code),
                ),
              ],
              const SizedBox(width: MmSpacing.sm),
              _buildJobNameDropdown(provider, isMobileTouchTarget: true),
            ],
          ),
        ),
        const SizedBox(height: MmSpacing.md),
        _buildHistoryContent(
          provider: provider,
          filteredLogs: filteredLogs,
          useTableLayout: false,
        ),
      ],
    );
  }

  Widget _buildJobNameDropdown(
    AdminWorkspaceProvider provider, {
    bool isMobileTouchTarget = false,
  }) {
    final jobNames = provider.availableJobNames;
    final selected =
        provider.selectedJobNameFilter == 'ALL' ||
                jobNames.contains(provider.selectedJobNameFilter)
            ? provider.selectedJobNameFilter
            : 'ALL';

    return Semantics(
      label: 'Filter executions by job name',
      child: Container(
        height: isMobileTouchTarget ? 48 : 34,
        alignment: Alignment.center,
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
          child: DropdownButton<String>(
            key: const Key('jobs_name_filter_dropdown'),
            value: selected,
            isDense: !isMobileTouchTarget,
            style: MmTypography.labelMedium.copyWith(color: MmColors.textPrimary),
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: MmColors.textSecondary,
            ),
            items: [
              const DropdownMenuItem<String>(
                value: 'ALL',
                child: Text('All Jobs'),
              ),
              for (final name in jobNames)
                DropdownMenuItem<String>(
                  value: name,
                  child: Text(name),
                ),
            ],
            onChanged: (next) {
              if (next != null) {
                provider.setSelectedJobNameFilter(next);
              }
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHistoryContent({
    required AdminWorkspaceProvider provider,
    required List<JobExecutionLogModel> filteredLogs,
    required bool useTableLayout,
  }) {
    if (filteredLogs.isEmpty) {
      final hasFilter = provider.hasActiveJobFilters;
      return MmEmptyState(
        icon: Icons.history_rounded,
        title: hasFilter
            ? 'No job runs match your filters'
            : 'No job executions recorded yet',
        message: hasFilter
            ? 'Try clearing your search term or switching the status/job filter.'
            : 'Scheduled cron executions and startup catch-up runs will appear here automatically.',
        actionLabel: hasFilter ? 'Clear Filters' : null,
        onAction: hasFilter
            ? () {
                _searchController.clear();
                provider.clearJobFilters();
              }
            : null,
      );
    }

    if (!useTableLayout) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < filteredLogs.length; i++) ...[
            if (i > 0) const SizedBox(height: MmSpacing.md),
            _JobExecutionMobileCard(
              log: filteredLogs[i],
              statusTone: _toneForLogStatus(filteredLogs[i].status),
              triggerColor: _mobileTriggerColor(filteredLogs[i]),
            ),
          ],
        ],
      );
    }

    // Desktop 6-column table matching Figma 163:822 with horizontal-scroll safety
    return LayoutBuilder(
      builder: (context, constraints) {
        final tableWidth = math.max(constraints.maxWidth, 940.0);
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
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: tableWidth,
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
                            width: 146,
                            child: Text(
                              'STARTED AT',
                              style: MmTypography.labelSmall.copyWith(
                                color: MmColors.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(width: MmSpacing.md),
                          SizedBox(
                            width: 124,
                            child: Text(
                              'JOB NAME',
                              style: MmTypography.labelSmall.copyWith(
                                color: MmColors.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(width: MmSpacing.md),
                          SizedBox(
                            width: 138,
                            child: Text(
                              'TRIGGER',
                              style: MmTypography.labelSmall.copyWith(
                                color: MmColors.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(width: MmSpacing.md),
                          SizedBox(
                            width: 108,
                            child: Text(
                              'STATUS',
                              style: MmTypography.labelSmall.copyWith(
                                color: MmColors.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(width: MmSpacing.md),
                          SizedBox(
                            width: 78,
                            child: Text(
                              'DURATION',
                              style: MmTypography.labelSmall.copyWith(
                                color: MmColors.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(width: MmSpacing.md),
                          Expanded(
                            child: Text(
                              'SUMMARY / ERROR',
                              style: MmTypography.labelSmall.copyWith(
                                color: MmColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (var i = 0; i < filteredLogs.length; i++)
                      _JobExecutionTableRow(
                        log: filteredLogs[i],
                        triggerTone:
                            _toneForTrigger(filteredLogs[i].triggerSource),
                        statusTone: _toneForLogStatus(filteredLogs[i].status),
                        showBottomBorder: i < filteredLogs.length - 1,
                      ),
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

// =============================================================================
// Private Design-System Sub-Components
// =============================================================================

class _SchedulerSummaryCard extends StatelessWidget {
  final String iconAsset;
  final Color iconBgColor;
  final Color iconColor;
  final String label;
  final String value;
  final String subtitle;

  const _SchedulerSummaryCard({
    super.key,
    required this.iconAsset,
    required this.iconBgColor,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 18,
        vertical: MmSpacing.lg,
      ),
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        borderRadius: BorderRadius.circular(MmRadius.lg),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
        boxShadow: MmElevation.xs,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: iconBgColor,
              borderRadius: BorderRadius.circular(MmRadius.md),
            ),
            child: SvgPicture.asset(
              iconAsset,
              width: 20,
              height: 20,
              colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: MmTypography.labelSmall.copyWith(
                    color: MmColors.textSecondary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: MmTypography.headingH3,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: MmTypography.bodySmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactMobileMetricTile extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const _CompactMobileMetricTile({
    super.key,
    required this.label,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(MmSpacing.md),
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        borderRadius: BorderRadius.circular(MmRadius.md),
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
          Text(
            label,
            style: MmTypography.labelSmall.copyWith(
              color: MmColors.textMuted,
            ),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: MmSpacing.xs),
          Text(
            value,
            style: MmTypography.labelLarge.copyWith(
              color: valueColor,
              fontWeight: FontWeight.w600,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _DesktopJobActionCard extends StatelessWidget {
  final String iconAsset;
  final Color iconBgColor;
  final Color iconColor;
  final String title;
  final String scheduleLine;
  final String badgeLabel;
  final StatusTone badgeTone;
  final String metric1Label;
  final String metric1Value;
  final bool metric1Mono;
  final String metric2Label;
  final String metric2Value;
  final String metric3Label;
  final String metric3Value;
  final String outputLine;
  final String footerNote;
  final Widget? actionButton;

  const _DesktopJobActionCard({
    super.key,
    required this.iconAsset,
    required this.iconBgColor,
    required this.iconColor,
    required this.title,
    required this.scheduleLine,
    required this.badgeLabel,
    required this.badgeTone,
    required this.metric1Label,
    required this.metric1Value,
    required this.metric1Mono,
    required this.metric2Label,
    required this.metric2Value,
    required this.metric3Label,
    required this.metric3Value,
    required this.outputLine,
    required this.footerNote,
    this.actionButton,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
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
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: iconBgColor,
                      borderRadius: BorderRadius.circular(MmRadius.md),
                    ),
                    child: SvgPicture.asset(
                      iconAsset,
                      width: 18,
                      height: 18,
                      colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn),
                    ),
                  ),
                  const SizedBox(width: MmSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: MmTypography.headingH4,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          scheduleLine,
                          style: MmTypography.codeMono,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: MmSpacing.sm),
                  StatusBadge(
                    label: badgeLabel,
                    tone: badgeTone,
                    showDot: true,
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Telemetry Strip
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: MmSpacing.md,
                ),
                decoration: BoxDecoration(
                  color: MmColors.bgCanvas,
                  borderRadius: BorderRadius.circular(MmRadius.md),
                  border: Border.all(
                    color: MmColors.borderDefault,
                    width: MmElevation.strokeThin,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _TelemetryCell(
                        label: metric1Label,
                        value: metric1Value,
                        isMono: metric1Mono,
                      ),
                    ),
                    const SizedBox(width: MmSpacing.md),
                    Expanded(
                      child: _TelemetryCell(
                        label: metric2Label,
                        value: metric2Value,
                        isMono: false,
                      ),
                    ),
                    const SizedBox(width: MmSpacing.md),
                    Expanded(
                      child: _TelemetryCell(
                        label: metric3Label,
                        value: metric3Value,
                        isMono: false,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Output summary
              Text(
                outputLine,
                style: MmTypography.bodySmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),

          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 14),
              const Divider(height: 1, color: MmColors.borderDefault),
              const SizedBox(height: 14),

              // Footer
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      footerNote,
                      style: MmTypography.bodySmall.copyWith(
                        color: MmColors.textMuted,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (actionButton != null) ...[
                    const SizedBox(width: MmSpacing.md),
                    actionButton!,
                  ],
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TelemetryCell extends StatelessWidget {
  final String label;
  final String value;
  final bool isMono;

  const _TelemetryCell({
    required this.label,
    required this.value,
    required this.isMono,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: MmTypography.labelSmall.copyWith(
            color: MmColors.textMuted,
          ),
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: MmSpacing.xs),
        Text(
          value,
          style: (isMono ? MmTypography.codeMono : MmTypography.labelMedium)
              .copyWith(color: MmColors.textPrimary),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class _MobileJobActionCard extends StatelessWidget {
  final String iconAsset;
  final Color iconBgColor;
  final Color iconColor;
  final String title;
  final String subtitle;
  final String badgeLabel;
  final StatusTone badgeTone;
  final String metaLine1;
  final String metaLine2;
  final Widget? actionButton;

  const _MobileJobActionCard({
    super.key,
    required this.iconAsset,
    required this.iconBgColor,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.badgeLabel,
    required this.badgeTone,
    required this.metaLine1,
    required this.metaLine2,
    this.actionButton,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(MmSpacing.lg),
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: iconBgColor,
                  borderRadius: BorderRadius.circular(MmRadius.md),
                ),
                child: SvgPicture.asset(
                  iconAsset,
                  width: 18,
                  height: 18,
                  colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: MmTypography.headingH4,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: MmTypography.codeMono.copyWith(fontSize: 12),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: MmSpacing.sm),
              StatusBadge(
                label: badgeLabel,
                tone: badgeTone,
                showDot: true,
              ),
            ],
          ),
          const SizedBox(height: MmSpacing.md),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: MmSpacing.md,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: MmColors.bgCanvas,
              borderRadius: BorderRadius.circular(MmRadius.md),
              border: Border.all(
                color: MmColors.borderDefault,
                width: MmElevation.strokeThin,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  metaLine1,
                  style: MmTypography.codeMono.copyWith(
                    color: MmColors.textPrimary,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: MmSpacing.xs),
                Text(
                  metaLine2,
                  style: MmTypography.bodySmall,
                ),
              ],
            ),
          ),
          if (actionButton != null) ...[
            const SizedBox(height: MmSpacing.md),
            actionButton!,
          ],
        ],
      ),
    );
  }
}

class _JobFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final bool isMobileTouchTarget;
  final VoidCallback onTap;

  const _JobFilterChip({
    super.key,
    required this.label,
    required this.selected,
    this.isMobileTouchTarget = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pill = Container(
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
    );

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(MmRadius.full),
          child: isMobileTouchTarget
              ? ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Center(widthFactor: 1.0, child: pill),
                )
              : pill,
        ),
      ),
    );
  }
}

class _JobExecutionTableRow extends StatelessWidget {
  final JobExecutionLogModel log;
  final StatusTone triggerTone;
  final StatusTone statusTone;
  final bool showBottomBorder;

  const _JobExecutionTableRow({
    required this.log,
    required this.triggerTone,
    required this.statusTone,
    required this.showBottomBorder,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: Key('jobs_row_${log.id}'),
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
            width: 146,
            child: Text(
              log.formattedStartedAt,
              style: MmTypography.codeMono,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: MmSpacing.md),
          SizedBox(
            width: 124,
            child: Text(
              log.jobName.isNotEmpty ? log.jobName : '—',
              style: MmTypography.codeMono.copyWith(
                color: MmColors.textPrimary,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: MmSpacing.md),
          SizedBox(
            width: 138,
            child: Align(
              alignment: Alignment.centerLeft,
              child: StatusBadge(
                label: log.triggerLabel,
                tone: triggerTone,
                showDot: false,
              ),
            ),
          ),
          const SizedBox(width: MmSpacing.md),
          SizedBox(
            width: 108,
            child: Align(
              alignment: Alignment.centerLeft,
              child: StatusBadge(
                label: log.statusLabel,
                tone: statusTone,
                showDot: true,
              ),
            ),
          ),
          const SizedBox(width: MmSpacing.md),
          SizedBox(
            width: 78,
            child: Text(
              log.formattedDuration,
              style: MmTypography.codeMono,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: MmSpacing.md),
          Expanded(
            child: Text(
              log.summaryOrError,
              style: MmTypography.bodySmall.copyWith(
                color: log.isFailed
                    ? MmColors.textDanger
                    : MmColors.textSecondary,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _JobExecutionMobileCard extends StatelessWidget {
  final JobExecutionLogModel log;
  final StatusTone statusTone;
  final Color triggerColor;

  const _JobExecutionMobileCard({
    required this.log,
    required this.statusTone,
    required this.triggerColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: Key('jobs_mobile_card_${log.id}'),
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
                StatusBadge(
                  label: log.statusLabel,
                  tone: statusTone,
                  showDot: true,
                ),
                Text(
                  log.formattedStartedAt,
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
                log.jobName.isNotEmpty ? log.jobName : '—',
                style: MmTypography.codeMono.copyWith(
                  color: MmColors.textPrimary,
                ),
              ),
              Text(
                '·',
                style: MmTypography.bodySmall.copyWith(
                  color: MmColors.textMuted,
                ),
              ),
              Text(
                log.triggerLabel,
                style: MmTypography.labelMedium.copyWith(
                  color: triggerColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            log.summaryOrError,
            style: MmTypography.bodySmall.copyWith(
              color:
                  log.isFailed ? MmColors.textDanger : MmColors.textSecondary,
            ),
          ),
          const SizedBox(height: MmSpacing.sm),
          Text(
            'Duration: ${log.formattedDuration}',
            style: MmTypography.codeMono.copyWith(
              color: MmColors.textMuted,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}
