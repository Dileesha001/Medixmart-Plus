import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'report_service.dart';

/// Shared export layout: all returned records, not just the visible page.
class ReportExport {
  final List<List<Object?>> rows;

  ReportExport._(this.rows);

  factory ReportExport.fromReport(ReportData data, {
    required bool sales, DateTime? from, DateTime? to,
  }) {
    if (sales && (from == null || to == null)) {
      throw ArgumentError('Sales dates are required.');
    }
    final fields = sales
        ? ['invoice_number', 'created_at', 'payment_type', 'payment_status',
            'total_amount', 'paid_amount', 'credit_amount']
        : ['name', 'category', 'reorder_level', 'total_stock',
            'sellable_stock', 'low_stock'];
    final headers = sales
        ? ['Invoice', 'Date (UTC)', 'Payment', 'Status', 'Total (LKR)',
            'Paid (LKR)', 'Credit (LKR)']
        : ['Medicine', 'Category', 'Reorder level', 'Physical stock',
            'Sellable stock', 'Low stock'];
    final totals = sales
        ? {'transactions': 'Transactions', 'total_amount': 'Sales (LKR)',
            'paid_amount': 'Paid (LKR)', 'credit_amount': 'Credit (LKR)'}
        : {'medicines': 'Medicines', 'total_stock': 'Physical units',
            'sellable_stock': 'Sellable units', 'low_stock': 'Low-stock items'};
    const numericFields = {'total_amount', 'paid_amount', 'credit_amount',
      'reorder_level', 'total_stock', 'sellable_stock'};
    Object? cell(String field, Object? value) {
      if (value == null) return null;
      if (numericFields.contains(field)) return _number(value);
      if (field == 'low_stock') return value == true ? 'Yes' : 'No';
      if (field == 'created_at') {
        return DateTime.tryParse(value.toString())?.toUtc().toIso8601String()
            ?? value.toString();
      }
      return value.toString();
    }

    return ReportExport._([
      [sales ? 'Sales report' : 'Stock report'],
      if (sales) ['From', ReportService.dateString(from!),
        'To', ReportService.dateString(to!)],
      headers,
      for (final row in data.rows)
        [for (final field in fields) cell(field, row[field])],
      [],
      ['Summary', 'Value'],
      for (final entry in totals.entries)
        [entry.value, _number(data.totals[entry.key])],
    ]);
  }

  static num? _number(Object? value) {
    final number = value is num ? value : num.tryParse(value?.toString() ?? '');
    return number != null && number.isFinite ? number : null;
  }

  static final RegExp _csvFormulaPrefix = RegExp(r'^\s*[=+\-@]|^[\t\r\n]');
  static const List<String> _colLetters = ['A', 'B', 'C', 'D', 'E', 'F', 'G'];

  // Spreadsheet applications may execute formula-like CSV text even if quoted.
  static void _writeCsvCell(StringBuffer out, Object? value) {
    if (value == null) return;
    if (value is num) {
      out.write(value);
      return;
    }
    final text = value.toString();
    out.write('"');
    if (_csvFormulaPrefix.hasMatch(text)) {
      out.write("'");
    }
    if (text.contains('"')) {
      out.write(text.replaceAll('"', '""'));
    } else {
      out.write(text);
    }
    out.write('"');
  }

  Uint8List csv() {
    final buffer = StringBuffer('\uFEFF');
    for (final row in rows) {
      for (var c = 0; c < row.length; c++) {
        if (c > 0) buffer.write(',');
        _writeCsvCell(buffer, row[c]);
      }
      buffer.write('\r\n');
    }
    return Uint8List.fromList(utf8.encode(buffer.toString()));
  }

  static void _writeXmlEscaped(StringBuffer out, String input) {
    final len = input.length;
    var start = 0;
    for (var i = 0; i < len; i++) {
      final code = input.codeUnitAt(i);
      if (code >= 32 && code <= 0xD7FF) {
        if (code == 38 || code == 60 || code == 62 || code == 34) {
          if (i > start) out.write(input.substring(start, i));
          if (code == 38) {
            out.write('&amp;');
          } else if (code == 60) {
            out.write('&lt;');
          } else if (code == 62) {
            out.write('&gt;');
          } else {
            out.write('&quot;');
          }
          start = i + 1;
        }
        continue;
      }
      if (code == 9 ||
          code == 10 ||
          code == 13 ||
          (code >= 0xE000 && code <= 0xFFFD)) {
        continue;
      }
      if (code >= 0xD800 && code <= 0xDBFF && i + 1 < len) {
        final low = input.codeUnitAt(i + 1);
        if (low >= 0xDC00 && low <= 0xDFFF) {
          i++;
          continue;
        }
      }
      if (i > start) out.write(input.substring(start, i));
      start = i + 1;
    }
    if (start == 0) {
      out.write(input);
    } else if (start < len) {
      out.write(input.substring(start));
    }
  }

  /// Minimal standards-based XLSX: numeric cells and inline strings.
  /// Text is never emitted as an Excel formula.
  Uint8List xlsx() {
    final sheet = StringBuffer('<?xml version="1.0" encoding="UTF-8"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheetData>');
    for (var r = 0; r < rows.length; r++) {
      final rowNum = r + 1;
      final row = rows[r];
      sheet
        ..write('<row r="')
        ..write(rowNum)
        ..write('">');
      for (var c = 0; c < row.length; c++) {
        final value = row[c];
        if (value == null) continue;
        // Current report schemas contain at most seven columns.
        final col =
            c < _colLetters.length ? _colLetters[c] : String.fromCharCode(65 + c);
        if (value is num) {
          sheet
            ..write('<c r="')
            ..write(col)
            ..write(rowNum)
            ..write('"><v>')
            ..write(value)
            ..write('</v></c>');
        } else {
          sheet
            ..write('<c r="')
            ..write(col)
            ..write(rowNum)
            ..write('" t="inlineStr"><is><t xml:space="preserve">');
          _writeXmlEscaped(sheet, value.toString());
          sheet.write('</t></is></c>');
        }
      }
      sheet.write('</row>');
    }
    sheet.write('</sheetData></worksheet>');
    final archive = Archive();
    void add(String path, String xml) {
      final bytes = utf8.encode(xml);
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }
    add('[Content_Types].xml', '<?xml version="1.0" encoding="UTF-8"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '</Types>');
    add('_rels/.rels', '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>');
    add('xl/workbook.xml', '<?xml version="1.0" encoding="UTF-8"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="Report" sheetId="1" r:id="rId1"/></sheets></workbook>');
    add('xl/_rels/workbook.xml.rels', '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '</Relationships>');
    add('xl/worksheets/sheet1.xml', sheet.toString());
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }
}
