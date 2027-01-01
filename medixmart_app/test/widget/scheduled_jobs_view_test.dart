import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/config/app_theme.dart';
import 'package:medixmart_app/models/admin_models.dart';
import 'package:medixmart_app/models/alert_model.dart';
import 'package:medixmart_app/models/staff_user_model.dart';
import 'package:medixmart_app/models/user_model.dart';
import 'package:medixmart_app/providers/admin_workspace_provider.dart';
import 'package:medixmart_app/providers/auth_provider.dart';
import 'package:medixmart_app/providers/staff_user_provider.dart';
import 'package:medixmart_app/screens/administration/staff_security_screen.dart';
import 'package:medixmart_app/services/admin_settings_service.dart';
import 'package:medixmart_app/services/alert_service.dart';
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

class _NoOpAuthService extends AuthService {
  const _NoOpAuthService();

  @override
  Future<void> logout(String token) async {}
}

class _FakeStaffUserService extends StaffUserService {
  _FakeStaffUserService() : super(ApiClient());

  @override
  Future<List<StaffUserModel>> fetchUsers() async => [
        StaffUserModel(
          id: 1,
          username: 'admin',
          role: 'admin',
          isActive: true,
          passwordChangedAt: DateTime.utc(2026, 12, 1),
          createdAt: DateTime.utc(2026, 10, 1),
        ),
      ];
}

class _FakeJobsAdminService extends AdminSettingsService {
  _FakeJobsAdminService({
    JobsObservabilityReportModel? initialReport,
    this.fetchCompleter,
  })  : report = initialReport ?? _sampleReport(),
        super(ApiClient());

  JobsObservabilityReportModel report;
  Completer<JobsObservabilityReportModel>? fetchCompleter;
  int fetchJobsCount = 0;

  static JobsObservabilityReportModel _sampleReport() {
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
          lastRunTime: DateTime(2026, 12, 5, 6, 0),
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
          id: 40,
          jobName: 'expiryJob',
          triggerSource: 'cron',
          status: 'success',
          summary: const {
            'expired_alerts_created': 1,
            'warning_alerts_created': 4,
            'alerts_auto_resolved': 2,
          },
          durationMs: 124,
          startedAt: DateTime(2026, 12, 5, 6, 0),
          completedAt: DateTime(2026, 12, 5, 6, 0, 0, 124),
        ),
        JobExecutionLogModel(
          id: 39,
          jobName: 'expiryJob',
          triggerSource: 'manual',
          status: 'success',
          summary: const {
            'expired_alerts_created': 0,
            'warning_alerts_created': 2,
            'alerts_auto_resolved': 1,
          },
          durationMs: 98,
          startedAt: DateTime(2026, 12, 4, 15, 22),
          completedAt: DateTime(2026, 12, 4, 15, 22, 0, 98),
        ),
        JobExecutionLogModel(
          id: 38,
          jobName: 'expiryJob',
          triggerSource: 'startup_catchup',
          status: 'failed',
          errorMessage: 'Database connection reset during expiry scan',
          durationMs: 412,
          startedAt: DateTime(2026, 12, 4, 8, 5),
          completedAt: DateTime(2026, 12, 4, 8, 5, 0, 412),
        ),
        JobExecutionLogModel(
          id: 37,
          jobName: 'birthdayJob',
          triggerSource: 'cron',
          status: 'skipped',
          summary: const {'reason': 'already_ran_today'},
          durationMs: 6,
          startedAt: DateTime(2026, 12, 3, 6, 0),
          completedAt: DateTime(2026, 12, 3, 6, 0, 0, 6),
        ),
      ],
    );
  }

  bool failNextFetch = false;

  @override
  Future<JobsObservabilityReportModel> fetchJobsStatus() async {
    fetchJobsCount++;
    if (fetchCompleter != null) {
      return fetchCompleter!.future;
    }
    if (failNextFetch) {
      failNextFetch = false;
      throw const ApiException(
        code: 'INTERNAL_ERROR',
        message: 'Live refresh timed out.',
        statusCode: 503,
      );
    }
    return report;
  }

  @override
  Future<PharmacySettingsModel> fetchSettings() async =>
      const PharmacySettingsModel(
        pharmacyName: 'Medixmart Pharmacy',
        defaultReorderLevel: 10,
        expiryAlertMonths: 7,
        currencyCode: 'LKR',
      );

  @override
  Future<List<AdminAuditLogModel>> fetchAuditLogs({int limit = 25}) async =>
      const [];
}

class _FakeJobsAlertService extends AlertService {
  _FakeJobsAlertService({
    this.expiryCompleter,
  }) : super(ApiClient());

  Completer<ExpiryCheckResult>? expiryCompleter;
  int expiryRunCount = 0;
  int lowStockRunCount = 0;

  bool failExpiry = false;
  bool failLowStock = false;

  @override
  Future<ExpiryCheckResult> runExpiryCheck({int? monthsAhead}) async {
    expiryRunCount++;
    if (expiryCompleter != null) {
      return expiryCompleter!.future;
    }
    if (failExpiry) {
      throw const ApiException(
        code: 'INTERNAL_ERROR',
        message: 'Expiry engine failed on server.',
        statusCode: 500,
      );
    }
    return const ExpiryCheckResult(
      message: 'Expiry check complete.',
      expiredAlertsCreated: 2,
      warningAlertsCreated: 5,
      alertsAutoResolved: 1,
    );
  }

  @override
  Future<LowStockScanResult> runLowStockScan() async {
    lowStockRunCount++;
    if (failLowStock) {
      throw const ApiException(
        code: 'INTERNAL_ERROR',
        message: 'Low-stock scan failed on server.',
        statusCode: 500,
      );
    }
    return const LowStockScanResult(
      message: 'Low-stock check completed.',
      medicinesChecked: 142,
      alertsCreated: 3,
      alertsResolved: 1,
    );
  }
}

AuthProvider _makeAuthProvider({required String role}) {
  return AuthProvider(
    authService: const _NoOpAuthService(),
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

Widget _buildHarness({
  required AuthProvider authProvider,
  required StaffUserProvider staffProvider,
  required AdminWorkspaceProvider workspaceProvider,
  bool showMenuButton = false,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
      ChangeNotifierProvider<StaffUserProvider>.value(value: staffProvider),
      ChangeNotifierProvider<AdminWorkspaceProvider>.value(
        value: workspaceProvider,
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

void main() {
  testWidgets(
      'Scheduled Jobs Desktop layout (1440x900) matches updated Figma copy and renders 6-column table cleanly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminService = _FakeJobsAdminService();
    final alertService = _FakeJobsAlertService();
    final workspace = AdminWorkspaceProvider(
      service: adminService,
      alertService: alertService,
      clock: () => DateTime(2026, 12, 5, 14, 30),
    );
    final auth = _makeAuthProvider(role: 'admin');
    final staff = StaffUserProvider(service: _FakeStaffUserService());

    await tester.pumpWidget(
      _buildHarness(
        authProvider: auth,
        staffProvider: staff,
        workspaceProvider: workspace,
      ),
    );
    await tester.pumpAndSettle();

    // Tap the 4th Admin tab: Scheduled Jobs
    expect(find.byKey(const Key('admin_tab_jobs')), findsOneWidget);
    expect(find.text('Scheduled Jobs'), findsOneWidget);
    await tester.tap(find.byKey(const Key('admin_tab_jobs')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(adminService.fetchJobsCount, 1);

    // KPI overview strip (updated Figma copy)
    expect(find.text('ACTIVE SCHEDULERS'), findsOneWidget);
    expect(find.text('01 Registered'), findsOneWidget);
    expect(find.text('0 running now'), findsOneWidget);
    expect(find.text('LAST SCHEDULED RUN'), findsOneWidget);
    expect(find.text('Today, 06:00'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('RECENT EXECUTIONS (4)'), findsOneWidget);
    expect(find.text('2 / 4 Succeeded'), findsOneWidget);
    expect(find.text('1 failed · 1 skipped'), findsOneWidget);

    // Registered job & Low-Stock engine cards
    expect(find.text('Daily Expiry Check'), findsOneWidget);
    expect(find.text('expiryJob · 0 6 * * * · Asia/Colombo'), findsOneWidget);
    expect(find.text('Scheduled · Idle'), findsOneWidget);
    expect(find.text('Low-Stock Threshold Engine'), findsOneWidget);
    expect(find.text('Trigger Active'), findsOneWidget);
    expect(find.byKey(const Key('jobs_run_expiry_button')), findsOneWidget);
    expect(find.byKey(const Key('jobs_run_low_stock_button')), findsOneWidget);

    // Execution history header with accurate session/scheduler copy (no raw API endpoint)
    expect(find.text('Job Execution History'), findsOneWidget);
    expect(
      find.text(
        'Recent persisted scheduler executions (cron & startup catch-ups). On-demand sweeps update card telemetry for this session.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('GET /api/jobs/status'), findsNothing);
    expect(find.text('Showing 4 of 4 runs'), findsOneWidget);

    // Desktop table columns & rows
    final historyCard = find.byKey(const Key('jobs_history_card'));
    expect(
      find.descendant(of: historyCard, matching: find.text('STARTED AT')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: historyCard, matching: find.text('JOB NAME')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: historyCard, matching: find.text('TRIGGER')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: historyCard, matching: find.text('DURATION')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('jobs_row_40')), findsOneWidget);
    expect(find.byKey(const Key('jobs_row_38')), findsOneWidget);
    expect(
      find.text('Database connection reset during expiry scan'),
      findsOneWidget,
    );
  });

  testWidgets(
      'Scheduled Jobs Mobile layout (390x844) renders compact tabs, tiles, 48dp CTA buttons, and mobile cards with zero overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminService = _FakeJobsAdminService();
    final alertService = _FakeJobsAlertService();
    final workspace = AdminWorkspaceProvider(
      service: adminService,
      alertService: alertService,
    );
    final auth = _makeAuthProvider(role: 'admin');
    final staff = StaffUserProvider(service: _FakeStaffUserService());

    await tester.pumpWidget(
      _buildHarness(
        authProvider: auth,
        staffProvider: staff,
        workspaceProvider: workspace,
        showMenuButton: true,
      ),
    );
    await tester.pumpAndSettle();

    // Compact 4-tab bar labels matching Figma Mobile 163:1438
    expect(find.text('Staff'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Audit'), findsOneWidget);
    expect(find.text('Jobs'), findsOneWidget);

    await tester.tap(find.byKey(const Key('admin_tab_jobs')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('SCHEDULERS'), findsOneWidget);
    expect(find.text('01 Active'), findsOneWidget);
    expect(find.text('LAST 4 RUNS'), findsOneWidget);
    expect(find.text('2 OK · 1 Failed'), findsOneWidget);

    // Compact mobile cards and 48dp button touch targets
    expect(find.text('Daily Expiry Check'), findsOneWidget);
    expect(find.text('Low-Stock Engine'), findsOneWidget);
    expect(find.byKey(const Key('jobs_mobile_card_40')), findsOneWidget);
    expect(find.byKey(const Key('jobs_mobile_card_38')), findsOneWidget);

    final expiryBtnSize =
        tester.getSize(find.byKey(const Key('jobs_run_expiry_button')));
    final lowStockBtnSize =
        tester.getSize(find.byKey(const Key('jobs_run_low_stock_button')));
    expect(expiryBtnSize.height, greaterThanOrEqualTo(48));
    expect(lowStockBtnSize.height, greaterThanOrEqualTo(48));
  });

  testWidgets(
      'Execution history filters by status, job name, and search query, and clears via Clear Filters',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminService = _FakeJobsAdminService();
    final workspace = AdminWorkspaceProvider(
      service: adminService,
      alertService: _FakeJobsAlertService(),
    )..setActiveTab(AdminWorkspaceTab.scheduledJobs);
    final auth = _makeAuthProvider(role: 'admin');
    final staff = StaffUserProvider(service: _FakeStaffUserService());

    await tester.pumpWidget(
      _buildHarness(
        authProvider: auth,
        staffProvider: staff,
        workspaceProvider: workspace,
      ),
    );
    await tester.pumpAndSettle();

    // Filter by Failed chip
    await tester.tap(find.byKey(const Key('jobs_status_filter_failed')));
    await tester.pumpAndSettle();
    expect(find.text('Showing 1 of 4 runs'), findsOneWidget);
    expect(find.byKey(const Key('jobs_row_38')), findsOneWidget);
    expect(find.byKey(const Key('jobs_row_40')), findsNothing);

    // Filter back to All, then filter by job name dropdown -> birthdayJob
    await tester.tap(find.byKey(const Key('jobs_status_filter_ALL')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('jobs_name_filter_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('birthdayJob').last);
    await tester.pumpAndSettle();
    expect(find.text('Showing 1 of 4 runs'), findsOneWidget);
    expect(find.byKey(const Key('jobs_row_37')), findsOneWidget);

    // Search for a non-matching term -> shows empty filtered state with Clear Filters
    await tester.enterText(
      find.byKey(const Key('jobs_search_bar')),
      'no-matching-run-xyz',
    );
    await tester.pumpAndSettle();
    expect(find.text('No job runs match your filters'), findsOneWidget);
    expect(find.text('Clear Filters'), findsOneWidget);

    await tester.ensureVisible(find.text('Clear Filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear Filters'));
    await tester.pumpAndSettle();
    expect(find.text('Showing 4 of 4 runs'), findsOneWidget);
    expect(find.byKey(const Key('jobs_row_40')), findsOneWidget);
  });

  testWidgets(
      'Manual Expiry Check and Low-Stock Scan trigger endpoints, guard tab switches while in flight, and update card telemetry',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final expiryCompleter = Completer<ExpiryCheckResult>();
    final adminService = _FakeJobsAdminService();
    final alertService = _FakeJobsAlertService(
      expiryCompleter: expiryCompleter,
    );
    var alertCallbackCount = 0;

    final workspace = AdminWorkspaceProvider(
      service: adminService,
      alertService: alertService,
      onAlertEngineCompleted: () => alertCallbackCount++,
      clock: () => DateTime(2026, 12, 5, 16, 45),
    )..setActiveTab(AdminWorkspaceTab.scheduledJobs);
    final auth = _makeAuthProvider(role: 'admin');
    final staff = StaffUserProvider(service: _FakeStaffUserService());

    await tester.pumpWidget(
      _buildHarness(
        authProvider: auth,
        staffProvider: staff,
        workspaceProvider: workspace,
      ),
    );
    await tester.pumpAndSettle();
    expect(adminService.fetchJobsCount, 1);

    // Start manual Expiry Check (stays in flight)
    await tester.tap(find.byKey(const Key('jobs_run_expiry_button')));
    await tester.pump();

    expect(workspace.isRunningExpiryCheck, isTrue);
    expect(workspace.isRunningJobAction, isTrue);

    // Attempt to switch tabs while sweep is in flight -> blocked with snackbar
    await tester.tap(find.byKey(const Key('admin_tab_settings')));
    await tester.pump();
    expect(workspace.activeTab, AdminWorkspaceTab.scheduledJobs);
    expect(
      find.text('Please wait for the current request to complete.'),
      findsOneWidget,
    );

    // Complete Expiry Check
    expiryCompleter.complete(
      const ExpiryCheckResult(
        message: 'Expiry check complete.',
        expiredAlertsCreated: 2,
        warningAlertsCreated: 5,
        alertsAutoResolved: 1,
      ),
    );
    await tester.pumpAndSettle();

    expect(alertService.expiryRunCount, 1);
    expect(alertCallbackCount, 1);
    expect(adminService.fetchJobsCount, 2);
    expect(
      find.text(
        'Last output: 2 expired · 5 return-window warnings · 1 auto-resolved',
      ),
      findsOneWidget,
    );

    // Run Low-Stock Scan
    await tester.tap(find.byKey(const Key('jobs_run_low_stock_button')));
    await tester.pumpAndSettle();

    expect(alertService.lowStockRunCount, 1);
    expect(alertCallbackCount, 2);
    expect(adminService.fetchJobsCount, 3);
    expect(find.text('142 Medicines'), findsOneWidget);
    expect(
      find.text(
        'Last sweep: 142 medicines checked · 3 alerts created · 1 auto-resolved',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
      'Scheduled Jobs renders loading, error with Retry recovery, and empty history states',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final pendingFetch = Completer<JobsObservabilityReportModel>();
    final adminService = _FakeJobsAdminService(fetchCompleter: pendingFetch);
    final workspace = AdminWorkspaceProvider(
      service: adminService,
      alertService: _FakeJobsAlertService(),
    )..setActiveTab(AdminWorkspaceTab.scheduledJobs);

    await tester.pumpWidget(
      _buildHarness(
        authProvider: _makeAuthProvider(role: 'admin'),
        staffProvider: StaffUserProvider(service: _FakeStaffUserService()),
        workspaceProvider: workspace,
      ),
    );
    await tester.pump();
    await tester.pump();

    // Loading state
    expect(find.text('Loading scheduled jobs...'), findsOneWidget);

    // Fail the initial request -> error state
    pendingFetch.completeError(
      const ApiException(
        code: 'INTERNAL_ERROR',
        message: 'Scheduler service unavailable.',
        statusCode: 503,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Unable to load scheduled jobs'), findsOneWidget);
    expect(find.text('Scheduler service unavailable.'), findsOneWidget);

    // Retry succeeds with empty execution logs
    adminService.fetchCompleter = null;
    adminService.report = const JobsObservabilityReportModel(
      activeCount: 0,
      anyRunning: false,
      jobs: [],
      recentLogs: [],
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('00 Registered'), findsOneWidget);
    expect(find.text('No job executions recorded yet'), findsOneWidget);
  });

  testWidgets(
      'Pharmacist role cannot see Scheduled Jobs tab or force-open ScheduledJobsView',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminService = _FakeJobsAdminService();
    final workspace = AdminWorkspaceProvider(
      service: adminService,
      alertService: _FakeJobsAlertService(),
    )..setActiveTab(AdminWorkspaceTab.scheduledJobs);

    await tester.pumpWidget(
      _buildHarness(
        authProvider: _makeAuthProvider(role: 'pharmacist'),
        staffProvider: StaffUserProvider(service: _FakeStaffUserService()),
        workspaceProvider: workspace,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('admin_tab_jobs')), findsNothing);
    expect(find.byKey(const Key('scheduled_jobs_view')), findsNothing);
    expect(find.text('Change Password'), findsOneWidget);
    expect(adminService.fetchJobsCount, 0);
  });

  testWidgets(
      'Renders inline refresh error banner when refresh fails after initial load and recovers on Retry',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminService = _FakeJobsAdminService();
    final workspace = AdminWorkspaceProvider(
      service: adminService,
      alertService: _FakeJobsAlertService(),
    )..setActiveTab(AdminWorkspaceTab.scheduledJobs);

    await tester.pumpWidget(
      _buildHarness(
        authProvider: _makeAuthProvider(role: 'admin'),
        staffProvider: StaffUserProvider(service: _FakeStaffUserService()),
        workspaceProvider: workspace,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('jobs_refresh_error_banner')), findsNothing);

    // Subsequent Refresh fails while keeping previously loaded report visible
    adminService.failNextFetch = true;
    await tester.tap(find.byKey(const Key('staff_refresh_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('jobs_refresh_error_banner')), findsOneWidget);
    expect(
      find.textContaining('Live refresh timed out.'),
      findsOneWidget,
    );
    expect(find.text('Daily Expiry Check'), findsOneWidget);

    // Retry clears the banner cleanly
    await tester.tap(find.byKey(const Key('jobs_refresh_error_retry_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('jobs_refresh_error_banner')), findsNothing);
  });

  testWidgets(
      'Two-job backend payload renders birthdayJob without duplicate DURATION/STATUS and aligns failed expiryJob card telemetry to newest run',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminService = _FakeJobsAdminService(
      initialReport: JobsObservabilityReportModel(
        activeCount: 2,
        anyRunning: false,
        jobs: [
          // Backend expiryJob failed at 07:00 while keeping 06:00 lastRunTime/lastRunStats
          RegisteredJobStatusModel(
            name: 'expiryJob',
            isScheduled: true,
            isRunning: false,
            cronExpression: '0 6 * * *',
            timezone: 'Asia/Colombo',
            expiryWindowMonths: 7,
            lastRunTime: DateTime(2026, 12, 5, 6, 0),
            lastRunStatus: 'failed',
            lastRunStats: const {
              'expired_alerts_created': 9,
              'warning_alerts_created': 9,
              'alerts_auto_resolved': 9,
            },
          ),
          // Backend birthdayJob succeeded at 08:00 without writing job_execution_logs
          RegisteredJobStatusModel(
            name: 'birthdayJob',
            isScheduled: true,
            isRunning: false,
            cronExpression: '0 8 * * *',
            timezone: 'Asia/Colombo',
            lastRunTime: DateTime(2026, 12, 5, 8, 0),
            lastRunStatus: 'success',
          ),
        ],
        recentLogs: [
          JobExecutionLogModel(
            id: 50,
            jobName: 'expiryJob',
            triggerSource: 'cron',
            status: 'failed',
            errorMessage: 'Connection lost during expiry query',
            durationMs: 501,
            startedAt: DateTime(2026, 12, 5, 7, 0),
            completedAt: DateTime(2026, 12, 5, 7, 0, 1),
          ),
        ],
      ),
    );
    final workspace = AdminWorkspaceProvider(
      service: adminService,
      alertService: _FakeJobsAlertService(),
      clock: () => DateTime(2026, 12, 5, 9, 0),
    )..setActiveTab(AdminWorkspaceTab.scheduledJobs);

    await tester.pumpWidget(
      _buildHarness(
        authProvider: _makeAuthProvider(role: 'admin'),
        staffProvider: StaffUserProvider(service: _FakeStaffUserService()),
        workspaceProvider: workspace,
      ),
    );
    await tester.pumpAndSettle();

    // Global KPI pairs birthdayJob's 08:00 timestamp with Completed (not expiryJob's Failed log)
    final lastRunKpi = find.byKey(const Key('jobs_kpi_last_run'));
    expect(
      find.descendant(of: lastRunKpi, matching: find.text('Today, 08:00')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: lastRunKpi, matching: find.text('Completed')),
      findsOneWidget,
    );

    // expiryJob card shows the newer 07:00 failed log instead of stale 06:00 success stats
    final expiryCard = find.byKey(const Key('jobs_card_expiryJob'));
    expect(
      find.descendant(of: expiryCard, matching: find.text('2026-12-05 07:00')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: expiryCard, matching: find.text('501 ms · Failed')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: expiryCard,
        matching: find.text('Last output: Connection lost during expiry query'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: expiryCard,
        matching: find.textContaining('9 expired'),
      ),
      findsNothing,
    );

    // birthdayJob card shows '—' for DURATION and 'Success' once under STATUS
    final birthdayCard = find.byKey(const Key('jobs_card_birthdayJob'));
    expect(
      find.descendant(of: birthdayCard, matching: find.text('—')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: birthdayCard, matching: find.text('Success')),
      findsOneWidget,
    );
  });

  testWidgets(
      'Newer server run supersedes session lastManualExpiryRun and search input stays synced across tab switches',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminService = _FakeJobsAdminService();
    final workspace = AdminWorkspaceProvider(
      service: adminService,
      alertService: _FakeJobsAlertService(),
      clock: () => DateTime(2026, 12, 5, 16, 45),
    )..setActiveTab(AdminWorkspaceTab.scheduledJobs);

    await tester.pumpWidget(
      _buildHarness(
        authProvider: _makeAuthProvider(role: 'admin'),
        staffProvider: StaffUserProvider(service: _FakeStaffUserService()),
        workspaceProvider: workspace,
      ),
    );
    await tester.pumpAndSettle();

    // Run manual expiry check -> shows manual telemetry
    await tester.tap(find.byKey(const Key('jobs_run_expiry_button')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Last output: 2 expired · 5 return-window warnings · 1 auto-resolved',
      ),
      findsOneWidget,
    );

    // Server later reports a newer cron run at 18:00 -> supersedes manual snapshot
    adminService.report = JobsObservabilityReportModel(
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
          lastRunTime: DateTime(2026, 12, 5, 18, 0),
          lastRunStatus: 'success',
          lastRunStats: const {
            'expired_alerts_created': 0,
            'warning_alerts_created': 1,
            'alerts_auto_resolved': 3,
          },
        ),
      ],
      recentLogs: const [],
    );
    await tester.tap(find.byKey(const Key('staff_refresh_button')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Last output: 0 expired · 1 return-window warnings · 3 auto-resolved',
      ),
      findsOneWidget,
    );

    // Type search query, switch to Settings, switch back -> search input still matches
    await tester.enterText(
      find.byKey(const Key('jobs_search_bar')),
      'birthday',
    );
    await tester.pumpAndSettle();
    expect(workspace.jobSearchQuery, 'birthday');

    await tester.tap(find.byKey(const Key('admin_tab_settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('admin_tab_jobs')));
    await tester.pumpAndSettle();

    final textField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('jobs_search_bar')),
        matching: find.byType(TextField),
      ),
    );
    expect(textField.controller?.text, 'birthday');
  });

  testWidgets(
      'Mobile history exposes job-name filter dropdown with consistent chip order, and fallback card avoids fabricated schedule metadata when expiryJob is unregistered',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminService = _FakeJobsAdminService(
      initialReport: JobsObservabilityReportModel(
        activeCount: 1,
        anyRunning: false,
        jobs: [
          RegisteredJobStatusModel(
            name: 'birthdayJob',
            isScheduled: true,
            cronExpression: '0 8 * * *',
            timezone: 'Asia/Colombo',
            lastRunTime: DateTime(2026, 12, 5, 8, 0),
            lastRunStatus: 'success',
          ),
        ],
        recentLogs: [
          JobExecutionLogModel(
            id: 60,
            jobName: 'expiryJob',
            triggerSource: 'cron',
            status: 'success',
            startedAt: DateTime(2026, 12, 5, 6, 0),
          ),
          JobExecutionLogModel(
            id: 59,
            jobName: 'birthdayJob',
            triggerSource: 'cron',
            status: 'skipped',
            startedAt: DateTime(2026, 12, 4, 8, 0),
          ),
        ],
      ),
    );
    final alertService = _FakeJobsAlertService()..failExpiry = true;
    final workspace = AdminWorkspaceProvider(
      service: adminService,
      alertService: alertService,
    )..setActiveTab(AdminWorkspaceTab.scheduledJobs);

    await tester.pumpWidget(
      _buildHarness(
        authProvider: _makeAuthProvider(role: 'admin'),
        staffProvider: StaffUserProvider(service: _FakeStaffUserService()),
        workspaceProvider: workspace,
        showMenuButton: true,
      ),
    );
    await tester.pumpAndSettle();

    // Unregistered expiryJob fallback still exposes manual Run Expiry Check without fake 0 6 * * * cron
    expect(find.byKey(const Key('jobs_card_expiryJob')), findsOneWidget);
    expect(find.textContaining('Not registered'), findsOneWidget);
    expect(find.textContaining('0 6 * * *'), findsNothing);
    expect(find.byKey(const Key('jobs_run_expiry_button')), findsOneWidget);

    // Mobile history exposes job-name filter dropdown & consistent Running-before-Skipped order
    expect(find.byKey(const Key('jobs_name_filter_dropdown')), findsOneWidget);
    final runningX = tester
        .getTopLeft(find.byKey(const Key('jobs_status_filter_running')))
        .dx;
    final skippedX = tester
        .getTopLeft(find.byKey(const Key('jobs_status_filter_skipped')))
        .dx;
    expect(runningX, lessThan(skippedX));

    // Manual sweep API error shows snackbar and unlocks controls
    await tester.ensureVisible(find.byKey(const Key('jobs_run_expiry_button')));
    await tester.tap(find.byKey(const Key('jobs_run_expiry_button')));
    await tester.pumpAndSettle();
    expect(find.text('Expiry engine failed on server.'), findsOneWidget);
    expect(workspace.isRunningJobAction, isFalse);
  });
}
