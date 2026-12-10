import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:billberrylite/domain/services/restaurant/customer_display_snapshot.dart';
import 'package:billberrylite/util/common/upi_qr_helper.dart';

void main() {
  test('snapshot survives the platform-channel codec round trip', () {
    final original = CustomerDisplaySnapshot(
      mode: CustomerDisplayMode.cart,
      storeName: 'Cafe',
      logo: Uint8List.fromList([1, 2, 3]),
      lines: const [
        CustomerDisplayLine(
            name: 'Tea', detail: 'Large', quantity: 2, amount: '₹40.00'),
      ],
      totals: const [
        CustomerDisplayTotal('Item Total', '₹40.00'),
        CustomerDisplayTotal('Total', '₹42.00', isGrandTotal: true),
      ],
      upiQr: Uint8List.fromList([9, 8]),
      upiCaption: 'Scan to pay ₹42.00',
      character: 'arjun',
      showPayments: false,
    );

    // Same codec the method channels use between the two engines.
    const codec = StandardMessageCodec();
    final decoded =
        codec.decodeMessage(codec.encodeMessage(original.toMap()))
            as Map<Object?, Object?>;
    final copy = CustomerDisplaySnapshot.fromMap(decoded);

    expect(copy.mode, CustomerDisplayMode.cart);
    expect(copy.storeName, 'Cafe');
    expect(copy.logo, [1, 2, 3]);
    expect(copy.lines.single.name, 'Tea');
    expect(copy.lines.single.detail, 'Large');
    expect(copy.lines.single.quantity, 2);
    expect(copy.lines.single.amount, '₹40.00');
    expect(copy.totals.last.isGrandTotal, isTrue);
    expect(copy.totals.last.value, '₹42.00');
    expect(copy.upiQr, [9, 8]);
    expect(copy.upiCaption, 'Scan to pay ₹42.00');
    expect(copy.character, 'arjun');
    expect(copy.showPayments, isFalse);
  });

  test('character and payment list default when absent', () {
    final copy = CustomerDisplaySnapshot.fromMap({'mode': 'idle'});
    expect(copy.character, 'ava');
    expect(copy.showPayments, isTrue);
  });

  test('unknown mode falls back to idle', () {
    final copy = CustomerDisplaySnapshot.fromMap({'mode': 'bogus'});
    expect(copy.mode, CustomerDisplayMode.idle);
    expect(copy.lines, isEmpty);
  });

  test('UPI link carries the amount only when given', () {
    final withAmount =
        UpiQrHelper.buildUpiUri('shop@okhdfc', payee: 'Greens', amount: 928.2);
    expect(withAmount, contains('am=928.20'));
    expect(withAmount, contains('pa=shop%40okhdfc'));
    expect(UpiQrHelper.buildUpiUri('shop@okhdfc'), isNot(contains('am=')));
  });
}
