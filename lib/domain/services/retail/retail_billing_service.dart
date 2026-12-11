import '../../../core/di/service_locator.dart';
import '../../../util/common/tax_split.dart';
import '../../../data/models/retail/hive_model/cart_model_202.dart';
import '../restaurant/cart_calculation_service.dart';
import 'gst_service.dart';

export '../restaurant/cart_calculation_service.dart' show DiscountType;

/// One priced line of a retail bill, already reconciled with the bill totals.
///
/// Callers persist these straight onto `SaleItemModel` — they must not re-derive
/// a per-item taxable amount, because the item's share of an order-level
/// discount is only knowable from the whole bill.
class RetailBillLine {
  /// The cart row this line was computed from.
  final CartItemModel item;

  /// price * qty, before any discount.
  final double originalAmount;

  /// TOTAL discount on this line — its own line discount plus its share of the
  /// order discount. This is what gets persisted onto `SaleItemModel`.
  final double discountAmount;

  /// The part of [discountAmount] that belonged to this line alone, after the
  /// engine's cap. A SUBSET of [discountAmount] — never add the two together.
  ///
  /// Persist THIS rather than the cart row's stored figure: a ₹500 discount
  /// typed on a ₹300 line is capped to ₹300 here, and a receipt printing the
  /// uncapped ₹500 would stop reconciling.
  final double lineDiscountAmount;

  /// Base this line is taxed on — after discount and loyalty redemption.
  final double taxableAmount;

  final double gstAmount;
  final double cgstAmount;
  final double sgstAmount;

  /// GST rate as a PERCENT (18 for 18%), matching `CartItemModel.gstRate`.
  final double gstRatePercent;

  /// GST by price only: the rate this line would carry at its full price,
  /// when the discounts moved it to [gstRatePercent]. Null otherwise.
  final double? priceGstRateBefore;

  /// GST by price only: value of one pair/piece after every discount — what
  /// decided [gstRatePercent]. Null for fixed-rate lines.
  final double? priceGstUnitValue;

  const RetailBillLine({
    required this.item,
    required this.originalAmount,
    required this.discountAmount,
    required this.lineDiscountAmount,
    required this.taxableAmount,
    required this.gstAmount,
    required this.cgstAmount,
    required this.sgstAmount,
    required this.gstRatePercent,
    this.priceGstRateBefore,
    this.priceGstUnitValue,
  });

  /// True when discounts moved this line to a different GST rate.
  bool get isPriceGstAdjusted => priceGstRateBefore != null;

  /// What this line contributes to the grand total.
  double get total => taxableAmount + gstAmount;

  /// This line's share of the ORDER-level discount. Derived, so it can never
  /// disagree with the two figures it comes from.
  double get billDiscountAmount => discountAmount - lineDiscountAmount;
}

/// The computed result of a retail bill. Every retail screen that creates a
/// record reads its numbers from here.
class RetailBill {
  /// Gross total of all lines, before any discount.
  final double itemTotal;

  /// Resolved discount in currency, whatever type was entered.
  final double discountAmount;

  /// Sum of line taxable amounts — after discount and loyalty, before GST.
  final double taxableAmount;

  final double totalGst;
  final double cgstAmount;
  final double sgstAmount;

  /// Currency value of loyalty points actually applied (clamped to the bill).
  final double loyaltyRedemption;

  /// Rounding adjustment applied to reach [grandTotal]; may be negative.
  final double roundOff;

  /// The amount payable. This is the ONLY number that should ever be shown as
  /// the bill total, on any screen.
  final double grandTotal;

  /// GST totals grouped by rate, keyed by PERCENT (18.0 for 18%).
  final Map<double, GstRateBreakdown> gstBreakdown;

  final List<RetailBillLine> lines;

  /// Tax mode this bill was computed under — persist it so a reprint months
  /// later renders the same way even if the store toggles the setting.
  final bool isTaxInclusive;

  const RetailBill({
    required this.itemTotal,
    required this.discountAmount,
    required this.taxableAmount,
    required this.totalGst,
    required this.cgstAmount,
    required this.sgstAmount,
    required this.loyaltyRedemption,
    required this.roundOff,
    required this.grandTotal,
    required this.gstBreakdown,
    required this.lines,
    required this.isTaxInclusive,
  });

  /// Lines whose GST rate the discounts moved (GST by price).
  List<RetailBillLine> get priceGstAdjustedLines =>
      lines.where((l) => l.isPriceGstAdjusted).toList();

  /// Total quantity across all lines.
  double get totalItems => lines.fold(0.0, (s, l) => s + l.item.qty);

  /// Sum of the per-line discounts, i.e. the part of [discountAmount] that
  /// belonged to individual lines rather than the order.
  ///
  /// A getter folding over [lines] on purpose: it is then BY CONSTRUCTION the sum
  /// of the very figures that get persisted and printed per line, so the
  /// receipt's "Item Discounts" row can never disagree with its own sub-rows.
  double get lineDiscountTotal =>
      lines.fold(0.0, (s, l) => s + l.lineDiscountAmount);

  /// The order-level remainder: what [discountAmount] holds beyond the per-line
  /// discounts. Clamped at zero — the per-line and total figures are rounded
  /// independently, so the residual can land a paisa negative.
  double get billDiscountRemainder {
    final remainder = discountAmount - lineDiscountTotal;
    return remainder > 0 ? remainder : 0;
  }

  static const RetailBill empty = RetailBill(
    itemTotal: 0,
    discountAmount: 0,
    taxableAmount: 0,
    totalGst: 0,
    cgstAmount: 0,
    sgstAmount: 0,
    loyaltyRedemption: 0,
    roundOff: 0,
    grandTotal: 0,
    gstBreakdown: {},
    lines: [],
    isTaxInclusive: false,
  );
}

/// The single source of truth for retail money math.
///
/// Every retail screen that CREATES a record — POS footer, cart panel, checkout
/// (including Pay Later), hold sale, restore-from-park, returns — computes via
/// this service and persists what it returns. Screens that DISPLAY a settled
/// record read the stored `SaleModel` fields instead and must never call this,
/// or a later change to a tax rate or the round-off setting would silently
/// reprice historical invoices.
///
/// Internally this delegates to [CartCalculationService], the same engine the
/// restaurant side uses, so the two verticals can never drift apart.
class RetailBillingService {
  RetailBillingService._();

  static double _r2(double v) => double.parse(v.toStringAsFixed(2));

  /// Compute a bill. Synchronous so it can be called directly from `build()`.
  ///
  /// [isTaxInclusive] must be supplied by the caller — fetch it once via
  /// [loadTaxInclusive] and hold it, rather than reading it per frame.
  static RetailBill compute({
    required List<CartItemModel> items,
    required bool isTaxInclusive,
    DiscountType discountType = DiscountType.amount,
    double discountValue = 0,
    double loyaltyRedemption = 0,
    bool? discountOnItems,
  }) {
    if (items.isEmpty) return RetailBill.empty;

    CartCalculationService run(List<double> ratesPercent) =>
        CartCalculationService.fromLines(
          lines: [
            for (int i = 0; i < items.length; i++)
              CalcLine(
                price: items[i].price,
                quantity: items[i].qty,
                // Per-line discount, already resolved to currency on the cart
                // row. The engine caps it at the line.
                lineDiscount: items[i].lineDiscountAmount ?? 0,
                // CartItemModel.gstRate is a PERCENT (18); the engine expects a
                // FRACTION (0.18). Getting this wrong is a 100x error.
                taxRate: ratesPercent[i] / 100.0,
              ),
          ],
          discountType: discountType,
          discountValue: discountValue,
          loyaltyRedemption: loyaltyRedemption,
          isTaxInclusive: isTaxInclusive,
          // Retail's money math must not depend on a restaurant toggle that is
          // commented out of the settings UI (staticswitch.dart:83) yet still
          // has a persisted key — a stale `true` would route retail down the
          // per-item branch. Default it explicitly.
          discountOnItems: discountOnItems ?? false,
          // Retail has no service or delivery charge — that is restaurant-only.
          serviceChargePercentage: 0,
          deliveryCharge: 0,
          isDeliveryOrder: false,
        );

    // Pass 1 at the lines' own rates. Pass 2 only when GST by price moves a
    // rate once the bill discount and loyalty are shared out (decisions R1–R3).
    // The shares are by net value, not tax, so pass 2 cannot move them again.
    final rates = [for (final i in items) i.gstRate ?? 0.0];
    var calc = run(rates);
    final priceGst = [for (final i in items) GstService.priceGstFor(i.productId)];
    final unitValues = List<double?>.filled(items.length, null);
    if (priceGst.any((p) => p != null)) {
      var changed = false;
      for (int i = 0; i < items.length; i++) {
        final p = priceGst[i];
        if (p == null) continue;
        final unit = _priceGstUnitValue(
            calc.lineResults[i], items[i].qty, p.pieces, isTaxInclusive);
        unitValues[i] = unit;
        final rate = p.rule.rateFor(unit, isTaxInclusive: isTaxInclusive);
        if (rate != rates[i]) {
          rates[i] = rate;
          changed = true;
        }
      }
      if (changed) calc = run(rates);
    }

    final lines = <RetailBillLine>[];
    for (int i = 0; i < items.length; i++) {
      final r = calc.lineResults[i];
      final p = priceGst[i];
      double? rateBefore;
      if (p != null) {
        final fullUnit =
            (items[i].originalPrice ?? items[i].price) / p.pieces;
        final full = p.rule.rateFor(fullUnit, isTaxInclusive: isTaxInclusive);
        if (full != rates[i]) rateBefore = full;
      }
      final gst = _r2(r.gstAmount);
      final halves = TaxSplit.halves(gst);
      lines.add(RetailBillLine(
        item: items[i],
        originalAmount: _r2(r.originalAmount),
        discountAmount: _r2(r.discountAmount),
        lineDiscountAmount: _r2(r.lineDiscountAmount),
        taxableAmount: _r2(r.taxableAmount),
        gstAmount: gst,
        cgstAmount: halves.cgst,
        sgstAmount: halves.sgst,
        gstRatePercent: _r2(r.taxRate * 100.0),
        priceGstRateBefore: rateBefore,
        priceGstUnitValue: unitValues[i] == null ? null : _r2(unitValues[i]!),
      ));
    }

    final totalGst = _r2(calc.totalGST);
    final totalHalves = TaxSplit.halves(totalGst);

    return RetailBill(
      itemTotal: _r2(calc.itemTotal),
      discountAmount: _r2(calc.discountAmount),
      taxableAmount: _r2(calc.taxableAmount),
      totalGst: totalGst,
      cgstAmount: totalHalves.cgst,
      sgstAmount: totalHalves.sgst,
      loyaltyRedemption: _r2(calc.loyaltyRedemptionAmount),
      roundOff: _r2(calc.roundOffAmount),
      grandTotal: _r2(calc.grandTotal),
      gstBreakdown: _breakdown(lines),
      lines: List.unmodifiable(lines),
      isTaxInclusive: isTaxInclusive,
    );
  }

  /// One pair/piece's value after every discount and loyalty: the pre-tax
  /// base when prices exclude tax, the amount paid when they include it (then
  /// compared with the limit plus low-rate tax, R4).
  static double _priceGstUnitValue(
    CalcLineResult r,
    double qty,
    int pieces,
    bool isTaxInclusive,
  ) {
    final value = isTaxInclusive ? r.taxableAmount + r.gstAmount : r.taxableAmount;
    final units = qty * pieces;
    return units > 0 ? value / units : value;
  }

  /// Points a customer can redeem on [billBefore] (the bill WITHOUT
  /// redemption), 1 point = 1 unit.
  ///
  /// The engine applies points to what they can reduce: the pre-tax base in
  /// exclusive mode (GST then falls with it), the gross in inclusive mode.
  /// Capping against the grand total including tax let a customer redeem
  /// points the engine then ignored (R8) — ₹100 + 18% with 118 points took
  /// all 118 for ₹100 of value.
  static int redeemablePoints({
    required RetailBill billBefore,
    required int available,
  }) {
    final reducible = billBefore.isTaxInclusive
        ? billBefore.taxableAmount + billBefore.totalGst
        : billBefore.taxableAmount;
    final cap = reducible > 0 ? reducible.floor() : 0;
    return available.clamp(0, cap).toInt();
  }

  /// Retail's tax-inclusive flag. Retail stores this under its own
  /// SharedPreferences key via [GstService], separate from the restaurant
  /// `AppSettings` toggle — so it must be passed to [compute] explicitly rather
  /// than letting the engine fall back to the restaurant setting.
  static Future<bool> loadTaxInclusive() => gstService.isTaxInclusiveMode();

  /// Convenience wrapper that resolves the tax mode itself.
  static Future<RetailBill> computeAsync({
    required List<CartItemModel> items,
    DiscountType discountType = DiscountType.amount,
    double discountValue = 0,
    double loyaltyRedemption = 0,
    bool? discountOnItems,
  }) async {
    return compute(
      items: items,
      isTaxInclusive: await loadTaxInclusive(),
      discountType: discountType,
      discountValue: discountValue,
      loyaltyRedemption: loyaltyRedemption,
      // Retail's money math must not depend on a restaurant toggle that is
      // commented out of the settings UI (staticswitch.dart:83) yet still has a
      // persisted key — a stale `true` would route retail down the per-item
      // branch. Default it explicitly.
      discountOnItems: discountOnItems ?? false,
    );
  }

  /// Per-rate rows. Each rate's GST is summed first and split ONCE, so its
  /// CGST + SGST equals its GST and the halves differ by at most a paisa —
  /// summing every line's halves piled each line's odd paisa onto CGST.
  static Map<double, GstRateBreakdown> _breakdown(List<RetailBillLine> lines) {
    final taxable = <double, double>{};
    final gst = <double, double>{};
    for (final l in lines) {
      final rate = l.gstRatePercent;
      taxable[rate] = (taxable[rate] ?? 0) + l.taxableAmount;
      gst[rate] = (gst[rate] ?? 0) + l.gstAmount;
    }
    return {
      for (final rate in gst.keys)
        rate: () {
          final total = double.parse(gst[rate]!.toStringAsFixed(2));
          final halves = TaxSplit.halves(total);
          return GstRateBreakdown(
            gstRate: rate,
            taxableAmount: taxable[rate]!,
            cgstAmount: halves.cgst,
            sgstAmount: halves.sgst,
            totalGstAmount: total,
          );
        }(),
    };
  }
}
