/// Pure-Dart display formatters for Medixmart Plus UI components.
abstract final class MmFormatters {
  /// Formats a numeric amount in Sri Lankan Rupees (`Rs. #,##0.00`).
  static String currencyLkr(double amount) {
    final isNegative = amount < 0;
    final fixed = amount.abs().toStringAsFixed(2);
    final parts = fixed.split('.');
    final intPart = parts[0];
    final decPart = parts[1];

    final buffer = StringBuffer();
    for (var i = 0; i < intPart.length; i++) {
      final remaining = intPart.length - i;
      if (i > 0 && remaining % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(intPart[i]);
    }

    final prefix = isNegative ? '-Rs. ' : 'Rs. ';
    return '$prefix${buffer.toString()}.$decPart';
  }

  /// Formats an exact integer-cent amount in Sri Lankan Rupees (`Rs. #,##0.00`).
  static String currencyLkrFromCents(BigInt cents) {
    final isNegative = cents.isNegative;
    final digits = cents.abs().toString().padLeft(3, '0');
    final split = digits.length - 2;
    final intPart = digits.substring(0, split);
    final decPart = digits.substring(split);
    final grouped = intPart.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    return '${isNegative ? '-Rs. ' : 'Rs. '}$grouped.$decPart';
  }

  /// Pads single-digit non-negative counts with a leading zero (e.g. `08`).
  static String twoDigitCount(int count) {
    if (count >= 0 && count < 10) {
      return '0$count';
    }
    return '$count';
  }

  static const List<String> _monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static const List<String> _weekdayNames = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  /// Formats a [DateTime] in local time as a 3-letter weekday (`Mon`..`Sun`).
  static String shortWeekday(DateTime dt) {
    final local = dt.toLocal();
    return _weekdayNames[local.weekday - 1];
  }

  /// Formats a [DateTime] in local time as `DDD, DD Mon YYYY` (e.g. `Sat, 05 Dec 2026`).
  static String weekdayDayMonthYear(DateTime dt) {
    final local = dt.toLocal();
    return '${shortWeekday(local)}, ${dayMonthYear(local)}';
  }

  /// Formats a [DateTime] in local time as 24-hour `HH:MM` (e.g. `17:15`).
  static String time24(DateTime dt) {
    final local = dt.toLocal();
    return '${twoDigitCount(local.hour)}:${twoDigitCount(local.minute)}';
  }

  /// Formats a monetary amount concisely for chart bar labels:
  /// - `<= 0` -> `'0'`
  /// - `< 1,000` -> rounded integer (`'450'`)
  /// - `1,000..999,949` -> thousands with trimmed `.0` (`'10k'`, `'34.2k'`, `'48.8k'`)
  /// - `>= 1,000,000` -> millions with trimmed `.0` (`'1M'`, `'1.2M'`)
  static String compactCurrency(double amount) {
    if (!amount.isFinite || amount <= 0) {
      return '0';
    }

    if (amount < 1000) {
      final rounded = amount.round();
      if (rounded < 1000) {
        return '$rounded';
      }
      return '1k';
    }

    if (amount < 1000000) {
      final thousands = amount / 1000.0;
      if ((thousands * 10).round() >= 10000) {
        return '1M';
      }
      return _formatCompactUnit(thousands, 'k');
    }

    return _formatCompactUnit(amount / 1000000.0, 'M');
  }

  static String _formatCompactUnit(double value, String suffix) {
    final fixed = value.toStringAsFixed(1);
    final trimmed =
        fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
    return '$trimmed$suffix';
  }

  /// Formats a [DateTime] in local time as `DD Mon YYYY, HH:MM`.
  static String shortDateTime(DateTime dt) {
    final local = dt.toLocal();
    final day = twoDigitCount(local.day);
    final month = _monthNames[local.month - 1];
    final year = local.year;
    final hour = twoDigitCount(local.hour);
    final minute = twoDigitCount(local.minute);
    return '$day $month $year, $hour:$minute';
  }

  /// Formats a [DateTime] in local time as `YYYY-MM-DD` (e.g. `2026-11-19`).
  static String isoDate(DateTime dt) {
    final local = dt.toLocal();
    final month = twoDigitCount(local.month);
    final day = twoDigitCount(local.day);
    return '${local.year}-$month-$day';
  }

  /// Formats a [DateTime] in local time as `DD Mon YYYY` (e.g. `19 Nov 2026`).
  static String dayMonthYear(DateTime dt) {
    final local = dt.toLocal();
    final day = twoDigitCount(local.day);
    final month = _monthNames[local.month - 1];
    return '$day $month ${local.year}';
  }

  /// Formats a [DateTime] in local time as `DD Mon` (e.g. `19 Nov`).
  static String dayMonth(DateTime dt) {
    final local = dt.toLocal();
    final day = twoDigitCount(local.day);
    final month = _monthNames[local.month - 1];
    return '$day $month';
  }

  /// Formats a [DateTime] in local time as `YYYY-MM` (e.g. `2027-03`).
  static String yearMonth(DateTime dt) {
    final local = dt.toLocal();
    return '${local.year}-${twoDigitCount(local.month)}';
  }

  /// Formats a [DateTime] in local time as `Mon YYYY` (e.g. `Oct 2026`).
  static String monthYear(DateTime dt) {
    final local = dt.toLocal();
    final month = _monthNames[local.month - 1];
    return '$month ${local.year}';
  }
}
