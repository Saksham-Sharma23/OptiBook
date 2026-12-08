import 'dart:convert';
import 'dart:typed_data';

import '../models/bill.dart';
import '../models/customer.dart';
import '../models/prescription.dart';
import '../models/shop.dart';
import 'xlsx.dart';

/// Everything a shop owns, ready to export.
class ShopExport {
  const ShopExport({
    required this.settings,
    required this.customers,
    required this.prescriptions,
    required this.bills,
    required this.exportedAt,
  });
  final ShopSettings settings;
  final List<Customer> customers;
  final List<Prescription> prescriptions;
  final List<Bill> bills;
  final DateTime exportedAt;

  /// File name without extension, e.g. "OptiBook Drishti Opticals 2026-11-28".
  String get fileStem {
    final shop = settings.name.replaceAll(RegExp(r'[^\w\s-]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final d = exportedAt;
    final date = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    return ['OptiBook', if (shop.isNotEmpty) shop, date].join(' ');
  }

  /// A spreadsheet for reading: Customers, Prescriptions, Bills, Items and Payments.
  Uint8List toXlsx() {
    final billsByCustomer = <String, List<Bill>>{};
    for (final b in bills) {
      (billsByCustomer[b.customerId] ??= []).add(b);
    }
    double sum(Iterable<Bill> l, double Function(Bill) f) => l.fold(0, (s, b) => s + f(b));

    return buildXlsx([
      XlsxSheet(
        'Customers',
        ['Name', 'Mobile', 'Other mobile', 'Date of birth', 'Age', 'Sex', 'Address', 'City', 'Notes', 'Added on', 'Billed', 'Balance due', 'ID'],
        [
          for (final c in customers)
            [
              c.name, c.mobile, c.altMobile, c.dob, c.ageNow, c.genderLabel, c.address, c.city, c.notes, c.createdAt,
              sum(billsByCustomer[c.id] ?? const [], (b) => b.total),
              sum(billsByCustomer[c.id] ?? const [], (b) => b.hasDue ? b.balance : 0),
              c.id,
            ],
        ],
        widths: [24, 14, 14, 13, 6, 8, 30, 14, 30, 14, 12, 12, 24],
      ),
      XlsxSheet(
        'Prescriptions',
        [
          'RX no', 'Date', 'Customer', 'Mobile', 'Type', 'Source',
          'R SPH', 'R CYL', 'R AXIS', 'R ADD', 'R VA', 'L SPH', 'L CYL', 'L AXIS', 'L ADD', 'L VA',
          'IPD distance', 'IPD near', 'Checked by', 'Doctor', 'Remarks', 'Notes', 'Photos', 'ID', 'Customer ID',
        ],
        [
          for (final r in prescriptions)
            [
              r.rxNo, r.date, r.customerName, r.customerMobile, r.type.label, r.source.label,
              r.right.sph, r.right.cyl, r.right.axis, r.right.add, r.right.va,
              r.left.sph, r.left.cyl, r.left.axis, r.left.add, r.left.va,
              r.ipdDistance, r.ipdNear, r.checkedBy, r.doctorName, r.remarks, r.notes, r.photoPaths.length,
              r.id, r.customerId,
            ],
        ],
        widths: [12, 14, 24, 14, 12, 18, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 10, 10, 14, 18, 30, 30, 7, 24, 24],
      ),
      XlsxSheet(
        'Bills',
        [
          'Bill no', 'Date', 'Customer', 'Mobile', 'Status', 'Subtotal', 'Discount', 'Total', 'Paid', 'Balance',
          'Pick-up date', 'Notes', 'ID', 'Customer ID', 'Prescription ID',
        ],
        [
          for (final b in bills)
            [
              b.billNo, b.date, b.customerName, b.customerMobile, b.status.label, b.subtotal, b.discountAmount,
              b.total, b.paid, b.balance, b.deliveryDate, b.notes, b.id, b.customerId, b.prescriptionId,
            ],
        ],
        widths: [12, 14, 24, 14, 11, 11, 10, 11, 11, 11, 14, 30, 24, 24, 24],
      ),
      XlsxSheet(
        'Items',
        ['Bill no', 'Date', 'Customer', 'Item', 'Category', 'Qty', 'Rate', 'Amount'],
        [
          for (final b in bills)
            for (final i in b.items) [b.billNo, b.date, b.customerName, i.name, i.category.label, i.qty, i.rate, i.amount],
        ],
        widths: [12, 14, 24, 30, 14, 6, 10, 11],
      ),
      XlsxSheet(
        'Payments',
        ['Bill no', 'Paid on', 'Customer', 'Amount', 'Mode'],
        [
          for (final b in bills)
            for (final p in b.payments) [b.billNo, p.date, b.customerName, p.amount, p.mode.label],
        ],
        widths: [12, 18, 24, 11, 8],
      ),
    ]);
  }

  /// A complete backup in the app's own format (every field, with ids).
  Uint8List toJson() => utf8.encode(const JsonEncoder.withIndent(' ').convert({
        'format': 'optibook-export',
        'version': 1,
        'exportedAt': exportedAt.toIso8601String(),
        'shop': {...settings.toMap(), 'priceList': [for (final i in settings.priceList) i.toMap()]},
        'customers': [for (final c in customers) {'id': c.id, ...c.toMap()..remove('keywords')}],
        'prescriptions': [for (final r in prescriptions) {'id': r.id, ...r.toMap()..remove('keywords')}],
        'bills': [for (final b in bills) {'id': b.id, ...b.toMap()..remove('keywords')}],
      }));
}
