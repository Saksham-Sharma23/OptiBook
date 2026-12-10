import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/format.dart';
import '../../core/optics.dart';
import '../../data/models/bill.dart';
import '../../data/models/prescription.dart';
import '../../data/models/shop.dart';

const _navy = PdfColor.fromInt(0xFF14365F);
const _light = PdfColor.fromInt(0xFFEFF5FB);
const _green = PdfColor.fromInt(0xFF1E7A46);
const _red = PdfColor.fromInt(0xFFB42318);

typedef _FontFiles = (ByteData regular, ByteData semiBold, ByteData bold);

/// The PDF fonts' files (regular, semi-bold, bold), read from the app once per run:
/// every bill after the first is made without reading them again.
Future<_FontFiles>? _fontCache;

Future<_FontFiles> _fontFiles() {
  final cached = _fontCache;
  if (cached != null) return cached;
  Future<ByteData> load(String weight) => rootBundle.load('assets/fonts/Inter-$weight.ttf');
  final fonts = (load('400'), load('600'), load('700')).wait;
  _fontCache = fonts;
  // A failed load (it shouldn't happen) is tried again next time instead of being kept.
  fonts.then((_) {}, onError: (Object _) => _fontCache = null);
  return fonts;
}

/// Builds the customer's bill as a PDF (A5, fits phones and printers). Before
/// the order is delivered it's headed ORDER (what was ordered, the advance and
/// the balance due on delivery); after, BILL, stamped PAID, PARTLY PAID or UNPAID.
///
/// Laid out and written in a background isolate, so the screen never freezes while
/// it's made. Only the font files are read here: the app's assets can't be read there.
Future<Uint8List> buildBillPdf(Bill bill, ShopSettings shop, {Prescription? rx}) async {
  final fonts = await _fontFiles();
  return compute(_buildBillPdf, (bill: bill, shop: shop, rx: rx, fonts: fonts));
}

Future<Uint8List> _buildBillPdf(({Bill bill, ShopSettings shop, Prescription? rx, _FontFiles fonts}) a) {
  final (bill, shop, rx) = (a.bill, a.shop, a.rx);
  final base = pw.Font.ttf(a.fonts.$1);
  final semi = pw.Font.ttf(a.fonts.$2);
  final bolder = pw.Font.ttf(a.fonts.$3);
  final doc = pw.Document(
    title: bill.billNo,
    author: shop.name,
    theme: pw.ThemeData.withFont(base: base, bold: bolder, fontFallback: [semi]),
  );
  final small = const pw.TextStyle(fontSize: 8, color: PdfColors.grey700);
  final bold = pw.TextStyle(fontWeight: pw.FontWeight.bold);

  pw.Widget cell(String t, {bool header = false, pw.TextAlign align = pw.TextAlign.left}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
    child: pw.Text(
      t,
      textAlign: align,
      style: pw.TextStyle(
        fontSize: 9,
        fontWeight: header ? pw.FontWeight.bold : null,
        color: header ? PdfColors.white : PdfColors.black,
      ),
    ),
  );

  pw.Widget totalRow(String label, String value, {bool strong = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
    child: pw.Row(
      children: [
        pw.Expanded(
          child: pw.Text(
            label,
            style: pw.TextStyle(fontSize: strong ? 11 : 9, fontWeight: strong ? pw.FontWeight.bold : null),
          ),
        ),
        pw.Text(
          value,
          style: pw.TextStyle(fontSize: strong ? 11 : 9, fontWeight: strong ? pw.FontWeight.bold : null),
        ),
      ],
    ),
  );

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a5,
      margin: const pw.EdgeInsets.all(24),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          // Shop letterhead, and what this document is.
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      shop.name,
                      style: pw.TextStyle(color: _navy, fontSize: 17, fontWeight: pw.FontWeight.bold),
                    ),
                    if (shop.address.isNotEmpty) pw.Text(shop.address, style: small),
                    if (shop.phone.isNotEmpty || shop.gstin.isNotEmpty)
                      pw.Text(
                        [
                          if (shop.phone.isNotEmpty) 'Phone ${shop.phone}',
                          if (shop.gstin.isNotEmpty) 'GSTIN ${shop.gstin}',
                        ].join('   ·   '),
                        style: small,
                      ),
                  ],
                ),
              ),
              pw.SizedBox(width: 12),
              pw.Text(
                bill.isBilled ? 'BILL' : 'ORDER',
                style: pw.TextStyle(color: _navy, fontSize: 15, fontWeight: pw.FontWeight.bold, letterSpacing: 2),
              ),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Container(height: 1.2, color: _navy),
          pw.SizedBox(height: 10),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Bill to', style: small),
                    pw.Text(bill.customerName, style: bold),
                    if (bill.customerMobile.isNotEmpty)
                      pw.Text('+91 ${bill.customerMobile}', style: const pw.TextStyle(fontSize: 9)),
                  ],
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text('${bill.isBilled ? 'Bill' : 'Order'} No: ${bill.billNo}', style: bold),
                  if (bill.hasTemporaryNumber) pw.Text('(temporary, issued offline)', style: small),
                  pw.Text(
                    '${bill.isBilled ? 'Ordered' : 'Date'}: ${formatDateTime(bill.date)}',
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                  if (bill.deliveryDate != null)
                    pw.Text(
                      '${bill.isBilled ? 'Delivered' : 'Delivery'}: ${formatDate(bill.deliveryDate!)}',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 10),
          // Items
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
            columnWidths: const {
              0: pw.FixedColumnWidth(18),
              1: pw.FlexColumnWidth(4),
              2: pw.FixedColumnWidth(28),
              3: pw.FixedColumnWidth(55),
              4: pw.FixedColumnWidth(60),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: _navy),
                children: [
                  cell('#', header: true),
                  cell('Item', header: true),
                  cell('Qty', header: true, align: pw.TextAlign.center),
                  cell('Rate', header: true, align: pw.TextAlign.right),
                  cell('Amount', header: true, align: pw.TextAlign.right),
                ],
              ),
              for (var i = 0; i < bill.items.length; i++)
                pw.TableRow(
                  decoration: pw.BoxDecoration(color: i.isOdd ? _light : PdfColors.white),
                  children: [
                    cell('${i + 1}'),
                    cell(bill.items[i].name),
                    cell('${bill.items[i].qty}', align: pw.TextAlign.center),
                    cell(money(bill.items[i].rate), align: pw.TextAlign.right),
                    cell(money(bill.items[i].amount), align: pw.TextAlign.right),
                  ],
                ),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Prescription summary, if linked
              pw.Expanded(
                child: rx == null || !rx.hasPower
                    ? pw.SizedBox()
                    : pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text('Prescription ${rx.rxNo}', style: small),
                          pw.SizedBox(height: 2),
                          pw.Table(
                            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
                            children: [
                              pw.TableRow(
                                children: [
                                  for (final h in ['', 'SPH', 'CYL', 'AXIS', 'ADD']) cell(h),
                                ],
                              ),
                              for (final e in [('R', rx.right), ('L', rx.left)])
                                pw.TableRow(
                                  children: [
                                    cell(e.$1),
                                    cell(Optics.power(e.$2.sph)),
                                    cell(Optics.power(e.$2.cyl)),
                                    cell(e.$2.axis?.toString() ?? ''),
                                    cell(Optics.power(e.$2.add)),
                                  ],
                                ),
                            ],
                          ),
                        ],
                      ),
              ),
              pw.SizedBox(width: 12),
              pw.SizedBox(
                width: 150,
                child: pw.Column(
                  children: [
                    totalRow('Subtotal', money(bill.subtotal)),
                    if (bill.discountAmount > 0)
                      totalRow(
                        'Discount${bill.discountType == DiscountType.percent ? ' (${bill.discountValue.toStringAsFixed(0)}%)' : ''}',
                        '- ${money(bill.discountAmount)}',
                      ),
                    pw.Divider(height: 6, color: PdfColors.grey400),
                    totalRow('Total', money(bill.total), strong: true),
                    for (final p in bill.payments)
                      totalRow('Paid ${formatShortDate(p.date)} (${p.mode.label})', money(p.amount)),
                    pw.Divider(height: 6, color: PdfColors.grey400),
                    totalRow(
                      !bill.hasDue ? 'Fully paid' : (bill.isBilled ? 'Balance due' : 'Balance on delivery'),
                      money(bill.balance.clamp(0, double.infinity)),
                      strong: true,
                    ),
                    if (bill.isBilled) ...[
                      pw.SizedBox(height: 10),
                      // A rubber stamp: PAID in green, otherwise in red.
                      pw.Align(
                        alignment: pw.Alignment.centerRight,
                        child: pw.Transform.rotate(
                          angle: 0.06,
                          child: pw.Container(
                            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: pw.BoxDecoration(
                              border: pw.Border.all(color: bill.hasDue ? _red : _green, width: 1.6),
                              borderRadius: pw.BorderRadius.circular(4),
                            ),
                            child: pw.Text(
                              bill.paymentLabel.toUpperCase(),
                              style: pw.TextStyle(
                                color: bill.hasDue ? _red : _green,
                                fontSize: 13,
                                fontWeight: pw.FontWeight.bold,
                                letterSpacing: 2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          pw.Spacer(),
          if (bill.terms.isNotEmpty) ...[
            pw.Text('Terms & Conditions', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
            for (final t in bill.terms) pw.Text('• $t', style: small),
            pw.SizedBox(height: 8),
          ],
          if (shop.footer.isNotEmpty)
            pw.Center(
              child: pw.Text(
                shop.footer,
                style: pw.TextStyle(color: _navy, fontWeight: pw.FontWeight.bold),
              ),
            ),
        ],
      ),
    ),
  );
  return doc.save();
}
