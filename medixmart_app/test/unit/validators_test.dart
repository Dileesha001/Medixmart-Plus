import 'package:flutter_test/flutter_test.dart';
import 'package:medixmart_app/utils/validators.dart';

void main() {
  group('MmValidators.requiredText & optionalMaxLength', () {
    test('requiredText checks non-empty, minLength, and maxLength after trimming',
        () {
      expect(
        MmValidators.requiredText(null, fieldName: 'Batch number'),
        'Batch number is required.',
      );
      expect(
        MmValidators.requiredText('   ', fieldName: 'Batch number'),
        'Batch number is required.',
      );
      expect(
        MmValidators.requiredText(
          ' A ',
          fieldName: 'Supplier name',
          minLength: 2,
        ),
        'Supplier name must be at least 2 characters.',
      );
      expect(
        MmValidators.requiredText(
          'ABCDEF',
          fieldName: 'Code',
          maxLength: 5,
        ),
        'Code cannot exceed 5 characters.',
      );
      expect(
        MmValidators.requiredText(
          '  B-2026-01  ',
          fieldName: 'Batch number',
          minLength: 2,
          maxLength: 20,
        ),
        isNull,
      );
    });

    test('optionalMaxLength allows empty values and enforces maxLength', () {
      expect(
        MmValidators.optionalMaxLength(null, fieldName: 'Notes', maxLength: 10),
        isNull,
      );
      expect(
        MmValidators.optionalMaxLength('  ', fieldName: 'Notes', maxLength: 10),
        isNull,
      );
      expect(
        MmValidators.optionalMaxLength(
          '12345678901',
          fieldName: 'Notes',
          maxLength: 10,
        ),
        'Notes cannot exceed 10 characters.',
      );
      expect(
        MmValidators.optionalMaxLength(
          '  1234567890  ',
          fieldName: 'Notes',
          maxLength: 10,
        ),
        isNull,
      );
    });
  });

  group('MmValidators.requiredSelection', () {
    test('rejects null and accepts any selected value', () {
      expect(
        MmValidators.requiredSelection<int>(null, fieldName: 'a medicine'),
        'Please select a medicine.',
      );
      expect(
        MmValidators.requiredSelection<int>(
          null,
          message: 'Medicine is required.',
        ),
        'Medicine is required.',
      );
      expect(
        MmValidators.requiredSelection<int>(42, fieldName: 'a medicine'),
        isNull,
      );
    });
  });

  group('MmValidators integer validators', () {
    test('positiveInt enforces strictly positive whole numbers and max', () {
      expect(MmValidators.positiveInt('', fieldName: 'Quantity'),
          'Quantity is required.');
      expect(
        MmValidators.positiveInt('', fieldName: 'Quantity', required: false),
        isNull,
      );
      expect(MmValidators.positiveInt('0', fieldName: 'Quantity'),
          'Quantity must be greater than zero.');
      expect(MmValidators.positiveInt('-5', fieldName: 'Quantity'),
          'Quantity must be greater than zero.');
      expect(MmValidators.positiveInt('12.5', fieldName: 'Quantity'),
          'Enter a valid whole number.');
      expect(MmValidators.positiveInt('abc', fieldName: 'Quantity'),
          'Enter a valid whole number.');
      expect(
        MmValidators.positiveInt('1001', fieldName: 'Quantity', max: 1000),
        'Quantity cannot exceed 1000.',
      );
      expect(
        MmValidators.positiveInt('50', fieldName: 'Quantity', max: 1000),
        isNull,
      );
    });

    test('nonNegativeInt allows zero and rejects negative or decimal values',
        () {
      expect(
        MmValidators.nonNegativeInt('', fieldName: 'Reorder level'),
        'Reorder level is required.',
      );
      expect(
        MmValidators.nonNegativeInt(
          '',
          fieldName: 'Reorder level',
          required: false,
        ),
        isNull,
      );
      expect(MmValidators.nonNegativeInt('0', fieldName: 'Reorder level'),
          isNull);
      expect(MmValidators.nonNegativeInt('15', fieldName: 'Reorder level'),
          isNull);
      expect(MmValidators.nonNegativeInt('-1', fieldName: 'Reorder level'),
          'Enter a non-negative integer.');
      expect(MmValidators.nonNegativeInt('3.5', fieldName: 'Reorder level'),
          'Enter a non-negative integer.');
      expect(
        MmValidators.nonNegativeInt('200', fieldName: 'Reorder level', max: 100),
        'Reorder level cannot exceed 100.',
      );
    });
  });

  group('MmValidators.currencyAmount', () {
    test('enforces decimal format, 2-decimal precision, zero rules, and max',
        () {
      expect(
        MmValidators.currencyAmount('', fieldName: 'Unit cost'),
        'Unit cost is required.',
      );
      expect(
        MmValidators.currencyAmount('', fieldName: 'Unit cost', required: false),
        isNull,
      );
      expect(
        MmValidators.currencyAmount('0', fieldName: 'Unit cost'),
        'Unit cost must be greater than zero.',
      );
      expect(
        MmValidators.currencyAmount(
          '0.00',
          fieldName: 'Selling price',
          allowZero: true,
        ),
        isNull,
      );
      expect(
        MmValidators.currencyAmount(
          '-5.00',
          fieldName: 'Selling price',
          allowZero: true,
        ),
        'Selling price cannot be negative.',
      );
      expect(
        MmValidators.currencyAmount('125.555', fieldName: 'Unit cost'),
        'Enter at most 2 decimal places.',
      );
      expect(
        MmValidators.currencyAmount('1e4', fieldName: 'Unit cost'),
        'Enter a valid positive amount.',
      );
      expect(
        MmValidators.currencyAmount(
          '1500.00',
          fieldName: 'Payment',
          max: 1000,
        ),
        'Payment cannot exceed Rs. 1,000.00.',
      );
      expect(
        MmValidators.currencyAmount('450.75', fieldName: 'Selling price'),
        isNull,
      );
    });
  });

  group('MmValidators.phone & email', () {
    test('phone validates required, allowed characters, digit count, and length',
        () {
      expect(MmValidators.phone(''), 'Phone number is required.');
      expect(MmValidators.phone('', required: false), isNull);
      expect(
        MmValidators.phone('12345'),
        'Enter a valid phone number (at least 7 digits).',
      );
      expect(
        MmValidators.phone('077-ABC-1234'),
        'Enter a valid phone number (at least 7 digits).',
      );
      expect(
        MmValidators.phone('+94 11 234 5678 9012345'),
        'Phone number cannot exceed 20 characters.',
      );
      expect(MmValidators.phone('+94 77 123 4567'), isNull);
      expect(MmValidators.phone('011-2345678'), isNull);
    });

    test('email validates optional/required, format, and max length', () {
      expect(MmValidators.email(''), isNull);
      expect(
        MmValidators.email('', required: true),
        'Email address is required.',
      );
      expect(MmValidators.email('not-an-email'), 'Enter a valid email address.');
      expect(
        MmValidators.email('${'a' * 95}@medix.lk'),
        'Email cannot exceed 100 characters.',
      );
      expect(MmValidators.email('orders@hemas.lk'), isNull);
    });
  });

  group('MmValidators.dateValue & compose', () {
    final refToday = DateTime(2026, 12, 13, 18, 45);

    test('evaluates date-only boundaries for expiry, received, and range checks',
        () {
      expect(
        MmValidators.dateValue(null, fieldName: 'Expiry date'),
        'Expiry date is required.',
      );
      expect(
        MmValidators.dateValue(null, fieldName: 'Birthday', required: false),
        isNull,
      );

      // Strict future date (batch expiry): today and yesterday must fail, tomorrow passes
      expect(
        MmValidators.dateValue(
          DateTime(2026, 12, 13, 23, 59),
          fieldName: 'Expiry date',
          mustBeFuture: true,
          allowToday: false,
          referenceDate: refToday,
        ),
        'Expiry date must be a future date.',
      );
      expect(
        MmValidators.dateValue(
          DateTime(2026, 12, 14, 0, 0),
          fieldName: 'Expiry date',
          mustBeFuture: true,
          allowToday: false,
          referenceDate: refToday,
        ),
        isNull,
      );

      // allowToday: true permits same calendar day regardless of earlier clock time
      expect(
        MmValidators.dateValue(
          DateTime(2026, 12, 13, 0, 1),
          fieldName: 'Follow-up date',
          mustBeFuture: true,
          allowToday: true,
          referenceDate: refToday,
        ),
        isNull,
      );

      // mustNotBeFuture (received date / birthday)
      expect(
        MmValidators.dateValue(
          DateTime(2026, 12, 14),
          fieldName: 'Received date',
          mustNotBeFuture: true,
          referenceDate: refToday,
        ),
        'Received date cannot be in the future.',
      );
      expect(
        MmValidators.dateValue(
          DateTime(2026, 12, 13),
          fieldName: 'Received date',
          mustNotBeFuture: true,
          referenceDate: refToday,
        ),
        isNull,
      );

      // Explicit minDate & maxDate bounds
      expect(
        MmValidators.dateValue(
          DateTime(2026, 11, 30),
          fieldName: 'Report end date',
          minDate: DateTime(2026, 12, 1),
          referenceDate: refToday,
        ),
        'Report end date must be on or after 01 Dec 2026.',
      );
      expect(
        MmValidators.dateValue(
          DateTime(2026, 12, 20),
          fieldName: 'Report start date',
          maxDate: DateTime(2026, 12, 15),
          referenceDate: refToday,
        ),
        'Report start date must be on or before 15 Dec 2026.',
      );
    });

    test('compose runs validators in sequence and stops at first failure', () {
      final validator = MmValidators.compose<String>([
        (v) => MmValidators.requiredText(v, fieldName: 'Batch number'),
        (v) => v != null && v.trim().startsWith('B-')
            ? null
            : 'Batch number must start with B-.',
      ]);

      expect(validator(''), 'Batch number is required.');
      expect(validator('X-100'), 'Batch number must start with B-.');
      expect(validator('B-2026-01'), isNull);
    });
  });
}
