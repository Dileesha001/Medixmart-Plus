import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medixmart_app/config/api_config.dart';
import 'package:medixmart_app/config/app_release_info.dart';
import 'package:medixmart_app/config/app_theme.dart';
import 'package:medixmart_app/models/admin_models.dart';
import 'package:medixmart_app/models/staff_user_model.dart';
import 'package:medixmart_app/models/user_model.dart';
import 'package:medixmart_app/providers/admin_workspace_provider.dart';
import 'package:medixmart_app/providers/auth_provider.dart';
import 'package:medixmart_app/providers/dashboard_provider.dart';
import 'package:medixmart_app/providers/server_config_provider.dart';
import 'package:medixmart_app/providers/staff_user_provider.dart';
import 'package:medixmart_app/screens/administration/staff_security_screen.dart';
import 'package:medixmart_app/screens/dashboard/admin_dashboard_screen.dart';
import 'package:medixmart_app/services/admin_settings_service.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/auth_service.dart';
import 'package:medixmart_app/services/staff_user_service.dart';
import 'package:provider/provider.dart';

class _InMemoryTokenStorage implements TokenStorage {
  final Map<String, String> _store = {
    AuthProvider.tokenStorageKey: 'test-jwt',
  };

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async => _store[key] = value;

  @override
  Future<void> delete(String key) async => _store.remove(key);
}

class _FakeStaffUserService extends StaffUserService {
  _FakeStaffUserService() : super(ApiClient());

  List<StaffUserModel> users = [
    StaffUserModel(
      id: 1,
      username: 'admin',
      role: 'admin',
      isActive: true,
      tokenVersion: 3,
      passwordChangedAt: DateTime.utc(2026, 11, 19),
      createdAt: DateTime.utc(2026, 10, 1),
    ),
    StaffUserModel(
      id: 2,
      username: 'dileesha_admin',
      role: 'admin',
      isActive: true,
      tokenVersion: 1,
      passwordChangedAt: DateTime.utc(2026, 11, 15),
      createdAt: DateTime.utc(2026, 10, 12),
    ),
    StaffUserModel(
      id: 3,
      username: 'nimal_pharm',
      role: 'pharmacist',
      isActive: true,
      tokenVersion: 1,
      passwordChangedAt: DateTime.utc(2026, 11, 10),
      createdAt: DateTime.utc(2026, 10, 18),
    ),
    StaffUserModel(
      id: 4,
      username: 'kasun_pharm',
      role: 'pharmacist',
      isActive: false,
      tokenVersion: 2,
      passwordChangedAt: DateTime.utc(2026, 10, 28),
      createdAt: DateTime.utc(2026, 10, 20),
      updatedAt: DateTime.utc(2026, 11, 4),
    ),
  ];

  bool blockLastAdmin = false;
  bool blockDuplicateUsername = false;

  @override
  Future<List<StaffUserModel>> fetchUsers() async => List.of(users);

  @override
  Future<StaffUserUpdateResult> createUser({
    required String username,
    required String password,
    required String role,
    bool isActive = true,
  }) async {
    if (blockDuplicateUsername ||
        users.any((u) => u.username.toLowerCase() == username.toLowerCase())) {
      throw ApiException(
        code: 'RESOURCE_CONFLICT',
        message: "Username '$username' already exists.",
        statusCode: 409,
      );
    }
    final nextId =
        users.isEmpty ? 1 : users.map((u) => u.id).reduce((a, b) => a > b ? a : b) + 1;
    final created = StaffUserModel(
      id: nextId,
      username: username,
      role: role,
      isActive: isActive,
      createdAt: DateTime.utc(2026, 12, 2),
    );
    users.add(created);
    return StaffUserUpdateResult(
      message: 'User created successfully.',
      user: created,
    );
  }

  @override
  Future<StaffUserUpdateResult> updateUser(
    int userId, {
    String? username,
    String? role,
    bool? isActive,
    String? password,
  }) async {
    if (blockLastAdmin) {
      throw const ApiException(
        code: 'AUTH_LAST_ADMIN_PROTECTED',
        message:
            'Cannot disable or demote the last remaining active Administrator account. Self-lockout prevented.',
        statusCode: 403,
      );
    }
    final index = users.indexWhere((u) => u.id == userId);
    final updated = users[index].copyWith(
      username: username ?? users[index].username,
      role: role ?? users[index].role,
      isActive: isActive ?? users[index].isActive,
    );
    users[index] = updated;
    return StaffUserUpdateResult(
      message: 'User updated successfully.',
      user: updated,
    );
  }

  @override
  Future<StaffUserUpdateResult> updateUserStatus(
    int userId, {
    required bool isActive,
  }) async {
    if (blockLastAdmin) {
      throw const ApiException(
        code: 'AUTH_LAST_ADMIN_PROTECTED',
        message:
            'Cannot disable the last remaining active Administrator account. Self-lockout prevented.',
        statusCode: 403,
      );
    }
    final index = users.indexWhere((u) => u.id == userId);
    final updated = users[index].copyWith(isActive: isActive);
    users[index] = updated;
    return StaffUserUpdateResult(
      message:
          'User account has been successfully ${isActive ? 'activated' : 'deactivated'}.',
      user: updated,
    );
  }

  @override
  Future<StaffUserUpdateResult> updateUserRole(
    int userId, {
    required String role,
  }) async {
    if (blockLastAdmin) {
      throw const ApiException(
        code: 'AUTH_LAST_ADMIN_PROTECTED',
        message:
            'Cannot demote the last remaining active Administrator account. Self-lockout prevented.',
        statusCode: 403,
      );
    }
    final index = users.indexWhere((u) => u.id == userId);
    final updated = users[index].copyWith(role: role);
    users[index] = updated;
    return StaffUserUpdateResult(
      message: 'User role successfully updated to "$role".',
      user: updated,
    );
  }
}

class _FakeAdminSettingsService extends AdminSettingsService {
  _FakeAdminSettingsService() : super(ApiClient());

  PharmacySettingsModel settings = PharmacySettingsModel(
    id: 1,
    pharmacyName: 'Medixmart Plus Pharmacy',
    pharmacyAddress: 'No. 42, Galle Road, Colombo 03, Sri Lanka',
    pharmacyPhone: '+94 11 234 5678',
    pharmacyEmail: 'admin@medixmart.lk',
    licenseNumber: 'NMRA-PH-2026-001',
    defaultReorderLevel: 10,
    expiryAlertMonths: 7,
    currencyCode: 'LKR',
    updatedBy: 1,
    updatedAt: DateTime.utc(2026, 12, 1, 9, 15),
  );

  List<AdminAuditLogModel> logs = [
    AdminAuditLogModel(
      id: 1,
      actorUserId: 1,
      actorUsername: 'admin',
      action: 'SETTINGS_UPDATED',
      targetType: 'pharmacy_settings',
      targetId: 1,
      details: const {'expiry_alert_months': 7, 'default_reorder_level': 10},
      ipAddress: '127.0.0.1',
      createdAt: DateTime.utc(2026, 12, 2, 13, 10),
    ),
    AdminAuditLogModel(
      id: 2,
      actorUserId: 1,
      actorUsername: 'admin',
      action: 'USER_CREATED',
      targetType: 'users',
      targetId: 5,
      details: const {'username': 'ruwan_pharm', 'role': 'pharmacist'},
      ipAddress: '192.168.1.100',
      createdAt: DateTime.utc(2026, 12, 2, 10, 42),
    ),
    AdminAuditLogModel(
      id: 3,
      actorUserId: 2,
      actorUsername: 'dileesha_admin',
      action: 'USER_DISABLED',
      targetType: 'users',
      targetId: 4,
      details: const {'username': 'kasun_pharm'},
      ipAddress: '127.0.0.1',
      createdAt: DateTime.utc(2026, 12, 1, 14, 0),
    ),
  ];

  @override
  Future<PharmacySettingsModel> fetchSettings() async => settings;

  @override
  Future<PharmacySettingsUpdateResult> updateSettings(
    PharmacySettingsModel updated,
  ) async {
    settings = updated.copyWith(updatedAt: DateTime.utc(2026, 12, 2, 18, 0));
    return PharmacySettingsUpdateResult(
      message: 'Pharmacy settings updated successfully.',
      settings: settings,
    );
  }

  @override
  Future<List<AdminAuditLogModel>> fetchAuditLogs({int limit = 25}) async =>
      logs.take(limit).toList(growable: false);

  @override
  Future<ServerHealthModel> checkServerHealth({String? candidateHost}) async {
    return ServerHealthModel(
      probeStatus: ServerProbeStatus.healthy,
      statusCode: 200,
      resolvedBaseUrl: ApiConfig.resolveBaseUrl(candidateHost ?? ''),
      databaseConnected: true,
      databaseName: 'medixmart_db',
      uptimeSeconds: 15120,
      latencyMs: 14,
      checkedAt: DateTime.utc(2026, 12, 2, 16, 44),
      message: 'Connected · PostgreSQL Healthy',
    );
  }

  @override
  Future<JobsObservabilityReportModel> fetchJobsStatus() async {
    return JobsObservabilityReportModel(
      activeCount: 1,
      anyRunning: false,
      jobs: [
        RegisteredJobStatusModel(
          name: 'expiryJob',
          isScheduled: true,
          isRunning: false,
          cronExpression: '0 6 * * *',
          timezone: 'Asia/Colombo',
          expiryWindowMonths: 7,
          lastRunTime: DateTime.utc(2026, 12, 2, 6, 0),
          lastRunStatus: 'success',
          lastRunStats: const {
            'expired_alerts_created': 1,
            'warning_alerts_created': 4,
            'alerts_auto_resolved': 2,
          },
        ),
      ],
      recentLogs: [
        JobExecutionLogModel(
          id: 1,
          jobName: 'expiryJob',
          triggerSource: 'cron',
          status: 'success',
          summary: const {
            'expired_alerts_created': 1,
            'warning_alerts_created': 4,
            'alerts_auto_resolved': 2,
          },
          durationMs: 124,
          startedAt: DateTime.utc(2026, 12, 2, 6, 0),
          completedAt: DateTime.utc(2026, 12, 2, 6, 0, 0, 124),
        ),
      ],
    );
  }
}

Widget _buildScreenHarness({
  required AuthProvider authProvider,
  required StaffUserProvider staffProvider,
  AdminWorkspaceProvider? workspaceProvider,
  ServerConfigProvider? serverConfigProvider,
  bool showMenuButton = false,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
      ChangeNotifierProvider<StaffUserProvider>.value(value: staffProvider),
      if (workspaceProvider != null)
        ChangeNotifierProvider<AdminWorkspaceProvider>.value(
          value: workspaceProvider,
        ),
      if (serverConfigProvider != null)
        ChangeNotifierProvider<ServerConfigProvider>.value(
          value: serverConfigProvider,
        ),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        backgroundColor: MmColors.bgCanvas,
        body: StaffSecurityScreen(showMenuButton: showMenuButton),
      ),
    ),
  );
}

AuthProvider _makeAuthProvider({
  required String role,
  http.Client? httpClient,
}) {
  return AuthProvider(
    authService: AuthService(
      baseUrl: 'http://127.0.0.1:3000/api',
      client: httpClient,
    ),
    tokenStorage: _InMemoryTokenStorage(),
    initialStatus: AuthStatus.authenticated,
    initialUser: UserModel(
      id: role == 'admin' ? 1 : 3,
      username: role == 'admin' ? 'admin' : 'nimal_pharm',
      role: role,
      fullName: role == 'admin' ? 'Ravindu Bandara' : 'Nimal Perera',
    ),
    initialToken: 'test-jwt',
  );
}

void main() {
  testWidgets(
      'StaffSecurityScreen renders refined Desktop Admin layout at 1440x900 with zero overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final staffProvider =
        StaffUserProvider(service: _FakeStaffUserService());
    final authProvider = _makeAuthProvider(role: 'admin');

    await tester.pumpWidget(
      _buildScreenHarness(
        authProvider: authProvider,
        staffProvider: staffProvider,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Administration'), findsOneWidget);
    expect(find.text('Staff & Security'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Audit Logs'), findsOneWidget);
    expect(find.text('Scheduled Jobs'), findsOneWidget);
    expect(find.text('Admin Access'), findsOneWidget);
    expect(find.text('Total Staff'), findsOneWidget);
    expect(find.text('04 Users'), findsOneWidget);
    expect(find.text('03 Active'), findsOneWidget);
    expect(find.text('01 Disabled'), findsOneWidget);
    expect(find.text('Session verified'), findsOneWidget);

    // Refined design omits technical banners
    expect(find.textContaining('token_version'), findsNothing);
    expect(find.textContaining('Administrative Self-Lockout Protection'),
        findsNothing);

    // Both cards rendered with live staff rows + Add Staff / Edit actions
    expect(find.text('Change Password'), findsOneWidget);
    expect(find.text('Staff Accounts'), findsOneWidget);
    expect(find.byKey(const Key('staff_add_button')), findsOneWidget);
    expect(find.byKey(const Key('staff_edit_btn_1')), findsOneWidget);
    expect(find.text('admin'), findsOneWidget);
    expect(find.text('dileesha_admin'), findsOneWidget);
    expect(find.text('nimal_pharm'), findsOneWidget);
    expect(find.text('kasun_pharm'), findsOneWidget);
  });

  testWidgets(
      'StaffSecurityScreen adapts cleanly at mobile 390x844 with zero overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final staffProvider =
        StaffUserProvider(service: _FakeStaffUserService());
    final authProvider = _makeAuthProvider(role: 'admin');

    await tester.pumpWidget(
      _buildScreenHarness(
        authProvider: authProvider,
        staffProvider: staffProvider,
        showMenuButton: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard_menu_button')), findsOneWidget);
    expect(find.text('Administration'), findsOneWidget);
    expect(find.text('Staff'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Audit'), findsOneWidget);
    expect(find.text('Jobs'), findsOneWidget);
    expect(find.text('Change Password'), findsOneWidget);
    expect(find.text('nimal_pharm'), findsOneWidget);
  });

  testWidgets(
      'StaffSecurityScreen adapts cleanly at tablet 862x692 with zero overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(862, 692);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final staffProvider =
        StaffUserProvider(service: _FakeStaffUserService());
    final authProvider = _makeAuthProvider(role: 'admin');

    await tester.pumpWidget(
      _buildScreenHarness(
        authProvider: authProvider,
        staffProvider: staffProvider,
        showMenuButton: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard_menu_button')), findsOneWidget);
    expect(find.text('Administration'), findsOneWidget);
    expect(find.text('Change Password'), findsOneWidget);
    expect(find.text('nimal_pharm'), findsOneWidget);
  });

  testWidgets(
      'StaffSecurityScreen hides KPI strip, Staff Accounts, Pharmacy Settings, Audit Logs, and Scheduled Jobs for Pharmacist while allowing Server Connection',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final staffProvider =
        StaffUserProvider(service: _FakeStaffUserService());
    final authProvider = _makeAuthProvider(role: 'pharmacist');
    final fakeAdminSvc = _FakeAdminSettingsService();
    final workspaceProvider = AdminWorkspaceProvider(service: fakeAdminSvc);
    final serverConfigProvider = ServerConfigProvider(
      storage: _InMemoryTokenStorage(),
      service: fakeAdminSvc,
    );

    await tester.pumpWidget(
      _buildScreenHarness(
        authProvider: authProvider,
        staffProvider: staffProvider,
        workspaceProvider: workspaceProvider,
        serverConfigProvider: serverConfigProvider,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Account Security'), findsWidgets);
    expect(find.text('Server Connection'), findsOneWidget);
    expect(find.byKey(const Key('admin_tab_audit')), findsNothing);
    expect(find.byKey(const Key('admin_tab_jobs')), findsNothing);
    expect(find.text('Pharmacist'), findsOneWidget);
    expect(find.text('Change Password'), findsOneWidget);
    expect(find.byKey(const Key('staff_accounts_section')), findsNothing);
    expect(find.text('Total Staff'), findsNothing);
    expect(find.byKey(const Key('staff_refresh_button')), findsNothing);

    // Pharmacist can switch to Server Connection tab without seeing Pharmacy Settings
    await tester.tap(find.byKey(const Key('admin_tab_settings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('server_connection_card')), findsOneWidget);
    expect(find.byKey(const Key('pharmacy_settings_card')), findsNothing);
    expect(find.byKey(const Key('app_release_version_text')), findsOneWidget);
    expect(
      find.text(
        '${AppReleaseInfo.appName} · ${AppReleaseInfo.formattedDisplayVersion}',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
      'Change Password submits rotated token and handles wrong current password inline',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var shouldFailWrongPwd = true;
    final mockClient = MockClient((request) async {
      if (shouldFailWrongPwd) {
        return http.Response(
          jsonEncode({
            'success': false,
            'error': {
              'code': 'AUTH_INVALID_CREDENTIALS',
              'message': 'Current password is incorrect.',
            },
          }),
          401,
        );
      }
      return http.Response(
        jsonEncode({
          'success': true,
          'data': {
            'message':
                'Password changed successfully. Prior sessions have been invalidated.',
            'token': 'rotated-jwt',
            'user': {'id': 3, 'username': 'nimal_pharm', 'role': 'pharmacist'},
            'expiresIn': '8h',
          },
        }),
        200,
      );
    });

    final authProvider =
        _makeAuthProvider(role: 'pharmacist', httpClient: mockClient);
    final staffProvider =
        StaffUserProvider(service: _FakeStaffUserService());

    await tester.pumpWidget(
      _buildScreenHarness(
        authProvider: authProvider,
        staffProvider: staffProvider,
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('pwd_current_field')),
      'WrongPass123',
    );
    await tester.enterText(
      find.byKey(const Key('pwd_new_field')),
      'Medix@2026!',
    );
    await tester.enterText(
      find.byKey(const Key('pwd_confirm_field')),
      'Medix@2026!',
    );
    await tester.tap(find.byKey(const Key('pwd_submit_button')));
    await tester.pumpAndSettle();

    expect(find.text('Current password is incorrect.'), findsOneWidget);
    expect(authProvider.isAuthenticated, isTrue);

    // Fix current password and succeed
    shouldFailWrongPwd = false;
    await tester.enterText(
      find.byKey(const Key('pwd_current_field')),
      'CorrectPass123',
    );
    await tester.tap(find.byKey(const Key('pwd_submit_button')));
    await tester.pumpAndSettle();

    expect(authProvider.token, 'rotated-jwt');
    expect(find.textContaining('Password changed successfully'), findsOneWidget);
  });

  testWidgets(
      'Admin can deactivate staff, promote pharmacist, and see AUTH_LAST_ADMIN_PROTECTED banner',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = _FakeStaffUserService();
    final staffProvider = StaffUserProvider(service: service);
    final authProvider = _makeAuthProvider(role: 'admin');

    await tester.pumpWidget(
      _buildScreenHarness(
        authProvider: authProvider,
        staffProvider: staffProvider,
      ),
    );
    await tester.pumpAndSettle();

    // 1. Deactivate nimal_pharm (#3)
    await tester.tap(find.byKey(const Key('staff_status_btn_3')));
    await tester.pumpAndSettle();
    expect(find.text('Deactivate Staff Account?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('staff_dialog_confirm')));
    await tester.pumpAndSettle();
    expect(find.text('02 Disabled'), findsOneWidget);

    // 2. Promote nimal_pharm (#3)
    await tester.tap(find.byKey(const Key('staff_role_btn_3')));
    await tester.pumpAndSettle();
    expect(find.text('Change Role to Administrator?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('staff_dialog_confirm')));
    await tester.pumpAndSettle();
    expect(staffProvider.adminCount, 3);

    // 3. Trigger AUTH_LAST_ADMIN_PROTECTED inline callout
    service.blockLastAdmin = true;
    await tester.tap(find.byKey(const Key('staff_status_btn_2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('staff_dialog_confirm')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('staff_action_error_banner')), findsOneWidget);
    expect(find.text('Action Blocked — Last Active Admin'), findsOneWidget);
    expect(find.text('403 Forbidden'), findsOneWidget);
    expect(find.text('code: AUTH_LAST_ADMIN_PROTECTED'), findsOneWidget);

    await tester.tap(find.byKey(const Key('staff_action_error_dismiss')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('staff_action_error_banner')), findsNothing);
  });

  testWidgets(
      'Tapping sidebar account card in AdminDashboardScreen opens StaffSecurityScreen inside shell',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authProvider = _makeAuthProvider(role: 'admin');
    final staffProvider =
        StaffUserProvider(service: _FakeStaffUserService());

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
          ChangeNotifierProvider(create: (_) => DashboardProvider()),
          ChangeNotifierProvider<StaffUserProvider>.value(value: staffProvider),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const AdminDashboardScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('sidebar_account_button')));
    await tester.pumpAndSettle();

    expect(find.text('Administration'), findsOneWidget);
    expect(find.text('Change Password'), findsOneWidget);
    expect(find.text('nimal_pharm'), findsOneWidget);
    // Persistent desktop sidebar remains mounted
    expect(find.text('Medixmart Plus'), findsOneWidget);
  });

  testWidgets(
      'Admin can create staff, handle 409 duplicate username, and edit staff with last-admin guard',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final staffService = _FakeStaffUserService();
    final staffProvider = StaffUserProvider(service: staffService);
    final authProvider = _makeAuthProvider(role: 'admin');
    final fakeAdminSvc = _FakeAdminSettingsService();
    final workspaceProvider = AdminWorkspaceProvider(service: fakeAdminSvc);

    await tester.pumpWidget(
      _buildScreenHarness(
        authProvider: authProvider,
        staffProvider: staffProvider,
        workspaceProvider: workspaceProvider,
      ),
    );
    await tester.pumpAndSettle();

    // Open Add Staff Account dialog
    await tester.tap(find.byKey(const Key('staff_add_button')));
    await tester.pumpAndSettle();
    expect(find.text('Add Staff Account'), findsOneWidget);

    // Duplicate username shows inline error
    await tester.enterText(
      find.byKey(const Key('staff_dialog_username_field')),
      'nimal_pharm',
    );
    await tester.enterText(
      find.byKey(const Key('staff_dialog_password_field')),
      'Medix@2026!',
    );
    await tester.enterText(
      find.byKey(const Key('staff_dialog_confirm_password_field')),
      'Medix@2026!',
    );
    await tester.tap(find.byKey(const Key('staff_dialog_submit_button')));
    await tester.pumpAndSettle();
    expect(find.text("Username 'nimal_pharm' already exists."), findsOneWidget);

    // Enter unique username and create
    await tester.enterText(
      find.byKey(const Key('staff_dialog_username_field')),
      'ruwan_pharm',
    );
    await tester.tap(find.byKey(const Key('staff_dialog_submit_button')));
    await tester.pumpAndSettle();

    expect(find.text('ruwan_pharm'), findsOneWidget);
    expect(find.text('05 Users'), findsOneWidget);

    // Open Edit dialog on dileesha_admin (#2) and trigger AUTH_LAST_ADMIN_PROTECTED
    staffService.blockLastAdmin = true;
    await tester.tap(find.byKey(const Key('staff_edit_btn_2')));
    await tester.pumpAndSettle();
    expect(find.text('Edit Staff Account'), findsOneWidget);

    await tester.tap(find.byKey(const Key('staff_dialog_role_pharmacist')));
    await tester.tap(find.byKey(const Key('staff_dialog_submit_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('staff_dialog_last_admin_banner')),
        findsOneWidget);
    expect(find.text('Action Blocked — Last Active Admin'), findsOneWidget);

    // Unblock and save username change
    staffService.blockLastAdmin = false;
    await tester.enterText(
      find.byKey(const Key('staff_dialog_username_field')),
      'dileesha_lead',
    );
    await tester.tap(find.byKey(const Key('staff_dialog_submit_button')));
    await tester.pumpAndSettle();

    expect(find.text('dileesha_lead'), findsOneWidget);
  });

  testWidgets(
      'Admin can configure Pharmacy Settings, test/save/reset Server Connection, and filter Audit Logs on desktop and mobile',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      ApiConfig.customHost = '';
    });

    final storage = _InMemoryTokenStorage();
    final staffProvider =
        StaffUserProvider(service: _FakeStaffUserService());
    final authProvider = _makeAuthProvider(role: 'admin');
    final fakeAdminSvc = _FakeAdminSettingsService();
    final workspaceProvider = AdminWorkspaceProvider(service: fakeAdminSvc);
    final serverConfigProvider = ServerConfigProvider(
      storage: storage,
      service: fakeAdminSvc,
    );

    await tester.pumpWidget(
      _buildScreenHarness(
        authProvider: authProvider,
        staffProvider: staffProvider,
        workspaceProvider: workspaceProvider,
        serverConfigProvider: serverConfigProvider,
      ),
    );
    await tester.pumpAndSettle();

    // 1. Switch to Settings tab
    await tester.tap(find.byKey(const Key('admin_tab_settings')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('pharmacy_settings_card')), findsOneWidget);
    expect(find.byKey(const Key('server_connection_card')), findsOneWidget);

    // Validate expiry alert months bounds (37 rejected)
    await tester.enterText(
      find.byKey(const Key('settings_expiry_months_field')),
      '37',
    );
    await tester.tap(find.byKey(const Key('settings_save_button')));
    await tester.pumpAndSettle();
    expect(find.text('Enter a whole number between 1 and 36.'), findsOneWidget);

    // Fix expiry months and save
    await tester.enterText(
      find.byKey(const Key('settings_expiry_months_field')),
      '8',
    );
    await tester.tap(find.byKey(const Key('settings_save_button')));
    await tester.pumpAndSettle();
    expect(fakeAdminSvc.settings.expiryAlertMonths, 8);

    // Test Connection & Save Server Address
    await tester.enterText(
      find.byKey(const Key('server_host_input_field')),
      '192.168.1.100',
    );
    await tester.tap(find.byKey(const Key('server_test_connection_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('server_health_banner')), findsOneWidget);
    expect(find.text('Connected · PostgreSQL Healthy'), findsOneWidget);

    await tester.tap(find.byKey(const Key('server_save_address_button')));
    await tester.pumpAndSettle();
    expect(ApiConfig.baseUrl, 'http://192.168.1.100:3000/api');
    expect(
      await storage.read(ServerConfigProvider.storageKey),
      '192.168.1.100',
    );

    await tester.tap(find.byKey(const Key('server_reset_default_button')));
    await tester.pumpAndSettle();
    expect(ApiConfig.customHost, isEmpty);

    // 2. Switch to Audit Logs tab
    await tester.tap(find.byKey(const Key('admin_tab_audit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('audit_logs_card')), findsOneWidget);
    expect(find.byKey(const Key('audit_row_1')), findsOneWidget);
    expect(find.byKey(const Key('audit_row_2')), findsOneWidget);
    expect(find.byKey(const Key('audit_row_3')), findsOneWidget);

    // Filter by USER_CREATED
    await tester.tap(find.byKey(const Key('audit_filter_USER_CREATED')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('audit_row_2')), findsOneWidget);
    expect(find.byKey(const Key('audit_row_1')), findsNothing);

    // Verify Mobile 390px renders Audit Logs & Settings with zero overflow
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('audit_mobile_card_2')), findsOneWidget);

    await tester.tap(find.byKey(const Key('admin_tab_settings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('server_connection_card')), findsOneWidget);
    expect(find.byKey(const Key('pharmacy_settings_card')), findsOneWidget);
    expect(find.byKey(const Key('app_release_version_text')), findsOneWidget);
  });
}
