/// Top-level workspace tabs inside the Administration screen (`89:2`).
enum AdminWorkspaceTab {
  staffAndSecurity,
  settings,
  auditLogs,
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
