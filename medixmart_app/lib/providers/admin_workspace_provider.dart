import 'package:flutter/foundation.dart';
import '../models/admin_models.dart';
import '../models/alert_model.dart';
import '../models/api_exception.dart';
import '../services/admin_settings_service.dart';
import '../services/alert_service.dart';

/// State provider for the upgraded Administration Workspace (`89:2`), managing
/// active tab selection, Pharmacy Configuration (`/api/admin/settings`),
/// Read-Only Audit Logs (`/api/admin/audit-logs`), and Scheduled Jobs &
/// Maintenance (`/api/jobs/status`, `/api/alerts/generate-*`).
class AdminWorkspaceProvider extends ChangeNotifier {
  static const List<int> allowedAuditLimits = [25, 50, 100];

  final AdminSettingsService _service;
  final AlertService? _alertService;
  final VoidCallback? _onAlertEngineCompleted;
  final DateTime Function() _clock;

  AdminWorkspaceTab _activeTab = AdminWorkspaceTab.staffAndSecurity;

  // Pharmacy settings state
  PharmacySettingsModel? _settings;
  bool _isLoadingSettings = false;
  bool _isRefreshingSettings = false;
  bool _isSavingSettings = false;
  bool _hasLoadedSettings = false;
  String? _settingsError;

  // Audit logs state
  List<AdminAuditLogModel> _auditLogs = const [];
  bool _isLoadingAuditLogs = false;
  bool _isRefreshingAuditLogs = false;
  bool _hasLoadedAuditLogs = false;
  bool _auditLogsStale = false;
  String? _auditLogsError;
  int _auditLimit = 25;
  String _actionFilter = 'ALL';
  String _auditSearchQuery = '';

  // Scheduled jobs & maintenance state
  JobsObservabilityReportModel? _jobsReport;
  bool _isLoadingJobs = false;
  bool _isRefreshingJobs = false;
  bool _hasLoadedJobs = false;
  String? _jobsError;
  String _jobStatusFilter = 'ALL';
  String _selectedJobNameFilter = 'ALL';
  String _jobSearchQuery = '';
  bool _isRunningExpiryCheck = false;
  bool _isRunningLowStockScan = false;
  ManualSweepSnapshot? _lastManualExpiryRun;
  ManualSweepSnapshot? _lastManualLowStockRun;

  int _settingsSeq = 0;
  int _auditSeq = 0;
  int _jobsSeq = 0;
  int _resetEpoch = 0;
  bool _isDisposed = false;

  AdminWorkspaceProvider({
    required AdminSettingsService service,
    AlertService? alertService,
    VoidCallback? onAlertEngineCompleted,
    DateTime Function()? clock,
  })  : _service = service,
        _alertService = alertService,
        _onAlertEngineCompleted = onAlertEngineCompleted,
        _clock = clock ?? DateTime.now;

  AdminWorkspaceTab get activeTab => _activeTab;

  PharmacySettingsModel? get settings => _settings;
  bool get isLoadingSettings => _isLoadingSettings;
  bool get isRefreshingSettings => _isRefreshingSettings;
  bool get isSavingSettings => _isSavingSettings;
  bool get hasLoadedSettings => _hasLoadedSettings;
  String? get settingsError => _settingsError;

  List<AdminAuditLogModel> get auditLogs => _auditLogs;
  bool get isLoadingAuditLogs => _isLoadingAuditLogs;
  bool get isRefreshingAuditLogs => _isRefreshingAuditLogs;
  bool get hasLoadedAuditLogs => _hasLoadedAuditLogs;
  String? get auditLogsError => _auditLogsError;
  int get auditLimit => _auditLimit;
  String get actionFilter => _actionFilter;
  String get auditSearchQuery => _auditSearchQuery;

  // Scheduled jobs getters
  JobsObservabilityReportModel? get jobsReport => _jobsReport;
  bool get isLoadingJobs => _isLoadingJobs;
  bool get isRefreshingJobs => _isRefreshingJobs;
  bool get hasLoadedJobs => _hasLoadedJobs;
  String? get jobsError => _jobsError;
  String get jobStatusFilter => _jobStatusFilter;
  String get selectedJobNameFilter => _selectedJobNameFilter;
  String get jobSearchQuery => _jobSearchQuery;
  bool get isRunningExpiryCheck => _isRunningExpiryCheck;
  bool get isRunningLowStockScan => _isRunningLowStockScan;
  bool get isRunningJobAction =>
      _isRunningExpiryCheck || _isRunningLowStockScan;
  ManualSweepSnapshot? get lastManualExpiryRun => _lastManualExpiryRun;
  ManualSweepSnapshot? get lastManualLowStockRun => _lastManualLowStockRun;
  bool get canTriggerManualSweeps => _alertService != null;
  DateTime get currentTime => _clock();

  void _safeNotify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  List<String> get availableJobNames =>
      _jobsReport?.distinctJobNames ?? const [];

  bool get hasActiveJobFilters =>
      _jobStatusFilter != 'ALL' ||
      _selectedJobNameFilter != 'ALL' ||
      _jobSearchQuery.trim().isNotEmpty;

  List<JobExecutionLogModel> get filteredJobLogs {
    final logs = _jobsReport?.recentLogs ?? const <JobExecutionLogModel>[];
    final query = _jobSearchQuery.trim().toLowerCase();
    return logs.where((log) {
      if (_jobStatusFilter != 'ALL' && log.status != _jobStatusFilter) {
        return false;
      }
      if (_selectedJobNameFilter != 'ALL' &&
          log.jobName != _selectedJobNameFilter) {
        return false;
      }
      if (query.isEmpty) return true;
      return log.jobName.toLowerCase().contains(query) ||
          log.triggerSource.toLowerCase().contains(query) ||
          log.triggerLabel.toLowerCase().contains(query) ||
          log.status.toLowerCase().contains(query) ||
          log.statusLabel.toLowerCase().contains(query) ||
          log.summaryOrError.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  List<AdminAuditLogModel> get filteredAuditLogs {
    final query = _auditSearchQuery.trim().toLowerCase();
    return _auditLogs.where((log) {
      if (_actionFilter != 'ALL' && log.action != _actionFilter) {
        return false;
      }
      if (query.isEmpty) return true;
      return log.actorUsername.toLowerCase().contains(query) ||
          log.action.toLowerCase().contains(query) ||
          log.targetLabel.toLowerCase().contains(query) ||
          log.detailsSummary.toLowerCase().contains(query) ||
          log.ipAddress.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  void setActiveTab(AdminWorkspaceTab tab) {
    if (_activeTab == tab) return;
    _activeTab = tab;
    notifyListeners();
  }

  Future<void> ensureSettingsLoaded() async {
    if (_hasLoadedSettings || _isLoadingSettings || _isSavingSettings) return;
    await _loadSettings(initial: true);
  }

  Future<void> refreshSettings() async {
    if (_isSavingSettings) return;
    await _loadSettings(initial: !_hasLoadedSettings);
  }

  Future<void> _loadSettings({required bool initial}) async {
    if (_isSavingSettings) return;
    final seq = ++_settingsSeq;
    final epoch = _resetEpoch;

    if (initial) {
      _isLoadingSettings = true;
    } else {
      _isRefreshingSettings = true;
    }
    _settingsError = null;
    notifyListeners();

    try {
      final fetched = await _service.fetchSettings();
      if (epoch != _resetEpoch || seq != _settingsSeq) return;
      _settings = fetched;
      _hasLoadedSettings = true;
      _settingsError = null;
    } on ApiException catch (e) {
      if (epoch != _resetEpoch || seq != _settingsSeq) return;
      _settingsError = e.message;
    } catch (_) {
      if (epoch != _resetEpoch || seq != _settingsSeq) return;
      _settingsError = 'Unable to load pharmacy settings. Please try again.';
    } finally {
      if (epoch == _resetEpoch && seq == _settingsSeq) {
        _isLoadingSettings = false;
        _isRefreshingSettings = false;
        notifyListeners();
      }
    }
  }

  Future<PharmacySettingsUpdateResult?> saveSettings(
    PharmacySettingsModel updated,
  ) async {
    if (_isSavingSettings) return null;
    final epoch = _resetEpoch;
    _isSavingSettings = true;
    _settingsError = null;
    notifyListeners();

    try {
      final result = await _service.updateSettings(updated);
      if (epoch != _resetEpoch) return null;
      _settingsSeq++;
      _isLoadingSettings = false;
      _isRefreshingSettings = false;
      _settings = result.settings;
      _hasLoadedSettings = true;
      _settingsError = null;
      _auditLogsStale = true;
      return result;
    } finally {
      if (epoch == _resetEpoch) {
        _isSavingSettings = false;
        notifyListeners();
      }
    }
  }

  /// Marks cached audit logs stale after an administrative mutation (user
  /// create/edit/disable or settings update) so switching to Audit Logs
  /// fetches the newly recorded entry immediately.
  void markAuditLogsStale() {
    _auditLogsStale = true;
  }

  Future<void> ensureAuditLogsLoaded() async {
    if (_isLoadingAuditLogs || _isRefreshingAuditLogs) return;
    if (!_hasLoadedAuditLogs) {
      await _loadAuditLogs(initial: true);
    } else if (_auditLogsStale) {
      await _loadAuditLogs(initial: false);
    }
  }

  Future<void> refreshAuditLogs() async {
    await _loadAuditLogs(initial: !_hasLoadedAuditLogs);
  }

  Future<void> setAuditLimit(int limit) async {
    final normalized = limit.clamp(1, 100);
    if (_auditLimit == normalized && _hasLoadedAuditLogs) return;
    _auditLimit = normalized;
    notifyListeners();
    await _loadAuditLogs(initial: !_hasLoadedAuditLogs);
  }

  void setActionFilter(String action) {
    if (_actionFilter == action) return;
    _actionFilter = action;
    notifyListeners();
  }

  void setAuditSearchQuery(String query) {
    if (_auditSearchQuery == query) return;
    _auditSearchQuery = query;
    notifyListeners();
  }

  Future<void> _loadAuditLogs({required bool initial}) async {
    final seq = ++_auditSeq;
    final epoch = _resetEpoch;

    if (initial) {
      _isLoadingAuditLogs = true;
    } else {
      _isRefreshingAuditLogs = true;
    }
    _auditLogsError = null;
    notifyListeners();

    try {
      final fetched = await _service.fetchAuditLogs(limit: _auditLimit);
      if (epoch != _resetEpoch || seq != _auditSeq) return;
      _auditLogs = List.unmodifiable(fetched);
      _hasLoadedAuditLogs = true;
      _auditLogsStale = false;
      _auditLogsError = null;
    } on ApiException catch (e) {
      if (epoch != _resetEpoch || seq != _auditSeq) return;
      _auditLogsError = e.message;
    } catch (_) {
      if (epoch != _resetEpoch || seq != _auditSeq) return;
      _auditLogsError = 'Unable to load audit logs. Please try again.';
    } finally {
      if (epoch == _resetEpoch && seq == _auditSeq) {
        _isLoadingAuditLogs = false;
        _isRefreshingAuditLogs = false;
        notifyListeners();
      }
    }
  }

  // --- Scheduled Jobs & Maintenance ---

  Future<void> ensureJobsStatusLoaded() async {
    if (_hasLoadedJobs || _isLoadingJobs || _isRefreshingJobs) return;
    await _loadJobsStatus(initial: true);
  }

  Future<void> refreshJobsStatus() async {
    if (isRunningJobAction) return;
    await _loadJobsStatus(initial: !_hasLoadedJobs);
  }

  void setJobStatusFilter(String status) {
    if (_jobStatusFilter == status) return;
    _jobStatusFilter = status;
    notifyListeners();
  }

  void setSelectedJobNameFilter(String jobName) {
    if (_selectedJobNameFilter == jobName) return;
    _selectedJobNameFilter = jobName;
    notifyListeners();
  }

  void setJobSearchQuery(String query) {
    if (_jobSearchQuery == query) return;
    _jobSearchQuery = query;
    notifyListeners();
  }

  void clearJobFilters() {
    if (!hasActiveJobFilters) return;
    _jobStatusFilter = 'ALL';
    _selectedJobNameFilter = 'ALL';
    _jobSearchQuery = '';
    notifyListeners();
  }

  Future<void> _loadJobsStatus({required bool initial}) async {
    final seq = ++_jobsSeq;
    final epoch = _resetEpoch;

    if (initial) {
      _isLoadingJobs = true;
    } else {
      _isRefreshingJobs = true;
    }
    _jobsError = null;
    _safeNotify();

    try {
      final report = await _service.fetchJobsStatus();
      if (epoch != _resetEpoch || seq != _jobsSeq || _isDisposed) return;
      _jobsReport = report;
      _hasLoadedJobs = true;
      _jobsError = null;
      if (_lastManualExpiryRun != null) {
        final serverExpiryTime = report.latestTimestampForJob('expiryJob');
        if (serverExpiryTime != null &&
            !_lastManualExpiryRun!.completedAt.isAfter(serverExpiryTime)) {
          _lastManualExpiryRun = null;
        }
      }
      if (_selectedJobNameFilter != 'ALL' &&
          !report.distinctJobNames.contains(_selectedJobNameFilter)) {
        _selectedJobNameFilter = 'ALL';
      }
    } on ApiException catch (e) {
      if (epoch != _resetEpoch || seq != _jobsSeq || _isDisposed) return;
      _jobsError = e.message;
    } catch (_) {
      if (epoch != _resetEpoch || seq != _jobsSeq || _isDisposed) return;
      _jobsError = 'Unable to load scheduled jobs status. Please try again.';
    } finally {
      if (epoch == _resetEpoch && seq == _jobsSeq && !_isDisposed) {
        _isLoadingJobs = false;
        _isRefreshingJobs = false;
        _safeNotify();
      }
    }
  }

  /// Triggers `POST /api/alerts/generate-expiry`, updates local telemetry, and
  /// refreshes scheduler status & alert/dashboard summaries.
  Future<ExpiryCheckResult> runManualExpiryCheck({int? monthsAhead}) async {
    final alertService = _alertService;
    if (alertService == null) {
      throw const ApiException(
        code: 'SERVICE_UNAVAILABLE',
        message: 'Alert service is not connected.',
        statusCode: 503,
      );
    }
    if (isRunningJobAction) {
      throw const ApiException(
        code: 'JOB_ACTION_IN_PROGRESS',
        message: 'Another maintenance scan is already running.',
        statusCode: 409,
      );
    }

    final epoch = _resetEpoch;
    final stopwatch = Stopwatch()..start();
    _isRunningExpiryCheck = true;
    _safeNotify();

    try {
      final result = await alertService.runExpiryCheck(
        monthsAhead: monthsAhead,
      );
      stopwatch.stop();
      if (epoch != _resetEpoch || _isDisposed) return result;

      _lastManualExpiryRun = ManualSweepSnapshot(
        completedAt: _clock(),
        durationMs: stopwatch.elapsedMilliseconds,
        desktopSummary:
            '${result.expiredAlertsCreated} expired · ${result.warningAlertsCreated} return-window warnings · ${result.alertsAutoResolved} auto-resolved',
        compactSummary:
            '${result.expiredAlertsCreated} expired · ${result.warningAlertsCreated} warnings · ${result.alertsAutoResolved} auto-resolved',
      );
      _onAlertEngineCompleted?.call();
      await _loadJobsStatus(initial: false);
      return result;
    } finally {
      if (epoch == _resetEpoch && !_isDisposed) {
        _isRunningExpiryCheck = false;
        _safeNotify();
      }
    }
  }

  /// Triggers `POST /api/alerts/generate-low-stock`, updates local sweep
  /// telemetry, and refreshes scheduler status & alert/dashboard summaries.
  Future<LowStockScanResult> runManualLowStockScan() async {
    final alertService = _alertService;
    if (alertService == null) {
      throw const ApiException(
        code: 'SERVICE_UNAVAILABLE',
        message: 'Alert service is not connected.',
        statusCode: 503,
      );
    }
    if (isRunningJobAction) {
      throw const ApiException(
        code: 'JOB_ACTION_IN_PROGRESS',
        message: 'Another maintenance scan is already running.',
        statusCode: 409,
      );
    }

    final epoch = _resetEpoch;
    final stopwatch = Stopwatch()..start();
    _isRunningLowStockScan = true;
    _safeNotify();

    try {
      final result = await alertService.runLowStockScan();
      stopwatch.stop();
      if (epoch != _resetEpoch || _isDisposed) return result;

      final alertWord = result.alertsCreated == 1 ? 'alert' : 'alerts';
      _lastManualLowStockRun = ManualSweepSnapshot(
        completedAt: _clock(),
        durationMs: stopwatch.elapsedMilliseconds,
        medicinesChecked: result.medicinesChecked,
        desktopSummary:
            '${result.medicinesChecked} medicines checked · ${result.alertsCreated} $alertWord created · ${result.alertsResolved} auto-resolved',
        compactSummary:
            '${result.medicinesChecked} medicines checked · ${result.alertsCreated} created · ${result.alertsResolved} resolved',
      );
      _onAlertEngineCompleted?.call();
      await _loadJobsStatus(initial: false);
      return result;
    } finally {
      if (epoch == _resetEpoch && !_isDisposed) {
        _isRunningLowStockScan = false;
        _safeNotify();
      }
    }
  }

  void reset() {
    _resetEpoch++;
    _settingsSeq++;
    _auditSeq++;
    _jobsSeq++;
    _activeTab = AdminWorkspaceTab.staffAndSecurity;
    _settings = null;
    _isLoadingSettings = false;
    _isRefreshingSettings = false;
    _isSavingSettings = false;
    _hasLoadedSettings = false;
    _settingsError = null;
    _auditLogs = const [];
    _isLoadingAuditLogs = false;
    _isRefreshingAuditLogs = false;
    _hasLoadedAuditLogs = false;
    _auditLogsStale = false;
    _auditLogsError = null;
    _auditLimit = 25;
    _actionFilter = 'ALL';
    _auditSearchQuery = '';
    _jobsReport = null;
    _isLoadingJobs = false;
    _isRefreshingJobs = false;
    _hasLoadedJobs = false;
    _jobsError = null;
    _jobStatusFilter = 'ALL';
    _selectedJobNameFilter = 'ALL';
    _jobSearchQuery = '';
    _isRunningExpiryCheck = false;
    _isRunningLowStockScan = false;
    _lastManualExpiryRun = null;
    _lastManualLowStockRun = null;
    _safeNotify();
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
