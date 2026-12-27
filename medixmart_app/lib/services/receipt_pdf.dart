import 'dart:ui' as ui;
import 'package:flutter/services.dart' show rootBundle, FontLoader;
import '../models/admin_models.dart';
import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/sale_model.dart';
import '../utils/formatters.dart';

enum ReceiptPaper {
  a4('A4', 210),
  wide('80 mm', 80),
  narrow('58 mm', 58);

  const ReceiptPaper(this.label, this.mm);
  final String label;
  final int mm;
}

/// Generate from the persisted sale lines, including separate FEFO batches.
abstract final class ReceiptPdf {
  static final _sinhala = RegExp(r'[\u0D80-\u0DFF]');
  static Future<void>? _fontReady;

  // Flutter shapes Sinhala vowel signs before the PDF embeds each affected line.
  static Future<pw.Widget> _shape(
      String text, double width, double size) async {
    _fontReady ??= (FontLoader('ReceiptSinhala')
          ..addFont(rootBundle.load('assets/fonts/NotoSansSinhala.ttf')))
        .load();
    await _fontReady;
    const scale = 4.0;
    final builder = ui.ParagraphBuilder(ui.ParagraphStyle(
        fontFamily: 'ReceiptSinhala',
        fontSize: size * scale,
        textDirection: ui.TextDirection.ltr))
      ..pushStyle(ui.TextStyle(color: const ui.Color(0xff10241b)))
      ..addText(text);
    final paragraph = builder.build()
      ..layout(ui.ParagraphConstraints(width: width * scale));
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawParagraph(paragraph, ui.Offset.zero);
    final picture = recorder.endRecording();
    final image = await picture.toImage(
        (width * scale).ceil(), paragraph.height.ceil() + 2);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return pw.Image(pw.MemoryImage(data!.buffer.asUint8List()),
          width: width, height: image.height / scale);
    } finally {
      image.dispose();
      picture.dispose();
      paragraph.dispose();
    }
  }

  static String filename(SaleDetailModel detail) =>
      'receipt-${detail.sale.invoiceNumber.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.pdf';

  static Future<Uint8List> build(SaleDetailModel detail,
      {ReceiptPaper paper = ReceiptPaper.a4,
      PharmacySettingsModel? settings}) async {
    if (detail.items.isEmpty) throw StateError('Receipt items unavailable');
    final sale = detail.sale;
    final font =
        pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSansSinhala.ttf'));
    final theme = pw.ThemeData.withFont(fontFallback: [font]);
    final name = settings?.pharmacyName.trim() ?? '';
    final title = name.isEmpty ? 'MEDIXMART PLUS' : name;
    final contacts = [
      settings?.pharmacyAddress,
      settings?.pharmacyPhone,
      settings?.pharmacyEmail
    ].whereType<String>().where((v) => v.trim().isNotEmpty);
    final shaped = <String, pw.Widget>{};
    final thermal = paper != ReceiptPaper.a4;
    final width = thermal ? (paper.mm - 6) * PdfPageFormat.mm : 510.0;
    for (final text in {
      title,
      ...contacts,
      'Cashier: ${sale.displayCashier}',
      'Customer: ${sale.displayCustomerWithId}',
      for (final item in detail.items) item.displayMedicineName
    }) {
      if (!_sinhala.hasMatch(text)) continue;
      final isItem =
          detail.items.any((item) => item.displayMedicineName == text);
      shaped[text] = await _shape(
          text,
          thermal
              ? width
              : isItem
                  ? 135
                  : text == title
                      ? 270
                      : width,
          thermal
              ? 8
              : isItem
                  ? 10
                  : 12);
    }
    final doc = pw.Document(
        theme: theme, title: sale.invoiceNumber, author: 'Medixmart Plus');
    const green = PdfColor.fromInt(0xff245d40);
    const bold = pw.TextStyle(fontWeight: pw.FontWeight.bold);
    const money = MmFormatters.currencyLkr;
    pw.Widget amount(String label, double value, {bool emphasis = false}) =>
        pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 4),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(label, style: emphasis ? bold : null),
                pw.Text(money(value), style: emphasis ? bold : null)
              ],
            ));
    if (paper != ReceiptPaper.a4) {
      final width = paper.mm * PdfPageFormat.mm;
      final small =
          pw.TextStyle(fontSize: paper == ReceiptPaper.narrow ? 8 : 9);
      pw.Widget line(String text) =>
          shaped[text] ?? pw.Text(text, style: small);
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat(width, double.infinity,
            marginAll: 3 * PdfPageFormat.mm),
        build: (_) => pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            shaped[title] ??
                pw.Text(title, style: bold, textAlign: pw.TextAlign.center),
            for (final text in contacts) line(text),
            pw.Divider(),
            line('Invoice: ${sale.invoiceNumber}'),
            line(MmFormatters.shortDateTime(sale.createdAt)),
            line('Cashier: ${sale.displayCashier}'),
            line('Customer: ${sale.displayCustomerWithId}'),
            line(
                'Payment: ${sale.paymentTypeDetailLabel} (${sale.paymentStatus.label})'),
            for (final item in detail.items) ...[
              pw.Divider(thickness: 0.4),
              line(item.displayMedicineName),
              line(
                  'Batch ${item.displayBatchNumber}   Exp ${item.formattedExpiryYearMonth ?? "-"}'),
              line('${item.quantity} x ${money(item.unitPrice)}'),
              pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: line(money(item.subtotal))),
            ],
            pw.Divider(),
            line('Subtotal: ${money(sale.subtotal)}'),
            if (sale.discountAmount > 0)
              line('Discount: -${money(sale.discountAmount)}'),
            pw.Text('Total: ${money(sale.totalAmount)}', style: bold),
            line('Paid: ${money(sale.paidAmount)}'),
            if (sale.creditAmount > 0)
              line('Credit: ${money(sale.creditAmount)}'),
            pw.SizedBox(height: 10),
          ],
        ),
      ));
      return doc.save();
    }
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(38),
      maxPages: 100,
      header: (context) => pw.Container(
        padding: const pw.EdgeInsets.only(bottom: 12),
        child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                  child: shaped[title] ??
                      pw.Text(title,
                          style: const pw.TextStyle(
                              color: green,
                              fontWeight: pw.FontWeight.bold,
                              fontSize: 18))),
              pw.Text('Receipt  ${sale.invoiceNumber}', style: bold),
            ]),
      ),
      footer: (context) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text('Page ${context.pageNumber} of ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 9))),
      build: (context) => [
        for (final text in contacts) shaped[text] ?? pw.Text(text),
        pw.Text(MmFormatters.shortDateTime(sale.createdAt)),
        pw.SizedBox(height: 10),
        shaped['Cashier: ${sale.displayCashier}'] ??
            pw.Text('Cashier: ${sale.displayCashier}'),
        shaped['Customer: ${sale.displayCustomerWithId}'] ??
            pw.Text('Customer: ${sale.displayCustomerWithId}'),
        pw.Text(
            'Payment: ${sale.paymentTypeDetailLabel} (${sale.paymentStatus.label})'),
        pw.SizedBox(height: 18),
        pw.TableHelper.fromTextArray(
          headers: const [
            'Medicine',
            'Batch / Expiry',
            'Qty',
            'Unit price',
            'Amount'
          ],
          data: [
            for (final line in detail.items)
              [
                shaped[line.displayMedicineName] ?? line.displayMedicineName,
                [
                  line.displayBatchNumber,
                  if (line.formattedExpiryYearMonth != null)
                    line.formattedExpiryYearMonth!
                ].join('\n'),
                line.quantity.toString(),
                money(line.unitPrice),
                money(line.subtotal),
              ]
          ],
          border: null,
          headerDecoration: const pw.BoxDecoration(color: green),
          headerStyle: const pw.TextStyle(
              color: PdfColors.white,
              fontWeight: pw.FontWeight.bold,
              fontSize: 10),
          cellStyle: const pw.TextStyle(fontSize: 10),
          cellPadding: const pw.EdgeInsets.all(6),
          oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
          columnWidths: const {
            0: pw.FlexColumnWidth(3),
            1: pw.FlexColumnWidth(2),
            2: pw.FlexColumnWidth(1),
            3: pw.FlexColumnWidth(2),
            4: pw.FlexColumnWidth(2)
          },
          cellAlignments: const {
            0: pw.Alignment.centerLeft,
            1: pw.Alignment.centerLeft,
            2: pw.Alignment.centerRight,
            3: pw.Alignment.centerRight,
            4: pw.Alignment.centerRight
          },
        ),
        pw.Container(
            alignment: pw.Alignment.centerRight,
            padding: const pw.EdgeInsets.only(top: 14),
            child: pw.SizedBox(
                width: 270,
                child: pw.Column(children: [
                  amount('Subtotal', sale.subtotal),
                  if (sale.discountAmount > 0)
                    amount('Discount', -sale.discountAmount),
                  pw.Divider(color: green),
                  amount('Total', sale.totalAmount, emphasis: true),
                  amount('Paid now', sale.paidAmount),
                  if (sale.creditAmount > 0)
                    amount('Credit on this sale', sale.creditAmount),
                ]))),
      ],
    ));
    return doc.save();
  }
}
