import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/app_assets.dart';
import '../config/app_theme.dart';
import '../models/dashboard_models.dart';
import '../providers/server_config_provider.dart';
import '../screens/administration/server_connection_card.dart';
import 'mm_button.dart';
import 'mm_pending_request_guard.dart';
import 'status_badge.dart';

/// Global non-destructive LAN server reachability banner (`139:439`).
///
/// Mounted permanently at the top of the authenticated workspace `Column` so
/// toggling visibility never unmounts active screens, carts, or form drafts.
class MmServerStatusBanner extends StatelessWidget {
  final VoidCallback? onReconnected;

  const MmServerStatusBanner({
    super.key,
    this.onReconnected,
  });

  Future<void> _handleRetry(
    BuildContext context,
    ServerConfigProvider provider,
  ) async {
    final result = await provider.retryConnection();
    if (result != null && result.isHealthy) {
      onReconnected?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ServerConfigProvider?>();
    if (provider == null || !provider.hasConnectivityIssue) {
      return const SizedBox.shrink();
    }

    final isTesting = provider.isTestingConnection;
    final isDegraded =
        !isTesting && provider.reachability == ServerReachability.degraded;

    final Color bannerBg =
        isDegraded ? MmColors.bgWarningSubtle : MmColors.bgDangerSubtle;
    final Color bannerBorder =
        isDegraded ? MmColors.borderWarning : MmColors.borderDanger;
    final Color iconTileBg =
        isDegraded ? const Color(0xFFFEF3C7) : const Color(0xFFFDE3E5);
    final Color accentColor =
        isDegraded ? MmColors.textWarning : MmColors.textDanger;

    final String title;
    final String badgeLabel;
    final StatusTone badgeTone;
    final String description;
    final IconData statusIcon;

    if (isTesting) {
      title = 'Checking pharmacy server connection...';
      badgeLabel = 'Probing';
      badgeTone = StatusTone.expired;
      description =
          'Probing API health (${provider.effectiveBaseUrl}) — your current screen and unsaved work are preserved.';
      statusIcon = Icons.sync_rounded;
    } else if (isDegraded) {
      title = 'Pharmacy database degraded';
      badgeLabel = '503 Degraded';
      badgeTone = StatusTone.lowStock;
      description =
          'Express API is reachable, but PostgreSQL service is offline. Your current screen and unsaved work are preserved.';
      statusIcon = Icons.warning_amber_rounded;
    } else {
      title = 'Pharmacy server unreachable';
      badgeLabel = 'Offline';
      badgeTone = StatusTone.expired;
      description =
          'Unable to reach server API (${provider.effectiveBaseUrl}). Verify server status or LAN Wi-Fi — your current screen and unsaved work are preserved.';
      statusIcon = Icons.wifi_off_rounded;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 720.0;

        final infoBlock = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: iconTileBg,
                borderRadius: BorderRadius.circular(MmRadius.md),
                border: Border.all(
                  color: bannerBorder,
                  width: MmElevation.strokeThin,
                ),
              ),
              child: Icon(
                statusIcon,
                size: 18,
                color: accentColor,
              ),
            ),
            const SizedBox(width: MmSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: MmSpacing.sm,
                    runSpacing: MmSpacing.xs,
                    children: [
                      Text(
                        title,
                        style: MmTypography.headingH4.copyWith(
                          color: accentColor,
                        ),
                      ),
                      StatusBadge(
                        label: badgeLabel,
                        tone: badgeTone,
                        showDot: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: MmSpacing.xs),
                  Text(
                    description,
                    style: MmTypography.bodySmall.copyWith(
                      color: MmColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        final retryButton = MmButton(
          key: const Key('server_status_retry_button'),
          label: isTesting ? 'Checking...' : 'Retry Connection',
          leadingIconAsset: AppAssets.iconRefresh,
          variant: MmButtonVariant.danger,
          size: MmButtonSize.small,
          isLoading: isTesting,
          tintIcon: true,
          onPressed: isTesting ? null : () => _handleRetry(context, provider),
        );

        final settingsButton = MmButton(
          key: const Key('server_status_settings_button'),
          label: 'Server Settings',
          leadingIconAsset: AppAssets.iconSettings,
          variant: MmButtonVariant.secondary,
          size: MmButtonSize.small,
          onPressed: isTesting
              ? null
              : () => unawaited(
                    showServerRecoveryDialog(
                      context,
                      onReconnected: onReconnected,
                    ),
                  ),
        );

        return Container(
          key: const Key('server_status_banner'),
          padding: EdgeInsets.symmetric(
            horizontal: isDesktop ? MmSpacing.xl : MmSpacing.lg,
            vertical: MmSpacing.md,
          ),
          decoration: BoxDecoration(
            color: bannerBg,
            border: Border(
              bottom: BorderSide(
                color: bannerBorder,
                width: MmElevation.strokeThin,
              ),
            ),
          ),
          child: isDesktop
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: infoBlock),
                    const SizedBox(width: MmSpacing.lg),
                    retryButton,
                    const SizedBox(width: MmSpacing.sm),
                    settingsButton,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    infoBlock,
                    const SizedBox(height: MmSpacing.md),
                    Row(
                      children: [
                        Expanded(child: retryButton),
                        const SizedBox(width: MmSpacing.sm),
                        Expanded(child: settingsButton),
                      ],
                    ),
                  ],
                ),
        );
      },
    );
  }
}

/// Opens the in-place Server Connection Recovery modal (`140:299`) over the
/// current workspace without discarding active form inputs or cart items.
Future<void> showServerRecoveryDialog(
  BuildContext context, {
  VoidCallback? onReconnected,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) {
      return _ServerRecoveryDialog(onReconnected: onReconnected);
    },
  );
}

class _ServerRecoveryDialog extends StatefulWidget {
  final VoidCallback? onReconnected;

  const _ServerRecoveryDialog({this.onReconnected});

  @override
  State<_ServerRecoveryDialog> createState() => _ServerRecoveryDialogState();
}

class _ServerRecoveryDialogState extends State<_ServerRecoveryDialog> {
  String? _statusFeedback;
  bool _reconnectedNotified = false;

  Future<void> _handleHostUpdated(String message) async {
    if (!mounted) return;
    setState(() => _statusFeedback = message);

    final provider = context.read<ServerConfigProvider?>();
    if (provider == null) return;

    final health = await provider.retryConnection();
    if (!mounted) return;
    if (health != null && health.isHealthy) {
      if (!_reconnectedNotified) {
        _reconnectedNotified = true;
        widget.onReconnected?.call();
      }
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ServerConfigProvider?>();
    final isTesting = provider?.isTestingConnection ?? false;

    return MmPendingRequestGuard(
      isPending: isTesting,
      pendingMessage: 'Testing server connection — please wait.',
      child: Dialog(
        key: const Key('server_recovery_dialog'),
        backgroundColor: MmColors.bgSurface,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: MmSpacing.lg,
          vertical: MmSpacing.xxl,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MmRadius.lg),
          side: const BorderSide(
            color: MmColors.borderDefault,
            width: MmElevation.strokeThin,
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 460;
              return SingleChildScrollView(
                padding: const EdgeInsets.all(MmSpacing.xxl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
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
                        const SizedBox(width: MmSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Server Connection Recovery',
                                style: MmTypography.headingH3,
                              ),
                              const SizedBox(height: MmSpacing.xxs),
                              Text(
                                'Test or update the local pharmacy LAN host without leaving your current screen.',
                                style: MmTypography.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: MmSpacing.sm),
                        IconButton(
                          key: const Key('server_recovery_close_button'),
                          tooltip: 'Close',
                          onPressed: isTesting
                              ? null
                              : () => Navigator.of(context).pop(),
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: MmColors.textSecondary,
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: MmSpacing.lg),
                    if (_statusFeedback != null) ...[
                      Container(
                        key: const Key('server_recovery_feedback_banner'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: MmSpacing.md,
                          vertical: MmSpacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: MmColors.bgInfoSubtle,
                          borderRadius: BorderRadius.circular(MmRadius.md),
                          border: Border.all(
                            color: MmColors.borderInfo,
                            width: MmElevation.strokeThin,
                          ),
                        ),
                        child: Text(
                          _statusFeedback!,
                          style: MmTypography.bodySmall.copyWith(
                            color: MmColors.textInfo,
                          ),
                        ),
                      ),
                      const SizedBox(height: MmSpacing.md),
                    ],
                    ServerConnectionCard(
                      isCompact: isCompact,
                      showHeader: false,
                      framed: false,
                      showProbingBanner: true,
                      saveButtonLabel: 'Save & Verify',
                      onStatusFeedback: (msg) =>
                          unawaited(_handleHostUpdated(msg)),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
