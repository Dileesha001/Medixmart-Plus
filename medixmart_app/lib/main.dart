import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'config/app_theme.dart';
import 'providers/admin_workspace_provider.dart';
import 'providers/alert_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/dashboard_provider.dart';
import 'providers/medicine_provider.dart';
import 'providers/pos_provider.dart';
import 'providers/server_config_provider.dart';
import 'providers/staff_user_provider.dart';
import 'providers/supplier_provider.dart';
import 'screens/auth/auth_gate.dart';
import 'services/admin_settings_service.dart';
import 'services/alert_service.dart';
import 'services/api_client.dart';
import 'services/auth_service.dart';
import 'services/customer_service.dart';
import 'services/firebase_messaging_check.dart';
import 'services/medicine_service.dart';
import 'services/sale_service.dart';
import 'services/staff_user_service.dart';
import 'services/supplier_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MedixmartApp());
  if (kDebugMode &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      const bool.fromEnvironment('FIREBASE_MESSAGING_CHECK')) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(prepareFirebaseMessagingCheck());
    });
  }
}

class MedixmartApp extends StatefulWidget {
  final AuthProvider? authProvider;
  final DashboardProvider? dashboardProvider;
  final ApiClient? apiClient;
  final MedicineProvider? medicineProvider;
  final AlertProvider? alertProvider;
  final StaffUserProvider? staffUserProvider;
  final AdminWorkspaceProvider? adminWorkspaceProvider;
  final ServerConfigProvider? serverConfigProvider;
  final PosProvider? posProvider;
  final SupplierProvider? supplierProvider;
  final CustomerService? customerService;

  const MedixmartApp({
    super.key,
    this.authProvider,
    this.dashboardProvider,
    this.apiClient,
    this.medicineProvider,
    this.alertProvider,
    this.staffUserProvider,
    this.adminWorkspaceProvider,
    this.serverConfigProvider,
    this.posProvider,
    this.supplierProvider,
    this.customerService,
  });

  @override
  State<MedixmartApp> createState() => _MedixmartAppState();
}

class _MedixmartAppState extends State<MedixmartApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final AuthProvider _authProvider;
  late final DashboardProvider _dashboardProvider;
  late final ApiClient _apiClient;
  late final MedicineService _medicineService;
  late final MedicineProvider _medicineProvider;
  late final AlertService _alertService;
  late final AlertProvider _alertProvider;
  late final StaffUserService _staffUserService;
  late final StaffUserProvider _staffUserProvider;
  late final AdminSettingsService _adminSettingsService;
  late final AdminWorkspaceProvider _adminWorkspaceProvider;
  late final ServerConfigProvider _serverConfigProvider;
  late final SaleService _saleService;
  late final PosProvider _posProvider;
  late final SupplierService _supplierService;
  late final SupplierProvider _supplierProvider;
  late final CustomerService _customerService;

  late final bool _ownsAuthProvider;
  late final bool _ownsDashboardProvider;
  late final bool _ownsApiClient;
  late final bool _ownsMedicineProvider;
  late final bool _ownsAlertProvider;
  late final bool _ownsStaffUserProvider;
  late final bool _ownsAdminWorkspaceProvider;
  late final bool _ownsServerConfigProvider;
  late final bool _ownsPosProvider;
  late final bool _ownsSupplierProvider;

  @override
  void initState() {
    super.initState();
    _ownsAuthProvider = widget.authProvider == null;
    _authProvider = widget.authProvider ??
        AuthProvider(
          authService: AuthService(
            onConnectivityFailure: (error) => _serverConfigProvider
                .reportConnectivityFailure(message: error.message),
            onConnectivityDegraded: (statusCode) => _serverConfigProvider
                .reportServerDegraded(statusCode: statusCode),
            onConnectivityRestored: () =>
                _serverConfigProvider.reportConnectivityRestored(),
          ),
        );

    _ownsApiClient = widget.apiClient == null;
    _apiClient = widget.apiClient ??
        ApiClient(
          tokenStorage: _authProvider.tokenStorage,
        );
    _apiClient.onSessionRevoked = (message) {
      _authProvider.handleSessionRevoked(message);
    };
    _apiClient.onConnectivityFailure = (error) {
      _serverConfigProvider.reportConnectivityFailure(message: error.message);
    };
    _apiClient.onConnectivityDegraded = (statusCode) {
      _serverConfigProvider.reportServerDegraded(statusCode: statusCode);
    };
    _apiClient.onConnectivityRestored = () {
      _serverConfigProvider.reportConnectivityRestored();
    };

    _medicineService = MedicineService(_apiClient);
    _saleService = SaleService(_apiClient);
    _alertService = AlertService(_apiClient);
    _customerService = widget.customerService ?? CustomerService(_apiClient);

    _ownsDashboardProvider = widget.dashboardProvider == null;
    _dashboardProvider = widget.dashboardProvider ??
        DashboardProvider(
          saleService: _saleService,
          medicineService: _medicineService,
          alertService: _alertService,
          customerService: _customerService,
        );

    _ownsMedicineProvider = widget.medicineProvider == null;
    _medicineProvider = widget.medicineProvider ??
        MedicineProvider(service: _medicineService);

    _ownsAlertProvider = widget.alertProvider == null;
    _alertProvider =
        widget.alertProvider ?? AlertProvider(service: _alertService);

    _staffUserService = StaffUserService(_apiClient);

    _ownsStaffUserProvider = widget.staffUserProvider == null;
    _staffUserProvider = widget.staffUserProvider ??
        StaffUserProvider(service: _staffUserService);

    _adminSettingsService = AdminSettingsService(_apiClient);

    _ownsAdminWorkspaceProvider = widget.adminWorkspaceProvider == null;
    _adminWorkspaceProvider = widget.adminWorkspaceProvider ??
        AdminWorkspaceProvider(
          service: _adminSettingsService,
          alertService: _alertService,
          onAlertEngineCompleted: () {
            unawaited(_alertProvider.syncAfterAlertMutation());
            _dashboardProvider.markDirty();
          },
        );

    _ownsServerConfigProvider = widget.serverConfigProvider == null;
    _serverConfigProvider = widget.serverConfigProvider ??
        ServerConfigProvider(
          storage: _authProvider.tokenStorage,
          service: _adminSettingsService,
        );
    _serverConfigProvider.loadSavedHost();

    _ownsPosProvider = widget.posProvider == null;
    _posProvider = widget.posProvider ??
        PosProvider(
          saleService: _saleService,
          medicineService: _medicineService,
          onSaleCompleted: () {
            unawaited(_alertProvider.refreshDashboardPreview());
            if (_dashboardProvider.selectedNavId == 'dashboard') {
              unawaited(_dashboardProvider.refresh(silent: true));
            } else {
              _dashboardProvider.markDirty();
            }
          },
        );

    _supplierService = SupplierService(_apiClient);
    _ownsSupplierProvider = widget.supplierProvider == null;
    _supplierProvider = widget.supplierProvider ??
        SupplierProvider(service: _supplierService);

    _authProvider.addListener(_handleAuthStateChanged);
  }

  void _handleAuthStateChanged() {
    if (!_authProvider.isAuthenticated) {
      _medicineProvider.reset();
      _supplierProvider.reset();
      _alertProvider.reset();
      _staffUserProvider.reset();
      _adminWorkspaceProvider.reset();
      _posProvider.reset();
      _dashboardProvider.reset();
      _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
  }

  @override
  void dispose() {
    _authProvider.removeListener(_handleAuthStateChanged);
    if (_ownsSupplierProvider) _supplierProvider.dispose();
    if (_ownsPosProvider) _posProvider.dispose();
    if (_ownsServerConfigProvider) _serverConfigProvider.dispose();
    if (_ownsAdminWorkspaceProvider) _adminWorkspaceProvider.dispose();
    if (_ownsStaffUserProvider) _staffUserProvider.dispose();
    if (_ownsAlertProvider) _alertProvider.dispose();
    if (_ownsMedicineProvider) _medicineProvider.dispose();
    if (_ownsDashboardProvider) _dashboardProvider.dispose();
    if (_ownsApiClient) _apiClient.close();
    if (_ownsAuthProvider) _authProvider.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: _authProvider),
        ChangeNotifierProvider<DashboardProvider>.value(
          value: _dashboardProvider,
        ),
        Provider<ApiClient>.value(value: _apiClient),
        Provider<MedicineService>.value(value: _medicineService),
        ChangeNotifierProvider<MedicineProvider>.value(
          value: _medicineProvider,
        ),
        Provider<AlertService>.value(value: _alertService),
        ChangeNotifierProvider<AlertProvider>.value(
          value: _alertProvider,
        ),
        Provider<StaffUserService>.value(value: _staffUserService),
        ChangeNotifierProvider<StaffUserProvider>.value(
          value: _staffUserProvider,
        ),
        Provider<AdminSettingsService>.value(value: _adminSettingsService),
        ChangeNotifierProvider<AdminWorkspaceProvider>.value(
          value: _adminWorkspaceProvider,
        ),
        ChangeNotifierProvider<ServerConfigProvider>.value(
          value: _serverConfigProvider,
        ),
        Provider<SaleService>.value(value: _saleService),
        ChangeNotifierProvider<PosProvider>.value(
          value: _posProvider,
        ),
        Provider<SupplierService>.value(value: _supplierService),
        ChangeNotifierProvider<SupplierProvider>.value(
          value: _supplierProvider,
        ),
        Provider<CustomerService>.value(value: _customerService),
      ],
      child: MaterialApp(
        navigatorKey: _navigatorKey,
        title: 'Medixmart Plus',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: const AuthGate(),
      ),
    );
  }
}
