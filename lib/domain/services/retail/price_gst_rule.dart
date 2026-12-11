/// GST chosen by the price of one unit — India's rule for footwear (per pair)
/// and ready-made clothing (per piece): up to [limit] → [lowRate], above it →
/// [highRate]. In force from 22 Sep 2025 at ₹2,500 / 5% / 18%; the figures are
/// settings because the law has changed them twice.
///
/// Pure: no Flutter, no storage. [GstService] loads and saves it; the cart
/// applies it when a line is written. See docs/plan/price_based_gst_plan.md
/// (decisions R1–R11).
class PriceGstRule {
  final double limit;
  final double lowRate;
  final double highRate;

  const PriceGstRule({
    required this.limit,
    required this.lowRate,
    required this.highRate,
  });

  static const PriceGstRule india2025 =
      PriceGstRule(limit: 2500, lowRate: 5, highRate: 18);

  /// Price per unit after the line's own discount (R1, R8). A price override
  /// is already in [price].
  static double unitValue({
    required double price,
    required double qty,
    double lineDiscount = 0,
  }) {
    if (qty <= 0) return price;
    return (price * qty - lineDiscount) / qty;
  }

  /// The highest unit price that still gets [lowRate].
  ///
  /// Prices excluding tax compare against [limit] itself. Prices INCLUDING tax
  /// compare against `limit × (1 + lowRate)` (R4): testing the ex-tax value
  /// would depend on the rate being tested and could flip between the two.
  double thresholdFor({required bool isTaxInclusive}) =>
      isTaxInclusive ? _paise(limit * (1 + lowRate / 100)) : limit;

  /// The rate for one unit priced at [unitPrice]. "Not exceeding" the limit is
  /// the low rate (R5); compared in paise so ₹2,500.00 is low and ₹2,500.01 is
  /// high.
  double rateFor(double unitPrice, {required bool isTaxInclusive}) {
    final threshold = thresholdFor(isTaxInclusive: isTaxInclusive);
    return _paiseInt(unitPrice) <= _paiseInt(threshold) ? lowRate : highRate;
  }

  /// How much a unit at [unitPrice] must come down to reach [lowRate], or null
  /// when it is already there.
  double? discountToLowRate(double unitPrice, {required bool isTaxInclusive}) {
    final threshold = thresholdFor(isTaxInclusive: isTaxInclusive);
    final gap = _paise(unitPrice - threshold);
    return gap > 0 ? gap : null;
  }

  bool get isValid => limit > 0 && lowRate >= 0 && highRate >= 0;

  static double _paise(double v) => _paiseInt(v) / 100;
  static int _paiseInt(double v) => (v * 100).round();

  @override
  bool operator ==(Object other) =>
      other is PriceGstRule &&
      other.limit == limit &&
      other.lowRate == lowRate &&
      other.highRate == highRate;

  @override
  int get hashCode => Object.hash(limit, lowRate, highRate);
}
