import 'package:flutter/foundation.dart';
import '../config/api_config.dart';
import '../models/admin_models.dart';
import '../services/admin_settings_service.dart';
import 'auth_provider.dart';

/// Live connectivity state of the configured pharmacy backend server.
enum ServerReachability {
  online,
  unreachable,
  degraded,
}

/// Persists and manages the installed client's LAN pharmacy server address
/// override (`medixmart_server_host`), live `/api/health` probing, and global
/// server reachability state.
class ServerConfigProvider extends ChangeNotifier {
  static const String storageKey = 'medixmart_server_host';

  final TokenStorage _storage;
  final AdminSettingsService _service;

  String _customHost;
  bool _isLoaded = false;
  bool _isTestingConnection = false;
  ServerHealthModel? _lastHealth;
  String? _validationError;

  ServerReachability _reachability = ServerReachability.online;
  String? _unreachableMessage;
  DateTime? _unreachableSince;

  int _probeSeq = 0;
  bool _isDisposed = false;

  ServerConfigProvider({
    required TokenStorage storage,
    required AdminSettingsService service,
  })  : _storage = storage,
        _service = service,
        _customHost = ApiConfig.customHost.trim();

  String get customHost => _customHost;
  bool get hasCustomHost => _customHost.isNotEmpty;
  bool get hasDefaultServer => ApiConfig.hasPlatformDefault;
  bool get needsServerSetup => !hasDefaultServer && !hasCustomHost;
  String get effectiveBaseUrl => ApiConfig.resolveBaseUrl(_customHost);
  String get defaultBaseUrl => ApiConfig.defaultBaseUrl;
  bool get isLoaded => _isLoaded;
  bool get isTestingConnection => _isTestingConnection;
  ServerHealthModel? get lastHealth => _lastHealth;
  String? get validationError => _validationError;

  ServerReachability get reachability => _reachability;
  bool get isServerReachable => _reachability == ServerReachability.online;
  bool get hasConnectivityIssue => _reachability != ServerReachability.online;
  String? get unreachableMessage => _unreachableMessage;
  DateTime? get unreachableSince => _unreachableSince;

  void _safeNotify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  /// Reports an API transport failure (socket error or timeout) from
  /// [ApiClient] or [AuthService] so the shell surfaces a non-destructive
  /// reconnection banner.
  void reportConnectivityFailure({String? message}) {
    final trimmed = message?.trim();
    final nextMessage = (trimmed != null && trimmed.isNotEmpty)
        ? trimmed
        : 'Unable to reach server API. Verify server status or LAN Wi-Fi.';
    final changed = _reachability != ServerReachability.unreachable ||
        _unreachableMessage != nextMessage;
    _reachability = ServerReachability.unreachable;
    _unreachableMessage = nextMessage;
    _unreachableSince ??= DateTime.now();
    if (changed) {
      _safeNotify();
    }
  }

  /// Reports a gateway or database outage response (HTTP 502/503/504) from
  /// [ApiClient] or [AuthService] so the shell surfaces the degraded banner.
  void reportServerDegraded({int? statusCode, String? message}) {
    final trimmed = message?.trim();
    final nextMessage = (trimmed != null && trimmed.isNotEmpty)
        ? trimmed
        : 'Server returned HTTP ${statusCode ?? 503}. Service may be temporarily degraded.';
    final changed = _reachability != ServerReachability.degraded ||
        _unreachableMessage != nextMessage;
    _reachability = ServerReachability.degraded;
    _unreachableMessage = nextMessage;
    _unreachableSince ??= DateTime.now();
    if (changed) {
      _safeNotify();
    }
  }

  /// Clears any active outage banner once a non-502/503/504 HTTP response is
  /// received from the active server.
  void reportConnectivityRestored() {
    if (_reachability == ServerReachability.online &&
        _unreachableMessage == null &&
        _unreachableSince == null) {
      return;
    }
    _reachability = ServerReachability.online;
    _unreachableMessage = null;
    _unreachableSince = null;
    _safeNotify();
  }

  void _syncReachabilityFromHealth(ServerHealthModel health) {
    switch (health.probeStatus) {
      case ServerProbeStatus.healthy:
        _reachability = ServerReachability.online;
        _unreachableMessage = null;
        _unreachableSince = null;
      case ServerProbeStatus.degraded:
        _reachability = ServerReachability.degraded;
        _unreachableMessage = health.message;
        _unreachableSince ??= DateTime.now();
      case ServerProbeStatus.unreachable:
        _reachability = ServerReachability.unreachable;
        _unreachableMessage = health.message;
        _unreachableSince ??= DateTime.now();
    }
  }

  /// Restores any previously persisted custom LAN host from [TokenStorage] and
  /// synchronizes [ApiConfig.customHost].
  Future<void> loadSavedHost() async {
    try {
      final stored = await _storage.read(storageKey);
      final normalized = (stored ?? '').trim();
      if (normalized.isNotEmpty &&
          ApiConfig.validateHostInput(normalized, allowEmpty: false) == null) {
        _customHost = normalized;
        ApiConfig.customHost = normalized;
      } else if (normalized.isEmpty) {
        _customHost = '';
        ApiConfig.customHost = '';
      }
    } catch (_) {
      // Keep current in-memory host if storage read fails.
    } finally {
      _isLoaded = true;
      _safeNotify();
    }
  }

  /// Validates [rawHost] without mutating global config.
  String? validateHost(String rawHost) {
    final err = ApiConfig.validateHostInput(
      rawHost,
      allowEmpty: hasDefaultServer,
    );
    _validationError = err;
    _safeNotify();
    return err;
  }

  /// Tests connectivity to [candidateHost] (or the currently active host when
  /// omitted) via public `GET /api/health` without committing [candidateHost].
  Future<ServerHealthModel?> testConnection({String? candidateHost}) async {
    final target = candidateHost ?? _customHost;
    final validation = ApiConfig.validateHostInput(
      target,
      allowEmpty: hasDefaultServer,
    );
    if (validation != null) {
      _validationError = validation;
      _safeNotify();
      return null;
    }

    final isActiveTarget =
        candidateHost == null || candidateHost.trim() == _customHost;
    final seq = ++_probeSeq;
    _validationError = null;
    _isTestingConnection = true;
    _safeNotify();

    try {
      final result = await _service.checkServerHealth(candidateHost: target);
      if (seq != _probeSeq || _isDisposed) return null;
      _lastHealth = result;
      if (isActiveTarget) {
        _syncReachabilityFromHealth(result);
      }
      return result;
    } finally {
      if (seq == _probeSeq && !_isDisposed) {
        _isTestingConnection = false;
        _safeNotify();
      }
    }
  }

  /// Re-probes the currently configured active server host via
  /// `GET /api/health`, guarding against overlapping retry presses.
  Future<ServerHealthModel?> retryConnection() async {
    if (_isTestingConnection) return null;
    return testConnection();
  }

  /// Validates, applies globally to [ApiConfig.customHost], and persists
  /// [rawHost] across app restarts. Passing an empty string clears the override
  /// back to the platform default.
  Future<bool> applyCustomHost(String rawHost) async {
    final trimmed = rawHost.trim();
    final validation = ApiConfig.validateHostInput(
      trimmed,
      allowEmpty: hasDefaultServer,
    );
    if (validation != null) {
      _validationError = validation;
      _safeNotify();
      return false;
    }

    _validationError = null;
    _customHost = trimmed;
    ApiConfig.customHost = trimmed;

    try {
      if (trimmed.isEmpty) {
        await _storage.delete(storageKey);
      } else {
        await _storage.write(storageKey, trimmed);
      }
    } catch (_) {
      // In-memory update still takes effect for the active session.
    }

    _safeNotify();
    return true;
  }

  /// One-click recovery resetting the client back to its platform default API
  /// address and clearing any persisted override.
  Future<void> resetToDefault() async {
    _probeSeq++;
    _isTestingConnection = false;
    _validationError = null;
    _lastHealth = null;
    _customHost = '';
    ApiConfig.customHost = '';

    try {
      await _storage.delete(storageKey);
    } catch (_) {
      // Ignore storage cleanup errors during reset recovery.
    }

    _safeNotify();
  }

  void clearHealthStatus() {
    if (_lastHealth == null && _validationError == null) return;
    _lastHealth = null;
    _validationError = null;
    _safeNotify();
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
