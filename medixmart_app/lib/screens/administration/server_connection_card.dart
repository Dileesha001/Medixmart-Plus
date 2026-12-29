import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/api_config.dart';
import '../../config/app_assets.dart';
import '../../config/app_release_info.dart';
import '../../config/app_theme.dart';
import '../../models/admin_models.dart';
import '../../models/dashboard_models.dart';
import '../../providers/server_config_provider.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/mm_input_field.dart';
import '../../widgets/status_badge.dart';

/// Reusable Client Server Connection card matching refined Figma `91:324`
/// (Desktop) and `91:628` (Mobile).
///
/// Allows installed desktop/mobile clients to view the active API endpoint,
/// validate & probe a candidate LAN host via `GET /api/health`, persist the
/// override across restarts, or recover back to the platform default.
class ServerConnectionCard extends StatefulWidget {
  final bool isCompact;
  final bool showHeader;
  final bool framed;
  final bool showProbingBanner;
  final String saveButtonLabel;
  final ValueChanged<String>? onStatusFeedback;

  const ServerConnectionCard({
    super.key,
    this.isCompact = false,
    this.showHeader = true,
    this.framed = true,
    this.showProbingBanner = false,
    this.saveButtonLabel = 'Save Address',
    this.onStatusFeedback,
  });

  @override
  State<ServerConnectionCard> createState() => _ServerConnectionCardState();
}

class _ServerConnectionCardState extends State<ServerConnectionCard> {
  late final TextEditingController _hostController;
  String? _localValidationError;
  String _syncedHost = '';

  @override
  void initState() {
    super.initState();
    final provider = context.read<ServerConfigProvider?>();
    _syncedHost = provider?.customHost ?? ApiConfig.customHost;
    _hostController = TextEditingController(text: _syncedHost);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provider = context.read<ServerConfigProvider?>();
    if (provider != null && provider.customHost != _syncedHost) {
      _syncedHost = provider.customHost;
      if (_hostController.text != _syncedHost) {
        _hostController.text = _syncedHost;
      }
    }
  }

  @override
  void dispose() {
    _hostController.dispose();
    super.dispose();
  }

  Future<void> _handleTestConnection() async {
    final raw = _hostController.text.trim();
    final provider = context.read<ServerConfigProvider?>();
    final allowEmpty =
        provider?.hasDefaultServer ?? ApiConfig.hasPlatformDefault;
    final validation = ApiConfig.validateHostInput(raw, allowEmpty: allowEmpty);
    if (validation != null) {
      setState(() => _localValidationError = validation);
      return;
    }
    setState(() => _localValidationError = null);

    if (provider == null) return;
    await provider.testConnection(candidateHost: raw);
  }

  Future<void> _handleSaveAddress() async {
    final raw = _hostController.text.trim();
    final provider = context.read<ServerConfigProvider?>();
    final allowEmpty =
        provider?.hasDefaultServer ?? ApiConfig.hasPlatformDefault;
    final validation = ApiConfig.validateHostInput(raw, allowEmpty: allowEmpty);
    if (validation != null) {
      setState(() => _localValidationError = validation);
      return;
    }
    setState(() => _localValidationError = null);

    if (provider != null) {
      final ok = await provider.applyCustomHost(raw);
      if (!mounted || !ok) return;
      _syncedHost = provider.customHost;
      widget.onStatusFeedback?.call(
        provider.hasCustomHost
            ? 'Server address saved: ${provider.effectiveBaseUrl}'
            : 'Using platform default server: ${provider.defaultBaseUrl}',
      );
    } else {
      ApiConfig.customHost = raw;
      _syncedHost = raw;
      setState(() {});
      widget.onStatusFeedback?.call('Server address updated: ${ApiConfig.baseUrl}');
    }
  }

  Future<void> _handleResetDefault() async {
    setState(() => _localValidationError = null);
    final provider = context.read<ServerConfigProvider?>();
    if (provider != null) {
      await provider.resetToDefault();
      if (!mounted) return;
      _syncedHost = '';
      _hostController.clear();
      widget.onStatusFeedback?.call(
        'Server address reset to default (${provider.defaultBaseUrl}).',
      );
    } else {
      ApiConfig.customHost = '';
      _syncedHost = '';
      _hostController.clear();
      setState(() {});
      widget.onStatusFeedback?.call(
        'Server address reset to default (${ApiConfig.defaultBaseUrl}).',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ServerConfigProvider?>();
    final rawEffectiveBaseUrl = provider?.effectiveBaseUrl ?? ApiConfig.baseUrl;
    final effectiveBaseUrl = rawEffectiveBaseUrl.isEmpty
        ? 'Not configured'
        : rawEffectiveBaseUrl;
    final rawDefaultBaseUrl =
        provider?.defaultBaseUrl ?? ApiConfig.defaultBaseUrl;
    final defaultBaseUrl = rawDefaultBaseUrl.isEmpty
        ? 'None (enter pharmacy server host)'
        : rawDefaultBaseUrl;
    final hasDefaultServer =
        provider?.hasDefaultServer ?? ApiConfig.hasPlatformDefault;
    final hasCustomHost =
        provider?.hasCustomHost ?? ApiConfig.customHost.trim().isNotEmpty;
    final isTesting = provider?.isTestingConnection ?? false;
    final lastHealth = provider?.lastHealth;
    final errorText = _localValidationError ?? provider?.validationError;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.showHeader) ...[
          // Header
          LayoutBuilder(
            builder: (context, headerBox) {
              final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final stackPill = headerBox.maxWidth <
                  290 * (textScale > 1.0 ? textScale : 1.0);
              final titleRow = Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: MmColors.bgInfoSubtle,
                      borderRadius: BorderRadius.circular(MmRadius.md),
                    ),
                    child: const Icon(
                      Icons.dns_outlined,
                      size: 18,
                      color: MmColors.textInfo,
                    ),
                  ),
                  const SizedBox(width: MmSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Client Server Connection',
                          style: MmTypography.headingH4,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: MmSpacing.xxs),
                        Text(
                          widget.isCompact
                              ? 'LAN host override'
                              : 'Local pharmacy LAN host override',
                          style: MmTypography.bodySmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              );
              final devicePill = Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: MmSpacing.sm,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: MmColors.bgInfoSubtle,
                  borderRadius: BorderRadius.circular(MmRadius.full),
                  border: Border.all(
                    color: MmColors.borderInfo,
                    width: MmElevation.strokeThin,
                  ),
                ),
                child: Text(
                  'This Device',
                  style: MmTypography.labelSmall.copyWith(
                    color: MmColors.textInfo,
                  ),
                ),
              );

              if (stackPill) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    titleRow,
                    const SizedBox(height: MmSpacing.xs),
                    devicePill,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: titleRow),
                  const SizedBox(width: MmSpacing.sm),
                  devicePill,
                ],
              );
            },
          ),
          const SizedBox(height: MmSpacing.md),
        ],

          // Active API Endpoint summary box
          Container(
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: MmSpacing.sm,
                  runSpacing: MmSpacing.xs,
                  children: [
                    Text(
                      'ACTIVE API ENDPOINT',
                      style: MmTypography.labelSmall.copyWith(
                        color: MmColors.textSecondary,
                      ),
                    ),
                    StatusBadge(
                      label: hasCustomHost ? 'Saved' : 'Default',
                      tone: hasCustomHost
                          ? StatusTone.inStock
                          : StatusTone.fefoBatch,
                      showDot: hasCustomHost,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SelectableText(
                  effectiveBaseUrl,
                  key: const Key('server_active_endpoint_text'),
                  style: MmTypography.codeMono.copyWith(
                    color: MmColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Default: $defaultBaseUrl',
                  style: MmTypography.bodySmall.copyWith(
                    color: MmColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: MmSpacing.md),

          // Host Input
          MmInputField(
            fieldKey: const Key('server_host_input_field'),
            label: 'Pharmacy Server Host / IP',
            hintText: 'e.g. 192.168.1.100 or 192.168.1.100:3000',
            helperText: 'LAN IP, host:port, or full URL (blank = default)',
            errorText: errorText,
            controller: _hostController,
            enabled: !isTesting,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            leadingIcon: const Icon(
              Icons.wifi_rounded,
              size: 16,
              color: MmColors.iconPrimary,
            ),
            onChanged: (_) {
              if (_localValidationError != null) {
                setState(() => _localValidationError = null);
              }
            },
            onFieldSubmitted: (_) => _handleSaveAddress(),
          ),

          // Live Health Probe Result Banner
          if (isTesting && widget.showProbingBanner) ...[
            const SizedBox(height: MmSpacing.md),
            const _ServerProbingBanner(),
          ] else if (lastHealth != null) ...[
            const SizedBox(height: MmSpacing.md),
            ServerHealthBanner(health: lastHealth),
          ],

          const SizedBox(height: MmSpacing.md),

          // Test Connection + Save Address Buttons
          if (widget.isCompact)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MmButton(
                  key: const Key('server_test_connection_button'),
                  label: isTesting ? 'Checking...' : 'Test Connection',
                  leadingIconAsset: AppAssets.iconRefresh,
                  variant: MmButtonVariant.secondary,
                  size: MmButtonSize.medium,
                  isLoading: isTesting,
                  onPressed: _handleTestConnection,
                ),
                const SizedBox(height: MmSpacing.sm),
                MmButton(
                  key: const Key('server_save_address_button'),
                  label: widget.saveButtonLabel,
                  leadingIconAsset: AppAssets.iconCheckOnBrand,
                  variant: MmButtonVariant.primary,
                  size: MmButtonSize.medium,
                  onPressed: isTesting ? null : _handleSaveAddress,
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: MmButton(
                    key: const Key('server_test_connection_button'),
                    label: isTesting ? 'Checking...' : 'Test Connection',
                    leadingIconAsset: AppAssets.iconRefresh,
                    variant: MmButtonVariant.secondary,
                    size: MmButtonSize.medium,
                    isLoading: isTesting,
                    onPressed: _handleTestConnection,
                  ),
                ),
                const SizedBox(width: MmSpacing.sm),
                Expanded(
                  child: MmButton(
                    key: const Key('server_save_address_button'),
                    label: widget.saveButtonLabel,
                    leadingIconAsset: AppAssets.iconCheckOnBrand,
                    variant: MmButtonVariant.primary,
                    size: MmButtonSize.medium,
                    onPressed: isTesting ? null : _handleSaveAddress,
                  ),
                ),
              ],
            ),

          const SizedBox(height: MmSpacing.md),
          const Divider(height: 1, color: MmColors.borderDefault),
          const SizedBox(height: MmSpacing.md),

          // Recovery Footer Row (12px gap matching fixed Figma 91:628 & 91:324)
          LayoutBuilder(
            builder: (context, footerBox) {
              final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final stackFooter = footerBox.maxWidth <
                  260 * (textScale > 1.0 ? textScale : 1.0);
              final helperText = Text(
                'Wrong IP saved? Reset anytime here or on Login.',
                style: MmTypography.bodySmall.copyWith(
                  color: MmColors.textMuted,
                ),
              );
              final resetBtn = MmButton(
                key: const Key('server_reset_default_button'),
                label: 'Reset Default',
                variant: MmButtonVariant.secondary,
                size: MmButtonSize.small,
                onPressed:
                    (isTesting || (!hasDefaultServer && !hasCustomHost))
                        ? null
                        : _handleResetDefault,
              );
              if (stackFooter) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    helperText,
                    const SizedBox(height: MmSpacing.sm),
                    resetBtn,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: helperText),
                  const SizedBox(width: MmSpacing.md),
                  resetBtn,
                ],
              );
            },
          ),
          const SizedBox(height: MmSpacing.sm),
          Row(
            children: [
              const Icon(
                Icons.verified_outlined,
                size: 13,
                color: MmColors.textMuted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${AppReleaseInfo.appName} · ${AppReleaseInfo.formattedDisplayVersion}',
                  key: const Key('app_release_version_text'),
                  style: MmTypography.bodySmall.copyWith(
                    color: MmColors.textMuted,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
    );

    if (!widget.framed) {
      return KeyedSubtree(
        key: const Key('server_connection_card'),
        child: content,
      );
    }

    return Container(
      key: const Key('server_connection_card'),
      padding: EdgeInsets.all(widget.isCompact ? MmSpacing.lg : MmSpacing.xl),
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        borderRadius: BorderRadius.circular(MmRadius.lg),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
        boxShadow: MmElevation.xs,
      ),
      child: content,
    );
  }
}

class _ServerProbingBanner extends StatelessWidget {
  const _ServerProbingBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('server_health_probing_banner'),
      padding: const EdgeInsets.all(MmSpacing.md),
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
            children: [
              Expanded(
                child: Text(
                  'Probing API health...',
                  style: MmTypography.labelMedium.copyWith(
                    color: MmColors.textDanger,
                  ),
                ),
              ),
              const SizedBox(width: MmSpacing.sm),
              const StatusBadge(
                label: 'Checking',
                tone: StatusTone.expired,
                showDot: false,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Waiting for server response...',
            style: MmTypography.bodySmall.copyWith(
              color: MmColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Reusable 3-state live `/api/health` probe banner matching Figma `93:813`
/// (`Connected · Healthy`, `Database Degraded`, `Server Unreachable`).
class ServerHealthBanner extends StatelessWidget {
  final ServerHealthModel health;
  final bool compact;

  const ServerHealthBanner({
    super.key,
    required this.health,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color border;
    final Color titleColor;
    final StatusTone badgeTone;
    final String title;

    switch (health.probeStatus) {
      case ServerProbeStatus.healthy:
        bg = MmColors.bgBrandSubtle;
        border = MmColors.borderBrand;
        titleColor = MmColors.textBrand;
        badgeTone = StatusTone.inStock;
        title = compact && health.latencyMs != null
            ? 'Connected · PostgreSQL Healthy (${health.latencyMs}ms)'
            : 'Connected · PostgreSQL Healthy';
      case ServerProbeStatus.degraded:
        bg = MmColors.bgWarningSubtle;
        border = MmColors.borderWarning;
        titleColor = MmColors.textWarning;
        badgeTone = StatusTone.lowStock;
        title = 'Database Degraded';
      case ServerProbeStatus.unreachable:
        bg = MmColors.bgDangerSubtle;
        border = MmColors.borderDanger;
        titleColor = MmColors.textDanger;
        badgeTone = StatusTone.expired;
        title = 'Server Unreachable';
    }

    final detailParts = <String>[];
    if (health.isHealthy) {
      if (health.databaseName != null && health.databaseName!.isNotEmpty) {
        detailParts.add('DB: ${health.databaseName}');
      }
      if (health.uptimeSeconds != null) {
        detailParts.add('Uptime: ${health.formattedUptime}');
      }
      detailParts.add('Checked ${health.formattedCheckedTime}');
    }
    final detailLine =
        health.isHealthy ? detailParts.join(' · ') : health.message;

    return Container(
      key: const Key('server_health_banner'),
      padding: EdgeInsets.symmetric(
        horizontal: MmSpacing.md,
        vertical: compact ? MmSpacing.sm : MmSpacing.md,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: Border.all(
          color: border,
          width: MmElevation.strokeThin,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: MmTypography.labelMedium.copyWith(color: titleColor),
                ),
              ),
              const SizedBox(width: MmSpacing.sm),
              StatusBadge(
                label: health.statusBadgeLabel,
                tone: badgeTone,
                showDot: false,
              ),
            ],
          ),
          if (!compact || !health.isHealthy) ...[
            const SizedBox(height: 6),
            Text(
              detailLine,
              style: (health.isHealthy
                      ? MmTypography.codeMono
                      : MmTypography.bodySmall)
                  .copyWith(color: MmColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}
