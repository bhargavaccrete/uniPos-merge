import 'app_logger.dart';
import 'log_module.dart';

/// Consistency checks for wrong numbers that throw no error (payments that do
/// not add up, stock below zero). Each check only LOGS a WARNING
/// `DATA_MISMATCH`; it never blocks the sale or changes any figure.
abstract final class DataChecks {
  static const double _tolerance = 0.01;

  /// The payment legs saved on a sale must add up to what the sale says was
  /// collected (`paidAmount`). A gap here makes End of Day and the payment
  /// reports disagree with the bill. Returns true when the figures agree.
  static bool salePayments({
    required String invoiceNo,
    required List<Map<String, dynamic>> paymentLegs,
    required double paidAmount,
    required double grandTotal,
  }) {
    try {
      final legs = paymentLegs.fold<double>(
          0, (sum, p) => sum + ((p['amount'] as num?)?.toDouble() ?? 0));
      if ((legs - paidAmount).abs() <= _tolerance) return true;
      AppLogger.warning(
        module: LogModule.checkout,
        event: 'DATA_MISMATCH',
        title: 'Sale payments do not add up to the amount collected',
        category: 'DATA_MISMATCH',
        reason: 'Payment legs ${legs.toStringAsFixed(2)} vs collected '
            '${paidAmount.toStringAsFixed(2)} (bill ${grandTotal.toStringAsFixed(2)})',
        extra: {
          'invoiceNo': invoiceNo,
          'expected': paidAmount,
          'actual': legs,
          'amount': grandTotal,
        },
      );
      return false;
    } catch (_) {
      return true; // a check must never break the sale
    }
  }

  /// A tracked product's stock must not go below zero after a sale, return
  /// or adjustment. Returns true when it did not.
  static bool stockNotNegative({
    required LogModule module,
    required String productId,
    String? variantId,
    required double stockAfter,
    String? invoiceNo,
  }) {
    try {
      if (stockAfter >= -_tolerance) return true;
      AppLogger.warning(
        module: module,
        event: 'DATA_MISMATCH',
        title: 'Stock went below zero',
        category: 'DATA_MISMATCH',
        reason: 'Stock after the change: ${stockAfter.toStringAsFixed(3)}',
        extra: {
          'productId': productId,
          if (variantId != null) 'variantId': variantId,
          if (invoiceNo != null) 'invoiceNo': invoiceNo,
          'actual': stockAfter,
        },
      );
      return false;
    } catch (_) {
      return true;
    }
  }
}
