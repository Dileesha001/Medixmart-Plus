import 'formatters.dart';

/// Shared pure-Dart form validators for Medixmart Plus input fields, selectors,
/// dropdowns, and date pickers.
abstract final class MmValidators {
  static final RegExp _phoneAllowedPattern = RegExp(r'^[+\d\s\-()]+$');
  static final RegExp _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static final RegExp _decimalPattern = RegExp(r'^-?(\d+(\.\d*)?|\.\d+)$');
  static final RegExp _integerPattern = RegExp(r'^-?\d+$');

  /// Validates required text input with optional minimum and maximum lengths.
  static String? requiredText(
    String? value, {
    String fieldName = 'This field',
    int? minLength,
    int? maxLength,
  }) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return '$fieldName is required.';
    }
    if (minLength != null && trimmed.length < minLength) {
      return '$fieldName must be at least $minLength characters.';
    }
    if (maxLength != null && trimmed.length > maxLength) {
      return '$fieldName cannot exceed $maxLength characters.';
    }
    return null;
  }

  /// Validates optional text input against a maximum trimmed length.
  static String? optionalMaxLength(
    String? value, {
    String fieldName = 'This field',
    required int maxLength,
  }) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.length > maxLength) {
      return '$fieldName cannot exceed $maxLength characters.';
    }
    return null;
  }

  /// Validates that a non-null option has been selected in a dropdown or selector.
  static String? requiredSelection<T>(
    T? value, {
    String fieldName = 'an option',
    String? message,
  }) {
    if (value == null) {
      return message ?? 'Please select $fieldName.';
    }
    return null;
  }

  /// Validates a strictly positive whole number (e.g. received batch quantity).
  static String? positiveInt(
    String? value, {
    String fieldName = 'Quantity',
    int? max,
    bool required = true,
  }) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? '$fieldName is required.' : null;
    }
    if (!_integerPattern.hasMatch(trimmed)) {
      return 'Enter a valid whole number.';
    }
    final parsed = int.tryParse(trimmed);
    if (parsed == null || parsed <= 0) {
      return '$fieldName must be greater than zero.';
    }
    if (max != null && parsed > max) {
      return '$fieldName cannot exceed $max.';
    }
    return null;
  }

  /// Validates a non-negative whole number (e.g. reorder level).
  static String? nonNegativeInt(
    String? value, {
    String fieldName = 'Value',
    int? max,
    bool required = true,
  }) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? '$fieldName is required.' : null;
    }
    if (!_integerPattern.hasMatch(trimmed)) {
      return 'Enter a non-negative integer.';
    }
    final parsed = int.tryParse(trimmed);
    if (parsed == null || parsed < 0) {
      return 'Enter a non-negative integer.';
    }
    if (max != null && parsed > max) {
      return '$fieldName cannot exceed $max.';
    }
    return null;
  }

  /// Validates a monetary LKR amount matching PostgreSQL `NUMERIC(10, 2)` rules.
  static String? currencyAmount(
    String? value, {
    String fieldName = 'Amount',
    bool allowZero = false,
    bool required = true,
    double? max,
    int maxDecimalPlaces = 2,
  }) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? '$fieldName is required.' : null;
    }
    if (!_decimalPattern.hasMatch(trimmed)) {
      return allowZero
          ? 'Enter a valid non-negative amount.'
          : 'Enter a valid positive amount.';
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite) {
      return allowZero
          ? 'Enter a valid non-negative amount.'
          : 'Enter a valid positive amount.';
    }
    if (allowZero ? parsed < 0 : parsed <= 0) {
      return allowZero
          ? '$fieldName cannot be negative.'
          : '$fieldName must be greater than zero.';
    }
    final dotIndex = trimmed.indexOf('.');
    if (dotIndex != -1) {
      final decimalPart = trimmed.substring(dotIndex + 1);
      if (decimalPart.length > maxDecimalPlaces) {
        return 'Enter at most $maxDecimalPlaces decimal places.';
      }
    }
    if (max != null && parsed > max) {
      return '$fieldName cannot exceed ${MmFormatters.currencyLkr(max)}.';
    }
    return null;
  }

  /// Validates a phone number using the standard pharmacy contact rules.
  static String? phone(
    String? value, {
    bool required = true,
    int minDigits = 7,
    int maxLength = 20,
  }) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? 'Phone number is required.' : null;
    }
    if (trimmed.length > maxLength) {
      return 'Phone number cannot exceed $maxLength characters.';
    }
    final digitsCount = trimmed.replaceAll(RegExp(r'\D'), '').length;
    if (!_phoneAllowedPattern.hasMatch(trimmed) || digitsCount < minDigits) {
      return 'Enter a valid phone number (at least $minDigits digits).';
    }
    return null;
  }

  /// Validates an email address.
  static String? email(
    String? value, {
    bool required = false,
    int maxLength = 100,
  }) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? 'Email address is required.' : null;
    }
    if (trimmed.length > maxLength) {
      return 'Email cannot exceed $maxLength characters.';
    }
    if (!_emailPattern.hasMatch(trimmed)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  /// Validates a calendar date using date-only comparison (ignoring time of day).
  ///
  /// For pharmacy expiry dates, set [mustBeFuture] to `true` and [allowToday]
  /// to `false` so expired or same-day expiring stock is rejected cleanly.
  static String? dateValue(
    DateTime? value, {
    String fieldName = 'Date',
    bool required = true,
    bool mustBeFuture = false,
    bool allowToday = true,
    bool mustNotBeFuture = false,
    DateTime? minDate,
    DateTime? maxDate,
    DateTime? referenceDate,
  }) {
    if (value == null) {
      return required ? '$fieldName is required.' : null;
    }

    final normalized = _dateOnly(value);
    final today = _dateOnly(referenceDate ?? DateTime.now());

    if (mustBeFuture) {
      final isInvalid =
          allowToday ? normalized.isBefore(today) : !normalized.isAfter(today);
      if (isInvalid) {
        return allowToday
            ? '$fieldName cannot be in the past.'
            : '$fieldName must be a future date.';
      }
    }

    if (mustNotBeFuture && normalized.isAfter(today)) {
      return '$fieldName cannot be in the future.';
    }

    if (minDate != null && normalized.isBefore(_dateOnly(minDate))) {
      return '$fieldName must be on or after ${MmFormatters.dayMonthYear(minDate)}.';
    }

    if (maxDate != null && normalized.isAfter(_dateOnly(maxDate))) {
      return '$fieldName must be on or before ${MmFormatters.dayMonthYear(maxDate)}.';
    }

    return null;
  }

  /// Combines multiple validators and returns the first non-null error message.
  static String? Function(T?) compose<T>(
    List<String? Function(T?)> validators,
  ) {
    return (T? value) {
      for (final validator in validators) {
        final error = validator(value);
        if (error != null) return error;
      }
      return null;
    };
  }

  static DateTime _dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);
}
