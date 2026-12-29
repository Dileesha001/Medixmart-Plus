import 'package:flutter/foundation.dart';
import '../models/admin_models.dart';
import '../models/api_exception.dart';
import '../services/admin_settings_service.dart';

/// State provider for the upgraded Administration Workspace (`89:2`), managing
/// active tab selection, Pharmacy Configuration (`/api/admin/settings`), and
/// Read-Only Audit Logs (`/api/admin/audit-logs`).
class AdminWorkspaceProvider extends ChangeNotifier {
  static const List<int> allowedAuditLimits = [25, 50, 100];

  final AdminSettingsService _service;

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

  int _settingsSeq = 0;
  int _auditSeq = 0;
  int _resetEpoch = 0;

  AdminWorkspaceProvider({required AdminSettingsService service})
      : _service = service;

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

  void reset() {
    _resetEpoch++;
    _settingsSeq++;
    _auditSeq++;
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
    notifyListeners();
  }
}
