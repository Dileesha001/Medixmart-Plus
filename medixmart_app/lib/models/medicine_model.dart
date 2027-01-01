import 'dashboard_models.dart';

/// Visual stock and lifecycle states for a medicine catalog record.
enum MedicineStockState {
  inactive,
  expiredHold,
  stockUnknown,
  outOfStock,
  lowStock,
  expiringSoon,
  inStock,
}

/// Evaluated stock and FEFO status snapshot derived from [MedicineModel].
class MedicineStockSummary {
  final MedicineStockState state;
  final String badgeLabel;
  final String detailBadgeLabel;
  final StatusTone badgeTone;
  final int? daysUntilExpiry;
  final bool isUrgentRow;
  final bool isExpired;
  final bool isExpiringWithinReturnWindow;

  const MedicineStockSummary({
    required this.state,
    required this.badgeLabel,
    required this.detailBadgeLabel,
    required this.badgeTone,
    this.daysUntilExpiry,
    this.isUrgentRow = false,
    this.isExpired = false,
    this.isExpiringWithinReturnWindow = false,
  });

  bool get hasOperationalAlert =>
      state == MedicineStockState.expiredHold ||
      state == MedicineStockState.outOfStock ||
      state == MedicineStockState.lowStock ||
      state == MedicineStockState.expiringSoon;
}

/// Domain model for a medicine catalog item (`GET /api/medicines`).
class MedicineModel {
  final int id;
  final int categoryId;
  final String? categoryName;
  final String name;
  final String? genericName;
  final String? brand;
  final String dosageForm;
  final String? strength;
  final double sellingPrice;
  final double costPrice;
  final int reorderLevel;
  final bool isActive;

  /// Optional total available stock across non-expired batches.
  /// Remains `null` until backend batch stock aggregation is joined.
  final int? availableStock;

  /// Optional earliest non-expired FEFO batch number (e.g. `B-2026-04`).
  final String? earliestBatchNumber;

  /// Optional earliest non-expired FEFO batch expiry date.
  final DateTime? earliestExpiryDate;

  /// True when remaining stock is expired and blocked from POS dispensing.
  final bool isExpiredHold;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  const MedicineModel({
    required this.id,
    required this.categoryId,
    this.categoryName,
    required this.name,
    this.genericName,
    this.brand,
    this.dosageForm = 'Tablet',
    this.strength,
    required this.sellingPrice,
    this.costPrice = 0.0,
    this.reorderLevel = 10,
    this.isActive = true,
    this.availableStock,
    this.earliestBatchNumber,
    this.earliestExpiryDate,
    this.isExpiredHold = false,
    this.createdAt,
    this.updatedAt,
  });

  String get subtitleSummary {
    final parts = <String>[
      if (genericName != null && genericName!.isNotEmpty) genericName!,
      if (brand != null && brand!.isNotEmpty) brand!,
    ];
    return parts.join(' · ');
  }

  String get formAndStrength {
    if (strength != null && strength!.isNotEmpty) {
      return '$dosageForm · $strength';
    }
    return dosageForm;
  }

  /// Concise metadata line shown under the medicine name in [MedicineSelector].
  String get selectorSubtitle {
    final parts = <String>[
      if (categoryName != null && categoryName!.isNotEmpty) categoryName!,
      formAndStrength,
      if (genericName != null && genericName!.isNotEmpty) genericName!,
    ];
    return parts.join(' · ');
  }

  /// Per-unit gross margin (`sellingPrice - costPrice`).
  double get unitMargin => sellingPrice - costPrice;

  /// Gross margin percentage relative to selling price, or `null` when
  /// [sellingPrice] is zero or negative.
  double? get marginPercent =>
      sellingPrice > 0 ? ((sellingPrice - costPrice) / sellingPrice) * 100 : null;

  /// Adds [months] calendar months to [date], clamping the day of month to the
  /// last valid day of the destination month to match PostgreSQL
  /// `CURRENT_DATE + INTERVAL '<N> months'` semantics (for example,
  /// `2026-07-31 + 7 months` -> `2027-02-28`, and `2027-07-31 + 7 months` ->
  /// `2028-02-29`).
  static DateTime addCalendarMonthsClamped(DateTime date, int months) {
    final totalMonths = (date.year * 12) + (date.month - 1) + months;
    final targetYear = totalMonths >= 0
        ? totalMonths ~/ 12
        : -((-totalMonths + 11) ~/ 12);
    final targetMonth = (totalMonths - (targetYear * 12)) + 1;
    final lastDayOfTargetMonth = DateTime(targetYear, targetMonth + 1, 0).day;
    final clampedDay =
        date.day > lastDayOfTargetMonth ? lastDayOfTargetMonth : date.day;
    return DateTime(targetYear, targetMonth, clampedDay);
  }

  /// Evaluates the operational stock and FEFO status for catalog rows,
  /// mobile cards, and the Medicine Detail modal.
  MedicineStockSummary evaluateStock({
    DateTime? now,
    int expiryWindowMonths = 7,
  }) {
    final current = (now ?? DateTime.now()).toLocal();
    final today = DateTime(current.year, current.month, current.day);
    final returnWindowEnd = addCalendarMonthsClamped(
      today,
      expiryWindowMonths,
    );

    final DateTime? expiryDay = earliestExpiryDate != null
        ? DateTime(
            earliestExpiryDate!.toLocal().year,
            earliestExpiryDate!.toLocal().month,
            earliestExpiryDate!.toLocal().day,
          )
        : null;
    final int? daysLeft = expiryDay?.difference(today).inDays;
    final bool dateExpired = expiryDay != null && expiryDay.isBefore(today);
    final bool inReturnWindow =
        expiryDay != null && !dateExpired && !expiryDay.isAfter(returnWindowEnd);

    if (!isActive) {
      return MedicineStockSummary(
        state: MedicineStockState.inactive,
        badgeLabel: 'Inactive',
        detailBadgeLabel: 'Inactive',
        badgeTone: StatusTone.expired,
        daysUntilExpiry: daysLeft,
        isExpired: dateExpired || isExpiredHold,
        isExpiringWithinReturnWindow: inReturnWindow,
      );
    }

    if (isExpiredHold || dateExpired) {
      return MedicineStockSummary(
        state: MedicineStockState.expiredHold,
        badgeLabel: 'Expired',
        detailBadgeLabel: 'Expired Hold',
        badgeTone: StatusTone.expired,
        daysUntilExpiry: daysLeft,
        isUrgentRow: true,
        isExpired: true,
      );
    }

    final stock = availableStock;
    if (stock == null) {
      return MedicineStockSummary(
        state: MedicineStockState.stockUnknown,
        badgeLabel: 'Active',
        detailBadgeLabel: 'Active',
        badgeTone: StatusTone.inStock,
        daysUntilExpiry: daysLeft,
        isExpiringWithinReturnWindow: inReturnWindow,
      );
    }

    if (stock <= 0) {
      return MedicineStockSummary(
        state: MedicineStockState.outOfStock,
        badgeLabel: 'Out of Stock',
        detailBadgeLabel: 'Out of Stock',
        badgeTone: StatusTone.expired,
        daysUntilExpiry: daysLeft,
        isUrgentRow: true,
        isExpiringWithinReturnWindow: inReturnWindow,
      );
    }

    if (stock <= reorderLevel) {
      return MedicineStockSummary(
        state: MedicineStockState.lowStock,
        badgeLabel: 'Low Stock',
        detailBadgeLabel: 'Low Stock',
        badgeTone: StatusTone.lowStock,
        daysUntilExpiry: daysLeft,
        isUrgentRow: true,
        isExpiringWithinReturnWindow: inReturnWindow,
      );
    }

    if (inReturnWindow) {
      return MedicineStockSummary(
        state: MedicineStockState.expiringSoon,
        badgeLabel: 'Expiring 7M',
        detailBadgeLabel: 'Expiring 7M',
        badgeTone: StatusTone.expiring7M,
        daysUntilExpiry: daysLeft,
        isExpiringWithinReturnWindow: true,
      );
    }

    return MedicineStockSummary(
      state: MedicineStockState.inStock,
      badgeLabel: 'In Stock',
      detailBadgeLabel: 'In Stock',
      badgeTone: StatusTone.inStock,
      daysUntilExpiry: daysLeft,
    );
  }

  factory MedicineModel.fromJson(Map<String, dynamic> json) {
    final rawStock = json['available_stock'] ?? json['total_stock'];
    final rawBatch = (json['earliest_batch_number'] ??
        json['fefo_batch_number'] ??
        json['batch_number']) as String?;
    final rawExpiry = (json['earliest_expiry_date'] ??
        json['fefo_expiry_date'] ??
        json['expiry_date']) as String?;
    final rawCreatedAt = json['created_at'] as String?;
    final rawUpdatedAt = json['updated_at'] as String?;

    return MedicineModel(
      id: _parseInt(json['id']),
      categoryId: _parseInt(json['category_id']),
      categoryName: _nullableTrimmed(json['category_name'] as String?),
      name: (json['name'] as String? ?? '').trim(),
      genericName: _nullableTrimmed(json['generic_name'] as String?),
      brand: _nullableTrimmed(json['brand'] as String?),
      dosageForm:
          _nullableTrimmed(json['dosage_form'] as String?) ?? 'Tablet',
      strength: _nullableTrimmed(json['strength'] as String?),
      sellingPrice: _parseDouble(json['selling_price']),
      costPrice: _parseDouble(json['cost_price']),
      reorderLevel: _parseInt(json['reorder_level'], fallback: 10),
      isActive: json['is_active'] is bool ? json['is_active'] as bool : true,
      availableStock: rawStock == null ? null : _parseNullableInt(rawStock),
      earliestBatchNumber: _nullableTrimmed(rawBatch),
      earliestExpiryDate:
          rawExpiry != null ? DateTime.tryParse(rawExpiry) : null,
      isExpiredHold: json['is_expired_hold'] is bool
          ? json['is_expired_hold'] as bool
          : false,
      createdAt: rawCreatedAt != null ? DateTime.tryParse(rawCreatedAt) : null,
      updatedAt: rawUpdatedAt != null ? DateTime.tryParse(rawUpdatedAt) : null,
    );
  }

  MedicineModel copyWith({
    int? id,
    int? categoryId,
    String? categoryName,
    String? name,
    String? genericName,
    String? brand,
    String? dosageForm,
    String? strength,
    double? sellingPrice,
    double? costPrice,
    int? reorderLevel,
    bool? isActive,
    int? availableStock,
    String? earliestBatchNumber,
    DateTime? earliestExpiryDate,
    bool? isExpiredHold,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return MedicineModel(
      id: id ?? this.id,
      categoryId: categoryId ?? this.categoryId,
      categoryName: categoryName ?? this.categoryName,
      name: name ?? this.name,
      genericName: genericName ?? this.genericName,
      brand: brand ?? this.brand,
      dosageForm: dosageForm ?? this.dosageForm,
      strength: strength ?? this.strength,
      sellingPrice: sellingPrice ?? this.sellingPrice,
      costPrice: costPrice ?? this.costPrice,
      reorderLevel: reorderLevel ?? this.reorderLevel,
      isActive: isActive ?? this.isActive,
      availableStock: availableStock ?? this.availableStock,
      earliestBatchNumber: earliestBatchNumber ?? this.earliestBatchNumber,
      earliestExpiryDate: earliestExpiryDate ?? this.earliestExpiryDate,
      isExpiredHold: isExpiredHold ?? this.isExpiredHold,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static double _parseDouble(dynamic value, {double fallback = 0.0}) {
    if (value == null) return fallback;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().trim()) ?? fallback;
  }

  static int _parseInt(dynamic value, {int fallback = 0}) {
    if (value == null) return fallback;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim()) ?? fallback;
  }

  static int? _parseNullableInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim());
  }

  static String? _nullableTrimmed(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// Request payload DTO for creating or updating a medicine.
class MedicineInput {
  final int categoryId;
  final String name;
  final String? genericName;
  final String? brand;
  final String dosageForm;
  final String? strength;
  final double sellingPrice;
  final double costPrice;
  final int reorderLevel;
  final bool? isActive;

  const MedicineInput({
    required this.categoryId,
    required this.name,
    this.genericName,
    this.brand,
    this.dosageForm = 'Tablet',
    this.strength,
    required this.sellingPrice,
    this.costPrice = 0.0,
    this.reorderLevel = 10,
    this.isActive,
  });

  Map<String, dynamic> toJson() {
    String? cleanOptional(String? value) {
      if (value == null) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    return {
      'category_id': categoryId,
      'name': name.trim(),
      'generic_name': cleanOptional(genericName),
      'brand': cleanOptional(brand),
      'dosage_form': dosageForm.trim().isEmpty ? 'Tablet' : dosageForm.trim(),
      'strength': cleanOptional(strength),
      'selling_price': sellingPrice,
      'cost_price': costPrice,
      'reorder_level': reorderLevel,
      if (isActive != null) 'is_active': isActive,
    };
  }
}
