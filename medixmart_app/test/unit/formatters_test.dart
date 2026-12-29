import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/utils/formatters.dart';

void main() {
  group('MmFormatters', () {
    test('currencyLkr formats positive, zero, and negative amounts', () {
      expect(MmFormatters.currencyLkr(0), 'Rs. 0.00');
      expect(MmFormatters.currencyLkr(12.5), 'Rs. 12.50');
      expect(MmFormatters.currencyLkr(1250.75), 'Rs. 1,250.75');
      expect(MmFormatters.currencyLkr(1234567.89), 'Rs. 1,234,567.89');
      expect(MmFormatters.currencyLkr(-450.2), '-Rs. 450.20');
    });

    test('currencyLkrFromCents formats exact BigInt cent values without drift', () {
      expect(MmFormatters.currencyLkrFromCents(BigInt.zero), 'Rs. 0.00');
      expect(MmFormatters.currencyLkrFromCents(BigInt.from(5)), 'Rs. 0.05');
      expect(MmFormatters.currencyLkrFromCents(BigInt.from(99)), 'Rs. 0.99');
      expect(MmFormatters.currencyLkrFromCents(BigInt.from(100)), 'Rs. 1.00');
      expect(
        MmFormatters.currencyLkrFromCents(BigInt.from(125075)),
        'Rs. 1,250.75',
      );
      expect(
        MmFormatters.currencyLkrFromCents(BigInt.parse('987654321098765432')),
        'Rs. 9,876,543,210,987,654.32',
      );
      expect(
        MmFormatters.currencyLkrFromCents(BigInt.from(-45020)),
        '-Rs. 450.20',
      );
    });

    test('date and time helpers format consistently in local time', () {
      final dt = DateTime(2027, 3, 5, 9, 4);
      expect(MmFormatters.twoDigitCount(4), '04');
      expect(MmFormatters.twoDigitCount(12), '12');
      expect(MmFormatters.yearMonth(dt), '2027-03');
      expect(MmFormatters.isoDate(dt), '2027-03-05');
      expect(MmFormatters.dayMonthYear(dt), '05 Mar 2027');
      expect(MmFormatters.dayMonth(dt), '05 Mar');
      expect(MmFormatters.monthYear(dt), 'Mar 2027');
      expect(MmFormatters.weekdayDayMonthYear(dt), 'Fri, 05 Mar 2027');
      expect(MmFormatters.time24(dt), '09:04');
      expect(MmFormatters.shortDateTime(dt), '05 Mar 2027, 09:04');
    });

    test('compactCurrency formats chart labels concisely', () {
      expect(MmFormatters.compactCurrency(0), '0');
      expect(MmFormatters.compactCurrency(-10), '0');
      expect(MmFormatters.compactCurrency(450), '450');
      expect(MmFormatters.compactCurrency(1000), '1k');
      expect(MmFormatters.compactCurrency(34200), '34.2k');
      expect(MmFormatters.compactCurrency(1000000), '1M');
      expect(MmFormatters.compactCurrency(1250000), '1.3M');
    });
  });
}
