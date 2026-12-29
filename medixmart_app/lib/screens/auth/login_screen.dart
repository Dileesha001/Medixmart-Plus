import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/api_config.dart';
import '../../config/app_assets.dart';
import '../../config/app_theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/server_config_provider.dart';
import '../../widgets/brand_emblem.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/mm_pending_request_guard.dart';
import '../../widgets/mm_shortcut_widgets.dart';
import '../administration/server_connection_card.dart';

/// Staff authentication screen for Medixmart Plus (Admin & Pharmacist).
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _serverHostController = TextEditingController(
    text: ApiConfig.customHost,
  );
  final _passwordFocusNode = FocusNode();

  bool _obscurePassword = true;
  bool _showServerSettings = false;
  String? _serverValidationError;
  String _syncedServerHost = ApiConfig.customHost;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final serverConfig = context.read<ServerConfigProvider?>();
    if (serverConfig != null && serverConfig.customHost != _syncedServerHost) {
      _syncedServerHost = serverConfig.customHost;
      if (_serverHostController.text != _syncedServerHost) {
        _serverHostController.text = _syncedServerHost;
      }
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _serverHostController.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    final authProvider = context.read<AuthProvider>();
    if (authProvider.isSubmitting) return;

    final serverConfig = context.read<ServerConfigProvider?>();
    final needsServerSetup =
        serverConfig?.needsServerSetup ?? ApiConfig.needsServerSetup;
    if (needsServerSetup) {
      setState(() {
        _showServerSettings = true;
        _serverValidationError =
            'Enter and save your pharmacy server address before signing in.';
      });
      return;
    }

    if (!_formKey.currentState!.validate()) {
      return;
    }

    FocusScope.of(context).unfocus();
    await authProvider.login(
      _usernameController.text.trim(),
      _passwordController.text,
    );
  }

  Future<void> _testServerConnection() async {
    final raw = _serverHostController.text.trim();
    final serverConfig = context.read<ServerConfigProvider?>();
    final allowEmpty =
        serverConfig?.hasDefaultServer ?? ApiConfig.hasPlatformDefault;
    final validation = ApiConfig.validateHostInput(raw, allowEmpty: allowEmpty);
    if (validation != null) {
      setState(() => _serverValidationError = validation);
      return;
    }
    setState(() => _serverValidationError = null);
    await serverConfig?.testConnection(candidateHost: raw);
  }

  Future<void> _applyServerHost() async {
    final raw = _serverHostController.text.trim();
    final serverConfig = context.read<ServerConfigProvider?>();
    final allowEmpty =
        serverConfig?.hasDefaultServer ?? ApiConfig.hasPlatformDefault;
    final validation = ApiConfig.validateHostInput(raw, allowEmpty: allowEmpty);
    if (validation != null) {
      setState(() => _serverValidationError = validation);
      return;
    }

    if (serverConfig != null) {
      final ok = await serverConfig.applyCustomHost(raw);
      if (!mounted || !ok) return;
      serverConfig.reportConnectivityRestored();
      _syncedServerHost = serverConfig.customHost;
    } else {
      ApiConfig.customHost = raw;
      _syncedServerHost = raw;
    }

    if (!mounted) return;
    setState(() {
      _serverValidationError = null;
      _showServerSettings = false;
    });
    context.read<AuthProvider>().clearError();
  }

  Future<void> _resetServerHost() async {
    final serverConfig = context.read<ServerConfigProvider?>();
    if (serverConfig != null) {
      await serverConfig.resetToDefault();
      serverConfig.reportConnectivityRestored();
    } else {
      ApiConfig.customHost = '';
    }
    if (!mounted) return;
    setState(() {
      _serverHostController.clear();
      _syncedServerHost = '';
      _serverValidationError = null;
      _showServerSettings = false;
    });
    context.read<AuthProvider>().clearError();
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();

    return MmPendingRequestGuard(
      isPending: authProvider.isSubmitting,
      pendingMessage: 'Signing in — please wait.',
      child: Scaffold(
        backgroundColor: MmColors.bgCanvas,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 860;

            return Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: isWide ? MmSpacing.xxxl : MmSpacing.lg,
                  vertical: MmSpacing.xxl,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: isWide ? 900 : 440,
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      color: MmColors.bgSurface,
                      borderRadius: BorderRadius.circular(MmRadius.lg),
                      border: Border.all(
                        color: MmColors.borderDefault,
                        width: MmElevation.strokeThin,
                      ),
                      boxShadow: MmElevation.xs,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: isWide
                        ? Stack(
                            children: [
                              Positioned.fill(
                                child: Row(
                                  children: [
                                    Expanded(
                                      flex: 5,
                                      child: Container(
                                        decoration: const BoxDecoration(
                                          color: MmColors.bgBrandSubtle,
                                          border: Border(
                                            right: BorderSide(
                                              color: MmColors.borderDefault,
                                              width: MmElevation.strokeThin,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const Expanded(
                                      flex: 6,
                                      child: ColoredBox(
                                        color: MmColors.bgSurface,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  const Expanded(
                                    flex: 5,
                                    child: _BrandOverviewPane(),
                                  ),
                                  Expanded(
                                    flex: 6,
                                    child: _buildFormPane(
                                      authProvider,
                                      showCompactBrand: false,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          )
                        : _buildFormPane(
                            authProvider,
                            showCompactBrand: true,
                          ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      ),
    );
  }

  Widget _buildFormPane(
    AuthProvider authProvider, {
    required bool showCompactBrand,
  }) {
    final isSubmitting = authProvider.isSubmitting;
    final errorMessage = authProvider.errorMessage;
    final serverConfig = context.watch<ServerConfigProvider?>();
    final needsServerSetup =
        serverConfig?.needsServerSetup ?? ApiConfig.needsServerSetup;
    final hasDefaultServer =
        serverConfig?.hasDefaultServer ?? ApiConfig.hasPlatformDefault;
    final showServerPanel = _showServerSettings || needsServerSetup;

    return Padding(
      padding: EdgeInsets.all(showCompactBrand ? MmSpacing.xxl : 40),
      child: MmFormShortcutWrapper(
        onSubmit: (isSubmitting || needsServerSetup) ? null : _handleSubmit,
        child: Form(
          key: _formKey,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showCompactBrand) ...[
                Row(
                  children: [
                    const BrandEmblem(size: 40),
                    const SizedBox(width: MmSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Medixmart Plus',
                            style: MmTypography.headingH3,
                          ),
                          Text(
                            'PHARMACY MANAGEMENT SYSTEM',
                            style: MmTypography.labelSmall.copyWith(
                              color: MmColors.textBrand,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: MmSpacing.xxl),
              ],

              Text(
                'Staff Sign In',
                style: MmTypography.headingH2,
              ),
              const SizedBox(height: MmSpacing.xs),
              Text(
                'Sign in with your administrator or pharmacist credentials to continue.',
                style: MmTypography.bodyMedium.copyWith(
                  color: MmColors.textSecondary,
                ),
              ),
              const SizedBox(height: MmSpacing.xxl),

              if (needsServerSetup) ...[
                Container(
                  key: const Key('login_server_setup_required_banner'),
                  padding: const EdgeInsets.all(MmSpacing.md),
                  decoration: BoxDecoration(
                    color: MmColors.bgWarningSubtle,
                    borderRadius: BorderRadius.circular(MmRadius.md),
                    border: Border.all(
                      color: MmColors.borderWarning,
                      width: MmElevation.strokeThin,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(
                          Icons.settings_ethernet_rounded,
                          size: 18,
                          color: MmColors.textWarning,
                        ),
                      ),
                      const SizedBox(width: MmSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Server Setup Required',
                              style: MmTypography.labelMedium.copyWith(
                                color: MmColors.textWarning,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Configure and save your pharmacy server address below before signing in.',
                              style: MmTypography.bodySmall.copyWith(
                                color: MmColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: MmSpacing.lg),
              ],

              if (errorMessage != null) ...[
                _AuthErrorBanner(
                  message: errorMessage,
                  showServerRecovery: authProvider.isNetworkError,
                  onOpenServerSettings: () {
                    setState(() => _showServerSettings = true);
                  },
                ),
                const SizedBox(height: MmSpacing.lg),
              ],

              // Username Field
              Text(
                'Username',
                style: MmTypography.labelMedium.copyWith(
                  color: MmColors.textPrimary,
                ),
              ),
              const SizedBox(height: MmSpacing.xs),
              TextFormField(
                key: const Key('login_username_field'),
                controller: _usernameController,
                enabled: !isSubmitting,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.username],
                style: MmTypography.bodyMedium,
                decoration: _inputDecoration(
                  hintText: 'Enter your username',
                  prefixIcon: Icons.person_outline_rounded,
                ),
                onChanged: (_) => authProvider.clearError(),
                onFieldSubmitted: (_) => _passwordFocusNode.requestFocus(),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Username is required.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: MmSpacing.lg),

              // Password Field
              Text(
                'Password',
                style: MmTypography.labelMedium.copyWith(
                  color: MmColors.textPrimary,
                ),
              ),
              const SizedBox(height: MmSpacing.xs),
              TextFormField(
                key: const Key('login_password_field'),
                controller: _passwordController,
                focusNode: _passwordFocusNode,
                enabled: !isSubmitting,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                style: MmTypography.bodyMedium,
                decoration: _inputDecoration(
                  hintText: 'Enter your password',
                  prefixIcon: Icons.lock_outline_rounded,
                  suffixIcon: IconButton(
                    key: const Key('login_password_visibility_toggle'),
                    tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                    onPressed: isSubmitting
                        ? null
                        : () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 18,
                      color: MmColors.textSecondary,
                    ),
                  ),
                ),
                onChanged: (_) => authProvider.clearError(),
                onFieldSubmitted: (_) => _handleSubmit(),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Password is required.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: MmSpacing.xxl),

              // Primary Sign In Action
              SizedBox(
                height: 44,
                child: ElevatedButton(
                  key: const Key('login_submit_button'),
                  onPressed:
                      (isSubmitting || needsServerSetup) ? null : _handleSubmit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: MmColors.bgBrand,
                    foregroundColor: MmColors.textOnBrand,
                    disabledBackgroundColor:
                        MmColors.bgBrand.withValues(alpha: 0.65),
                    disabledForegroundColor: MmColors.textOnBrand,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(MmRadius.md),
                    ),
                  ).copyWith(
                    side: WidgetStateProperty.resolveWith((states) {
                      if (states.contains(WidgetState.focused)) {
                        return const BorderSide(
                          color: MmColors.textPrimary,
                          width: MmElevation.strokeThick,
                        );
                      }
                      return BorderSide.none;
                    }),
                  ),
                  child: isSubmitting
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  MmColors.textOnBrand,
                                ),
                              ),
                            ),
                            const SizedBox(width: MmSpacing.sm),
                            Text(
                              'Signing in...',
                              style: MmTypography.labelLarge.copyWith(
                                color: MmColors.textOnBrand,
                              ),
                            ),
                          ],
                        )
                      : Text(
                          'Sign In',
                          style: MmTypography.labelLarge.copyWith(
                            color: MmColors.textOnBrand,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: MmSpacing.xl),

              // Local Pharmacy Server Connection Footer
              Builder(
                builder: (context) {
                  final rawActiveUrl =
                      serverConfig?.effectiveBaseUrl ?? ApiConfig.baseUrl;
                  final activeUrl = rawActiveUrl.isEmpty
                      ? 'Server not configured'
                      : rawActiveUrl;
                  final isTesting = serverConfig?.isTestingConnection ?? false;
                  final lastHealth = serverConfig?.lastHealth;
                  final hostErr =
                      _serverValidationError ?? serverConfig?.validationError;

                  return Container(
                    padding: const EdgeInsets.only(top: MmSpacing.md),
                    decoration: const BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: MmColors.borderDefault,
                          width: MmElevation.strokeThin,
                        ),
                      ),
                    ),
                      child: LayoutBuilder(
                        builder: (context, footerBox) {
                          final textScale =
                              MediaQuery.textScalerOf(context).scale(14) / 14;
                          final stackToggle = footerBox.maxWidth <
                              260 * (textScale > 1.0 ? textScale : 1.0);
                          final urlRow = Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.dns_outlined,
                                size: 14,
                                color: MmColors.textMuted,
                              ),
                              const SizedBox(width: MmSpacing.xs),
                              Flexible(
                                child: Text(
                                  activeUrl,
                                  style: MmTypography.codeMono.copyWith(
                                    fontSize: 11,
                                    color: needsServerSetup
                                        ? MmColors.textWarning
                                        : MmColors.textSecondary,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          );
                          final toggleButton = !needsServerSetup
                              ? TextButton(
                                  key: const Key('login_server_toggle_button'),
                                  onPressed: isSubmitting
                                      ? null
                                      : () => setState(
                                            () => _showServerSettings =
                                                !_showServerSettings,
                                          ),
                                  style: TextButton.styleFrom(
                                    foregroundColor: MmColors.textBrand,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: MmSpacing.sm,
                                      vertical: MmSpacing.xs,
                                    ),
                                    minimumSize: const Size(48, 44),
                                    tapTargetSize:
                                        MaterialTapTargetSize.padded,
                                  ),
                                  child: Text(
                                    _showServerSettings
                                        ? 'Cancel'
                                        : 'Change server',
                                    style: MmTypography.labelSmall.copyWith(
                                      color: MmColors.textBrand,
                                    ),
                                  ),
                                )
                              : null;

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (stackToggle) ...[
                                urlRow,
                                if (toggleButton != null)
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: toggleButton,
                                  ),
                              ] else
                                Row(
                                  children: [
                                    Expanded(child: urlRow),
                                    if (toggleButton != null) toggleButton,
                                  ],
                                ),
                              if (showServerPanel) ...[
                          const SizedBox(height: MmSpacing.md),
                          Container(
                            key: const Key('login_server_settings_panel'),
                            padding: const EdgeInsets.all(MmSpacing.md),
                            decoration: BoxDecoration(
                              color: MmColors.bgSubtle,
                              borderRadius: BorderRadius.circular(MmRadius.md),
                              border: Border.all(
                                color: MmColors.borderDefault,
                                width: MmElevation.strokeThin,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.wifi_rounded,
                                      size: 16,
                                      color: MmColors.iconPrimary,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'Pharmacy Server Connection',
                                        style: MmTypography.labelMedium.copyWith(
                                          color: MmColors.textPrimary,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  activeUrl,
                                  style: MmTypography.codeMono.copyWith(
                                    color: MmColors.textBrand,
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: MmSpacing.sm),
                                Text(
                                  'Host IP or URL',
                                  style: MmTypography.labelMedium.copyWith(
                                    color: MmColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                TextField(
                                  key: const Key('login_server_host_field'),
                                  controller: _serverHostController,
                                  enabled: !isTesting,
                                  style: MmTypography.codeMono.copyWith(
                                    color: MmColors.textPrimary,
                                  ),
                                  decoration: _inputDecoration(
                                    hintText:
                                        'e.g. 192.168.1.100 or http://host:3000',
                                    prefixIcon: Icons.wifi_rounded,
                                  ).copyWith(
                                    fillColor: MmColors.bgSurface,
                                    errorText: hostErr,
                                  ),
                                  onChanged: (_) {
                                    if (_serverValidationError != null) {
                                      setState(
                                        () => _serverValidationError = null,
                                      );
                                    }
                                  },
                                  onSubmitted: (_) => _applyServerHost(),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Persisted locally across app restarts · Leave blank for default',
                                  style: MmTypography.bodySmall,
                                ),
                                if (lastHealth != null) ...[
                                  const SizedBox(height: MmSpacing.sm),
                                  ServerHealthBanner(
                                    health: lastHealth,
                                    compact: true,
                                  ),
                                ],
                                const SizedBox(height: MmSpacing.md),
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: MmSpacing.sm,
                                  runSpacing: MmSpacing.sm,
                                  children: [
                                    if (serverConfig != null)
                                      MmButton(
                                        key: const Key(
                                          'login_server_test_button',
                                        ),
                                        label: 'Test Connection',
                                        leadingIconAsset: AppAssets.iconRefresh,
                                        variant: MmButtonVariant.secondary,
                                        size: MmButtonSize.small,
                                        isLoading: isTesting,
                                        onPressed: _testServerConnection,
                                      ),
                                    if (hasDefaultServer)
                                      MmButton(
                                        key: const Key(
                                          'login_server_reset_button',
                                        ),
                                        label: 'Use Default',
                                        variant: MmButtonVariant.secondary,
                                        size: MmButtonSize.small,
                                        onPressed: isTesting
                                            ? null
                                            : _resetServerHost,
                                      ),
                                    MmButton(
                                      key: const Key(
                                        'login_server_save_button',
                                      ),
                                      label: 'Save & Apply',
                                      leadingIconAsset:
                                          AppAssets.iconCheckOnBrand,
                                      variant: MmButtonVariant.primary,
                                      size: MmButtonSize.small,
                                      onPressed: isTesting
                                          ? null
                                          : _applyServerHost,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              );
            },
          ),
        ],
      ),
    ),
  ),
  ),
);
  }

  InputDecoration _inputDecoration({
    required String hintText,
    required IconData prefixIcon,
    Widget? suffixIcon,
  }) {
    final defaultBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(MmRadius.md),
      borderSide: const BorderSide(
        color: MmColors.borderDefault,
        width: MmElevation.strokeThin,
      ),
    );
    final focusedBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(MmRadius.md),
      borderSide: const BorderSide(
        color: MmColors.borderBrand,
        width: 1.5,
      ),
    );
    final errorBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(MmRadius.md),
      borderSide: const BorderSide(
        color: MmColors.borderDanger,
        width: MmElevation.strokeThin,
      ),
    );

    return InputDecoration(
      hintText: hintText,
      hintStyle: MmTypography.bodyMedium.copyWith(color: MmColors.textMuted),
      filled: true,
      fillColor: MmColors.bgCanvas,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.md,
        vertical: MmSpacing.md,
      ),
      prefixIcon: Icon(
        prefixIcon,
        size: 18,
        color: MmColors.textSecondary,
      ),
      suffixIcon: suffixIcon,
      border: defaultBorder,
      enabledBorder: defaultBorder,
      focusedBorder: focusedBorder,
      errorBorder: errorBorder,
      focusedErrorBorder: errorBorder.copyWith(
        borderSide: const BorderSide(
          color: MmColors.borderDanger,
          width: 1.5,
        ),
      ),
      errorStyle: MmTypography.bodySmall.copyWith(color: MmColors.textDanger),
    );
  }
}

class _BrandOverviewPane extends StatelessWidget {
  const _BrandOverviewPane();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const BrandEmblem(size: 44),
                  const SizedBox(width: MmSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Medixmart Plus',
                          style: MmTypography.headingH3,
                        ),
                        const SizedBox(height: MmSpacing.xxs),
                        Text(
                          'MEDIXMART PHARMACY',
                          style: MmTypography.labelSmall.copyWith(
                            color: MmColors.textBrand,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: MmSpacing.xxxl),
              Text(
                'Pharmacy Operations & POS',
                style: MmTypography.headingH2.copyWith(
                  color: MmColors.textPrimary,
                ),
              ),
              const SizedBox(height: MmSpacing.md),
              Text(
                'Manage batch-level stock, counter sales, customer credit ledgers, and return-window alerts from one workstation.',
                style: MmTypography.bodyMedium.copyWith(
                  color: MmColors.textSecondary,
                ),
              ),
              const SizedBox(height: MmSpacing.xxl),
              const _FeatureBullet(
                icon: Icons.verified_user_outlined,
                title: 'Role-Based Access Control',
                subtitle: 'Protected sessions for Administrators & Pharmacists',
              ),
              const SizedBox(height: MmSpacing.md),
              const _FeatureBullet(
                icon: Icons.inventory_2_outlined,
                title: 'Expiry-First (FEFO) Inventory',
                subtitle: 'Batch tracking with proactive 7-month return alerts',
              ),
              const SizedBox(height: MmSpacing.md),
              const _FeatureBullet(
                icon: Icons.point_of_sale_outlined,
                title: 'Local-Network POS Ready',
                subtitle: 'Shared Windows & Android access over pharmacy Wi-Fi',
              ),
            ],
          ),
          const SizedBox(height: MmSpacing.xxl),
          Text(
            'Session tokens expire automatically after 8 hours for counter security.',
            style: MmTypography.bodySmall.copyWith(
              color: MmColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureBullet extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _FeatureBullet({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: MmColors.bgSurface,
            borderRadius: BorderRadius.circular(MmRadius.md),
            border: Border.all(
              color: MmColors.borderBrand.withValues(alpha: 0.35),
              width: MmElevation.strokeThin,
            ),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 16, color: MmColors.iconBrand),
        ),
        const SizedBox(width: MmSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: MmTypography.labelLarge),
              const SizedBox(height: MmSpacing.xxs),
              Text(
                subtitle,
                style: MmTypography.bodySmall.copyWith(
                  color: MmColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AuthErrorBanner extends StatelessWidget {
  final String message;
  final bool showServerRecovery;
  final VoidCallback? onOpenServerSettings;

  const _AuthErrorBanner({
    required this.message,
    this.showServerRecovery = false,
    this.onOpenServerSettings,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('login_error_banner'),
      padding: const EdgeInsets.symmetric(
        horizontal: MmSpacing.md,
        vertical: MmSpacing.md,
      ),
      decoration: BoxDecoration(
        color: MmColors.bgDangerSubtle,
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: Border.all(
          color: MmColors.borderDanger,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.error_outline_rounded,
                  size: 18,
                  color: MmColors.textDanger,
                ),
              ),
              const SizedBox(width: MmSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  style: MmTypography.bodySmall.copyWith(
                    color: MmColors.textDanger,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          if (showServerRecovery && onOpenServerSettings != null) ...[
            const SizedBox(height: MmSpacing.sm),
            Material(
              color: Colors.transparent,
              child: InkWell(
                key: const Key('login_network_recovery_button'),
                onTap: onOpenServerSettings,
                borderRadius: BorderRadius.circular(MmRadius.sm),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: MmSpacing.sm,
                    vertical: MmSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: MmColors.bgSurface,
                    borderRadius: BorderRadius.circular(MmRadius.sm),
                    border: Border.all(
                      color: MmColors.borderDanger,
                      width: MmElevation.strokeThin,
                    ),
                  ),
                  child: Text(
                    'Check / Reset Server Address ↓',
                    style: MmTypography.labelMedium.copyWith(
                      color: MmColors.textDanger,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
