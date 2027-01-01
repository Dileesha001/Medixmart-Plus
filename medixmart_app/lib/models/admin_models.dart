/// Top-level workspace tabs inside the Administration screen (`89:2`).
enum AdminWorkspaceTab {
  staffAndSecurity,
  settings,
  auditLogs,
  scheduledJobs,
}

/// Immutable pharmacy configuration returned by `GET /api/admin/settings` and
/// updated via `PUT /api/admin/settings`.
class PharmacySettingsModel {
  final int id;
  final String pharmacyName;
  final String pharmacyAddress;
  final String pharmacyPhone;
  final String pharmacyEmail;
  final String licenseNumber;
  final int defaultReorderLevel;
  final int expiryAlertMonths;
  final String currencyCode;
  final int? updatedBy;
  final DateTime? updatedAt;

  const PharmacySettingsModel({
    this.id = 1,
    required this.pharmacyName,
    this.pharmacyAddress = '',
    this.pharmacyPhone = '',
    this.pharmacyEmail = '',
    this.licenseNumber = '',
    this.defaultReorderLevel = 10,
    this.expiryAlertMonths = 7,
    this.currencyCode = 'LKR',
    this.updatedBy,
    this.updatedAt,
  });

  static int _parseInt(Object? raw, {required int fallback}) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
    return fallback;
  }

  static int? _parseNullableInt(Object? raw) {
    if (raw == null) return null;
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim());
    return null;
  }

  static DateTime? _parseDate(Object? raw) {
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim());
    }
    return null;
  }

  factory PharmacySettingsModel.fromJson(Map<String, dynamic> json) {
    return PharmacySettingsModel(
      id: _parseInt(json['id'], fallback: 1),
      pharmacyName: (json['pharmacy_name'] as String? ?? '').trim(),
      pharmacyAddress: (json['pharmacy_address'] as String? ?? '').trim(),
      pharmacyPhone: (json['pharmacy_phone'] as String? ?? '').trim(),
      pharmacyEmail: (json['pharmacy_email'] as String? ?? '').trim(),
      licenseNumber: (json['license_number'] as String? ?? '').trim(),
      defaultReorderLevel:
          _parseInt(json['default_reorder_level'], fallback: 10),
      expiryAlertMonths: _parseInt(json['expiry_alert_months'], fallback: 7),
      currencyCode: (json['currency_code'] as String? ?? 'LKR').trim(),
      updatedBy: _parseNullableInt(json['updated_by']),
      updatedAt: _parseDate(json['updated_at']),
    );
  }

  Map<String, dynamic> toUpdateJson() {
    return {
      'pharmacy_name': pharmacyName.trim(),
      'pharmacy_address': pharmacyAddress.trim(),
      'pharmacy_phone': pharmacyPhone.trim(),
      'pharmacy_email': pharmacyEmail.trim(),
      'license_number': licenseNumber.trim(),
      'default_reorder_level': defaultReorderLevel,
      'expiry_alert_months': expiryAlertMonths,
      'currency_code':
          currencyCode.trim().isEmpty ? 'LKR' : currencyCode.trim().toUpperCase(),
    };
  }

  PharmacySettingsModel copyWith({
    int? id,
    String? pharmacyName,
    String? pharmacyAddress,
    String? pharmacyPhone,
    String? pharmacyEmail,
    String? licenseNumber,
    int? defaultReorderLevel,
    int? expiryAlertMonths,
    String? currencyCode,
    int? updatedBy,
    DateTime? updatedAt,
  }) {
    return PharmacySettingsModel(
      id: id ?? this.id,
      pharmacyName: pharmacyName ?? this.pharmacyName,
      pharmacyAddress: pharmacyAddress ?? this.pharmacyAddress,
      pharmacyPhone: pharmacyPhone ?? this.pharmacyPhone,
      pharmacyEmail: pharmacyEmail ?? this.pharmacyEmail,
      licenseNumber: licenseNumber ?? this.licenseNumber,
      defaultReorderLevel: defaultReorderLevel ?? this.defaultReorderLevel,
      expiryAlertMonths: expiryAlertMonths ?? this.expiryAlertMonths,
      currencyCode: currencyCode ?? this.currencyCode,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PharmacySettingsModel &&
        other.pharmacyName == pharmacyName &&
        other.pharmacyAddress == pharmacyAddress &&
        other.pharmacyPhone == pharmacyPhone &&
        other.pharmacyEmail == pharmacyEmail &&
        other.licenseNumber == licenseNumber &&
        other.defaultReorderLevel == defaultReorderLevel &&
        other.expiryAlertMonths == expiryAlertMonths &&
        other.currencyCode == currencyCode;
  }

  @override
  int get hashCode => Object.hash(
        pharmacyName,
        pharmacyAddress,
        pharmacyPhone,
        pharmacyEmail,
        licenseNumber,
        defaultReorderLevel,
        expiryAlertMonths,
        currencyCode,
      );
}

/// Response wrapper returned by `PUT /api/admin/settings`.
class PharmacySettingsUpdateResult {
  final String message;
  final PharmacySettingsModel settings;

  const PharmacySettingsUpdateResult({
    required this.message,
    required this.settings,
  });

  factory PharmacySettingsUpdateResult.fromJson(Map<String, dynamic> json) {
    return PharmacySettingsUpdateResult(
      message: json['message'] as String? ??
          'Pharmacy settings updated successfully.',
      settings: PharmacySettingsModel.fromJson(
        (json['settings'] as Map<String, dynamic>?) ?? const {},
      ),
    );
  }
}

/// Immutable read-only administrative audit record from
/// `GET /api/admin/audit-logs`.
class AdminAuditLogModel {
  final int id;
  final int? actorUserId;
  final String actorUsername;
  final String action;
  final String targetType;
  final int? targetId;
  final Map<String, dynamic> details;
  final String ipAddress;
  final DateTime? createdAt;

  const AdminAuditLogModel({
    required this.id,
    this.actorUserId,
    required this.actorUsername,
    required this.action,
    required this.targetType,
    this.targetId,
    this.details = const {},
    this.ipAddress = '',
    this.createdAt,
  });

  static int _parseInt(Object? raw, {int fallback = 0}) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
    return fallback;
  }

  static int? _parseNullableInt(Object? raw) {
    if (raw == null) return null;
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim());
    return null;
  }

  static DateTime? _parseDate(Object? raw) {
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim());
    }
    return null;
  }

  factory AdminAuditLogModel.fromJson(Map<String, dynamic> json) {
    final rawDetails = json['details'];
    final parsedDetails = rawDetails is Map<String, dynamic>
        ? Map<String, dynamic>.unmodifiable(rawDetails)
        : rawDetails is Map
            ? Map<String, dynamic>.unmodifiable(
                rawDetails.map((k, v) => MapEntry(k.toString(), v)),
              )
            : const <String, dynamic>{};

    final rawActor = (json['actor_username'] as String? ?? '').trim();
    final actorId = _parseNullableInt(json['actor_user_id']);

    return AdminAuditLogModel(
      id: _parseInt(json['id']),
      actorUserId: actorId,
      actorUsername: rawActor.isNotEmpty
          ? rawActor
          : (actorId != null ? 'user #$actorId' : 'system'),
      action: (json['action'] as String? ?? '').trim().toUpperCase(),
      targetType: (json['target_type'] as String? ?? '').trim(),
      targetId: _parseNullableInt(json['target_id']),
      details: parsedDetails,
      ipAddress: (json['ip_address'] as String? ?? '').trim(),
      createdAt: _parseDate(json['created_at']),
    );
  }

  String get targetLabel {
    if (targetType.isEmpty) return targetId != null ? '#$targetId' : '—';
    return targetId != null ? '$targetType #$targetId' : targetType;
  }

  /// Renders sanitized key-value details as a clean single-string summary.
  String get detailsSummary {
    if (details.isEmpty) return '—';
    return details.entries.map((entry) => '${entry.key}: ${entry.value}').join(' · ');
  }

  /// Compact timestamp `YYYY-MM-DD HH:MM` in local time for table & card display.
  String get formattedTimestamp {
    final dt = createdAt?.toLocal();
    if (dt == null) return '—';
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }
}

/// Live health probe result from `GET /api/health`.
enum ServerProbeStatus { healthy, degraded, unreachable }

class ServerHealthModel {
  final ServerProbeStatus probeStatus;
  final int statusCode;
  final String resolvedBaseUrl;
  final bool databaseConnected;
  final String? databaseName;
  final String? environment;
  final int? uptimeSeconds;
  final int? latencyMs;
  final DateTime checkedAt;
  final String message;

  const ServerHealthModel({
    required this.probeStatus,
    required this.statusCode,
    required this.resolvedBaseUrl,
    required this.databaseConnected,
    this.databaseName,
    this.environment,
    this.uptimeSeconds,
    this.latencyMs,
    required this.checkedAt,
    required this.message,
  });

  bool get isHealthy => probeStatus == ServerProbeStatus.healthy;
  bool get isDegraded => probeStatus == ServerProbeStatus.degraded;
  bool get isUnreachable => probeStatus == ServerProbeStatus.unreachable;

  String get statusBadgeLabel {
    switch (probeStatus) {
      case ServerProbeStatus.healthy:
        return '$statusCode OK';
      case ServerProbeStatus.degraded:
        return '$statusCode';
      case ServerProbeStatus.unreachable:
        return statusCode == 408 ? 'Timeout' : 'Offline';
    }
  }

  String get formattedUptime {
    final secs = uptimeSeconds;
    if (secs == null || secs < 0) return '—';
    final hours = secs ~/ 3600;
    final minutes = (secs % 3600) ~/ 60;
    if (hours > 0) return '${hours}h ${minutes}m';
    if (minutes > 0) return '${minutes}m';
    return '${secs}s';
  }

  String get formattedCheckedTime {
    final local = checkedAt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}

/// Live status for a single registered background job returned inside
/// `GET /api/jobs/status` (`data.jobs.<jobName>`).
class RegisteredJobStatusModel {
  final String name;
  final bool isScheduled;
  final bool isRunning;
  final String cronExpression;
  final String timezone;
  final int? expiryWindowMonths;
  final DateTime? lastRunTime;
  final String lastRunStatus;
  final Map<String, dynamic> lastRunStats;

  const RegisteredJobStatusModel({
    required this.name,
    this.isScheduled = false,
    this.isRunning = false,
    this.cronExpression = '',
    this.timezone = '',
    this.expiryWindowMonths,
    this.lastRunTime,
    this.lastRunStatus = 'idle',
    this.lastRunStats = const {},
  });

  factory RegisteredJobStatusModel.fromJson(
    String name,
    Map<String, dynamic> json,
  ) {
    final rawStats = json['lastRunStats'];
    final parsedStats = rawStats is Map<String, dynamic>
        ? Map<String, dynamic>.unmodifiable(rawStats)
        : rawStats is Map
            ? Map<String, dynamic>.unmodifiable(
                rawStats.map((k, v) => MapEntry(k.toString(), v)),
              )
            : const <String, dynamic>{};

    return RegisteredJobStatusModel(
      name: name.trim(),
      isScheduled: _parseJobBool(json['isScheduled']),
      isRunning: _parseJobBool(json['isRunning']),
      cronExpression: (json['cronExpression'] as String? ?? '').trim(),
      timezone: (json['timezone'] as String? ?? '').trim(),
      expiryWindowMonths: _parseJobNullableInt(json['expiryWindowMonths']),
      lastRunTime: _parseJobDate(json['lastRunTime']),
      lastRunStatus:
          (json['lastRunStatus'] as String? ?? 'idle').trim().toLowerCase(),
      lastRunStats: parsedStats,
    );
  }

  bool get isExpiryJob => name == 'expiryJob';

  /// Friendly display title for known and future registered backend jobs.
  String get displayTitle {
    switch (name) {
      case 'expiryJob':
        return 'Daily Expiry Check';
      case 'birthdayJob':
        return 'Birthday Greetings Job';
      default:
        final spaced = name
            .replaceAll('_', ' ')
            .replaceAllMapped(
              RegExp(r'([a-z])([A-Z])'),
              (m) => '${m.group(1)} ${m.group(2)}',
            )
            .trim();
        if (spaced.isEmpty) return 'Background Job';
        return spaced
            .split(RegExp(r'\s+'))
            .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
            .join(' ');
    }
  }

  /// Desktop schedule line (e.g., `expiryJob · 0 6 * * * · Asia/Colombo`).
  String get desktopScheduleLine {
    final parts = <String>[name];
    if (cronExpression.isNotEmpty) parts.add(cronExpression);
    if (timezone.isNotEmpty) parts.add(timezone);
    return parts.join(' · ');
  }

  /// Compact mobile schedule line (e.g., `expiryJob · 0 6 * * *`).
  String get mobileScheduleLine {
    if (cronExpression.isEmpty) return name;
    return '$name · $cronExpression';
  }

  String get statusBadgeLabel {
    if (isRunning) return 'Running';
    if (isScheduled) return 'Scheduled · Idle';
    return 'Stopped';
  }

  String get compactStatusBadgeLabel {
    if (isRunning) return 'Running';
    if (isScheduled) return 'Scheduled';
    return 'Stopped';
  }

  String get formattedLastRunTime => _formatJobTimestamp(lastRunTime);

  String get formattedLastRunStatus {
    switch (lastRunStatus) {
      case 'success':
        return 'Success';
      case 'failed':
        return 'Failed';
      case 'running':
        return 'Running';
      case 'skipped':
        return 'Skipped';
      default:
        return 'Idle';
    }
  }

  /// Human-readable output summary from [lastRunStats].
  String get formattedStatsSummary {
    if (lastRunStats.isEmpty) {
      return 'No execution output recorded yet.';
    }
    if (lastRunStats.containsKey('expired_alerts_created') ||
        lastRunStats.containsKey('warning_alerts_created')) {
      final expired = _parseJobInt(lastRunStats['expired_alerts_created']);
      final warnings = _parseJobInt(lastRunStats['warning_alerts_created']);
      final resolved = _parseJobInt(lastRunStats['alerts_auto_resolved']);
      return '$expired expired · $warnings return-window warnings · $resolved auto-resolved';
    }
    return lastRunStats.entries
        .map((e) => '${e.key}: ${e.value}')
        .join(' · ');
  }
}

/// Immutable execution history record from `job_execution_logs` returned inside
/// `GET /api/jobs/status` (`data.recentLogs`).
class JobExecutionLogModel {
  final int id;
  final String jobName;
  final String triggerSource;
  final String status;
  final Map<String, dynamic> summary;
  final String? errorMessage;
  final int? durationMs;
  final DateTime? startedAt;
  final DateTime? completedAt;

  const JobExecutionLogModel({
    required this.id,
    required this.jobName,
    required this.triggerSource,
    required this.status,
    this.summary = const {},
    this.errorMessage,
    this.durationMs,
    this.startedAt,
    this.completedAt,
  });

  factory JobExecutionLogModel.fromJson(Map<String, dynamic> json) {
    final rawSummary = json['summary'];
    final parsedSummary = rawSummary is Map<String, dynamic>
        ? Map<String, dynamic>.unmodifiable(rawSummary)
        : rawSummary is Map
            ? Map<String, dynamic>.unmodifiable(
                rawSummary.map((k, v) => MapEntry(k.toString(), v)),
              )
            : const <String, dynamic>{};

    final rawError = (json['error_message'] as String?)?.trim();
    return JobExecutionLogModel(
      id: _parseJobInt(json['id']),
      jobName: (json['job_name'] as String? ?? '').trim(),
      triggerSource:
          (json['trigger_source'] as String? ?? '').trim().toLowerCase(),
      status: (json['status'] as String? ?? '').trim().toLowerCase(),
      summary: parsedSummary,
      errorMessage: (rawError != null && rawError.isNotEmpty) ? rawError : null,
      durationMs: _parseJobNullableInt(json['duration_ms']),
      startedAt: _parseJobDate(json['started_at']),
      completedAt: _parseJobDate(json['completed_at']),
    );
  }

  bool get isFailed => status == 'failed';
  bool get isSuccess => status == 'success';
  bool get isRunning => status == 'running';
  bool get isSkipped => status == 'skipped';

  /// Canonical execution timestamp preferring [completedAt] over [startedAt].
  DateTime? get effectiveTimestamp => completedAt ?? startedAt;

  String get formattedStartedAt =>
      _formatJobTimestamp(startedAt ?? completedAt);

  String get formattedEffectiveTimestamp =>
      _formatJobTimestamp(effectiveTimestamp);

  String get formattedDuration {
    final ms = durationMs;
    if (ms == null) return '—';
    return '$ms ms';
  }

  String get triggerLabel {
    switch (triggerSource) {
      case 'cron':
        return 'Scheduled Cron';
      case 'startup_catchup':
        return 'Startup Catch-Up';
      case 'manual':
        return 'Manual';
      default:
        if (triggerSource.isEmpty) return 'Unknown';
        return triggerSource
            .split('_')
            .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
            .join(' ');
    }
  }

  String get statusLabel {
    switch (status) {
      case 'success':
        return 'Success';
      case 'failed':
        return 'Failed';
      case 'running':
        return 'Running';
      case 'skipped':
        return 'Skipped';
      default:
        if (status.isEmpty) return 'Unknown';
        return '${status[0].toUpperCase()}${status.substring(1)}';
    }
  }

  /// Displays the error message on failed runs, or formatted summary stats.
  String get summaryOrError {
    if (errorMessage != null && errorMessage!.isNotEmpty) {
      return errorMessage!;
    }
    if (summary.isEmpty) return '—';
    if (summary.containsKey('expired_alerts_created') ||
        summary.containsKey('warning_alerts_created')) {
      final expired = _parseJobInt(summary['expired_alerts_created']);
      final warnings = _parseJobInt(summary['warning_alerts_created']);
      final resolved = _parseJobInt(summary['alerts_auto_resolved']);
      return 'expired: $expired · return_warnings: $warnings · auto_resolved: $resolved';
    }
    return summary.entries.map((e) => '${e.key}: ${e.value}').join(' · ');
  }
}

/// Complete observability payload returned by `GET /api/jobs/status`.
class JobsObservabilityReportModel {
  final int activeCount;
  final bool anyRunning;
  final List<RegisteredJobStatusModel> jobs;
  final List<JobExecutionLogModel> recentLogs;

  const JobsObservabilityReportModel({
    required this.activeCount,
    required this.anyRunning,
    this.jobs = const [],
    this.recentLogs = const [],
  });

  factory JobsObservabilityReportModel.fromJson(Map<String, dynamic> json) {
    final rawJobs = json['jobs'];
    final parsedJobs = <RegisteredJobStatusModel>[];
    if (rawJobs is Map) {
      for (final entry in rawJobs.entries) {
        final key = entry.key.toString();
        final value = entry.value;
        if (value is Map<String, dynamic>) {
          parsedJobs.add(RegisteredJobStatusModel.fromJson(key, value));
        } else if (value is Map) {
          parsedJobs.add(
            RegisteredJobStatusModel.fromJson(
              key,
              value.map((k, v) => MapEntry(k.toString(), v)),
            ),
          );
        }
      }
    }

    final rawLogs = json['recentLogs'];
    final parsedLogs = rawLogs is List
        ? rawLogs
            .whereType<Map>()
            .map(
              (item) => JobExecutionLogModel.fromJson(
                item is Map<String, dynamic>
                    ? item
                    : item.map((k, v) => MapEntry(k.toString(), v)),
              ),
            )
            .toList(growable: false)
        : const <JobExecutionLogModel>[];

    return JobsObservabilityReportModel(
      activeCount: _parseJobInt(json['activeCount'], fallback: parsedJobs.length),
      anyRunning: _parseJobBool(json['anyRunning']),
      jobs: List.unmodifiable(parsedJobs),
      recentLogs: List.unmodifiable(parsedLogs),
    );
  }

  int get runningJobCount {
    final counted = jobs.where((j) => j.isRunning).length;
    if (counted > 0) return counted;
    return anyRunning ? 1 : 0;
  }

  int get succeededLogCount => recentLogs.where((l) => l.isSuccess).length;
  int get failedLogCount => recentLogs.where((l) => l.isFailed).length;
  int get skippedLogCount => recentLogs.where((l) => l.isSkipped).length;
  int get runningLogCount => recentLogs.where((l) => l.isRunning).length;

  /// Resolves a single canonical latest execution across registered jobs and
  /// persisted execution logs so [latestRunTime] and [latestRunStatusLabel]
  /// always describe the same run (even when logs are unsorted or a live job
  /// such as `birthdayJob` or a log-write-failed `expiryJob` is newer).
  ({DateTime? timestamp, String status}) get _latestExecution {
    DateTime? bestTime;
    String bestStatus = 'idle';

    for (final job in jobs) {
      final dt = job.lastRunTime;
      if (dt == null) continue;
      final status = job.lastRunStatus;
      if (bestTime == null ||
          dt.isAfter(bestTime) ||
          (dt.isAtSameMomentAs(bestTime) &&
              bestStatus == 'idle' &&
              status != 'idle')) {
        bestTime = dt;
        bestStatus = status;
      }
    }

    for (final log in recentLogs) {
      final dt = log.effectiveTimestamp;
      if (dt == null) continue;
      final status = log.status;
      if (bestTime == null ||
          dt.isAfter(bestTime) ||
          (dt.isAtSameMomentAs(bestTime) &&
              bestStatus == 'idle' &&
              status.isNotEmpty)) {
        bestTime = dt;
        bestStatus = status;
      }
    }

    if (bestTime == null) {
      for (final job in jobs) {
        if (job.lastRunStatus.isNotEmpty && job.lastRunStatus != 'idle') {
          bestStatus = job.lastRunStatus;
          break;
        }
      }
      if (bestStatus == 'idle') {
        for (final log in recentLogs) {
          if (log.status.isNotEmpty) {
            bestStatus = log.status;
            break;
          }
        }
      }
    }

    return (timestamp: bestTime, status: bestStatus);
  }

  /// Latest run timestamp across registered jobs and recent logs.
  DateTime? get latestRunTime => _latestExecution.timestamp;

  /// Status label for the latest scheduled run (`Completed`, `Failed`,
  /// `Running`, `Skipped`, or `Idle`), derived from the same execution as
  /// [latestRunTime] while preserving live running-state precedence.
  String get latestRunStatusLabel {
    if (anyRunning || jobs.any((j) => j.isRunning)) return 'Running';
    switch (_latestExecution.status) {
      case 'success':
        return 'Completed';
      case 'failed':
        return 'Failed';
      case 'skipped':
        return 'Skipped';
      case 'running':
        return 'Running';
      default:
        return 'Idle';
    }
  }

  /// Returns the most recent persisted execution log for [jobName] by
  /// [JobExecutionLogModel.effectiveTimestamp], regardless of list ordering.
  JobExecutionLogModel? latestLogForJob(String jobName) {
    JobExecutionLogModel? best;
    DateTime? bestTime;
    for (final log in recentLogs) {
      if (log.jobName != jobName) continue;
      final dt = log.effectiveTimestamp;
      if (best == null) {
        best = log;
        bestTime = dt;
      } else if (dt != null && (bestTime == null || dt.isAfter(bestTime))) {
        best = log;
        bestTime = dt;
      }
    }
    return best;
  }

  /// Returns the latest server-known timestamp for [jobName] across live job
  /// status and persisted execution logs.
  DateTime? latestTimestampForJob(String jobName) {
    DateTime? best;
    for (final job in jobs) {
      if (job.name != jobName) continue;
      final dt = job.lastRunTime;
      if (dt != null && (best == null || dt.isAfter(best))) {
        best = dt;
      }
    }
    final logTime = latestLogForJob(jobName)?.effectiveTimestamp;
    if (logTime != null && (best == null || logTime.isAfter(best))) {
      best = logTime;
    }
    return best;
  }

  /// Distinct job names appearing across registered jobs and recent logs.
  List<String> get distinctJobNames {
    final names = <String>{};
    for (final job in jobs) {
      if (job.name.isNotEmpty) names.add(job.name);
    }
    for (final log in recentLogs) {
      if (log.jobName.isNotEmpty) names.add(log.jobName);
    }
    final sorted = names.toList()..sort();
    return List.unmodifiable(sorted);
  }
}

/// Session-scoped telemetry snapshot recorded when an Admin triggers an
/// on-demand alert sweep (`POST /api/alerts/generate-expiry` or
/// `POST /api/alerts/generate-low-stock`).
class ManualSweepSnapshot {
  final DateTime completedAt;
  final int durationMs;
  final String desktopSummary;
  final String compactSummary;
  final int? medicinesChecked;

  const ManualSweepSnapshot({
    required this.completedAt,
    required this.durationMs,
    required this.desktopSummary,
    required this.compactSummary,
    this.medicinesChecked,
  });

  String get formattedCompletedAt => _formatJobTimestamp(completedAt);
}

int _parseJobInt(Object? raw, {int fallback = 0}) {
  if (raw == null) return fallback;
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
  return fallback;
}

int? _parseJobNullableInt(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

bool _parseJobBool(Object? raw, {bool fallback = false}) {
  if (raw is bool) return raw;
  if (raw is String) {
    final normalized = raw.trim().toLowerCase();
    if (normalized == 'true') return true;
    if (normalized == 'false') return false;
  }
  return fallback;
}

DateTime? _parseJobDate(Object? raw) {
  if (raw is String && raw.trim().isNotEmpty) {
    return DateTime.tryParse(raw.trim());
  }
  return null;
}

String _formatJobTimestamp(DateTime? raw) {
  final dt = raw?.toLocal();
  if (dt == null) return '—';
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm';
}
