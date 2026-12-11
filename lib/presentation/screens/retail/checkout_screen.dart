import 'package:billberrylite/domain/services/retail/line_discount_service.dart';
import 'package:billberrylite/domain/services/retail/checkout_customer_posting.dart';
import 'package:billberrylite/domain/services/retail/checkout_sale_lines.dart';
import 'package:billberrylite/domain/services/retail/loyalty_redemption_check.dart';
import 'package:flutter/material.dart';
import 'package:billberrylite/core/logging/logging.dart';
import 'package:billberrylite/util/restaurant/restaurant_session.dart';
import 'package:billberrylite/util/common/short_ref.dart';
import 'package:uuid/uuid.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:billberrylite/core/config/tax_label_rule.dart';
import 'package:billberrylite/core/di/service_locator.dart';
import 'package:billberrylite/core/config/tax_feature.dart';
import 'package:billberrylite/core/plan/plan_enforcement.dart';
import 'package:billberrylite/core/plan/retail_entitlement_keys.dart';
import 'package:billberrylite/data/models/common/customer_model_125.dart';
import 'package:billberrylite/data/models/retail/hive_model/sale_model_203.dart';
import 'package:billberrylite/domain/services/retail/gst_service.dart';
import 'package:billberrylite/presentation/widget/componets/common/money_scope.dart';
import 'package:billberrylite/domain/services/retail/retail_billing_service.dart';
import 'package:billberrylite/domain/services/retail/retail_checkout_commit.dart';
import 'package:billberrylite/domain/services/retail/store_settings_service.dart';
import 'package:billberrylite/presentation/screens/retail/customer_selection_screen.dart';
import 'package:billberrylite/presentation/widget/componets/common/split_payment_widget.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:billberrylite/presentation/widget/componets/common/app_dialog.dart';
import 'package:billberrylite/presentation/widget/componets/common/app_empty_state.dart';
import 'package:billberrylite/presentation/widget/componets/common/app_text_field.dart';
import 'package:billberrylite/presentation/widget/componets/common/primary_app_bar.dart';
import 'package:billberrylite/util/color.dart';
import 'package:billberrylite/util/common/app_responsive.dart';
import 'package:billberrylite/util/common/currency_helper.dart';
import 'package:billberrylite/util/common/decimal_settings.dart';
import 'package:billberrylite/util/common/loyalty_points.dart';
import 'package:billberrylite/domain/services/restaurant/notification_service.dart';

import '../../../data/models/retail/hive_model/sale_item_model_204.dart';
import 'package:billberrylite/core/plan/plan_guard.dart';

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

// Values in this file that stay STATIC on purpose:
//
// * `circular(10)` on the Pay Later / Complete Payment buttons — the house
//   "rectangular buttons, radius 10" rule. Panels use smallBorderRadius.
// * The 20x20 spinner inside the pay button — an affordance sized to the
//   button's label, not to a breakpoint.
// * Gaps below 8 (`SizedBox` 2/4/6, `only(right: 6)`, `vertical: 6`,
//   `right: 4`) — smallSpacing starts at 8, so snapping would double them.
// * `circular(6)` badges and the `width: 1` divider — decorative hairlines.
class _CheckoutScreenState extends State<CheckoutScreen> {
  final TextEditingController _discountController = TextEditingController(
    text: '0',
  );

  // PRESENTATION ONLY. The bill's tax figures — including the cgst/sgst halves
  // on every line — are computed and stored exactly as before in every country.
  // These decide what the tax is CALLED here, and whether the two halves may be
  // shown: they are an Indian intra-state concept and mean nothing under VAT or
  // US sales tax.
  late final String _taxName = TaxLabelRule.name;
  late final bool _splitsTax = TaxLabelRule.splitsIntoComponents;
  late final ({String first, String second})? _taxComponents =
      TaxLabelRule.components;
  bool _isProcessing = false;

  /// The sale already written for this cart, from the moment
  /// `addSaleWithItems` succeeds until the cart is cleared. While set, both
  /// complete buttons FINISH this sale (stock, cart, receipt) instead of
  /// minting a new invoice — a retry after a mid-way failure used to record
  /// the sale twice and deduct its stock twice.
  SaleModel? _committedSale;
  List<SaleItemModel> _committedItems = const [];
  bool _committedIsCredit = false;

  /// The committed sale's persisted work (BLK-13B): customer steps, stock,
  /// cart — each exactly once, finished by a retry, by leaving the screen,
  /// or by startup recovery after a crash.
  RetailCheckoutEntry? _committedEntry;

  /// Set synchronously by the first tap, before any await (SALE-1): a second
  /// tap arriving while the first is still checking stock or limits returns
  /// at once instead of creating a second sale.
  bool _submitting = false;

  // Split payment state
  List<PaymentEntry> _paymentEntries = [];
  double _totalPaid = 0;
  double _changeReturn = 0;
  bool _isPaymentValid = false;

  // Credit/Pay Later state
  bool _isCreditSale = false;

  /// Why a discount was given. Retail-specific wording — restaurant's list is
  /// about customer relationships, which doesn't fit a counter sale.
  static const List<String> _discountReasons = [
    'Customer Discount',
    'Promotion',
    'Price Match',
    'Damaged Product',
    'Manual Adjustment',
    'Other',
  ];

  String _selectedDiscountReason = _discountReasons.first;
  final TextEditingController _otherReasonController = TextEditingController();

  /// Resolved reason for the ORDER-LEVEL discount.
  ///
  /// Gated on the bill-discount INPUT, not on `_bill.discountAmount` — that total
  /// now also contains per-line discounts, so a line-discount-only sale would
  /// otherwise get a bill-discount reason stamped on it explaining nothing. Line
  /// discounts carry their own `lineDiscountReason`.
  String? get _discountReason {
    if (retailCartStore.discountValue <= 0) return null;
    return _selectedDiscountReason == 'Other'
        ? _otherReasonController.text.trim()
        : _selectedDiscountReason;
  }

  /// Collect less than the bill now and put the balance on the customer's
  /// account. Requires a customer, same as a full Pay Later.
  bool _allowPartialPayment = false;

  /// Balance that would remain unpaid, given what has been tendered.
  double get _balanceDue {
    final due = _grandTotal - _totalPaid;
    return due > 0.009 ? double.parse(due.toStringAsFixed(2)) : 0;
  }

  /// Whether "Complete Payment" should be enabled.
  ///
  /// Normally the split-payment widget must cover the bill. In partial mode we
  /// only require that something was actually collected and a customer is
  /// attached to carry the balance.
  bool get _canSubmitPayment {
    if (_isProcessing) return false;
    if (!_allowPartialPayment) return _isPaymentValid;
    return _totalPaid > 0 &&
        customerStore.selectedCustomer != null &&
        // R7: amounts adding up to more than the bill are refused here too.
        !PaymentAllocation.exceedsBill(_paymentEntries, _grandTotal);
  }

  @override
  void initState() {
    super.initState();
    // Seed the field FROM the store, not the other way round. Leaving checkout
    // without paying and coming back would otherwise show an empty field while
    // the store still held the discount — the bill and the input disagreeing.
    final existing = retailCartStore.discountValue;
    _discountController.text = existing > 0 ? _trimZeros(existing) : '0';

    // From here on, keep the store in step with the field.
    _discountController.addListener(_syncDiscountToStore);
  }

  /// "10.0" reads badly in a discount box; show "10".
  static String _trimZeros(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  void _syncDiscountToStore() {
    retailCartStore.setDiscount(
      value: double.tryParse(_discountController.text) ?? 0,
    );
  }

  @override
  void dispose() {
    // Leaving with a saved-but-unfinished sale: finish its stock and clear the
    // cart in the background, so the same cart can never be checked out again
    // as a second sale. Deduction is idempotent per sale.
    final pending = _committedSale;
    final entry = _committedEntry;
    if (pending != null && entry != null) {
      () async {
        try {
          // Whatever is still pending for the saved sale — once only. If this
          // fails too, the journal entry stays for startup recovery.
          await RetailCheckoutCommit.finish(entry,
              clearCart: cartStore.clearCartAndSave);
        } catch (e, s) {
          AppLogger.error(
            module: LogModule.checkout,
            event: 'SALE_FINISH_FAILED',
            title: 'Saved sale could not be finished after leaving checkout',
            error: e,
            stack: s,
            extra: {'invoiceNo': pending.invoiceNumber, 'saleId': pending.saleId},
          );
        }
        }();
    }
    _discountController.removeListener(_syncDiscountToStore);
    _discountController.dispose();
    _otherReasonController.dispose();
    super.dispose();
  }

  void _onPaymentChanged(
    List<PaymentEntry> payments,
    double totalPaid,
    double change,
  ) {
    setState(() {
      _paymentEntries = payments;
      _totalPaid = totalPaid;
      _changeReturn = change;
    });
  }

  void _onValidationChanged(bool isValid) {
    setState(() {
      _isPaymentValid = isValid;
    });
  }

  /// The single source of truth for every figure on this screen: totals, tax,
  /// round-off, and each line's share of the discount.
  ///
  /// Derived in the store (a MobX `@computed`, so it is memoised and shared
  /// with the POS screen) — this screen only renders it.
  RetailBill get _bill => retailCartStore.bill;

  double get _subtotal => _bill.itemTotal;
  double get _discountAmount => _bill.discountAmount;

  /// The part of [_discountAmount] that came from individual lines, and the
  /// order-level remainder. Read straight off the bill (which folds over its own
  /// lines) so these can never disagree with the per-line figures the cart shows
  /// or the receipt prints.
  double get _lineDiscountTotal => _bill.lineDiscountTotal;
  double get _billDiscountRemainder => _bill.billDiscountRemainder;
  double get _totalTaxableAmount => _bill.taxableAmount;
  double get _totalGstAmount => _bill.totalGst;
  double get _totalCgstAmount => _bill.cgstAmount;
  double get _totalSgstAmount => _bill.sgstAmount;
  double get _grandTotal => _bill.grandTotal;

  // ==================== TAX PRESENTATION ====================
  // Inclusive and exclusive pricing need different wording for the SAME rows.
  // Under exclusive the tax is added to reach the total; under inclusive it was
  // always inside the item price, so a "+" reads as a second charge.

  /// "+ " on an exclusive bill, nothing on an inclusive one.
  String get _taxSign => _bill.isTaxInclusive ? '' : '+ ';

  /// Label for the combined tax row.
  String get _taxLabel {
    final base = _splitsTax ? 'Total $_taxName' : _taxName;
    return _bill.isTaxInclusive ? '$base (included)' : base;
  }

  /// Whether the taxable base is worth a row of its own — only when it differs
  /// from the Item Total the customer can already see.
  bool get _showTaxableRow => (_subtotal - _totalTaxableAmount).abs() > 0.009;

  /// Process a Credit/Pay Later sale
  /// Plan gate — blocks a NEW bill once the per-day cap is reached. Counts
  /// today's completed sales. No-op until a retail manifest is present, and
  /// `0/absent = unlimited` (see PlanEnforce). Mirrors restaurant's per-day cap
  /// enforced at the order entrance (customerdetails.dart).
  Future<bool> _withinDailyBillCap() async {
    final billsToday = (await saleStore.getTodaySales()).length;
    if (PlanEnforce.withinLimit(RetailEntKeys.billingPerDayMax, billsToday)) {
      return true;
    }
    final max = PlanEnforce.limit(RetailEntKeys.billingPerDayMax);
    if (mounted) {
      NotificationService.instance.showError(
        'Daily bill limit reached${max != null ? ' (max $max)' : ''}. Upgrade your plan to bill more today.',
      );
    }
    return false;
  }

  /// Runs [body] for the first tap only; later taps return at once until it
  /// has finished (SALE-1).
  Future<void> _oneAtATime(Future<void> Function() body) async {
    if (_submitting) return;
    _submitting = true;
    try {
      await body();
    } finally {
      _submitting = false;
    }
  }

  Future<void> _processCreditSale() => _oneAtATime(_runCreditSale);

  Future<void> _runCreditSale() async {
    if (_isProcessing) return;
    if (_committedSale != null) return _resumeCommittedSale();

    // Plan gate — daily bill cap (a credit sale is still a bill).
    if (!await _withinDailyBillCap()) return;
    if (!await _hasStockForCheckout()) return;
    if (!await _loyaltyRedemptionStillValid()) return;

    // Require customer for credit sales
    if (customerStore.selectedCustomer == null) {
      NotificationService.instance.showError(
        'Customer is required for Pay Later sales',
      );
      return;
    }

    AppLogger.step('Pay Later sale pressed');
    // Check credit limit
    final customerId = customerStore.selectedCustomer!.customerId;
    final canCredit = await customerStore.canMakeCreditPurchase(
      customerId,
      _grandTotal,
    );
    if (!canCredit) {
      final availableCredit = await customerStore.getAvailableCredit(
        customerId,
      );
      if (mounted) {
        final symbol = CurrencyHelper.currentSymbol;
        final precision = DecimalSettings.precision;
        final formattedCredit = availableCredit.toStringAsFixed(precision);
        NotificationService.instance.showError(
          'Credit limit exceeded. Available credit: $symbol$formattedCredit',
        );
      }
      return;
    }

    // Confirm credit sale
    final symbol = CurrencyHelper.currentSymbol;
    final precision = DecimalSettings.precision;
    final formattedTotal = _grandTotal.toStringAsFixed(precision);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AppDialogShell(
        title: 'Confirm Pay Later',
        subtitle: 'Settle this bill against the customer\'s account',
        icon: Icons.schedule_rounded,
        accent: AppColors.warning,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _payLaterRow(
              dialogContext,
              'Customer',
              customerStore.selectedCustomer!.name ?? 'Unnamed',
            ),
            _payLaterRow(
              dialogContext,
              'Amount',
              '$symbol$formattedTotal',
              emphasise: true,
            ),
            SizedBox(height: AppResponsive.mediumSpacing(context)),
            Container(
              padding: EdgeInsets.all(AppResponsive.mediumSpacing(context)),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(
                  AppResponsive.smallBorderRadius(context),
                ),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: AppResponsive.smallIconSize(context),
                    color: AppColors.warning,
                  ),
                  SizedBox(width: AppResponsive.smallSpacing(context)),
                  Expanded(
                    child: Text(
                      'This creates a credit sale. The amount is added to the '
                      'customer\'s outstanding balance.',
                      style: GoogleFonts.poppins(
                        fontSize: AppResponsive.captionFontSize(dialogContext),
                        color: AppColors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          appDialogCancelButton(dialogContext),
          SizedBox(width: AppResponsive.mediumSpacing(context)),
          appDialogPrimaryButton(
            label: 'Pay Later',
            color: AppColors.warning,
            onPressed: () => Navigator.pop(dialogContext, true),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() {
      _isProcessing = true;
      _isCreditSale = true;
    });

    try {
      // The key is a UUID and stays one — every foreign key points at it. The
      // invoice number is a separate, customer-facing label.
      final saleId = const Uuid().v4();
      final invoiceNumber = await saleStore.nextInvoiceNumber();

      // Same rule as the paid path: one bill snapshot drives the record, the
      // lines and the credit balance.
      final bill = _bill;

      // Create credit sale record
      final sale = SaleModel.createCreditSale(
        saleId: saleId,
        invoiceNumber: invoiceNumber,
        customerId: customerId,
        totalItems: bill.totalItems,
        subtotal: bill.itemTotal,
        discountAmount: bill.discountAmount,
        totalTaxableAmount: bill.taxableAmount,
        totalGstAmount: bill.totalGst,
        grandTotal: bill.grandTotal,
        discountType: retailCartStore.discountType.name,
        discountValue: retailCartStore.discountValue,
        discountReason: _discountReason,
        // How much of discountAmount came from individual lines. Lets a reprint
        // split "Item Discounts" from "Bill Discount" without re-deriving.
        lineDiscountTotal: bill.lineDiscountTotal,
        // R8: the points the bill actually applied, never the request.
        loyaltyPointsUsed: bill.loyaltyRedemption.floor(),
        roundOff: bill.roundOff,
        isTaxInclusive: bill.isTaxInclusive,
        taxEnabled: TaxFeature.enabled,
        storeGstNumber: await StoreSettingsService().gstNumberSnapshot(),
        // Stamp the open shift so the Shift Report and Staff Performance can
        // attribute this sale directly instead of inferring from its timestamp.
        shiftId: RestaurantSession.currentShiftId,
      );

      // The customer's credit balance and points move only AFTER the sale is
      // saved (BLK-13), in _finishCommittedSale — a failed save used to leave
      // them already moved, and the retry moved them again.
      final posting = CheckoutCustomerPosting.creditSale(
        customerId: customerId,
        grandTotal: bill.grandTotal,
        // R8: deduct the points the bill applied, never more.
        pointsRedeemed: bill.loyaltyRedemption.floor(),
      );

      // The work is journaled BEFORE the sale is written (BLK-13B), then the
      // sale is saved. From here on the sale EXISTS: anything that fails
      // below is finished by a retry or by recovery, never re-created.
      final saleItems = await _buildSaleItems(saleId, bill);
      final entry = await RetailCheckoutCommit.begin(
        saleId: saleId,
        invoiceNumber: invoiceNumber,
        tabId: cartStore.activeTabId,
        lines: cartStore.items.toList(),
        posting: posting,
      );
      await RetailCheckoutCommit.saveSale(entry, sale, saleItems);
      _committedSale = sale;
      _committedItems = saleItems;
      _committedIsCredit = true;
      _committedEntry = entry;

      await _finishCommittedSale();
    } catch (e, s) {
      _logSaleFailure(e, s, credit: true);
      if (mounted) {
        NotificationService.instance.showError(
          _committedSale != null
              ? _unfinishedSaleMessage(e)
              : 'Error processing credit sale: $e',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _isCreditSale = false;
        });
      }
    }
  }

  /// One label/value line of the Pay Later confirmation — same shape the
  /// Settings day-info dialog uses, so confirmations read alike.
  Widget _payLaterRow(
    BuildContext context,
    String label,
    String value, {
    bool emphasise = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: AppResponsive.smallSpacing(context)),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: AppResponsive.smallFontSize(context),
              color: AppColors.textSecondary,
            ),
          ),
          SizedBox(width: AppResponsive.largeSpacing(context)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                fontSize: emphasise
                    ? AppResponsive.subheadingFontSize(context)
                    : AppResponsive.bodyFontSize(context),
                fontWeight: FontWeight.w600,
                color: emphasise ? AppColors.warning : AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Sale lines from the shared helper — the same code the debug test-data
  /// generator uses, so the two can never drift.
  Future<List<SaleItemModel>> _buildSaleItems(
    String saleId,
    RetailBill bill,
  ) =>
      CheckoutSaleLines.build(saleId, bill);

  /// Everything after a sale is saved: stock, cart, receipt. Shared by both
  /// paths and by a retry, so it must be safe to run again for the same sale —
  /// the deduction is idempotent per [SaleModel.saleId], and nothing here
  /// writes a sale or touches the customer.
  Future<void> _finishCommittedSale() async {
    final sale = _committedSale!;
    // Store customer before clearing
    final customer = customerStore.selectedCustomer;

    // The customer's account, the stock and the cart — each step already done
    // by an earlier try is skipped, so a retry never charges credit or points
    // twice nor deducts twice.
    await RetailCheckoutCommit.finish(_committedEntry!,
        clearCart: cartStore.clearCartAndSave);

    final saleItems = _committedItems;
    final isCredit = _committedIsCredit;
    _committedSale = null;
    _committedItems = const [];
    _committedIsCredit = false;
    _committedEntry = null;

    if (isCredit) creditStore.loadData();

    if (mounted) {
      if (isCredit) {
        await _showCreditSuccessDialog(sale: sale, customer: customer!);
      } else {
        await _showSuccessDialog(
          sale: sale,
          saleItems: saleItems,
          customer: customer,
        );
      }
    }

    // Closing the dialog only closed the DIALOG — the cart was cleared above,
    // so the user was left on an empty Checkout. Hand control back to the POS,
    // which already awaits `true` to toast the success.
    if (mounted) Navigator.of(context).pop(true);
  }

  /// Logs a failed checkout: before the sale was saved (nothing written) or
  /// after it (saved but not finished; a retry or startup recovery finishes it).
  void _logSaleFailure(Object e, StackTrace s, {required bool credit}) {
    final saved = _committedSale;
    AppLogger.error(
      module: LogModule.checkout,
      event: saved != null
          ? 'SALE_FINISH_FAILED'
          : (credit ? 'CREDIT_SALE_SAVE_FAILED' : 'SALE_SAVE_FAILED'),
      title: saved != null
          ? 'Sale was saved but could not be finished'
          : (credit
              ? 'Credit sale could not be saved'
              : 'Sale could not be saved'),
      error: e,
      stack: s,
      extra: {
        if (saved != null) 'invoiceNo': saved.invoiceNumber,
        if (saved != null) 'saleId': saved.saleId,
        'amount': saved?.grandTotal ?? _bill.grandTotal,
        'count': cartStore.items.length,
      },
    );
  }

  /// Either button pressed again after a failure that happened AFTER the sale
  /// was saved: finish that sale, never create another.
  Future<void> _resumeCommittedSale() async {
    setState(() => _isProcessing = true);
    try {
      AppLogger.step('Retry finishing saved sale');
      await _finishCommittedSale();
    } catch (e, s) {
      _logSaleFailure(e, s, credit: _committedIsCredit);
      if (mounted) {
        NotificationService.instance.showError(_unfinishedSaleMessage(e));
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  /// R6: a partial payment puts the unpaid balance on the customer's account,
  /// so it obeys the same credit limit as Pay Later — before anything is
  /// written or an invoice number is taken.
  Future<bool> _balanceWithinCreditLimit() async {
    final customer = customerStore.selectedCustomer;
    final balance = _balanceDue;
    if (!_allowPartialPayment || customer == null || balance <= 0) return true;
    if (await customerStore.canMakeCreditPurchase(customer.customerId, balance)) {
      return true;
    }
    final available = await customerStore.getAvailableCredit(customer.customerId);
    if (mounted) {
      NotificationService.instance.showError(
        'Credit limit exceeded. Available credit: '
        '${CurrencyHelper.currentSymbol}'
        '${available.toStringAsFixed(DecimalSettings.precision)}',
      );
    }
    return false;
  }

  /// Last stock check before a sale is written — see
  /// `CartStore.checkoutShortfalls`. Runs before an invoice number is minted,
  /// so a refused cart burns nothing.
  Future<bool> _hasStockForCheckout() async {
    final shortfalls = await cartStore.checkoutShortfalls();
    if (shortfalls.isEmpty) return true;
    if (mounted) {
      await showAppErrorDialog(
        context: context,
        title: 'Not enough stock',
        errors: shortfalls,
        message: 'Another open bill may have sold these since they were added. '
            'Reduce the quantities, then check out.',
        icon: Icons.inventory_2_outlined,
      );
    }
    return false;
  }

  /// LOY-1: the points this bill applies must belong to the customer on it,
  /// who must still hold them (read from storage, not the picked copy). Runs
  /// before an invoice number is minted. A refused redemption is removed so
  /// the cashier sees the corrected total before taking payment again.
  Future<bool> _loyaltyRedemptionStillValid() async {
    final problem = await LoyaltyRedemptionCheck.atCommit(
      points: _bill.loyaltyRedemption.floor(),
      customerId: customerStore.selectedCustomer?.customerId,
      lookup: customerStore.getCustomerById,
    );
    if (problem == null) return true;
    retailCartStore.setLoyaltyRedemption(0);
    if (mounted) {
      NotificationService.instance.showError(
        '$problem The points were removed from this bill — check the total '
        'and payment, then try again.',
      );
    }
    return false;
  }

  String _unfinishedSaleMessage(Object e) =>
      'Sale ${_committedSale!.invoiceNumber} is saved, but finishing it '
      'failed: $e. Tap again to finish it — it will not be recorded twice.';

  Future<void> _processCheckout() => _oneAtATime(_runCheckout);

  Future<void> _runCheckout() async {
    if (_isProcessing) return;
    if (_committedSale != null) return _resumeCommittedSale();

    // Plan gate — daily bill cap, checked before we start processing.
    if (!await _withinDailyBillCap()) return;
    if (!await _hasStockForCheckout()) return;
    if (!await _loyaltyRedemptionStillValid()) return;
    if (!await _balanceWithinCreditLimit()) return;

    AppLogger.step('Complete sale pressed');
    setState(() {
      _isProcessing = true;
    });

    try {
      // The key stays a UUID — sale lines, credit payments, returns and the
      // cash drawer all point at it. The invoice number is the customer-facing
      // label beside it, minted here at SUBMIT so an abandoned checkout never
      // burns a number out of the series.
      final saleId = const Uuid().v4();
      final invoiceNumber = await saleStore.nextInvoiceNumber();

      // Snapshot the bill ONCE. Everything below — the sale record, the line
      // items and the receipt — must come from this same instance, or the
      // stored figures can disagree with what the customer was shown.
      final bill = _bill;

      // Convert payment entries to list of maps for storage
      final paymentList = _paymentEntries.map((e) => e.toMap()).toList();

      // Create sale record with GST totals and split payment
      final sale = SaleModel.createWithSplitPayment(
        saleId: saleId,
        invoiceNumber: invoiceNumber,
        customerId: customerStore.selectedCustomer?.customerId,
        totalItems: bill.totalItems,
        subtotal: bill.itemTotal,
        discountAmount: bill.discountAmount,
        totalTaxableAmount: bill.taxableAmount,
        totalGstAmount: bill.totalGst,
        grandTotal: bill.grandTotal,
        paymentList: paymentList,
        totalPaid: _totalPaid,
        changeReturn: _changeReturn,
        discountType: retailCartStore.discountType.name,
        discountValue: retailCartStore.discountValue,
        discountReason: _discountReason,
        // How much of discountAmount came from individual lines. Lets a reprint
        // split "Item Discounts" from "Bill Discount" without re-deriving.
        lineDiscountTotal: bill.lineDiscountTotal,
        // R8: the points the bill actually applied, never the request.
        loyaltyPointsUsed: bill.loyaltyRedemption.floor(),
        roundOff: bill.roundOff,
        isTaxInclusive: bill.isTaxInclusive,
        taxEnabled: TaxFeature.enabled,
        storeGstNumber: await StoreSettingsService().gstNumberSnapshot(),
        // In partial mode record what was actually collected; the factory
        // derives dueAmount and flips the status to partially_paid.
        amountCollected: _allowPartialPayment ? _totalPaid : null,
        // Stamp the open shift so the Shift Report and Staff Performance can
        // attribute this sale directly instead of inferring from its timestamp.
        shiftId: RestaurantSession.currentShiftId,
      );

      // The customer's purchase data moves only AFTER the sale is saved
      // (BLK-13), in _finishCommittedSale. An unpaid balance is credit — put
      // on the customer's account so it shows up in credit reports and can be
      // collected later.
      final selected = customerStore.selectedCustomer;
      final posting = selected == null
          ? null
          : CheckoutCustomerPosting.paidSale(
              customerId: selected.customerId,
              // R8: deduct the points the bill applied, never more.
              pointsRedeemed: bill.loyaltyRedemption.floor(),
              dueAmount: sale.dueAmount,
              grandTotal: bill.grandTotal,
              pointsEarned: LoyaltyPoints.earnedFor(bill.grandTotal),
            );

      // Journal the work BEFORE the sale is written (BLK-13B), then persist
      // the header and its lines through the store.
      final saleItems = await _buildSaleItems(saleId, bill);
      final entry = await RetailCheckoutCommit.begin(
        saleId: saleId,
        invoiceNumber: invoiceNumber,
        tabId: cartStore.activeTabId,
        lines: cartStore.items.toList(),
        posting: posting,
      );
      await RetailCheckoutCommit.saveSale(entry, sale, saleItems);
      DataChecks.salePayments(
        invoiceNo: invoiceNumber,
        paymentLegs: paymentList,
        paidAmount: sale.paidAmount,
        grandTotal: sale.grandTotal ?? bill.grandTotal,
      );
      // The sale EXISTS from here: a failure below is finished by a retry.
      _committedSale = sale;
      _committedItems = saleItems;
      _committedIsCredit = false;
      _committedEntry = entry;

      await _finishCommittedSale();
    } catch (e, s) {
      _logSaleFailure(e, s, credit: false);
      if (mounted) {
        NotificationService.instance.showError(
          _committedSale != null
              ? _unfinishedSaleMessage(e)
              : 'Error processing checkout: $e',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceLight,
      appBar: buildPrimaryAppBar(
        title: 'Checkout',
        centerTitle: true,
        titleFontSize: AppResponsive.subheadingFontSize(context),
      ),
      body: AppResponsive.constrainedContent(
        context: context,
        alignment: Alignment.topCenter,
        // maxCardWidth, not maxFormWidth: this is mostly summary rows with the
        // label left and the amount right, which read fine wider — 600 left a
        // dead gap either side on a tablet.
        maxWidth: AppResponsive.maxCardWidth(context),
        child: Observer(
          builder: (context) {
            if (cartStore.itemCount == 0) {
              return const AppEmptyState(
                icon: Icons.shopping_cart_outlined,
                title: 'Cart is empty',
                message: 'Add items on the billing screen to check out.',
              );
            }

            return SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              padding: AppResponsive.padding(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Customer Section
                  _buildSectionTitle('Customer'),
                  SizedBox(height: AppResponsive.mediumSpacing(context)),
                  _buildCustomerCard(),
                  SizedBox(height: AppResponsive.mediumSpacing(context)),
                  _buildLoyaltyCard(),
                  SizedBox(height: AppResponsive.mediumSpacing(context)),

                  // Order Summary Section
                  _buildSectionTitle('Order Summary'),
                  SizedBox(height: AppResponsive.mediumSpacing(context)),
                  _buildOrderSummaryCard(),
                  SizedBox(height: AppResponsive.extraLargeSpacing(context)),

                  // Billing Details Section
                  _buildSectionTitle('Billing Details'),
                  SizedBox(height: AppResponsive.mediumSpacing(context)),
                  _buildBillingDetailsCard(),
                  SizedBox(height: AppResponsive.extraLargeSpacing(context)),

                  // Items whose GST the discount moved (GST by price)
                  _buildPriceGstNotice(),

                  // Per-rate GST slabs (hidden when tax is off or zero)
                  _buildGstBreakdownCard(),

                  // Total Summary Section
                  _buildTotalSummaryCard(),
                  SizedBox(height: AppResponsive.extraLargeSpacing(context)),

                  // Split Payment Section
                  _buildSectionTitle('Payment'),
                  SizedBox(height: AppResponsive.mediumSpacing(context)),
                  SplitPaymentWidget(
                    billTotal: _grandTotal,
                    onPaymentChanged: _onPaymentChanged,
                    onValidationChanged: _onValidationChanged,
                    // Lets the widget label the amount box as what is being
                    // taken NOW and state the shortfall instead of flagging it
                    // as an error — the shortfall is the intent here.
                    allowPartial: _allowPartialPayment,
                  ),
                  SizedBox(height: AppResponsive.mediumSpacing(context)),
                  _buildPartialPaymentCard(),
                  SizedBox(height: AppResponsive.extraLargeSpacing(context)),

                  // Payment Action Buttons
                  Row(
                    children: [
                      // Pay Later Button
                      Expanded(
                        flex: 1,
                        child: SizedBox(
                          height: AppResponsive.buttonHeight(context),
                          child: ElevatedButton.icon(
                            onPressed: _isProcessing
                                ? null
                                : _processCreditSale,
                            icon: Icon(
                              Icons.schedule,
                              size: AppResponsive.iconSize(context),
                            ),
                            label: Text(
                              'Pay Later',
                              style: GoogleFonts.poppins(
                                fontSize: AppResponsive.bodyFontSize(context),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.warning,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              elevation: 0,
                              disabledBackgroundColor: AppColors.textSecondary
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: AppResponsive.mediumSpacing(context)),
                      // Complete Payment Button
                      Expanded(
                        flex: 2,
                        child: SizedBox(
                          height: AppResponsive.buttonHeight(context),
                          child: ElevatedButton(
                            onPressed: _canSubmitPayment
                                ? _processCheckout
                                : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.success,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              elevation: 0,
                              disabledBackgroundColor: AppColors.textSecondary
                                  .withValues(alpha: 0.4),
                            ),
                            child: _isProcessing && !_isCreditSale
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : ValueListenableBuilder<String>(
                                    valueListenable:
                                        CurrencyHelper.currencyNotifier,
                                    builder: (context, currencyCode, child) {
                                      return ValueListenableBuilder<int>(
                                        valueListenable:
                                            DecimalSettings.precisionNotifier,
                                        builder: (context, precision, child) {
                                          final symbol =
                                              CurrencyHelper.currentSymbol;
                                          final formattedChange = _changeReturn
                                              .toStringAsFixed(precision);
                                          return Text(
                                            _changeReturn > 0
                                                ? 'Pay ($symbol$formattedChange change)'
                                                : 'Complete Payment',
                                            style: GoogleFonts.poppins(
                                              fontSize:
                                                  AppResponsive.bodyFontSize(
                                                    context,
                                                  ),
                                              fontWeight: FontWeight.w600,
                                            ),
                                          );
                                        },
                                      );
                                    },
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: GoogleFonts.poppins(
        fontSize: AppResponsive.subheadingFontSize(context),
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  Widget _buildOrderSummaryCard() {
    return Container(
      padding: AppResponsive.cardPadding(context),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(
          AppResponsive.smallBorderRadius(context),
        ),
        border: Border.all(color: AppColors.divider, width: 0.5),
      ),
      child: Column(
        children: [
          _buildSummaryRow(
            'Total Items',
            '${cartStore.totalItems}',
            isBold: false,
          ),
          SizedBox(height: AppResponsive.mediumSpacing(context)),
          ValueListenableBuilder<String>(
            valueListenable: CurrencyHelper.currencyNotifier,
            builder: (context, currencyCode, child) {
              return ValueListenableBuilder<int>(
                valueListenable: DecimalSettings.precisionNotifier,
                builder: (context, precision, child) {
                  final symbol = CurrencyHelper.currentSymbol;
                  final formattedSubtotal = _subtotal.toStringAsFixed(
                    precision,
                  );
                  return _buildSummaryRow(
                    // The same figure means two different things by mode, so
                    // the label has to say which — it is the tax-inclusive
                    // gross under inclusive pricing and the pre-tax base under
                    // exclusive. Matches the Total Summary card's wording.
                    _bill.isTaxInclusive
                        ? 'Subtotal (incl. $_taxName)'
                        : 'Subtotal',
                    '$symbol$formattedSubtotal',
                    isBold: false,
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildBillingDetailsCard() {
    return Container(
      padding: AppResponsive.cardPadding(context),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(
          AppResponsive.smallBorderRadius(context),
        ),
        border: Border.all(color: AppColors.divider, width: 0.5),
      ),
      child: Column(
        children: [
          // Bill-level discount — Manager only, same gate as a line discount.
          // Hidden rather than disabled, per the retail house pattern. The
          // checkout route itself stays open to every role: it is mid-sale, and
          // the billing entrance is the gate.
          if (LineDiscountService.canDiscount) ...[
            // Discount type — flat amount or percentage of the item total
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Discount',
                    style: GoogleFonts.poppins(
                      fontSize: AppResponsive.bodyFontSize(context),
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                _buildDiscountTypeToggle(),
              ],
            ),
            SizedBox(height: AppResponsive.mediumSpacing(context)),

            // Preset percentages — only meaningful in percentage mode
            if (retailCartStore.discountType == DiscountType.percentage) ...[
              Row(
                children: [
                  5,
                  10,
                  15,
                  20,
                  25,
                ].map((p) => Expanded(child: _buildPercentPreset(p))).toList(),
              ),
              SizedBox(height: AppResponsive.mediumSpacing(context)),
            ],

            Row(
              children: [
                Expanded(
                  child: Text(
                    retailCartStore.discountType == DiscountType.percentage
                        ? 'Percentage off'
                        : 'Amount off',
                    style: GoogleFonts.poppins(
                      fontSize: AppResponsive.smallFontSize(context),
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                SizedBox(
                  width: AppResponsive.getValue(
                    context,
                    mobile: 120.0,
                    tablet: 140.0,
                    desktop: 160.0,
                  ),
                  child: AppTextField(
                    controller: _discountController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    // keyboardType alone is a hint, not a constraint — a hardware
                    // keyboard or paste can still enter '-50'. The engine clamps
                    // the value too; this just stops it being typed.
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(r'^\d*\.?\d{0,2}'),
                      ),
                    ],
                    textAlign: TextAlign.right,
                    // The affix has to follow the mode, or a 25% discount reads
                    // as "₹25". Percentage takes the leading icon the line
                    // discount dialog uses; an amount keeps the currency symbol.
                    icon:
                        retailCartStore.discountType == DiscountType.percentage
                        ? Icons.percent_rounded
                        : null,
                    prefixWidget:
                        retailCartStore.discountType == DiscountType.percentage
                        ? null
                        : Padding(
                            padding: EdgeInsets.only(
                              left: AppResponsive.mediumSpacing(context),
                              right: 4,
                            ),
                            // Needs its own style: a field prefix has no
                            // ancestor text style to inherit, so an unstyled
                            // Text here renders the currency glyph in the
                            // platform default while the field beside it is
                            // Poppins.
                            child: Text(
                              CurrencyHelper.currentSymbol,
                              style: GoogleFonts.poppins(
                                fontSize: AppResponsive.bodyFontSize(context),
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                    onChanged: (value) {
                      setState(() {});
                    },
                  ),
                ),
              ],
            ),

            // Reason — only asked for once an ORDER-LEVEL discount applies.
            // Line discounts collect their own reason in their own dialog.
            if (retailCartStore.discountValue > 0) ...[
              Divider(
                height: AppResponsive.extraLargeSpacing(context),
                thickness: 0.5,
                color: AppColors.divider,
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Reason',
                      style: GoogleFonts.poppins(
                        fontSize: AppResponsive.bodyFontSize(context),
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  DropdownButton<String>(
                    value: _selectedDiscountReason,
                    underline: const SizedBox.shrink(),
                    style: GoogleFonts.poppins(
                      fontSize: AppResponsive.bodyFontSize(context),
                      fontWeight: FontWeight.w500,
                    ),
                    items: _discountReasons
                        .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() => _selectedDiscountReason = v);
                    },
                  ),
                ],
              ),
              if (_selectedDiscountReason == 'Other') ...[
                SizedBox(height: AppResponsive.smallSpacing(context)),
                AppTextField(
                  controller: _otherReasonController,
                  hint: 'Enter reason',
                  icon: Icons.notes_rounded,
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ],
          ],
        ],
      ),
    );
  }

  /// Collect part of the bill now, balance to the customer's account.
  ///
  /// Deliberately requires a customer: an unpaid balance with nobody attached
  /// is money that can never be collected.
  Widget _buildPartialPaymentCard() {
    return Observer(
      builder: (context) {
        final hasCustomer = customerStore.selectedCustomer != null;
        final symbol = CurrencyHelper.currentSymbol;
        final precision = DecimalSettings.precision;

        return Container(
          padding: AppResponsive.cardPadding(context),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(
              AppResponsive.smallBorderRadius(context),
            ),
            border: Border.all(color: AppColors.divider, width: 0.5),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Partial Payment',
                          style: GoogleFonts.poppins(
                            fontSize: AppResponsive.bodyFontSize(context),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          hasCustomer
                              ? 'Collect part now, balance on account'
                              : 'Select a customer to enable',
                          style: GoogleFonts.poppins(
                            fontSize: AppResponsive.smallFontSize(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _allowPartialPayment,
                    activeColor: AppColors.warning,
                    // Stays tappable without a customer so we can explain why
                    // it won't turn on, rather than greying out silently.
                    onChanged: (on) {
                      if (on && !hasCustomer) {
                        NotificationService.instance.showError(
                          'Select a customer to use partial payment',
                        );
                        return;
                      }
                      setState(() => _allowPartialPayment = on);
                    },
                  ),
                ],
              ),
              // The customer can be cleared after switching this on — say so,
              // instead of just disabling the pay button with no reason.
              if (_allowPartialPayment && !hasCustomer) ...[
                Divider(
                  height: AppResponsive.largeSpacing(context),
                  thickness: 0.5,
                  color: AppColors.divider,
                ),
                Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: AppResponsive.smallIconSize(context),
                      color: AppColors.warning,
                    ),
                    SizedBox(width: AppResponsive.smallSpacing(context)),
                    Expanded(
                      child: Text(
                        'Select a customer — the balance is recorded on their account.',
                        style: GoogleFonts.poppins(
                          fontSize: AppResponsive.smallFontSize(context),
                          color: AppColors.warning,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              // Both halves of the split, always — the payment widget starts
              // pre-filled with the WHOLE bill, so a partial sale where nothing
              // was reduced would otherwise look partial while recording as
              // fully paid.
              if (_allowPartialPayment && hasCustomer) ...[
                Divider(
                  height: AppResponsive.largeSpacing(context),
                  thickness: 0.5,
                  color: AppColors.divider,
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Collecting Now',
                      style: GoogleFonts.poppins(
                        fontSize: AppResponsive.bodyFontSize(context),
                        color: AppColors.textSecondary,
                      ),
                    ),
                    Text(
                      '$symbol${_totalPaid.toStringAsFixed(precision)}',
                      style: GoogleFonts.poppins(
                        fontSize: AppResponsive.bodyFontSize(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Balance Due',
                      style: GoogleFonts.poppins(
                        fontSize: AppResponsive.bodyFontSize(context),
                        color: AppColors.textSecondary,
                      ),
                    ),
                    Text(
                      '$symbol${_balanceDue.toStringAsFixed(precision)}',
                      style: GoogleFonts.poppins(
                        fontSize: AppResponsive.subheadingFontSize(context),
                        fontWeight: FontWeight.w700,
                        color: _balanceDue > 0 ? null : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                if (_balanceDue <= 0) ...[
                  SizedBox(height: AppResponsive.smallSpacing(context)),
                  Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: AppResponsive.smallIconSize(context),
                        color: AppColors.textSecondary,
                      ),
                      SizedBox(width: AppResponsive.smallSpacing(context)),
                      Expanded(
                        child: Text(
                          'The full bill is tendered — this records as fully '
                          'paid. Reduce the amount above to leave a balance.',
                          style: GoogleFonts.poppins(
                            fontSize: AppResponsive.smallFontSize(context),
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        );
      },
    );
  }

  /// Loyalty redemption. Hidden unless a customer with points is attached.
  ///
  /// Redemption is all-or-nothing and capped at the bill; the engine folds it
  /// into the taxable base BEFORE tax, so redeeming also reduces the GST.
  Widget _buildLoyaltyCard() {
    return Observer(
      builder: (context) {
        final customer = customerStore.selectedCustomer;
        final available = customer?.loyaltyPoints ?? 0;
        if (customer == null || available <= 0) return const SizedBox.shrink();

        final symbol = CurrencyHelper.currentSymbol;
        // Cap against the bill computed WITHOUT redemption, so toggling on and
        // off can't ratchet the cap downwards.
        final billBefore = RetailBillingService.compute(
          items: retailCartStore.items,
          isTaxInclusive: retailCartStore.isTaxInclusive,
          discountType: retailCartStore.discountType,
          discountValue: retailCartStore.discountValue,
        );
        // R8: capped at what points can actually take off — not the total
        // with tax — so a customer never gives up points worth more than
        // the bill came down by.
        final redeemable = RetailBillingService.redeemablePoints(
          billBefore: billBefore,
          available: available,
        );

        return Container(
          padding: AppResponsive.cardPadding(context),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(
              AppResponsive.smallBorderRadius(context),
            ),
            border: Border.all(color: AppColors.warning.withOpacity(0.25)),
          ),
          child: Row(
            children: [
              Icon(
                Icons.card_giftcard,
                color: AppColors.warning,
                size: AppResponsive.iconSize(context),
              ),
              SizedBox(width: AppResponsive.mediumSpacing(context)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Redeem Loyalty Points',
                      style: GoogleFonts.poppins(
                        fontSize: AppResponsive.bodyFontSize(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      redeemable > 0
                          ? '$available pts available · redeem $redeemable = $symbol$redeemable'
                          : '$available pts available',
                      style: GoogleFonts.poppins(
                        fontSize: AppResponsive.smallFontSize(context),
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                // Read from the store, not a screen copy: a customer change
                // drops the redemption there (LOY-1) and this must follow.
                value: retailCartStore.loyaltyRedemption > 0,
                activeColor: AppColors.warning,
                onChanged: redeemable <= 0
                    ? null
                    : (on) {
                        // Show-and-block, not hide: the card stays visible and
                        // the upgrade sheet explains why. Gating the toggle
                        // (the entrance) rather than the commit at settle keeps
                        // a redemption already in the cart from breaking.
                        if (on &&
                            !PlanGuard.allowedOr(
                              context,
                              RetailEntKeys.loyalty,
                              featureName: 'Loyalty Points',
                            )) {
                          return;
                        }
                        retailCartStore.setLoyaltyRedemption(
                          on ? redeemable.toDouble() : 0,
                        );
                      },
              ),
            ],
          ),
        );
      },
    );
  }

  /// Flat-amount vs percentage selector. Writes to the store so the bill (and
  /// every screen reading it) recomputes.
  Widget _buildDiscountTypeToggle() {
    Widget option(DiscountType type, String label) {
      final selected = retailCartStore.discountType == type;
      return GestureDetector(
        onTap: () {
          // Value means something different per mode — clear it on switch so
          // "50" doesn't silently become "50%".
          _discountController.clear();
          retailCartStore.setDiscount(type: type, value: 0);
          setState(() {});
        },
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: AppResponsive.cardPadding(context).left,
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: selected ? AppColors.success : AppColors.surfaceMedium,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: AppResponsive.bodyFontSize(context),
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : AppColors.textSecondary,
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        option(DiscountType.amount, CurrencyHelper.currentSymbol),
        const SizedBox(width: 6),
        option(DiscountType.percentage, '%'),
      ],
    );
  }

  Widget _buildPercentPreset(int percent) {
    final selected = retailCartStore.discountValue == percent.toDouble();
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: () {
          _discountController.text = percent.toString();
          setState(() {});
        },
        child: Container(
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(
            vertical: AppResponsive.smallSpacing(context),
          ),
          decoration: BoxDecoration(
            color: selected ? AppColors.success.withOpacity(0.1) : Colors.white,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: selected ? AppColors.success : AppColors.divider,
            ),
          ),
          child: Text(
            '$percent%',
            style: GoogleFonts.poppins(
              fontSize: AppResponsive.smallFontSize(context),
              fontWeight: FontWeight.w600,
              color: selected ? AppColors.success : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  /// Informational only: which items the discount moved to another GST rate
  /// (footwear / clothing by price). The total does not change for it — the
  /// customer pays the same; only the tax inside moves.
  Widget _buildPriceGstNotice() {
    final adjusted = _bill.priceGstAdjustedLines;
    if (adjusted.isEmpty) return const SizedBox.shrink();
    final style = GoogleFonts.poppins(
      fontSize: AppResponsive.smallFontSize(context),
      color: AppColors.info,
    );
    final count = adjusted.length;
    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(bottom: AppResponsive.mediumSpacing(context)),
      padding: AppResponsive.cardPadding(context),
      decoration: BoxDecoration(
        color: AppColors.info.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(
          AppResponsive.smallBorderRadius(context),
        ),
        border: Border.all(color: AppColors.info.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.sell_outlined,
                size: AppResponsive.smallIconSize(context),
                color: AppColors.info,
              ),
              SizedBox(width: AppResponsive.smallSpacing(context)),
              Expanded(
                child: Text(
                  '$_taxName adjusted for $count item${count == 1 ? '' : 's'}',
                  style: style.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          SizedBox(height: AppResponsive.smallSpacing(context)),
          for (final l in adjusted)
            Text(
              '${l.item.productName}: '
              '${formatMoney(l.priceGstUnitValue ?? 0)}/unit after discount, '
              '${GstService.formatGstRate(l.priceGstRateBefore!)} → '
              '${GstService.formatGstRate(l.gstRatePercent)}',
              style: style,
            ),
        ],
      ),
    );
  }

  Widget _buildGstBreakdownCard() {
    if (!TaxFeature.enabled) {
      return const SizedBox.shrink();
    }
    // Per-rate slabs come from the engine, not from the cart store, so they
    // reflect the discounted taxable base rather than the pre-discount one.
    final breakdown = _bill.gstBreakdown;
    if (breakdown.isEmpty || _totalGstAmount == 0) {
      return const SizedBox.shrink();
    }
    // With one rate the totals card below already shows the same CGST / SGST
    // amounts, so this card only repeated them. It earns its place when the
    // bill mixes rates (e.g. 5% shoes and 18% socks).
    final ratesWithGst =
        breakdown.values.where((d) => d.totalGstAmount != 0).length;
    if (ratesWithGst < 2) return const SizedBox.shrink();

    return Container(
      margin: EdgeInsets.only(bottom: AppResponsive.extraLargeSpacing(context)),
      padding: AppResponsive.cardPadding(context),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(
          AppResponsive.smallBorderRadius(context),
        ),
        border: Border.all(color: AppColors.divider, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$_taxName Breakdown',
            style: GoogleFonts.poppins(
              fontSize: AppResponsive.bodyFontSize(context),
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: AppResponsive.mediumSpacing(context)),
          ...breakdown.entries.map((entry) {
            final rate = entry.key;
            final data = entry.value;
            if (data.totalGstAmount == 0) return const SizedBox.shrink();
            return ValueListenableBuilder<String>(
              valueListenable: CurrencyHelper.currencyNotifier,
              builder: (context, currencyCode, child) {
                return ValueListenableBuilder<int>(
                  valueListenable: DecimalSettings.precisionNotifier,
                  builder: (context, precision, child) {
                    final symbol = CurrencyHelper.currentSymbol;
                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: AppResponsive.smallSpacing(context),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '$_taxName ${GstService.formatGstRate(rate)}',
                                style: GoogleFonts.poppins(
                                  color: AppColors.textSecondary,
                                  fontSize: AppResponsive.smallFontSize(
                                    context,
                                  ),
                                ),
                              ),
                              Text(
                                '$symbol${data.totalGstAmount.toStringAsFixed(precision)}',
                                style: GoogleFonts.poppins(
                                  fontSize: AppResponsive.smallFontSize(
                                    context,
                                  ),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                          if (_splitsTax && _taxComponents != null) ...[
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '  ${_taxComponents.first} ${GstService.formatGstRate(rate / 2)}',
                                  style: GoogleFonts.poppins(
                                    color: AppColors.textSecondary,
                                    fontSize: AppResponsive.smallFontSize(
                                      context,
                                    ),
                                  ),
                                ),
                                Text(
                                  '$symbol${data.cgstAmount.toStringAsFixed(precision)}',
                                  style: GoogleFonts.poppins(
                                    color: AppColors.textSecondary,
                                    fontSize: AppResponsive.smallFontSize(
                                      context,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '  ${_taxComponents.second} ${GstService.formatGstRate(rate / 2)}',
                                  style: GoogleFonts.poppins(
                                    color: AppColors.textSecondary,
                                    fontSize: AppResponsive.smallFontSize(
                                      context,
                                    ),
                                  ),
                                ),
                                Text(
                                  '$symbol${data.sgstAmount.toStringAsFixed(precision)}',
                                  style: GoogleFonts.poppins(
                                    color: AppColors.textSecondary,
                                    fontSize: AppResponsive.smallFontSize(
                                      context,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                );
              },
            );
          }),
        ],
      ),
    );
  }

  Widget _buildTotalSummaryCard() {
    return ValueListenableBuilder<String>(
      valueListenable: CurrencyHelper.currencyNotifier,
      builder: (context, currencyCode, child) {
        return ValueListenableBuilder<int>(
          valueListenable: DecimalSettings.precisionNotifier,
          builder: (context, precision, child) {
            final symbol = CurrencyHelper.currentSymbol;
            return Container(
              padding: AppResponsive.padding(context),
              decoration: BoxDecoration(
                color: AppColors.success.withOpacity(0.05),
                borderRadius: BorderRadius.circular(
                  AppResponsive.smallBorderRadius(context),
                ),
                border: Border.all(
                  color: AppColors.success.withOpacity(0.2),
                  width: 1,
                ),
              ),
              child: Column(
                children: [
                  // Gross before any discount — always shown so the customer
                  // can see what the discount came off.
                  _buildSummaryRow(
                    _bill.isTaxInclusive
                        ? 'Item Total (incl. $_taxName)'
                        : 'Item Total',
                    '$symbol${_subtotal.toStringAsFixed(precision)}',
                    isBold: false,
                  ),
                  SizedBox(height: AppResponsive.smallSpacing(context)),
                  if (_discountAmount > 0) ...[
                    // Split exactly as the receipt does, so the cashier and the
                    // customer are never looking at differently-grouped numbers.
                    // A lumped "Discount" row would pass per-line reductions off
                    // as an order-level one. Both figures come from the same
                    // bill, so the rows always sum to _discountAmount.
                    if (_lineDiscountTotal > 0.009) ...[
                      _buildSummaryRow(
                        'Item Discounts',
                        '- $symbol${_lineDiscountTotal.toStringAsFixed(precision)}',
                        isBold: false,
                        color: Colors.red,
                      ),
                      SizedBox(height: AppResponsive.smallSpacing(context)),
                    ],
                    if (_billDiscountRemainder > 0.009) ...[
                      _buildSummaryRow(
                        _lineDiscountTotal > 0.009
                            ? 'Bill Discount'
                            : 'Discount',
                        '- $symbol${_billDiscountRemainder.toStringAsFixed(precision)}',
                        isBold: false,
                        color: Colors.red,
                      ),
                      SizedBox(height: AppResponsive.smallSpacing(context)),
                    ],
                  ],
                  // Shown whenever it differs from the Item Total — i.e. under
                  // inclusive pricing (tax was extracted) or after a discount.
                  // It used to be gated on the discount alone, so an inclusive
                  // bill jumped from "Item Total 100" to "Grand Total 100" with
                  // a "+15.25" tax row between them and nothing to reconcile
                  // against. On an exclusive bill with no discount it equals the
                  // Item Total, so repeating it would be noise.
                  if (_showTaxableRow) ...[
                    _buildSummaryRow(
                      'Taxable Amount',
                      '$symbol${_totalTaxableAmount.toStringAsFixed(precision)}',
                      isBold: false,
                    ),
                    SizedBox(height: AppResponsive.smallSpacing(context)),
                  ],
                  if (_totalGstAmount > 0) ...[
                    if (_splitsTax && _taxComponents != null) ...[
                      _buildSummaryRow(
                        _taxComponents.first,
                        '$_taxSign$symbol${_totalCgstAmount.toStringAsFixed(precision)}',
                        isBold: false,
                        color: AppColors.success,
                      ),
                      const SizedBox(height: 4),
                      _buildSummaryRow(
                        _taxComponents.second,
                        '$_taxSign$symbol${_totalSgstAmount.toStringAsFixed(precision)}',
                        isBold: false,
                        color: AppColors.success,
                      ),
                      SizedBox(height: AppResponsive.smallSpacing(context)),
                    ],
                    _buildSummaryRow(
                      // "Total" only means something when the two component
                      // rows above it were actually shown. Under VAT or sales
                      // tax there is nothing to total. Under inclusive pricing
                      // the tax is already in the Item Total, so say so rather
                      // than leaving a bare figure that looks addable.
                      _taxLabel,
                      '$_taxSign$symbol${_totalGstAmount.toStringAsFixed(precision)}',
                      isBold: false,
                      color: AppColors.success,
                    ),
                    Divider(
                      height: AppResponsive.largeSpacing(context),
                      thickness: 0.5,
                      color: AppColors.divider,
                    ),
                  ],
                  if (_bill.loyaltyRedemption > 0) ...[
                    _buildSummaryRow(
                      'Points Redeemed',
                      '- $symbol${_bill.loyaltyRedemption.toStringAsFixed(precision)}',
                      isBold: false,
                    ),
                    SizedBox(height: AppResponsive.smallSpacing(context)),
                  ],
                  // Rounding adjustment baked into the grand total; signed so a
                  // downward rounding reads as a deduction.
                  if (_bill.roundOff.abs() > 0.009) ...[
                    _buildSummaryRow(
                      'Round Off',
                      '${_bill.roundOff >= 0 ? '+ ' : '- '}$symbol${_bill.roundOff.abs().toStringAsFixed(precision)}',
                      isBold: false,
                    ),
                    SizedBox(height: AppResponsive.smallSpacing(context)),
                  ],
                  _buildSummaryRow(
                    _bill.loyaltyRedemption > 0 ? 'Net Payable' : 'Grand Total',
                    '$symbol${_grandTotal.toStringAsFixed(precision)}',
                    isBold: true,
                    fontSize: AppResponsive.headingFontSize(context),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSummaryRow(
    String label,
    String value, {
    bool isBold = true,
    double? fontSize,
    Color? color,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.poppins(
            fontSize: fontSize ?? AppResponsive.bodyFontSize(context),
            color: color ?? AppColors.textPrimary,
            fontWeight: isBold ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        Text(
          value,
          style: GoogleFonts.poppins(
            fontSize: fontSize ?? AppResponsive.bodyFontSize(context),
            color: color ?? AppColors.textPrimary,
            fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Future<void> _showSuccessDialog({
    required SaleModel sale,
    required List<SaleItemModel> saleItems,
    Customer? customer,
  }) async {
    final isPartial = sale.dueAmount > 0;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AppDialogShell(
        // A partly-settled bill is not "paid" — title and accent both say so.
        title: isPartial ? 'Partial Payment Received' : 'Payment Successful!',
        subtitle: 'Receipt ${sale.displayNumber}',
        accent: isPartial ? AppColors.warning : AppColors.success,
        icon: isPartial ? Icons.schedule_rounded : Icons.check_circle,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          // stretch, not the default centre: AppDialogShell's outer Column is
          // start-aligned, so a shrink-wrapping body sizes to its widest child
          // and hugs the left edge of the dialog.
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Amount
            Container(
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(
                horizontal: AppResponsive.padding(context).left,
                vertical: AppResponsive.mediumSpacing(context),
              ),
              decoration: BoxDecoration(
                color: AppColors.surfaceMedium,
                borderRadius: BorderRadius.circular(
                  AppResponsive.smallBorderRadius(context),
                ),
              ),
              child: ValueListenableBuilder<String>(
                valueListenable: CurrencyHelper.currencyNotifier,
                builder: (context, currencyCode, child) {
                  return ValueListenableBuilder<int>(
                    valueListenable: DecimalSettings.precisionNotifier,
                    builder: (context, precision, child) {
                      final symbol = CurrencyHelper.currentSymbol;
                      // Show what was COLLECTED, not the bill total — on a
                      // partial payment those differ, and showing the bill
                      // reads as though the customer paid in full.
                      final formattedAmount = sale.paidAmount.toStringAsFixed(
                        precision,
                      );
                      return Text(
                        '$symbol$formattedAmount',
                        style: GoogleFonts.poppins(
                          fontSize: AppResponsive.getValue(
                            context,
                            mobile: 28.0,
                            tablet: 32.0,
                            desktop: 36.0,
                          ),
                          color: AppColors.success,
                          fontWeight: FontWeight.w700,
                        ),
                      );
                    },
                  );
                },
              ),
            ),

            // Partial payment: spell out the bill and what is still owed,
            // so a big green number can't be mistaken for a settled sale.
            if (isPartial) ...[
              SizedBox(height: AppResponsive.largeSpacing(context)),
              ValueListenableBuilder<int>(
                valueListenable: DecimalSettings.precisionNotifier,
                builder: (context, precision, child) {
                  final symbol = CurrencyHelper.currentSymbol;
                  return Container(
                    padding: EdgeInsets.all(
                      AppResponsive.mediumSpacing(context),
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(
                        AppResponsive.smallBorderRadius(context),
                      ),
                      border: Border.all(
                        color: AppColors.warning.withOpacity(0.25),
                      ),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Bill Total',
                              style: GoogleFonts.poppins(
                                fontSize: AppResponsive.smallFontSize(context),
                                color: AppColors.textSecondary,
                              ),
                            ),
                            Text(
                              '$symbol${sale.totalAmount.toStringAsFixed(precision)}',
                              style: GoogleFonts.poppins(
                                fontSize: AppResponsive.smallFontSize(context),
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Balance Due',
                              style: GoogleFonts.poppins(
                                fontSize: AppResponsive.bodyFontSize(context),
                                color: AppColors.textSecondary,
                              ),
                            ),
                            Text(
                              '$symbol${sale.dueAmount.toStringAsFixed(precision)}',
                              style: GoogleFonts.poppins(
                                fontSize: AppResponsive.subheadingFontSize(
                                  context,
                                ),
                                fontWeight: FontWeight.w700,
                                color: AppColors.warning,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ],
        ),
        actions: [
          appDialogCancelButton(dialogContext, label: 'Skip & Close'),
          SizedBox(width: AppResponsive.mediumSpacing(context)),
          appDialogPrimaryButton(
            label: 'Print Receipt',
            color: AppColors.success,
            onPressed: () async {
              // Fetch store settings
              final storeSettings = StoreSettingsService();
              final storeName = await storeSettings.getStoreName();
              final storeAddress = await storeSettings.getFormattedAddress();
              final storePhone = await storeSettings.getStorePhone();
              final storeEmail = await storeSettings.getStoreEmail();
              final gstNumber = await storeSettings.getGSTNumber();

              if (mounted) {
                await printService.showPrintOptionsDialog(
                  context: this.context,
                  sale: sale,
                  items: saleItems,
                  customer: customer,
                  storeName: storeName,
                  storeAddress: storeAddress,
                  storePhone: storePhone,
                  storeEmail: storeEmail,
                  gstNumber: gstNumber,
                  // Bill composition read from the STORED sale, so a
                  // reprint always matches the original receipt even if
                  // settings changed since.
                  itemTotal: sale.subtotal,
                  loyaltyPointsDiscount: sale.loyaltyPointsUsed,
                  roundOff: sale.roundOff,
                  isTaxInclusive: sale.isTaxInclusive,
                );
                // Close the success dialog once printing is done. Guarded on
                // the DIALOG's context — the print sheet is an await, so the
                // dialog may already be gone by the time we get back.
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop(true);
                }
              }
            },
          ),
        ],
      ),
    );
  }

  /// Show success dialog for credit/pay later sale
  Future<void> _showCreditSuccessDialog({
    required SaleModel sale,
    required Customer customer,
  }) async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AppDialogShell(
        title: 'Credit Sale Recorded!',
        subtitle: 'Invoice ${sale.displayNumber}',
        accent: AppColors.warning,
        icon: Icons.schedule,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          // See _showSuccessDialog — the shell is start-aligned, so the body
          // must stretch or it hugs the left edge.
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Amount Info
            Container(
              padding: AppResponsive.cardPadding(context),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(
                  AppResponsive.smallBorderRadius(context),
                ),
                border: Border.all(color: AppColors.warning.withOpacity(0.3)),
              ),
              child: ValueListenableBuilder<String>(
                valueListenable: CurrencyHelper.currencyNotifier,
                builder: (context, currencyCode, child) {
                  return ValueListenableBuilder<int>(
                    valueListenable: DecimalSettings.precisionNotifier,
                    builder: (context, precision, child) {
                      final symbol = CurrencyHelper.currentSymbol;
                      final formattedTotal = sale.totalAmount.toStringAsFixed(
                        precision,
                      );
                      final formattedBalance =
                          (customer.creditBalance + sale.totalAmount)
                              .toStringAsFixed(precision);
                      return Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Total Amount',
                                style: GoogleFonts.poppins(
                                  fontSize: AppResponsive.bodyFontSize(context),
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              Text(
                                '$symbol$formattedTotal',
                                style: GoogleFonts.poppins(
                                  fontSize: AppResponsive.subheadingFontSize(
                                    context,
                                  ),
                                  color: AppColors.warning,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Customer',
                                style: GoogleFonts.poppins(
                                  fontSize: AppResponsive.bodyFontSize(context),
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              Text(
                                customer.name ?? '',
                                style: GoogleFonts.poppins(
                                  fontSize: AppResponsive.bodyFontSize(context),
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: AppResponsive.smallSpacing(context)),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'New Balance',
                                style: GoogleFonts.poppins(
                                  fontSize: AppResponsive.bodyFontSize(context),
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              Text(
                                '$symbol$formattedBalance',
                                style: GoogleFonts.poppins(
                                  fontSize: AppResponsive.bodyFontSize(context),
                                  color: Colors.red,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
            SizedBox(height: AppResponsive.smallSpacing(context)),
            Text(
              'Payment is pending. Stock has been deducted.',
              style: GoogleFonts.poppins(
                fontSize: AppResponsive.smallFontSize(context),
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
        // Both buttons pop the DIALOG only. `_processCreditSale` pops the
        // Checkout screen itself once this future returns — the old code
        // popped twice here as well, which only avoided over-popping because
        // `mounted` had already gone false.
        actions: [
          appDialogCancelButton(dialogContext, label: 'Skip & Close'),
          SizedBox(width: AppResponsive.mediumSpacing(context)),
          appDialogPrimaryButton(
            label: 'Print Invoice',
            color: AppColors.warning,
            onPressed: () async {
              final saleItems = await saleStore.getItemsForSale(sale.saleId);

              // Fetch store settings
              final storeSettings = StoreSettingsService();
              final storeName = await storeSettings.getStoreName();
              final storeAddress = await storeSettings.getFormattedAddress();
              final storePhone = await storeSettings.getStorePhone();
              final storeEmail = await storeSettings.getStoreEmail();
              final gstNumber = await storeSettings.getGSTNumber();

              if (mounted) {
                await printService.showPrintOptionsDialog(
                  context: this.context,
                  sale: sale,
                  items: saleItems,
                  customer: customer,
                  storeName: storeName,
                  storeAddress: storeAddress,
                  storePhone: storePhone,
                  storeEmail: storeEmail,
                  gstNumber: gstNumber,
                  // Bill composition read from the STORED sale, so a
                  // reprint always matches the original receipt even if
                  // settings changed since.
                  itemTotal: sale.subtotal,
                  loyaltyPointsDiscount: sale.loyaltyPointsUsed,
                  roundOff: sale.roundOff,
                  isTaxInclusive: sale.isTaxInclusive,
                );
                // The print sheet is an await, so the dialog may already be
                // gone by the time we get back.
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerCard() {
    return Observer(
      builder: (context) {
        final customer = customerStore.selectedCustomer;

        return InkWell(
          onTap: () async {
            final result = await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const CustomerSelectionScreen(),
              ),
            );

            if (result != null) {
              setState(() {});
            }
          },
          child: Container(
            padding: AppResponsive.cardPadding(context),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(
                AppResponsive.smallBorderRadius(context),
              ),
              border: Border.all(color: AppColors.divider, width: 0.5),
            ),
            child: Row(
              children: [
                Container(
                  width: AppResponsive.avatarSize(context),
                  height: AppResponsive.avatarSize(context),
                  decoration: BoxDecoration(
                    color: customer != null
                        ? AppColors.success.withOpacity(0.1)
                        : AppColors.surfaceMedium,
                    borderRadius: BorderRadius.circular(
                      AppResponsive.smallBorderRadius(context),
                    ),
                  ),
                  child: Icon(
                    color: customer != null
                        ? AppColors.success
                        : AppColors.textSecondary,
                    size: AppResponsive.iconSize(context),
                    customer != null ? Icons.person : Icons.person_add_outlined,
                  ),
                ),
                SizedBox(width: AppResponsive.mediumSpacing(context)),
                Expanded(
                  child: customer != null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              customer.name ?? '',
                              style: GoogleFonts.poppins(
                                fontSize: AppResponsive.bodyFontSize(context),
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              customer.phone ?? '',
                              style: GoogleFonts.poppins(
                                color: AppColors.textSecondary,
                                fontSize: AppResponsive.smallFontSize(context),
                              ),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Add Customer',
                              style: GoogleFonts.poppins(
                                fontSize: AppResponsive.bodyFontSize(context),
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Optional - Tap to select',
                              style: GoogleFonts.poppins(
                                color: AppColors.textSecondary,
                                fontSize: AppResponsive.smallFontSize(context),
                              ),
                            ),
                          ],
                        ),
                ),
                Icon(
                  size: AppResponsive.smallIconSize(context),
                  color: AppColors.textSecondary,
                  customer != null
                      ? Icons.edit_outlined
                      : Icons.arrow_forward_ios,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
