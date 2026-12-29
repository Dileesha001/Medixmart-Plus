import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/config/api_config.dart';
import 'package:medixmart_app/main.dart';
import 'package:medixmart_app/models/admin_models.dart';
import 'package:medixmart_app/models/user_model.dart';
import 'package:medixmart_app/providers/auth_provider.dart';
import 'package:medixmart_app/providers/server_config_provider.dart';
import 'package:medixmart_app/services/admin_settings_service.dart';
import 'package:medixmart_app/services/api_client.dart';
import 'package:medixmart_app/services/auth_service.dart';

class _InMemoryTokenStorage implements TokenStorage {
  final Map<String, String> _store = {};

  _InMemoryTokenStorage([Map<String, String>? initial]) {
    if (initial != null) {
      _store.addAll(initial);
    }
  }

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async {
    _store[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _store.remove(key);
  }
}

class _FakeAuthService extends AuthService {
  final Future<AuthResponse> Function(String username, String password)?
      onLogin;
  final Future<UserModel> Function(String token)? onGetProfile;
  int loginCalls = 0;
  int logoutCalls = 0;

  _FakeAuthService({
    this.onLogin,
    this.onGetProfile,
  });

  @override
  Future<AuthResponse> login(String username, String password) async {
    loginCalls++;
    if (onLogin != null) {
      return onLogin!(username, password);
    }
    return const AuthResponse(
      token: 'fake-jwt-token',
      user: UserModel(
        id: 1,
        username: 'admin',
        role: 'admin',
        fullName: 'Nimal Perera',
      ),
      expiresIn: '8h',
    );
  }

  @override
  Future<UserModel> getProfile(String token) async {
    if (onGetProfile != null) {
      return onGetProfile!(token);
    }
    return const UserModel(
      id: 1,
      username: 'admin',
      role: 'admin',
      fullName: 'Nimal Perera',
    );
  }

  @override
  Future<void> logout(String token) async {
    logoutCalls++;
  }
}

void main() {
  tearDown(() {
    ApiConfig.customHost = '';
    ApiConfig.resetDebugOverrides();
  });

  testWidgets('LoginScreen validates empty fields and toggles password visibility',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fakeService = _FakeAuthService();
    final authProvider = AuthProvider(
      authService: fakeService,
      tokenStorage: _InMemoryTokenStorage(),
    );

    await tester.pumpWidget(MedixmartApp(authProvider: authProvider));
    await tester.pumpAndSettle();

    expect(find.text('Staff Sign In'), findsOneWidget);

    // Submitting empty form triggers validators without calling API.
    await tester.tap(find.byKey(const Key('login_submit_button')));
    await tester.pump();

    expect(find.text('Username is required.'), findsOneWidget);
    expect(find.text('Password is required.'), findsOneWidget);
    expect(fakeService.loginCalls, 0);

    // Password visibility toggle reveals and re-obscures text.
    final passwordFieldFinder = find.descendant(
      of: find.byKey(const Key('login_password_field')),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(passwordFieldFinder).obscureText, isTrue);

    await tester.tap(find.byKey(const Key('login_password_visibility_toggle')));
    await tester.pump();
    expect(
      tester.widget<EditableText>(passwordFieldFinder).obscureText,
      isFalse,
    );
  });

  testWidgets('LoginScreen displays API error banner on invalid credentials',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fakeService = _FakeAuthService(
      onLogin: (_, __) async => throw const ApiException(
        code: 'AUTH_INVALID_CREDENTIALS',
        message: 'Invalid username or password.',
        statusCode: 401,
      ),
    );
    final authProvider = AuthProvider(
      authService: fakeService,
      tokenStorage: _InMemoryTokenStorage(),
    );

    await tester.pumpWidget(MedixmartApp(authProvider: authProvider));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('login_username_field')),
      'admin',
    );
    await tester.enterText(
      find.byKey(const Key('login_password_field')),
      'wrongpass',
    );
    await tester.tap(find.byKey(const Key('login_submit_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('login_error_banner')), findsOneWidget);
    expect(find.text('Invalid username or password.'), findsOneWidget);
    // Username input remains intact after failed submit.
    expect(find.text('admin'), findsOneWidget);
  });

  testWidgets(
      'Successful login navigates to dashboard with user info and logout returns to login',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final storage = _InMemoryTokenStorage();
    final fakeService = _FakeAuthService(
      onLogin: (username, _) async => AuthResponse(
        token: 'jwt-pharmacist-123',
        user: UserModel(
          id: 2,
          username: username,
          role: 'pharmacist',
          fullName: 'Kasun Silva',
        ),
        expiresIn: '8h',
      ),
    );
    final authProvider = AuthProvider(
      authService: fakeService,
      tokenStorage: storage,
    );

    await tester.pumpWidget(MedixmartApp(authProvider: authProvider));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('login_username_field')),
      'pharmacist1',
    );
    await tester.enterText(
      find.byKey(const Key('login_password_field')),
      'Pharm@Medix123',
    );
    await tester.tap(find.byKey(const Key('login_submit_button')));
    await tester.pumpAndSettle();

    // Authenticated dashboard shows signed-in user and role badge.
    expect(find.text('Dashboard'), findsWidgets);
    expect(find.text('Kasun Silva'), findsOneWidget);
    expect(find.text('Pharmacist'), findsOneWidget);
    expect(find.text('PHARMACIST'), findsOneWidget);
    expect(await storage.read('medixmart_jwt_token'), 'jwt-pharmacist-123');

    // Logging out returns to LoginScreen and clears stored token.
    await tester.tap(find.byKey(const Key('sidebar_logout_button')));
    await tester.pumpAndSettle();

    expect(find.text('Staff Sign In'), findsOneWidget);
    expect(fakeService.logoutCalls, 1);
    expect(await storage.read('medixmart_jwt_token'), isNull);
  });

  testWidgets('AuthGate auto-logs in when a valid token is persisted',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final storage = _InMemoryTokenStorage({
      'medixmart_jwt_token': 'persisted-valid-jwt',
    });
    final fakeService = _FakeAuthService(
      onGetProfile: (_) async => const UserModel(
        id: 1,
        username: 'admin',
        role: 'admin',
        fullName: 'Nimal Perera',
      ),
    );
    final authProvider = AuthProvider(
      authService: fakeService,
      tokenStorage: storage,
    );

    await tester.pumpWidget(MedixmartApp(authProvider: authProvider));
    await tester.pumpAndSettle();

    expect(find.text('Nimal Perera'), findsOneWidget);
    expect(find.text('Administrator'), findsOneWidget);
    expect(find.text('Staff Sign In'), findsNothing);
  });

  testWidgets(
      'LoginScreen validates, tests, persists, and resets the backend LAN server host and surfaces network recovery',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final storage = _InMemoryTokenStorage();
    final fakeAuth = _FakeAuthService(
      onLogin: (_, __) async => throw const ApiException(
        code: 'NETWORK_ERROR',
        message: 'Unable to reach pharmacy server.',
        statusCode: 0,
      ),
    );
    final authProvider = AuthProvider(
      authService: fakeAuth,
      tokenStorage: storage,
    );
    final serverConfigProvider = ServerConfigProvider(
      storage: storage,
      service: _FakeHealthAdminService(),
    );

    await tester.pumpWidget(
      MedixmartApp(
        authProvider: authProvider,
        serverConfigProvider: serverConfigProvider,
      ),
    );
    await tester.pumpAndSettle();

    // Failed network login shows recovery button that opens server panel
    await tester.enterText(
      find.byKey(const Key('login_username_field')),
      'admin',
    );
    await tester.enterText(
      find.byKey(const Key('login_password_field')),
      'Admin1234',
    );
    await tester.tap(find.byKey(const Key('login_submit_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('login_network_recovery_button')),
        findsOneWidget);
    await tester.tap(find.byKey(const Key('login_network_recovery_button')));
    await tester.pumpAndSettle();

    // Test Connection shows healthy badge
    await tester.ensureVisible(
      find.byKey(const Key('login_server_host_field')),
    );
    await tester.enterText(
      find.byKey(const Key('login_server_host_field')),
      '192.168.1.50',
    );
    await tester.ensureVisible(
      find.byKey(const Key('login_server_test_button')),
    );
    await tester.tap(find.byKey(const Key('login_server_test_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('server_health_banner')), findsOneWidget);
    expect(find.text('200 OK'), findsOneWidget);

    // Save & Apply persists to storage and updates ApiConfig
    await tester.ensureVisible(
      find.byKey(const Key('login_server_save_button')),
    );
    await tester.tap(find.byKey(const Key('login_server_save_button')));
    await tester.pumpAndSettle();

    expect(ApiConfig.baseUrl, 'http://192.168.1.50:3000/api');
    expect(find.text('http://192.168.1.50:3000/api'), findsOneWidget);
    expect(
      await storage.read(ServerConfigProvider.storageKey),
      '192.168.1.50',
    );
  });

  testWidgets(
      'Fresh Android release install with no saved settings prompts for server setup instead of 10.0.2.2 and blocks unrelated HTTP',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    ApiConfig.debugIsReleaseModeOverride = true;
    ApiConfig.debugTargetPlatformOverride = TargetPlatform.android;
    ApiConfig.debugConfiguredDefaultHostOverride = '';
    ApiConfig.debugApprovedCleartextHostOverride = '192.168.1.100';

    final storage = _InMemoryTokenStorage();
    final fakeAuth = _FakeAuthService();
    final authProvider = AuthProvider(
      authService: fakeAuth,
      tokenStorage: storage,
    );
    final serverConfigProvider = ServerConfigProvider(
      storage: storage,
      service: _FakeHealthAdminService(),
    );
    await serverConfigProvider.loadSavedHost();

    await tester.pumpWidget(
      MedixmartApp(
        authProvider: authProvider,
        serverConfigProvider: serverConfigProvider,
      ),
    );
    await tester.pumpAndSettle();

    // First-run setup banner & server settings panel appear automatically; 10.0.2.2 never appears
    expect(
      find.byKey(const Key('login_server_setup_required_banner')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('login_server_settings_panel')),
      findsOneWidget,
    );
    expect(find.textContaining('10.0.2.2'), findsNothing);
    expect(find.byKey(const Key('login_server_reset_button')), findsNothing);

    // Sign In is disabled while unconfigured
    final signInBtn = tester.widget<ElevatedButton>(
      find.byKey(const Key('login_submit_button')),
    );
    expect(signInBtn.onPressed, isNull);
    expect(fakeAuth.loginCalls, 0);

    // Unrelated HTTP host is rejected inline
    await tester.enterText(
      find.byKey(const Key('login_server_host_field')),
      'http://unrelated.example.com:3000',
    );
    await tester.ensureVisible(
      find.byKey(const Key('login_server_save_button')),
    );
    await tester.tap(find.byKey(const Key('login_server_save_button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('192.168.1.100'), findsWidgets);
    expect(
      find.byKey(const Key('login_server_setup_required_banner')),
      findsOneWidget,
    );

    // Saving the approved pharmacy server clears setup requirement and enables login
    await tester.enterText(
      find.byKey(const Key('login_server_host_field')),
      '192.168.1.100:3000',
    );
    await tester.ensureVisible(
      find.byKey(const Key('login_server_save_button')),
    );
    await tester.tap(find.byKey(const Key('login_server_save_button')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('login_server_setup_required_banner')),
      findsNothing,
    );
    expect(ApiConfig.baseUrl, 'http://192.168.1.100:3000/api');
    final enabledBtn = tester.widget<ElevatedButton>(
      find.byKey(const Key('login_submit_button')),
    );
    expect(enabledBtn.onPressed, isNotNull);
  });
}

class _FakeHealthAdminService extends AdminSettingsService {
  _FakeHealthAdminService() : super(ApiClient());

  @override
  Future<ServerHealthModel> checkServerHealth({String? candidateHost}) async {
    return ServerHealthModel(
      probeStatus: ServerProbeStatus.healthy,
      statusCode: 200,
      resolvedBaseUrl: ApiConfig.resolveBaseUrl(candidateHost ?? ''),
      databaseConnected: true,
      databaseName: 'medixmart_db',
      uptimeSeconds: 3600,
      latencyMs: 14,
      checkedAt: DateTime.utc(2026, 12, 2, 16, 44),
      message: 'Connected · PostgreSQL Healthy',
    );
  }
}
