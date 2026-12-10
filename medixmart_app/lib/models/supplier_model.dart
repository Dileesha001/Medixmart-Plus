/// Domain model for a medicine supplier (`GET /api/suppliers`).
class SupplierModel {
  final int id;
  final String name;
  final String? contactPerson;
  final String phone;
  final String? email;
  final String? address;
  final bool isActive;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const SupplierModel({
    required this.id,
    required this.name,
    this.contactPerson,
    required this.phone,
    this.email,
    this.address,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });

  bool get hasContactPerson =>
      contactPerson != null && contactPerson!.trim().isNotEmpty;

  bool get hasEmail => email != null && email!.trim().isNotEmpty;

  bool get hasAddress => address != null && address!.trim().isNotEmpty;

  /// Concise phone + optional email summary for directory rows and cards.
  String get primaryContactSummary {
    if (hasEmail) {
      return '$phone · ${email!.trim()}';
    }
    return phone;
  }

  /// Concise contact person + phone subtitle for [SupplierSelector] display.
  String get selectorSubtitle {
    final parts = <String>[
      if (hasContactPerson) contactPerson!.trim(),
      if (phone.trim().isNotEmpty) phone.trim(),
    ];
    return parts.join(' · ');
  }

  factory SupplierModel.fromJson(Map<String, dynamic> json) {
    final rawCreatedAt = json['created_at'] as String?;
    final rawUpdatedAt = json['updated_at'] as String?;

    return SupplierModel(
      id: _parseInt(json['id']),
      name: (json['name']?.toString() ?? '').trim(),
      contactPerson: _nullableTrimmed(json['contact_person']?.toString()),
      phone: (json['phone']?.toString() ?? '').trim(),
      email: _nullableTrimmed(json['email']?.toString()),
      address: _nullableTrimmed(json['address']?.toString()),
      isActive: _parseBool(json['is_active'], fallback: true),
      createdAt: rawCreatedAt != null ? DateTime.tryParse(rawCreatedAt) : null,
      updatedAt: rawUpdatedAt != null ? DateTime.tryParse(rawUpdatedAt) : null,
    );
  }

  SupplierModel copyWith({
    int? id,
    String? name,
    String? contactPerson,
    String? phone,
    String? email,
    String? address,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return SupplierModel(
      id: id ?? this.id,
      name: name ?? this.name,
      contactPerson: contactPerson ?? this.contactPerson,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      address: address ?? this.address,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static int _parseInt(dynamic value, {int fallback = 0}) {
    if (value == null) return fallback;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim()) ?? fallback;
  }

  static bool _parseBool(dynamic value, {required bool fallback}) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final lower = value.trim().toLowerCase();
      if (lower == 'true' || lower == '1') return true;
      if (lower == 'false' || lower == '0') return false;
    }
    return fallback;
  }

  static String? _nullableTrimmed(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// Request payload DTO for creating or updating a supplier.
class SupplierInput {
  final String name;
  final String? contactPerson;
  final String phone;
  final String? email;
  final String? address;
  final bool? isActive;

  const SupplierInput({
    required this.name,
    this.contactPerson,
    required this.phone,
    this.email,
    this.address,
    this.isActive,
  });

  /// Builds a full update payload from an existing [SupplierModel],
  /// optionally overriding [isActive] (used for `PUT /api/suppliers/:id` status toggles).
  factory SupplierInput.fromSupplier(
    SupplierModel supplier, {
    bool? isActive,
  }) {
    return SupplierInput(
      name: supplier.name,
      contactPerson: supplier.contactPerson,
      phone: supplier.phone,
      email: supplier.email,
      address: supplier.address,
      isActive: isActive ?? supplier.isActive,
    );
  }

  Map<String, dynamic> toJson() {
    String? cleanOptional(String? value) {
      if (value == null) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    return {
      'name': name.trim(),
      'contact_person': cleanOptional(contactPerson),
      'phone': phone.trim(),
      'email': cleanOptional(email),
      'address': cleanOptional(address),
      if (isActive != null) 'is_active': isActive,
    };
  }
}
