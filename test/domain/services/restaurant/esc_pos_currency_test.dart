import 'package:billberrylite/domain/services/restaurant/esc_pos_receipt_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('non-ASCII currency symbols print as their code', () {
    expect(EscPosReceiptBuilder.printableCurrency('₹'), 'Rs.');
    expect(EscPosReceiptBuilder.printableCurrency('€'), 'EUR');
    expect(EscPosReceiptBuilder.printableCurrency(r'$'), r'$');
    expect(EscPosReceiptBuilder.printableCurrency('AED'), 'AED');
  });

  test('settlement ticket: plain final amount, no empty order-type block', () {
    final bytes = EscPosReceiptBuilder.buildEodSettlementTicket(
      paperWidth: 80,
      storeName: 'orange store',
      currencySymbol: '₹',
      shiftUser: 'Admin',
      shiftStart: DateTime(2026, 12, 11, 18),
      shiftEnd: DateTime(2026, 12, 11, 18),
      orderTypes: const [],
      totalSale: 5000,
      discount: 0,
      netSale: 5000,
      tax: 0,
      roundOff: 0,
      grossSale: 5000,
      cash: 5000,
      totalCredit: 0,
      openingBalance: 0,
      cashExpense: 0,
      totalExpense: 0,
      drawerBalance: 5000,
      withdrawalCash: 0,
      cashDifference: 0,
      paymentMethods: const [(name: 'cash', amount: 5000)],
      noOfBill: 1,
      reprintBill: 0,
      cancelledBill: 0,
      cancelledBillAmount: 0,
      cancelledProducts: 0,
      cancelledProductsAmount: 0,
      saleReturnAmount: 0,
      finalAmount: 5000,
    );
    // Text bytes only — every one must be plain ASCII (control codes included).
    expect(bytes.where((b) => b > 0x7F), isEmpty);
    final text = String.fromCharCodes(bytes);
    // No currency sign on the settlement — plain amounts, like every other row.
    expect(text, isNot(contains('Rs.')));
    expect(text, matches(RegExp(r'FINAL AMOUNT: +5000\.00')));
    // Retail passes no order types, so the order-type block is left out.
    expect(text, isNot(contains('TOTAL (ORDER TYPE)')));
  });
}
