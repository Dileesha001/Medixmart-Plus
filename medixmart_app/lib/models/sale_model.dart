import 'medicine_model.dart';

/// Supported POS payment methods matching `medixmart-backend/src/services/sale.service.js`.
enum SalePaymentType {
  cash('cash', 'Cash'),
  card('card', 'Card'),
  credit('credit', 'Credit'),
  split('split', 'Split');

  final String apiValue;
  final String label;
  const SalePaymentType(this.apiValue, this.label);

  bool get requiresCustomer => this == credit || this == split;

  static SalePaymentType fromApi(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final value in SalePaymentType.values) {
      if (value.apiValue == normalized) return value;
    }
    return SalePaymentType.cash;
  }
}

/// Supported POS payment settlement statuses returned by `/api/sales`.
enum SalePaymentStatus {
  paid('paid', 'Paid'),
  partial('partial', 'Partial'),
  unpaid('unpaid', 'Unpaid');

  final String apiValue;
  final String label;
  const SalePaymentStatus(this.apiValue, this.label);

  static SalePaymentStatus fromApi(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final value in SalePaymentStatus.values) {
      if (value.apiValue == normalized) return value;
    }
    return SalePaymentStatus.paid;
  }
}

/// Assigned customer context for POS Checkout (required for Credit / Split sales).
class PosCustomerSelection {
  final int id;
  final String name;
  final double? currentBalance;
  final double? creditLimit;

  const PosCustomerSelection({
    required this.id,
    required this.name,
    this.currentBalance,
    this.creditLimit,
  });

  String get displayLabel => name.trim().isNotEmpty ? '$name (#$id)' : 'Customer #$id';

  bool get hasCreditProfile =>
      currentBalance != null && creditLimit != null && creditLimit! > 0;

  double proposedBalance(double additionalCredit) {
    return _roundMoney((currentBalance ?? 0.0) + additionalCredit);
  }

  double remainingCreditAfter(double additionalCredit) {
    if (!hasCreditProfile) return 0.0;
    return _roundMoney(creditLimit! - proposedBalance(additionalCredit));
  }

  bool exceedsLimit(double additionalCredit) {
    if (!hasCreditProfile) return false;
    return proposedBalance(additionalCredit) > creditLimit!;
  }

  double usageRatio(double additionalCredit) {
    if (!hasCreditProfile) return 0.0;
    final ratio = proposedBalance(additionalCredit) / creditLimit!;
    return ratio.clamp(0.0, 1.0);
  }
}

/// Active item inside the cashier's POS cart.
class PosCartItem {
  final MedicineModel medicine;
  final int quantity;
  final double? unitPriceOverride;
  final int? batchId;

  const PosCartItem({
    required this.medicine,
    required this.quantity,
    this.unitPriceOverride,
    this.batchId,
  });

  double get unitPrice => _roundMoney(unitPriceOverride ?? medicine.sellingPrice);

  double get lineSubtotal => _roundMoney(unitPrice * quantity);

  /// Display name combining medicine name and strength when not already included.
  String get displayName {
    final strength = medicine.strength?.trim();
    if (strength == null || strength.isEmpty) return medicine.name;
    if (medicine.name.toLowerCase().contains(strength.toLowerCase())) {
      return medicine.name;
    }
    return '${medicine.name} $strength';
  }

  /// Compact batch badge label matching the refined Figma design (`B-2026-04` or `Auto FEFO`).
  String get batchBadgeLabel {
    final batch = medicine.earliestBatchNumber?.trim();
    if (batch != null && batch.isNotEmpty) {
      return batch.startsWith('#') ? batch.substring(1) : batch;
    }
    return 'Auto FEFO';
  }

  PosCartItem copyWith({
    MedicineModel? medicine,
    int? quantity,
    double? unitPriceOverride,
    int? batchId,
  }) {
    return PosCartItem(
      medicine: medicine ?? this.medicine,
      quantity: quantity ?? this.quantity,
      unitPriceOverride: unitPriceOverride ?? this.unitPriceOverride,
      batchId: batchId ?? this.batchId,
    );
  }
}

/// Request line item payload for `POST /api/sales`.
class CreateSaleItemRequest {
  final int medicineId;
  final int quantity;
  final double? unitPrice;
  final int? batchId;

  const CreateSaleItemRequest({
    required this.medicineId,
    required this.quantity,
    this.unitPrice,
    this.batchId,
  });

  Map<String, dynamic> toJson() {
    return {
      'medicine_id': medicineId,
      'quantity': quantity,
      if (unitPrice != null) 'unit_price': _roundMoney(unitPrice!),
      if (batchId != null) 'batch_id': batchId,
    };
  }
}

/// Request payload DTO for `POST /api/sales`.
class CreateSaleRequest {
  final int? customerId;
  final SalePaymentType paymentType;
  final double paidAmount;
  final double discountAmount;
  final List<CreateSaleItemRequest> items;

  const CreateSaleRequest({
    this.customerId,
    required this.paymentType,
    this.paidAmount = 0.0,
    this.discountAmount = 0.0,
    required this.items,
  });

  Map<String, dynamic> toJson() {
    return {
      if (customerId != null) 'customer_id': customerId,
      'payment_type': paymentType.apiValue,
      'paid_amount': _roundMoney(paidAmount),
      'discount_amount': _roundMoney(discountAmount),
      'items': items.map((item) => item.toJson()).toList(growable: false),
    };
  }
}

/// Sale summary header returned by `GET /api/sales`, `GET /api/sales/:id`, and `POST /api/sales`.
class SaleSummaryModel {
  final int id;
  final String invoiceNumber;
  final int userId;
  final String? cashierName;
  final int? customerId;
  final String? customerName;
  final double subtotal;
  final double discountAmount;
  final double totalAmount;
  final SalePaymentType paymentType;
  final double paidAmount;
  final double creditAmount;
  final SalePaymentStatus paymentStatus;
  final DateTime createdAt;

  const SaleSummaryModel({
    required this.id,
    required this.invoiceNumber,
    required this.userId,
    this.cashierName,
    this.customerId,
    this.customerName,
    required this.subtotal,
    required this.discountAmount,
    required this.totalAmount,
    required this.paymentType,
    required this.paidAmount,
    required this.creditAmount,
    required this.paymentStatus,
    required this.createdAt,
  });

  String get displayCustomer {
    final trimmed = customerName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    if (customerId != null) return 'Customer #$customerId';
    return 'Walk-in Customer';
  }

  String get displayCustomerWithId {
    final trimmed = customerName?.trim();
    if (trimmed != null && trimmed.isNotEmpty && customerId != null) {
      return '$trimmed (#$customerId)';
    }
    return displayCustomer;
  }

  String get displayCashier {
    final trimmed = cashierName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return 'Staff #$userId';
  }

  String get paymentTypeDetailLabel {
    switch (paymentType) {
      case SalePaymentType.cash:
        return 'Cash';
      case SalePaymentType.card:
        return 'Card';
      case SalePaymentType.credit:
        return 'Credit';
      case SalePaymentType.split:
        return 'Split (Cash + Credit)';
    }
  }

  factory SaleSummaryModel.fromJson(Map<String, dynamic> json) {
    final rawCreatedAt = json['created_at'] as String?;
    return SaleSummaryModel(
      id: _parseInt(json['id']),
      invoiceNumber: (json['invoice_number'] as String? ?? '').trim(),
      userId: _parseInt(json['user_id']),
      cashierName: _nullableTrimmed(json['cashier_name'] as String?),
      customerId: _parseNullableInt(json['customer_id']),
      customerName: _nullableTrimmed(json['customer_name'] as String?),
      subtotal: _parseDouble(json['subtotal']),
      discountAmount: _parseDouble(json['discount_amount']),
      totalAmount: _parseDouble(json['total_amount']),
      paymentType: SalePaymentType.fromApi(json['payment_type'] as String?),
      paidAmount: _parseDouble(json['paid_amount']),
      creditAmount: _parseDouble(json['credit_amount']),
      paymentStatus:
          SalePaymentStatus.fromApi(json['payment_status'] as String?),
      createdAt:
          (rawCreatedAt != null ? DateTime.tryParse(rawCreatedAt) : null) ??
              DateTime.now(),
    );
  }
}

/// Allocated FEFO sale line item returned by `GET /api/sales/:id` or `POST /api/sales`.
class SaleLineItemModel {
  final int id;
  final int medicineId;
  final String? medicineName;
  final String? strength;
  final int batchId;
  final String? batchNumber;
  final DateTime? expiryDate;
  final int quantity;
  final double unitPrice;
  final double subtotal;

  const SaleLineItemModel({
    required this.id,
    required this.medicineId,
    this.medicineName,
    this.strength,
    required this.batchId,
    this.batchNumber,
    this.expiryDate,
    required this.quantity,
    required this.unitPrice,
    required this.subtotal,
  });

  String get displayMedicineName {
    final base = medicineName?.trim();
    if (base == null || base.isEmpty) return 'Medicine #$medicineId';
    final s = strength?.trim();
    if (s == null || s.isEmpty || base.toLowerCase().contains(s.toLowerCase())) {
      return base;
    }
    return '$base $s';
  }

  String get displayBatchNumber {
    final bn = batchNumber?.trim();
    if (bn != null && bn.isNotEmpty) return bn;
    return 'Batch #$batchId';
  }

  String? get formattedExpiryYearMonth {
    if (expiryDate == null) return null;
    final local = expiryDate!.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    return '${local.year}-$month';
  }

  factory SaleLineItemModel.fromJson(Map<String, dynamic> json) {
    final rawExpiry = json['expiry_date'] as String?;
    return SaleLineItemModel(
      id: _parseInt(json['id']),
      medicineId: _parseInt(json['medicine_id']),
      medicineName: _nullableTrimmed(json['medicine_name'] as String?),
      strength: _nullableTrimmed(json['strength'] as String?),
      batchId: _parseInt(json['batch_id']),
      batchNumber: _nullableTrimmed(json['batch_number'] as String?),
      expiryDate: rawExpiry != null ? DateTime.tryParse(rawExpiry) : null,
      quantity: _parseInt(json['quantity']),
      unitPrice: _parseDouble(json['unit_price']),
      subtotal: _parseDouble(json['subtotal']),
    );
  }
}

/// Complete invoice receipt detail (`GET /api/sales/:id` or `POST /api/sales`).
class SaleDetailModel {
  final SaleSummaryModel sale;
  final List<SaleLineItemModel> items;

  const SaleDetailModel({
    required this.sale,
    required this.items,
  });

  factory SaleDetailModel.fromJson(Map<String, dynamic> json) {
    final saleJson = json['sale'] as Map<String, dynamic>? ?? json;
    final rawItems = json['items'] as List<dynamic>? ?? const [];
    return SaleDetailModel(
      sale: SaleSummaryModel.fromJson(saleJson),
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(SaleLineItemModel.fromJson)
          .toList(growable: false),
    );
  }
}

/// Derived Sales History KPI totals calculated from fetched invoice rows.
class SalesHistoryKpiSummary {
  final double totalRevenue;
  final int totalBills;
  final double cashAndCardTotal;
  final int settledInvoices;
  final int partialSplitBills;
  final double partialUpfrontTotal;
  final double creditIssuedTotal;
  final int creditTransactions;

  const SalesHistoryKpiSummary({
    required this.totalRevenue,
    required this.totalBills,
    required this.cashAndCardTotal,
    required this.settledInvoices,
    required this.partialSplitBills,
    required this.partialUpfrontTotal,
    required this.creditIssuedTotal,
    required this.creditTransactions,
  });

  factory SalesHistoryKpiSummary.fromSales(
    List<SaleSummaryModel> sales, {
    int? totalRecordsOverride,
  }) {
    var totalRev = 0.0;
    var cashCardRev = 0.0;
    var settledCount = 0;
    var partialCount = 0;
    var partialUpfront = 0.0;
    var creditTotal = 0.0;
    var creditCount = 0;

    for (final s in sales) {
      totalRev += s.totalAmount;
      if (s.paymentType == SalePaymentType.cash ||
          s.paymentType == SalePaymentType.card) {
        cashCardRev += s.totalAmount;
      }
      if (s.paymentStatus == SalePaymentStatus.paid) {
        settledCount++;
      }
      if (s.paymentStatus == SalePaymentStatus.partial) {
        partialCount++;
        partialUpfront += s.paidAmount;
      }
      if (s.creditAmount > 0 ||
          s.paymentType == SalePaymentType.credit ||
          s.paymentType == SalePaymentType.split) {
        creditTotal += s.creditAmount;
        creditCount++;
      }
    }

    return SalesHistoryKpiSummary(
      totalRevenue: _roundMoney(totalRev),
      totalBills: totalRecordsOverride ?? sales.length,
      cashAndCardTotal: _roundMoney(cashCardRev),
      settledInvoices: settledCount,
      partialSplitBills: partialCount,
      partialUpfrontTotal: _roundMoney(partialUpfront),
      creditIssuedTotal: _roundMoney(creditTotal),
      creditTransactions: creditCount,
    );
  }
}

double _roundMoney(double value) => double.parse(value.toStringAsFixed(2));

double _parseDouble(dynamic value, {double fallback = 0.0}) {
  if (value == null) return fallback;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().trim()) ?? fallback;
}

int _parseInt(dynamic value, {int fallback = 0}) {
  if (value == null) return fallback;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString().trim()) ?? fallback;
}

int? _parseNullableInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString().trim());
}

String? _nullableTrimmed(String? value) {
  if (value == null) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}
