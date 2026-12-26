import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../config/app_assets.dart';
import '../../config/app_theme.dart';
import '../../models/api_exception.dart';
import '../../models/dashboard_models.dart';
import '../../models/staff_user_model.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/mm_input_field.dart';
import '../../widgets/mm_pending_request_guard.dart';
import '../../widgets/mm_shortcut_widgets.dart';
import '../../widgets/status_badge.dart';

/// Callback executed when submitting the Create Staff Account dialog.
typedef CreateStaffCallback = Future<StaffUserUpdateResult?> Function({
  required String username,
  required String password,
  required String role,
  required bool isActive,
});

/// Callback executed when submitting the Edit Staff Account dialog.
typedef EditStaffCallback = Future<StaffUserUpdateResult?> Function(
  int userId, {
  String? username,
  String? role,
  bool? isActive,
  String? password,
});

/// Shows the Create Staff Account modal matching refined Figma `90:417`.
Future<StaffUserUpdateResult?> showCreateStaffAccountDialog(
  BuildContext context, {
  required CreateStaffCallback onCreate,
}) {
  return showDialog<StaffUserUpdateResult>(
    context: context,
    barrierDismissible: true,
    builder: (_) => StaffAccountDialog.create(onCreate: onCreate),
  );
}

/// Shows the Edit Staff Account modal matching refined Figma `90:417`.
Future<StaffUserUpdateResult?> showEditStaffAccountDialog(
  BuildContext context, {
  required StaffUserModel staff,
  required EditStaffCallback onEdit,
}) {
  return showDialog<StaffUserUpdateResult>(
    context: context,
    barrierDismissible: true,
    builder: (_) => StaffAccountDialog.edit(
      staff: staff,
      onEdit: onEdit,
    ),
  );
}

/// Modal dialog supporting both Add Staff Account (`POST /api/admin/users`)
/// and Edit Staff Account (`PUT /api/admin/users/:id`).
class StaffAccountDialog extends StatefulWidget {
  final StaffUserModel? existingStaff;
  final CreateStaffCallback? onCreate;
  final EditStaffCallback? onEdit;

  const StaffAccountDialog.create({
    super.key,
    required CreateStaffCallback this.onCreate,
  })  : existingStaff = null,
        onEdit = null;

  const StaffAccountDialog.edit({
    super.key,
    required StaffUserModel staff,
    required EditStaffCallback this.onEdit,
  })  : existingStaff = staff,
        onCreate = null;

  bool get isEditMode => existingStaff != null;

  @override
  State<StaffAccountDialog> createState() => _StaffAccountDialogState();
}

class _StaffAccountDialogState extends State<StaffAccountDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  late final TextEditingController _confirmPasswordController;

  late String _selectedRole;
  late bool _isActive;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _isSubmitting = false;

  String? _usernameServerError;
  String? _passwordServerError;
  String? _generalError;
  String? _lastAdminError;

  @override
  void initState() {
    super.initState();
    final staff = widget.existingStaff;
    _usernameController = TextEditingController(text: staff?.username ?? '');
    _passwordController = TextEditingController();
    _confirmPasswordController = TextEditingController();
    _selectedRole = staff?.role ?? 'pharmacist';
    _isActive = staff?.isActive ?? true;
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    if (_isSubmitting) return;
    setState(() {
      _usernameServerError = null;
      _passwordServerError = null;
      _generalError = null;
      _lastAdminError = null;
    });

    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final StaffUserUpdateResult? result;
      if (widget.isEditMode) {
        final staff = widget.existingStaff!;
        final newPassword = _passwordController.text;
        result = await widget.onEdit!(
          staff.id,
          username: _usernameController.text.trim(),
          role: _selectedRole,
          isActive: _isActive,
          password: newPassword.isNotEmpty ? newPassword : null,
        );
      } else {
        result = await widget.onCreate!(
          username: _usernameController.text.trim(),
          password: _passwordController.text,
          role: _selectedRole,
          isActive: _isActive,
        );
      }

      if (!mounted) return;
      if (result != null) {
        Navigator.of(context).pop(result);
      } else {
        setState(() => _isSubmitting = false);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isSessionRevoked) {
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        _isSubmitting = false;
        if (e.code == 'AUTH_LAST_ADMIN_PROTECTED') {
          _lastAdminError = e.message;
        } else if (e.statusCode == 409 ||
            e.code == 'DUPLICATE_ENTRY' ||
            e.code == 'RESOURCE_CONFLICT' ||
            e.message.toLowerCase().contains('username')) {
          _usernameServerError = e.message;
        } else if (e.message.toLowerCase().contains('password')) {
          _passwordServerError = e.message;
        } else {
          _generalError = e.message;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _generalError = widget.isEditMode
            ? 'Unable to save account changes. Please try again.'
            : 'Unable to create staff account. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.isEditMode;
    final staff = widget.existingStaff;

    return MmPendingRequestGuard(
      isPending: _isSubmitting,
      pendingMessage: 'Saving staff account — please wait.',
      child: Dialog(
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
        constraints: const BoxConstraints(maxWidth: 460),
        child: MmFormShortcutWrapper(
          onSubmit: _isSubmitting ? null : _handleSubmit,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(MmSpacing.xxl),
            child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: isEdit
                            ? MmColors.bgInfoSubtle
                            : MmColors.bgBrandSubtle,
                        borderRadius: BorderRadius.circular(MmRadius.md),
                      ),
                      child: Center(
                        child: isEdit
                            ? const Icon(
                                Icons.edit_outlined,
                                size: 18,
                                color: MmColors.textInfo,
                              )
                            : SvgPicture.asset(
                                AppAssets.iconUser,
                                width: 18,
                                height: 18,
                              ),
                      ),
                    ),
                    const SizedBox(width: MmSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isEdit ? 'Edit Staff Account' : 'Add Staff Account',
                            style: MmTypography.headingH3,
                          ),
                          const SizedBox(height: MmSpacing.xxs),
                          Text(
                            isEdit
                                ? 'ID #${staff!.id} · ${staff.username}'
                                : 'Recorded in audit trail',
                            style: MmTypography.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('staff_dialog_close_button'),
                      onPressed: _isSubmitting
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
                      tooltip: 'Close',
                    ),
                  ],
                ),
                const SizedBox(height: MmSpacing.lg),

                // Username Field
                MmInputField(
                  fieldKey: const Key('staff_dialog_username_field'),
                  label: 'Username *',
                  hintText: 'e.g. ruwan_pharm',
                  controller: _usernameController,
                  errorText: _usernameServerError,
                  enabled: !_isSubmitting,
                  textInputAction: TextInputAction.next,
                  leadingIcon: SvgPicture.asset(
                    AppAssets.iconUser,
                    width: 16,
                    height: 16,
                  ),
                  onChanged: (_) {
                    if (_usernameServerError != null) {
                      setState(() => _usernameServerError = null);
                    }
                  },
                  validator: (value) {
                    final trimmed = (value ?? '').trim();
                    if (trimmed.isEmpty) {
                      return 'Username is required.';
                    }
                    if (trimmed.length < 3) {
                      return 'Username must be at least 3 characters.';
                    }
                    if (RegExp(r'\s').hasMatch(trimmed)) {
                      return 'Username cannot contain spaces.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: MmSpacing.md),

                // Assigned Role Picker
                Text(
                  'Assigned Role *',
                  style: MmTypography.labelMedium.copyWith(
                    color: MmColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: _RoleOptionCard(
                        key: const Key('staff_dialog_role_pharmacist'),
                        title: 'Pharmacist',
                        subtitle: 'POS, catalog & alerts',
                        selected: _selectedRole == 'pharmacist',
                        enabled: !_isSubmitting,
                        onTap: () => setState(() {
                          _selectedRole = 'pharmacist';
                          _lastAdminError = null;
                        }),
                      ),
                    ),
                    const SizedBox(width: MmSpacing.sm),
                    Expanded(
                      child: _RoleOptionCard(
                        key: const Key('staff_dialog_role_admin'),
                        title: 'Administrator',
                        subtitle: 'Full system & settings',
                        selected: _selectedRole == 'admin',
                        enabled: !_isSubmitting,
                        onTap: () => setState(() {
                          _selectedRole = 'admin';
                          _lastAdminError = null;
                        }),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: MmSpacing.md),

                // Password Field (required on create, optional reset on edit)
                MmInputField(
                  fieldKey: const Key('staff_dialog_password_field'),
                  label: isEdit
                      ? 'Reset Password (Optional)'
                      : 'Initial Password *',
                  hintText: isEdit
                      ? 'Leave blank to keep current password'
                      : 'Minimum 8 characters',
                  helperText: isEdit
                      ? 'Changing password, role, or status revokes active sessions'
                      : 'Minimum 8 characters (bcrypt hashed on server)',
                  controller: _passwordController,
                  errorText: _passwordServerError,
                  enabled: !_isSubmitting,
                  obscureText: _obscurePassword,
                  textInputAction: TextInputAction.next,
                  leadingIcon: SvgPicture.asset(
                    AppAssets.iconLock,
                    width: 16,
                    height: 16,
                  ),
                  trailingIcon: InkWell(
                    onTap: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                    borderRadius: BorderRadius.circular(MmRadius.sm),
                    child: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 18,
                      color: MmColors.textSecondary,
                    ),
                  ),
                  onChanged: (_) {
                    if (_passwordServerError != null) {
                      setState(() => _passwordServerError = null);
                    }
                    if (isEdit) {
                      setState(() {});
                    }
                  },
                  validator: (value) {
                    final pwd = value ?? '';
                    if (!isEdit && pwd.isEmpty) {
                      return 'Password is required.';
                    }
                    if (pwd.isNotEmpty && pwd.length < 8) {
                      return 'Password must be at least 8 characters.';
                    }
                    return null;
                  },
                ),

                // Confirm Password (always on create, shown when resetting on edit)
                if (!isEdit || _passwordController.text.isNotEmpty) ...[
                  const SizedBox(height: MmSpacing.md),
                  MmInputField(
                    fieldKey: const Key('staff_dialog_confirm_password_field'),
                    label: 'Confirm Password *',
                    hintText: 'Re-enter password',
                    controller: _confirmPasswordController,
                    enabled: !_isSubmitting,
                    obscureText: _obscureConfirm,
                    textInputAction: TextInputAction.done,
                    leadingIcon: SvgPicture.asset(
                      AppAssets.iconLock,
                      width: 16,
                      height: 16,
                    ),
                    trailingIcon: InkWell(
                      onTap: () =>
                          setState(() => _obscureConfirm = !_obscureConfirm),
                      borderRadius: BorderRadius.circular(MmRadius.sm),
                      child: Icon(
                        _obscureConfirm
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 18,
                        color: MmColors.textSecondary,
                      ),
                    ),
                    validator: (value) {
                      final pwd = _passwordController.text;
                      if (!isEdit || pwd.isNotEmpty) {
                        if ((value ?? '').isEmpty) {
                          return 'Please confirm the password.';
                        }
                        if (value != pwd) {
                          return 'Passwords do not match.';
                        }
                      }
                      return null;
                    },
                  ),
                ],
                const SizedBox(height: MmSpacing.md),

                // Account Active Switch Card
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: MmSpacing.md,
                    vertical: MmSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: MmColors.bgSubtle,
                    borderRadius: BorderRadius.circular(MmRadius.md),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isEdit
                                  ? 'Account Active'
                                  : 'Account Active Immediately',
                              style: MmTypography.labelMedium.copyWith(
                                color: MmColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isEdit
                                  ? 'Disabling revokes active sessions immediately'
                                  : 'Allow sign-in as soon as account is created',
                              style: MmTypography.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: MmSpacing.sm),
                      Switch.adaptive(
                        key: const Key('staff_dialog_active_switch'),
                        value: _isActive,
                        activeTrackColor: MmColors.bgBrand,
                        onChanged: _isSubmitting
                            ? null
                            : (val) => setState(() {
                                  _isActive = val;
                                  _lastAdminError = null;
                                }),
                      ),
                    ],
                  ),
                ),

                // Last-Admin Guard Banner (403 AUTH_LAST_ADMIN_PROTECTED)
                if (_lastAdminError != null) ...[
                  const SizedBox(height: MmSpacing.md),
                  Container(
                    key: const Key('staff_dialog_last_admin_banner'),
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
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Action Blocked — Last Active Admin',
                                style: MmTypography.labelMedium.copyWith(
                                  color: MmColors.textDanger,
                                ),
                              ),
                            ),
                            const SizedBox(width: MmSpacing.sm),
                            const StatusBadge(
                              label: '403 Forbidden',
                              tone: StatusTone.expired,
                              showDot: false,
                            ),
                          ],
                        ),
                        const SizedBox(height: MmSpacing.xs),
                        Text(
                          _lastAdminError!,
                          style: MmTypography.bodySmall.copyWith(
                            color: MmColors.textDanger,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // General Error Banner
                if (_generalError != null) ...[
                  const SizedBox(height: MmSpacing.md),
                  Container(
                    key: const Key('staff_dialog_general_error'),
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
                      _generalError!,
                      style: MmTypography.bodySmall.copyWith(
                        color: MmColors.textDanger,
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: MmSpacing.xl),

                // Footer Actions
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    MmButton(
                      key: const Key('staff_dialog_cancel_button'),
                      label: 'Cancel',
                      variant: MmButtonVariant.secondary,
                      size: MmButtonSize.medium,
                      onPressed: _isSubmitting
                          ? null
                          : () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: MmSpacing.sm),
                    MmButton(
                      key: const Key('staff_dialog_submit_button'),
                      label: isEdit ? 'Save Changes' : 'Create Account',
                      leadingIconAsset: isEdit
                          ? AppAssets.iconCheckOnBrand
                          : AppAssets.iconPlusSm,
                      variant: MmButtonVariant.primary,
                      size: MmButtonSize.medium,
                      isLoading: _isSubmitting,
                      onPressed: _handleSubmit,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        ),
      ),
      ),
    );
  }
}

class _RoleOptionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const _RoleOptionCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(MmRadius.md),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: MmSpacing.md,
            vertical: MmSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: selected ? MmColors.bgBrandSubtle : MmColors.bgSurface,
            borderRadius: BorderRadius.circular(MmRadius.md),
            border: Border.all(
              color: selected ? MmColors.borderBrand : MmColors.borderDefault,
              width: selected ? 1.5 : MmElevation.strokeThin,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: MmTypography.labelMedium.copyWith(
                  color: selected ? MmColors.textBrand : MmColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: MmTypography.bodySmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
