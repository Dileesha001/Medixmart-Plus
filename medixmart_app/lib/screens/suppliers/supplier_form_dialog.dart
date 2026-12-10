import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/app_theme.dart';
import '../../models/api_exception.dart';
import '../../models/supplier_model.dart';
import '../../providers/supplier_provider.dart';
import '../../widgets/mm_button.dart';
import '../../widgets/mm_input_field.dart';

/// Opens the Add / Edit Supplier dialog and returns the saved [SupplierModel],
/// or `null` if cancelled.
Future<SupplierModel?> showSupplierFormDialog(
  BuildContext context, {
  SupplierModel? initialSupplier,
}) {
  return showDialog<SupplierModel>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return _SupplierFormDialog(initialSupplier: initialSupplier);
    },
  );
}

class _SupplierFormDialog extends StatefulWidget {
  final SupplierModel? initialSupplier;

  const _SupplierFormDialog({this.initialSupplier});

  @override
  State<_SupplierFormDialog> createState() => _SupplierFormDialogState();
}

class _SupplierFormDialogState extends State<_SupplierFormDialog> {
  static final RegExp _phoneAllowedPattern = RegExp(r'^[+\d\s\-()]+$');
  static final RegExp _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _contactPersonController;
  late final TextEditingController _phoneController;
  late final TextEditingController _emailController;
  late final TextEditingController _addressController;

  late bool _isActive;
  bool _isSubmitting = false;
  String? _formError;
  Map<String, String> _serverFieldErrors = const {};

  bool get _isEditing => widget.initialSupplier != null;

  @override
  void initState() {
    super.initState();
    final supplier = widget.initialSupplier;
    _nameController = TextEditingController(text: supplier?.name ?? '');
    _contactPersonController =
        TextEditingController(text: supplier?.contactPerson ?? '');
    _phoneController = TextEditingController(text: supplier?.phone ?? '');
    _emailController = TextEditingController(text: supplier?.email ?? '');
    _addressController = TextEditingController(text: supplier?.address ?? '');
    _isActive = supplier?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _contactPersonController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  void _clearFieldError(String field) {
    if (_serverFieldErrors.containsKey(field) || _formError != null) {
      setState(() {
        final next = Map<String, String>.from(_serverFieldErrors)
          ..remove(field);
        _serverFieldErrors = next;
        _formError = null;
      });
    }
  }

  String? _validateName(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Supplier name is required.';
    }
    if (trimmed.length < 2) {
      return 'Supplier name must be at least 2 characters.';
    }
    if (trimmed.length > 100) {
      return 'Supplier name cannot exceed 100 characters.';
    }
    return null;
  }

  String? _validateContactPerson(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.length > 100) {
      return 'Contact person cannot exceed 100 characters.';
    }
    return null;
  }

  String? _validatePhone(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Phone number is required.';
    }
    if (trimmed.length > 20) {
      return 'Phone number cannot exceed 20 characters.';
    }
    final digitsCount = trimmed.replaceAll(RegExp(r'\D'), '').length;
    if (!_phoneAllowedPattern.hasMatch(trimmed) || digitsCount < 7) {
      return 'Enter a valid phone number (at least 7 digits).';
    }
    return null;
  }

  String? _validateEmail(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    if (trimmed.length > 100) {
      return 'Email cannot exceed 100 characters.';
    }
    if (!_emailPattern.hasMatch(trimmed)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  Future<void> _handleSubmit() async {
    if (_isSubmitting) return;
    setState(() {
      _formError = null;
      _serverFieldErrors = const {};
    });

    if (!_formKey.currentState!.validate()) {
      return;
    }

    final input = SupplierInput(
      name: _nameController.text.trim(),
      contactPerson: _contactPersonController.text.trim(),
      phone: _phoneController.text.trim(),
      email: _emailController.text.trim(),
      address: _addressController.text.trim(),
      isActive: _isEditing ? _isActive : null,
    );

    setState(() => _isSubmitting = true);
    try {
      final provider = context.read<SupplierProvider>();
      final SupplierModel saved;
      if (_isEditing) {
        saved = await provider.updateSupplier(
          widget.initialSupplier!.id,
          input,
        );
      } else {
        saved = await provider.createSupplier(input);
      }
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on ApiException catch (e) {
      if (!mounted) return;
      final fieldErrors = <String, String>{};
      for (final field in const [
        'name',
        'contact_person',
        'phone',
        'email',
        'address',
      ]) {
        final msg = e.fieldError(field);
        if (msg != null) {
          fieldErrors[field] = msg;
        }
      }
      setState(() {
        _isSubmitting = false;
        _serverFieldErrors = fieldErrors;
        _formError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _formError = 'Unable to save supplier. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      key: const Key('supplier_form_dialog'),
      backgroundColor: MmColors.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MmRadius.lg),
        side: const BorderSide(
          color: MmColors.borderDefault,
          width: MmElevation.strokeThin,
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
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
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isEditing ? 'Edit Supplier' : 'Add Supplier',
                            style: MmTypography.headingH3,
                          ),
                          const SizedBox(height: MmSpacing.xxs),
                          Text(
                            _isEditing
                                ? 'Update supplier contact details, address, or active status.'
                                : 'Register a pharmaceutical distributor or wholesale vendor.',
                            style: MmTypography.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: _isSubmitting
                          ? null
                          : () => Navigator.of(context).pop(null),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: MmColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: MmSpacing.lg),

                if (_formError != null) ...[
                  Container(
                    key: const Key('supplier_form_error_banner'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: MmSpacing.md,
                      vertical: MmSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: MmColors.bgDangerSubtle,
                      borderRadius: BorderRadius.circular(MmRadius.md),
                      border: Border.all(
                        color: MmColors.borderDanger,
                        width: MmElevation.strokeThin,
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          size: 16,
                          color: MmColors.textDanger,
                        ),
                        const SizedBox(width: MmSpacing.sm),
                        Expanded(
                          child: Text(
                            _formError!,
                            style: MmTypography.bodySmall.copyWith(
                              color: MmColors.textDanger,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: MmSpacing.lg),
                ],

                // Supplier Name
                MmInputField(
                  fieldKey: const Key('supplier_form_name'),
                  label: 'Supplier Name *',
                  hintText: 'e.g. Hemas Pharmaceuticals (Pvt) Ltd',
                  controller: _nameController,
                  enabled: !_isSubmitting,
                  errorText: _serverFieldErrors['name'],
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => _clearFieldError('name'),
                  validator: _validateName,
                ),
                const SizedBox(height: MmSpacing.md),

                // Contact Person & Phone row
                LayoutBuilder(
                  builder: (context, constraints) {
                    final stacked = constraints.maxWidth < 420;
                    final contactField = MmInputField(
                      fieldKey: const Key('supplier_form_contact_person'),
                      label: 'Contact Person',
                      hintText: 'e.g. Dr. Nimal Perera',
                      controller: _contactPersonController,
                      enabled: !_isSubmitting,
                      errorText: _serverFieldErrors['contact_person'],
                      textInputAction: TextInputAction.next,
                      onChanged: (_) => _clearFieldError('contact_person'),
                      validator: _validateContactPerson,
                    );
                    final phoneField = MmInputField(
                      fieldKey: const Key('supplier_form_phone'),
                      label: 'Phone Number *',
                      hintText: 'e.g. +94 11 269 1234',
                      controller: _phoneController,
                      enabled: !_isSubmitting,
                      errorText: _serverFieldErrors['phone'],
                      leadingIcon: const Icon(
                        Icons.phone_outlined,
                        size: 16,
                        color: MmColors.textMuted,
                      ),
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      onChanged: (_) => _clearFieldError('phone'),
                      validator: _validatePhone,
                    );

                    if (stacked) {
                      return Column(
                        children: [
                          contactField,
                          const SizedBox(height: MmSpacing.md),
                          phoneField,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: contactField),
                        const SizedBox(width: MmSpacing.md),
                        Expanded(child: phoneField),
                      ],
                    );
                  },
                ),
                const SizedBox(height: MmSpacing.md),

                // Email
                MmInputField(
                  fieldKey: const Key('supplier_form_email'),
                  label: 'Email',
                  hintText: 'e.g. orders@hemaspharma.lk',
                  controller: _emailController,
                  enabled: !_isSubmitting,
                  errorText: _serverFieldErrors['email'],
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => _clearFieldError('email'),
                  validator: _validateEmail,
                ),
                const SizedBox(height: MmSpacing.md),

                // Address
                MmInputField(
                  fieldKey: const Key('supplier_form_address'),
                  label: 'Address',
                  hintText: 'e.g. No. 75 Braybrooke Place, Colombo 02',
                  controller: _addressController,
                  enabled: !_isSubmitting,
                  errorText: _serverFieldErrors['address'],
                  maxLines: 3,
                  keyboardType: TextInputType.multiline,
                  onChanged: (_) => _clearFieldError('address'),
                ),

                // Edit-mode Active Status toggle
                if (_isEditing) ...[
                  const SizedBox(height: MmSpacing.md),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: MmSpacing.md,
                      vertical: MmSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: MmColors.bgSubtle,
                      borderRadius: BorderRadius.circular(MmRadius.md),
                      border: Border.all(
                        color: MmColors.borderDefault,
                        width: MmElevation.strokeThin,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Active Supplier',
                                style: MmTypography.labelMedium,
                              ),
                              const SizedBox(height: MmSpacing.xxs),
                              Text(
                                'Inactive suppliers are hidden from Receive Stock pickers.',
                                style: MmTypography.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: MmSpacing.sm),
                        Switch(
                          key: const Key('supplier_form_active_switch'),
                          value: _isActive,
                          activeTrackColor: MmColors.bgBrand,
                          onChanged: _isSubmitting
                              ? null
                              : (value) {
                                  setState(() => _isActive = value);
                                },
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: MmSpacing.xxl),

                // Footer actions
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    MmButton(
                      key: const Key('supplier_form_cancel'),
                      label: 'Cancel',
                      variant: MmButtonVariant.secondary,
                      size: MmButtonSize.medium,
                      onPressed: _isSubmitting
                          ? null
                          : () => Navigator.of(context).pop(null),
                    ),
                    const SizedBox(width: MmSpacing.sm),
                    MmButton(
                      key: const Key('supplier_form_submit'),
                      label: _isSubmitting
                          ? 'Saving...'
                          : (_isEditing ? 'Save Changes' : 'Add Supplier'),
                      variant: MmButtonVariant.primary,
                      size: MmButtonSize.medium,
                      isLoading: _isSubmitting,
                      onPressed: _isSubmitting ? null : _handleSubmit,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
