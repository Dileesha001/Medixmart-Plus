import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import '../../config/app_assets.dart';
import '../../config/app_theme.dart';
import '../../models/admin_models.dart';
import '../../models/api_exception.dart';
import '../../providers/admin_workspace_provider.dart';
import '../../providers/staff_user_provider.dart';
import '../../utils/formatters.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/mm_feedback_states.dart';
import '../../widgets/mm_input_field.dart';
import 'server_connection_card.dart';

/// Responsive Settings workspace matching refined Figma `91:324` (Desktop)
/// and `91:610` (Mobile).
///
/// - **Admin:** Displays Pharmacy Configuration (`GET/PUT /api/admin/settings`)
///   alongside Client Server Connection (`ServerConnectionCard`).
/// - **Pharmacist:** Displays only Client Server Connection (centered).
class PharmacySettingsView extends StatefulWidget {
  final bool isAdmin;
  final double areaWidth;
  final ValueChanged<String> onSuccessMessage;
  final ValueChanged<String> onErrorMessage;

  const PharmacySettingsView({
    super.key,
    required this.isAdmin,
    required this.areaWidth,
    required this.onSuccessMessage,
    required this.onErrorMessage,
  });

  @override
  State<PharmacySettingsView> createState() => _PharmacySettingsViewState();
}

class _PharmacySettingsViewState extends State<PharmacySettingsView> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _licenseController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _addressController = TextEditingController();
  final _reorderController = TextEditingController();
  final _expiryMonthsController = TextEditingController();
  final _currencyController = TextEditingController();

  PharmacySettingsModel? _populatedFrom;
  bool _isDirty = false;
  String? _serverFormError;
  bool _loadQueued = false;

  @override
  void initState() {
    super.initState();
    _scheduleLoad();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleLoad();
    final settings = context.read<AdminWorkspaceProvider?>()?.settings;
    if (settings != null && _populatedFrom == null) {
      _populateForm(settings);
    }
  }

  void _scheduleLoad() {
    if (!widget.isAdmin || _loadQueued) return;
    final provider = context.read<AdminWorkspaceProvider?>();
    if (provider == null ||
        provider.hasLoadedSettings ||
        provider.isLoadingSettings ||
        provider.settingsError != null) {
      return;
    }
    _loadQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadQueued = false;
      if (!mounted) return;
      context.read<AdminWorkspaceProvider?>()?.ensureSettingsLoaded();
    });
  }

  void _populateForm(PharmacySettingsModel settings) {
    _populatedFrom = settings;
    _nameController.text = settings.pharmacyName;
    _licenseController.text = settings.licenseNumber;
    _phoneController.text = settings.pharmacyPhone;
    _emailController.text = settings.pharmacyEmail;
    _addressController.text = settings.pharmacyAddress;
    _reorderController.text = '${settings.defaultReorderLevel}';
    _expiryMonthsController.text = '${settings.expiryAlertMonths}';
    _currencyController.text = settings.currencyCode;
    _isDirty = false;
    _serverFormError = null;
  }

  void _markDirty() {
    if (!_isDirty || _serverFormError != null) {
      setState(() {
        _isDirty = true;
        _serverFormError = null;
      });
    }
  }

  void _resetChanges() {
    final source =
        context.read<AdminWorkspaceProvider?>()?.settings ?? _populatedFrom;
    if (source == null) return;
    setState(() {
      _populateForm(source);
    });
    _formKey.currentState?.reset();
  }

  Future<void> _handleSave() async {
    final provider = context.read<AdminWorkspaceProvider?>();
    if (provider == null || provider.isSavingSettings) return;

    setState(() => _serverFormError = null);
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final base = provider.settings ??
        _populatedFrom ??
        const PharmacySettingsModel(pharmacyName: '');
    final updated = base.copyWith(
      pharmacyName: _nameController.text.trim(),
      licenseNumber: _licenseController.text.trim(),
      pharmacyPhone: _phoneController.text.trim(),
      pharmacyEmail: _emailController.text.trim(),
      pharmacyAddress: _addressController.text.trim(),
      defaultReorderLevel: int.parse(_reorderController.text.trim()),
      expiryAlertMonths: int.parse(_expiryMonthsController.text.trim()),
      currencyCode: _currencyController.text.trim().isEmpty
          ? 'LKR'
          : _currencyController.text.trim().toUpperCase(),
    );

    try {
      final result = await provider.saveSettings(updated);
      if (!mounted || result == null) return;
      setState(() {
        _populateForm(result.settings);
      });
      widget.onSuccessMessage(result.message);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isSessionRevoked) return;
      setState(() => _serverFormError = e.message);
      widget.onErrorMessage(e.message);
    } catch (_) {
      if (!mounted) return;
      const msg = 'Unable to save pharmacy settings. Please try again.';
      setState(() => _serverFormError = msg);
      widget.onErrorMessage(msg);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _licenseController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _addressController.dispose();
    _reorderController.dispose();
    _expiryMonthsController.dispose();
    _currencyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = widget.areaWidth < 760;

    if (!widget.isAdmin) {
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ServerConnectionCard(
            isCompact: isCompact,
            onStatusFeedback: widget.onSuccessMessage,
          ),
        ),
      );
    }

    final provider = context.watch<AdminWorkspaceProvider?>();
    final staffProvider = context.watch<StaffUserProvider?>();

    // Populate inputs the first time backend settings arrive (or after refresh if not dirty)
    final liveSettings = provider?.settings;
    if (liveSettings != null &&
        (_populatedFrom == null ||
            (!_isDirty && _populatedFrom != liveSettings))) {
      _populateForm(liveSettings);
    }

    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final useDesktopSplit =
        widget.areaWidth >= 1040 * (textScale > 1.0 ? textScale : 1.0);
    final pharmacyCard = _buildPharmacyConfigurationCard(
      provider: provider,
      staffProvider: staffProvider,
      isCompact: isCompact,
    );
    final serverCard = ServerConnectionCard(
      isCompact: isCompact,
      onStatusFeedback: widget.onSuccessMessage,
    );

    if (useDesktopSplit) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: pharmacyCard),
          const SizedBox(width: MmSpacing.xl),
          SizedBox(width: 392, child: serverCard),
        ],
      );
    }

    // Mobile & tablet stack Server Connection first for quick LAN recovery
    // (matching refined Figma 91:610)
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        serverCard,
        SizedBox(height: isCompact ? MmSpacing.lg : MmSpacing.xl),
        pharmacyCard,
      ],
    );
  }

  Widget _buildPharmacyConfigurationCard({
    required AdminWorkspaceProvider? provider,
    required StaffUserProvider? staffProvider,
    required bool isCompact,
  }) {
    final settings = provider?.settings;
    final isLoading =
        provider != null && provider.isLoadingSettings && !provider.hasLoadedSettings;
    final isSaving = provider?.isSavingSettings ?? false;
    final isRefreshing = provider?.isRefreshingSettings ?? false;

    return Container(
      key: const Key('pharmacy_settings_card'),
      padding: EdgeInsets.all(isCompact ? MmSpacing.lg : MmSpacing.xxl),
      decoration: BoxDecoration(
        color: MmColors.bgSurface,
        borderRadius: BorderRadius.circular(MmRadius.lg),
        border: Border.all(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
        boxShadow: MmElevation.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header
          Row(
            children: [
              if (!isCompact) ...[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: MmColors.bgBrandSubtle,
                    borderRadius: BorderRadius.circular(MmRadius.md),
                  ),
                  child: const Icon(
                    Icons.storefront_outlined,
                    size: 20,
                    color: MmColors.textBrand,
                  ),
                ),
                const SizedBox(width: MmSpacing.md),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: MmSpacing.sm,
                      runSpacing: MmSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Pharmacy Configuration',
                          style: isCompact
                              ? MmTypography.headingH4
                              : MmTypography.headingH3,
                        ),
                        Container(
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
                            'Admin Only',
                            style: MmTypography.labelSmall.copyWith(
                              color: MmColors.textInfo,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!isCompact) ...[
                      const SizedBox(height: MmSpacing.xxs),
                      Text(
                        'Applies to receipts & alert thresholds',
                        style: MmTypography.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (isRefreshing) ...[
            const SizedBox(height: MmSpacing.md),
            const ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(MmRadius.full)),
              child: LinearProgressIndicator(
                minHeight: 2,
                color: MmColors.bgBrand,
                backgroundColor: MmColors.bgBrandSubtle,
              ),
            ),
          ],
          const SizedBox(height: MmSpacing.lg),

          if (isLoading)
            const MmLoadingView(message: 'Loading pharmacy configuration...')
          else if (provider?.settingsError != null && settings == null)
            MmErrorState(
              title: 'Unable to load pharmacy settings',
              message: provider!.settingsError!,
              onRetry: () => provider.refreshSettings(),
            )
          else
            Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!isCompact) ...[
                    Text(
                      'PHARMACY IDENTITY & CONTACT',
                      style: MmTypography.labelSmall.copyWith(
                        color: MmColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: MmSpacing.md),
                  ],

                  // Row 1: Pharmacy Name + License Number
                  _buildResponsivePair(
                    isCompact: isCompact,
                    first: MmInputField(
                      fieldKey: const Key('settings_pharmacy_name_field'),
                      label: 'Pharmacy Name *',
                      hintText: 'Medixmart Plus Pharmacy',
                      controller: _nameController,
                      enabled: !isSaving,
                      leadingIcon: const Icon(
                        Icons.storefront_outlined,
                        size: 16,
                        color: MmColors.iconPrimary,
                      ),
                      onChanged: (_) => _markDirty(),
                      validator: (v) {
                        if ((v ?? '').trim().isEmpty) {
                          return 'Pharmacy name cannot be empty.';
                        }
                        return null;
                      },
                    ),
                    second: MmInputField(
                      fieldKey: const Key('settings_license_field'),
                      label: isCompact
                          ? 'License Number'
                          : 'NMRA License Number',
                      hintText: 'NMRA-PH-2026-001',
                      controller: _licenseController,
                      enabled: !isSaving,
                      leadingIcon: SvgPicture.asset(
                        AppAssets.iconSettings,
                        width: 16,
                        height: 16,
                      ),
                      onChanged: (_) => _markDirty(),
                    ),
                  ),
                  const SizedBox(height: MmSpacing.md),

                  // Row 2: Phone + Email
                  _buildResponsivePair(
                    isCompact: isCompact,
                    first: MmInputField(
                      fieldKey: const Key('settings_phone_field'),
                      label: 'Phone Number',
                      hintText: '+94 11 234 5678',
                      controller: _phoneController,
                      enabled: !isSaving,
                      keyboardType: TextInputType.phone,
                      leadingIcon: const Icon(
                        Icons.phone_outlined,
                        size: 16,
                        color: MmColors.iconPrimary,
                      ),
                      onChanged: (_) => _markDirty(),
                    ),
                    second: MmInputField(
                      fieldKey: const Key('settings_email_field'),
                      label: 'Pharmacy Email',
                      hintText: 'admin@medixmart.lk',
                      controller: _emailController,
                      enabled: !isSaving,
                      keyboardType: TextInputType.emailAddress,
                      leadingIcon: const Icon(
                        Icons.email_outlined,
                        size: 16,
                        color: MmColors.iconPrimary,
                      ),
                      onChanged: (_) => _markDirty(),
                      validator: (v) {
                        final trimmed = (v ?? '').trim();
                        if (trimmed.isNotEmpty && !trimmed.contains('@')) {
                          return 'Enter a valid email address.';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(height: MmSpacing.md),

                  // Address
                  MmInputField(
                    fieldKey: const Key('settings_address_field'),
                    label: 'Pharmacy Address',
                    hintText: 'No. 42, Galle Road, Colombo 03, Sri Lanka',
                    controller: _addressController,
                    enabled: !isSaving,
                    leadingIcon: const Icon(
                      Icons.location_on_outlined,
                      size: 16,
                      color: MmColors.iconPrimary,
                    ),
                    onChanged: (_) => _markDirty(),
                  ),

                  const SizedBox(height: MmSpacing.lg),
                  const Divider(height: 1, color: MmColors.borderDefault),
                  const SizedBox(height: MmSpacing.lg),

                  if (!isCompact) ...[
                    Text(
                      'OPERATIONAL THRESHOLDS & CURRENCY',
                      style: MmTypography.labelSmall.copyWith(
                        color: MmColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: MmSpacing.md),
                  ],

                  // Thresholds Row (3-col desktop / stacked mobile)
                  _buildResponsiveTriple(
                    isCompact: isCompact,
                    first: MmInputField(
                      fieldKey: const Key('settings_reorder_level_field'),
                      label: 'Default Reorder Level *',
                      hintText: '10',
                      helperText: isCompact
                          ? 'Non-negative integer'
                          : 'Non-negative integer (units)',
                      controller: _reorderController,
                      enabled: !isSaving,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      leadingIcon: SvgPicture.asset(
                        AppAssets.iconPackage,
                        width: 16,
                        height: 16,
                      ),
                      onChanged: (_) => _markDirty(),
                      validator: (v) {
                        final parsed = int.tryParse((v ?? '').trim());
                        if (parsed == null || parsed < 0) {
                          return 'Must be an integer ≥ 0.';
                        }
                        return null;
                      },
                    ),
                    second: MmInputField(
                      fieldKey: const Key('settings_expiry_months_field'),
                      label: 'Expiry Alert Window (Months) *',
                      hintText: '7',
                      helperText: isCompact
                          ? '1 – 36 months (default 7)'
                          : 'Allowed range: 1 – 36 months',
                      controller: _expiryMonthsController,
                      enabled: !isSaving,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      leadingIcon: SvgPicture.asset(
                        AppAssets.iconClock,
                        width: 16,
                        height: 16,
                      ),
                      onChanged: (_) => _markDirty(),
                      validator: (v) {
                        final parsed = int.tryParse((v ?? '').trim());
                        if (parsed == null || parsed < 1 || parsed > 36) {
                          return 'Enter a whole number between 1 and 36.';
                        }
                        return null;
                      },
                    ),
                    third: MmInputField(
                      fieldKey: const Key('settings_currency_field'),
                      label: 'Currency Code',
                      hintText: 'LKR',
                      helperText: isCompact ? null : 'Used on POS & receipts',
                      controller: _currencyController,
                      enabled: !isSaving,
                      leadingIcon: SvgPicture.asset(
                        AppAssets.iconCreditCard,
                        width: 16,
                        height: 16,
                      ),
                      onChanged: (_) => _markDirty(),
                      validator: (v) {
                        final trimmed = (v ?? '').trim();
                        if (trimmed.isEmpty || trimmed.length > 10) {
                          return 'Enter a valid currency code (e.g. LKR).';
                        }
                        return null;
                      },
                    ),
                  ),

                  if (_serverFormError != null) ...[
                    const SizedBox(height: MmSpacing.md),
                    Container(
                      key: const Key('settings_server_error_banner'),
                      padding: const EdgeInsets.all(MmSpacing.md),
                      decoration: BoxDecoration(
                        color: MmColors.bgDangerSubtle,
                        borderRadius: BorderRadius.circular(MmRadius.md),
                        border: Border.all(
                          color: MmColors.borderDanger,
                          width: MmElevation.strokeThin,
                        ),
                      ),
                      child: Text(
                        _serverFormError!,
                        style: MmTypography.bodySmall.copyWith(
                          color: MmColors.textDanger,
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: MmSpacing.lg),
                  const Divider(height: 1, color: MmColors.borderDefault),
                  const SizedBox(height: MmSpacing.lg),

                  // Footer (matching refined Figma 91:324 & 91:610)
                  if (isCompact)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        MmButton(
                          key: const Key('settings_save_button'),
                          label: 'Save Settings',
                          leadingIconAsset: AppAssets.iconCheckOnBrand,
                          variant: MmButtonVariant.primary,
                          size: MmButtonSize.medium,
                          isLoading: isSaving,
                          onPressed: _handleSave,
                        ),
                        if (_isDirty) ...[
                          const SizedBox(height: MmSpacing.sm),
                          MmButton(
                            key: const Key('settings_reset_button'),
                            label: 'Reset Changes',
                            variant: MmButtonVariant.secondary,
                            size: MmButtonSize.medium,
                            onPressed: isSaving ? null : _resetChanges,
                          ),
                        ],
                      ],
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _buildLastUpdatedLabel(settings, staffProvider),
                            style: MmTypography.bodySmall.copyWith(
                              color: MmColors.textMuted,
                            ),
                          ),
                        ),
                        const SizedBox(width: MmSpacing.md),
                        MmButton(
                          key: const Key('settings_reset_button'),
                          label: 'Reset Changes',
                          variant: MmButtonVariant.secondary,
                          size: MmButtonSize.medium,
                          onPressed:
                              (!_isDirty || isSaving) ? null : _resetChanges,
                        ),
                        const SizedBox(width: MmSpacing.sm),
                        MmButton(
                          key: const Key('settings_save_button'),
                          label: 'Save Settings',
                          leadingIconAsset: AppAssets.iconCheckOnBrand,
                          variant: MmButtonVariant.primary,
                          size: MmButtonSize.medium,
                          isLoading: isSaving,
                          onPressed: _handleSave,
                        ),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _buildLastUpdatedLabel(
    PharmacySettingsModel? settings,
    StaffUserProvider? staffProvider,
  ) {
    if (settings?.updatedAt == null) {
      return 'Configuration synchronized with pharmacy server';
    }
    final formatted = MmFormatters.shortDateTime(settings!.updatedAt!);
    final actor = staffProvider?.findUserById(settings.updatedBy)?.username;
    if (actor != null && actor.isNotEmpty) {
      return 'Last updated: $formatted by $actor';
    }
    return 'Last updated: $formatted';
  }

  Widget _buildResponsivePair({
    required bool isCompact,
    required Widget first,
    required Widget second,
  }) {
    if (isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          first,
          const SizedBox(height: MmSpacing.md),
          second,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: first),
        const SizedBox(width: MmSpacing.md),
        Expanded(child: second),
      ],
    );
  }

  Widget _buildResponsiveTriple({
    required bool isCompact,
    required Widget first,
    required Widget second,
    required Widget third,
  }) {
    if (isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          first,
          const SizedBox(height: MmSpacing.md),
          second,
          const SizedBox(height: MmSpacing.md),
          third,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: first),
        const SizedBox(width: MmSpacing.md),
        Expanded(child: second),
        const SizedBox(width: MmSpacing.md),
        Expanded(child: third),
      ],
    );
  }
}
