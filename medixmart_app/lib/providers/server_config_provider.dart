import 'package:flutter/foundation.dart';
import '../config/api_config.dart';
import '../models/admin_models.dart';
import '../services/admin_settings_service.dart';
import 'auth_provider.dart';

/// Persists and manages the installed client's LAN pharmacy server address
/// override (`medixmart_server_host`) plus live `/api/health` probing.
class ServerConfigProvider extends ChangeNotifier {
  static const String storageKey = 'medixmart_server_host';

  final TokenStorage _storage;
  final AdminSettingsService _service;

  String _customHost;
  bool _isLoaded = false;
  bool _isTestingConnection = false;
  ServerHealthModel? _lastHealth;
  String? _validationError;

  int _probeSeq = 0;

  ServerConfigProvider({
    required TokenStorage storage,
    required AdminSettingsService service,
  })  : _storage = storage,
        _service = service,
        _customHost = ApiConfig.customHost.trim();

  String get customHost => _customHost;
  bool get hasCustomHost => _customHost.isNotEmpty;
  String get effectiveBaseUrl => ApiConfig.resolveBaseUrl(_customHost);
  String get defaultBaseUrl => ApiConfig.defaultBaseUrl;
  bool get isLoaded => _isLoaded;
  bool get isTestingConnection => _isTestingConnection;
  ServerHealthModel? get lastHealth => _lastHealth;
  String? get validationError => _validationError;

  /// Restores any previously persisted custom LAN host from [TokenStorage] and
  /// synchronizes [ApiConfig.customHost].
  Future<void> loadSavedHost() async {
    try {
      final stored = await _storage.read(storageKey);
      final normalized = (stored ?? '').trim();
      if (ApiConfig.validateHostInput(normalized) == null) {
        _customHost = normalized;
        ApiConfig.customHost = normalized;
      }
    } catch (_) {
      // Keep current in-memory host if storage read fails.
    } finally {
      _isLoaded = true;
      notifyListeners();
    }
  }

  /// Validates [rawHost] without mutating global config.
  String? validateHost(String rawHost) {
    final err = ApiConfig.validateHostInput(rawHost);
    _validationError = err;
    notifyListeners();
    return err;
  }

  /// Tests connectivity to [candidateHost] (or the currently active host when
  /// omitted) via public `GET /api/health` without committing [candidateHost].
  Future<ServerHealthModel?> testConnection({String? candidateHost}) async {
    final target = candidateHost ?? _customHost;
    final validation = ApiConfig.validateHostInput(target);
    if (validation != null) {
      _validationError = validation;
      notifyListeners();
      return null;
    }

    final seq = ++_probeSeq;
    _validationError = null;
    _isTestingConnection = true;
    notifyListeners();

    try {
      final result = await _service.checkServerHealth(candidateHost: target);
      if (seq != _probeSeq) return null;
      _lastHealth = result;
      return result;
    } finally {
      if (seq == _probeSeq) {
        _isTestingConnection = false;
        notifyListeners();
      }
    }
  }

  /// Validates, applies globally to [ApiConfig.customHost], and persists
  /// [rawHost] across app restarts. Passing an empty string clears the override
  /// back to the platform default.
  Future<bool> applyCustomHost(String rawHost) async {
    final trimmed = rawHost.trim();
    final validation = ApiConfig.validateHostInput(trimmed);
    if (validation != null) {
      _validationError = validation;
      notifyListeners();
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

    notifyListeners();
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

    notifyListeners();
  }

  void clearHealthStatus() {
    if (_lastHealth == null && _validationError == null) return;
    _lastHealth = null;
    _validationError = null;
    notifyListeners();
  }
}
