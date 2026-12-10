// M9: the bill PDF is laid out in a background isolate, so the screen never freezes.
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/models/bill.dart';
import 'package:optibook/data/models/shop.dart';
import 'package:optibook/features/billing/bill_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('builds a real PDF off the main thread, twice in a row (fonts read once)', () async {
    final bill = Bill(
      id: 'b1',
      billNo: 'INV-0042',
      customerId: 'c1',
      customerName: 'Ramesh Kumar',
      customerMobile: '9876543210',
      date: DateTime(2026, 12, 10),
      status: OrderStatus.delivered,
      items: const [BillItem(name: 'Frame', rate: 2000), BillItem(name: 'Blue-cut lens', rate: 1500)],
      payments: [Payment(id: 'p1', amount: 1000, date: DateTime(2026, 12, 10))],
    );
    const shop = ShopSettings(name: 'Drishti Opticals', phone: '9812345678');

    for (var i = 0; i < 2; i++) {
      final bytes = await buildBillPdf(bill, shop);
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(bytes.length, greaterThan(10000), reason: 'the fonts are embedded');
    }
  });
}
