import '../../../util/common/tax_split.dart';

/// One row of the bill's "Tax Summary" — a tax rate with its taxable base and GST.
class TaxRateLine {
  final double ratePercent; // e.g. 5, 18
  final double taxable; // base the GST is charged on (after discount)
  final double gst; // GST amount for this rate

  const TaxRateLine({
    required this.ratePercent,
    required this.taxable,
    required this.gst,
  });
}

/// One row of an HSN-wise tax table: a code at one rate, with its share of
/// that rate's taxable base and GST. [cgst]/[sgst] are the paisa-safe halves.
class HsnTaxLine {
  final String hsn; // '' when the item has no HSN code
  final double ratePercent;
  final double taxable;
  final double gst;

  const HsnTaxLine({
    required this.hsn,
    required this.ratePercent,
    required this.taxable,
    required this.gst,
  });

  double get cgst => TaxSplit.halves(gst).cgst;
  double get sgst => TaxSplit.halves(gst).sgst;
}

/// One [TaxRateLine] printed as its two components (CGST + SGST), each charged
/// at half the rate on the SAME taxable base.
///
/// The amounts are [TaxSplit.halves] of the rate's own GST — the owner-approved
/// display rule (2026-11-18): ₹25.85 prints as 12.93 + 12.92, so the two rows
/// always add back to the GST charged and the Round Off line is untouched.
class TaxComponentLine {
  final double ratePercent; // combined, e.g. 5
  final double taxable;
  final String firstLabel; // "CGST (2.5%)"
  final String secondLabel; // "SGST (2.5%)"
  final double first;
  final double second;

  const TaxComponentLine({
    required this.ratePercent,
    required this.taxable,
    required this.firstLabel,
    required this.secondLabel,
    required this.first,
    required this.second,
  });

  double get gst => first + second;
}

/// Builds the per-rate tax summary for a bill.
///
/// Two kinds of discount reach a bill and they must be spread differently:
///
///  * a **line discount** belongs to one item, so it comes off that item's own
///    rate bucket and nothing else;
///  * a **bill discount** belongs to the whole order, so it is inherently
///    uniform and spreads proportionally over whatever is left.
///
/// Line discounts first, then the bill discount on the remainder — matching
/// `cart_calculation_service.dart` (discount before tax) and how a shop explains
/// it ("40% off this shirt, then 10% off the bill"). Computed purely from
/// receipt data, so it works for first-prints and re-prints alike.
class TaxBreakdown {
  /// Per-rate summary for a bill whose discount is entirely order-level.
  ///
  /// [items] = each line's gross (price*qty) + its tax rate (%).
  /// [billDiscount] = the order's total discount amount.
  ///
  /// A thin adapter over [computeWithLineDiscounts] with every line discount at
  /// zero, so this signature — and therefore both existing receipt callers —
  /// stay exactly as they were.
  static List<TaxRateLine> compute({
    required List<({double gross, double ratePercent})> items,
    required double billDiscount,
    required bool isTaxInclusive,
    double? reconcileToGst,
  }) {
    return computeWithLineDiscounts(
      items: items
          .map((it) => (
                gross: it.gross,
                lineDiscount: 0.0,
                ratePercent: it.ratePercent,
              ))
          .toList(),
      billDiscount: billDiscount,
      isTaxInclusive: isTaxInclusive,
      reconcileToGst: reconcileToGst,
    );
  }

  /// Per-rate summary where each line may carry its OWN discount.
  ///
  /// [items] = per line: gross (price*qty), that line's own discount, its rate.
  /// [billDiscount] = order-level discount ONLY. Anything already accounted for
  /// in a line's [lineDiscount] must not be repeated here, or it is deducted
  /// twice.
  /// [reconcileToGst] = the order's authoritative total GST (`sale.taxAmount`).
  /// When provided, the per-rate GST is scaled so the lines sum EXACTLY to it,
  /// while each taxable is PRESERVED (it is the real per-rate base, and matches
  /// the amounts printed on the item lines).
  /// Returns rates ascending; 0% rates are dropped from the summary table.
  ///
  /// A line discount larger than its line is capped at the line — it can never
  /// bleed onto another rate.
  static List<TaxRateLine> computeWithLineDiscounts({
    required List<({double gross, double lineDiscount, double ratePercent})>
        items,
    required double billDiscount,
    required bool isTaxInclusive,
    double? reconcileToGst,
  }) {
    final totalGross = items.fold<double>(0, (s, it) => s + it.gross);
    if (totalGross <= 0) return const [];

    // STEP 1 — each line's own discount comes off its own rate bucket.
    final netByRate = <double, double>{};
    double totalNet = 0;
    for (final it in items) {
      // Capped at the line, and a zero discount leaves `gross` untouched
      // (including a negative gross) so the discount-free path is unchanged.
      final wanted = it.lineDiscount > 0 ? it.lineDiscount : 0.0;
      final capped = wanted > it.gross ? (it.gross > 0 ? it.gross : 0.0) : wanted;
      final net = it.gross - capped;

      netByRate[it.ratePercent] = (netByRate[it.ratePercent] ?? 0) + net;
      totalNet += net;
    }

    // STEP 2 — the order-level remainder is uniform by nature, so it spreads
    // proportionally across what the line discounts left behind.
    final afterBillDiscount =
        (totalNet - billDiscount).clamp(0, double.infinity).toDouble();
    // Guard the division: line discounts can legitimately take the whole bill
    // to zero, which must yield zeroed rows rather than NaN.
    final factor = totalNet > 0 ? afterBillDiscount / totalNet : 0.0;

    var lines = <TaxRateLine>[];
    final rates = netByRate.keys.toList()..sort();
    for (final rate in rates) {
      if (rate <= 0) continue; // 0% items don't appear in the summary
      final rateShare = netByRate[rate]! * factor;
      final double taxable;
      final double gst;
      if (isTaxInclusive) {
        taxable = rateShare / (1 + rate / 100);
        gst = rateShare - taxable;
      } else {
        taxable = rateShare;
        gst = taxable * (rate / 100);
      }
      lines.add(TaxRateLine(
          ratePercent: rate, taxable: _round2(taxable), gst: _round2(gst)));
    }

    // Reconcile the GST split to the authoritative total so the printed lines
    // always sum to the order's GST. Each line's taxable is PRESERVED (it is the
    // real per-rate base = the amount shown on the item line); only the GST is
    // scaled, so `Σ taxable = Sub Total` and `Σ gst = Total GST` both hold and
    // the taxable column matches the line amounts exactly.
    if (reconcileToGst != null && reconcileToGst > 0.009 && lines.isNotEmpty) {
      final rawSum = lines.fold<double>(0, (s, l) => s + l.gst);
      if (rawSum > 0.009) {
        final f = reconcileToGst / rawSum;
        lines = [
          for (final l in lines)
            TaxRateLine(
              ratePercent: l.ratePercent,
              gst: _round2(l.gst * f),
              taxable: l.taxable, // preserve the real base; only GST is reconciled
            )
        ];
        // Push any rounding residual onto the largest line so they sum exactly.
        final residual =
            _round2(reconcileToGst - lines.fold<double>(0, (s, l) => s + l.gst));
        if (residual.abs() >= 0.01) {
          var bi = 0;
          for (var i = 1; i < lines.length; i++) {
            if (lines[i].gst > lines[bi].gst) bi = i;
          }
          final b = lines[bi];
          lines[bi] = TaxRateLine(
            ratePercent: b.ratePercent,
            gst: _round2(b.gst + residual),
            taxable: b.taxable, // keep the base; residual only adjusts GST
          );
        }
      }
    }
    return lines;
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;

  /// [lines] as component rows for a tax that splits in two ([names] comes from
  /// `TaxLabelRule.components`). Presentation only: totals are not recomputed,
  /// so each pair sums to its line's GST and all pairs sum to the bill's.
  static List<TaxComponentLine> splitComponents(
    List<TaxRateLine> lines, {
    required ({String first, String second}) names,
  }) {
    return [
      for (final l in lines)
        () {
          final halves = TaxSplit.halves(l.gst);
          final rate = formatRatePercent(l.ratePercent / 2);
          return TaxComponentLine(
            ratePercent: l.ratePercent,
            taxable: l.taxable,
            firstLabel: '${names.first} ($rate%)',
            secondLabel: '${names.second} ($rate%)',
            first: halves.cgst,
            second: halves.sgst,
          );
        }(),
    ];
  }

  /// [rateLines] re-cut by HSN code for an HSN-wise tax table.
  ///
  /// Each rate's already-reconciled taxable and GST are shared among the HSN
  /// codes sold at that rate, in proportion to their net amount (after line
  /// discount). The last code at a rate takes the rounding remainder, so every
  /// rate still totals exactly what the rate-wise table would print — the bill's
  /// Total Tax cannot move. A blank code is kept as '' (print it as "-").
  static List<HsnTaxLine> splitByHsn(
    List<TaxRateLine> rateLines,
    List<({String hsn, double ratePercent, double net})> items,
  ) {
    final out = <HsnTaxLine>[];
    for (final line in rateLines) {
      final netByHsn = <String, double>{};
      for (final it in items) {
        if (it.ratePercent != line.ratePercent) continue;
        final code = it.hsn.trim();
        netByHsn[code] = (netByHsn[code] ?? 0) + it.net;
      }
      final totalNet = netByHsn.values.fold<double>(0, (a, b) => a + b);
      final codes = netByHsn.keys.toList()
        ..sort((a, b) => a.isEmpty != b.isEmpty
            ? (a.isEmpty ? 1 : -1)
            : a.compareTo(b));
      if (codes.isEmpty || totalNet <= 0) {
        out.add(HsnTaxLine(
            hsn: '', ratePercent: line.ratePercent,
            taxable: line.taxable, gst: line.gst));
        continue;
      }
      var taxableLeft = line.taxable, gstLeft = line.gst;
      for (var i = 0; i < codes.length; i++) {
        final last = i == codes.length - 1;
        final share = netByHsn[codes[i]]! / totalNet;
        final taxable = last ? _round2(taxableLeft) : _round2(line.taxable * share);
        final gst = last ? _round2(gstLeft) : _round2(line.gst * share);
        taxableLeft -= taxable;
        gstLeft -= gst;
        out.add(HsnTaxLine(
            hsn: codes[i], ratePercent: line.ratePercent,
            taxable: taxable, gst: gst));
      }
    }
    return out;
  }

  /// A rate for a label with no trailing zeros: 5 → "5", 2.5 → "2.5",
  /// 0.125 → "0.125". Three places, because half of 0.25% is 0.125%.
  static String formatRatePercent(double percent) {
    var s = percent.toStringAsFixed(3);
    s = s.replaceFirst(RegExp(r'0+$'), '');
    return s.endsWith('.') ? s.substring(0, s.length - 1) : s;
  }

  /// Robustly derive the tax mode from the order's own totals — the stored
  /// `isTaxInclusive` flag can be null/stale and fall back to the current global
  /// setting, which may not match how THIS order was priced.
  ///
  /// Inclusive  ⇒ grand ≈ (gross − discount)            (tax already inside)
  /// Exclusive  ⇒ grand ≈ (gross − discount) + tax       (tax added on top)
  static bool isInclusiveFromTotals({
    required double grossBeforeDiscount,
    required double discount,
    required double taxAmount,
    required double grandTotal,
    double serviceCharge = 0,
    double loyaltyDiscount = 0,
    required bool fallback,
  }) {
    if (grossBeforeDiscount <= 0 || taxAmount <= 0.009) return fallback;
    final afterDiscount =
        grossBeforeDiscount - discount + serviceCharge - loyaltyDiscount;
    final inclusiveErr = (grandTotal - afterDiscount).abs();
    final exclusiveErr = (grandTotal - (afterDiscount + taxAmount)).abs();
    return inclusiveErr <= exclusiveErr;
  }
}
