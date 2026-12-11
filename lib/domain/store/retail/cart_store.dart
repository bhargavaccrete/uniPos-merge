import 'package:mobx/mobx.dart';
import 'package:billberrylite/data/models/common/categorymodel_300.dart';
import 'package:billberrylite/data/models/common/customer_model_125.dart';
import 'package:billberrylite/data/models/retail/hive_model/product_model_200.dart';
import 'package:billberrylite/data/models/retail/hive_model/variante_model_201.dart';
import 'package:uuid/uuid.dart';

import '../../../core/di/service_locator.dart';
import '../../../core/config/tax_feature.dart';
import '../../../data/models/retail/hive_model/cart_model_202.dart';
import '../../../data/models/retail/hive_model/billing_tab_model_173.dart';
import '../../../data/repositories/retail/cart_repository.dart';
import '../../services/retail/gst_service.dart';
import '../../services/retail/price_gst_rule.dart';
import '../../services/retail/inventory_service.dart';
import '../../services/retail/retail_billing_service.dart';
import '../../services/retail/line_discount_service.dart';
import '../../services/retail/quick_item_service.dart';



part 'cart_store.g.dart';

/// Upper bound on a typed cart quantity.
///
/// A typo guard only — the real limit is the variant's stock, checked on every
/// quantity change. Four digits so the UI formatter and the store agree; the
/// field limits input length and this backs it up for non-UI callers.
///
/// Top-level rather than a `static` on the store: `CartStore` is a mixin
/// application (`= _CartStore with _$CartStore`), so statics on the private
/// base class are unreachable through it.
const int kMaxCartLineQuantity = 9999;

/// Result of cart operations with stock validation
class CartOperationResult {
  final bool success;
  final String? errorMessage;
  final double? availableStock;
  final double? requestedQuantity;

  CartOperationResult({
    required this.success,
    this.errorMessage,
    this.availableStock,
    this.requestedQuantity,
  });

  factory CartOperationResult.success() => CartOperationResult(success: true);

  factory CartOperationResult.outOfStock() => CartOperationResult(
        success: false,
        errorMessage: 'Item is out of stock',
        availableStock: 0,
      );

  factory CartOperationResult.unconfiguredBundle() => CartOperationResult(
        success: false,
        errorMessage:
            'This bundle has no components set up. Edit the product to add them.',
        availableStock: 0,
      );

  /// Renders a quantity without a trailing ".0" so a piece product still
  /// reads "Only 3 items available", not "Only 3.0 items available".
  static String formatQty(double q) =>
      q == q.roundToDouble() ? q.toInt().toString() : q.toString();

  factory CartOperationResult.insufficientStock({
    required double available,
    required double requested,
  }) =>
      CartOperationResult(
        success: false,
        errorMessage:
            'Only ${formatQty(available)} items available in stock',
        availableStock: available,
        requestedQuantity: requested,
      );
}

class CartStore = _CartStore with _$CartStore;

abstract class _CartStore with Store {
  final CartRepository _repository;

  _CartStore(this._repository) {
    // Restore saved tabs, or create the default one on a fresh install
    final savedTabs = _repository.getAllTabs();
    if (savedTabs.isEmpty) {
      _createInitialTab();
    } else {
      tabs.addAll(savedTabs);
    }

    // Load cart items from the active tab
    _loadActiveTabItems();

    // Tax mode lives in SharedPreferences, so it can't be read synchronously
    // here. Start it in the background; `bill` recomputes when it lands, and
    // cart writes await the same future rather than racing it.
    ensureTaxModeLoaded();
  }

  @observable
  ObservableList<CartItemModel> items = ObservableList<CartItemModel>();

  @observable
  ObservableList<BillingTabModel> tabs = ObservableList<BillingTabModel>();

  @observable
  int activeTabIndex = 0;

  // ==================== BILLING INPUTS ====================
  // The inputs to the bill live here rather than in a screen, so the POS
  // footer, checkout and receipt all read the same numbers.

  /// Retail's own tax-inclusive setting (GstService), NOT the restaurant
  /// AppSettings toggle — they are separate keys.
  @observable
  bool isTaxInclusive = false;

  @observable
  DiscountType discountType = DiscountType.amount;

  /// Raw discount input as typed. The engine clamps it to the bill.
  @observable
  double discountValue = 0;

  /// Currency value of loyalty points being redeemed.
  @observable
  double loyaltyRedemption = 0;

  /// The single source of truth for every money figure in retail.
  ///
  /// MobX memoises this, so reading it repeatedly in a build is free; it only
  /// recomputes when the cart or a billing input actually changes.
  ///
  /// Note: it also reads `AppSettings.roundOff` and `TaxFeature.enabled`, which
  /// are not observables — changing those mid-bill won't invalidate this. They
  /// are set in settings screens that rebuild anyway.
  @computed
  RetailBill get bill => RetailBillingService.compute(
        items: items,
        isTaxInclusive: isTaxInclusive,
        discountType: discountType,
        discountValue: discountValue,
        loyaltyRedemption: loyaltyRedemption,
      );

  /// The first tax-mode read, kept so callers can await it. The constructor
  /// starts it but cannot await; a line added in that window would otherwise be
  /// priced under the default rather than the saved mode.
  Future<void>? _taxModeLoad;

  @action
  Future<void> loadTaxMode() async {
    isTaxInclusive = await RetailBillingService.loadTaxInclusive();
    // The bill engine is synchronous and reads the GST-by-price rule from
    // GstService's copy, so it is loaded alongside the tax mode.
    await _loadPriceRule();
  }

  Future<void> ensureTaxModeLoaded() => _taxModeLoad ??= loadTaxMode();

  /// The tax mode, guaranteed loaded. Every cart write reads it from HERE, not
  /// from `gstService` directly — the row and the bill must be built under one
  /// mode, and a per-row prefs read could differ from the store's copy.
  Future<bool> _taxMode() async {
    await ensureTaxModeLoaded();
    return isTaxInclusive;
  }

  /// The ONLY way to change retail's tax mode.
  ///
  /// Writing the preference without this left the store holding the old value —
  /// the bill kept computing the previous way until the app restarted, and
  /// checkout then FROZE that stale mode onto the saved sale, so every reprint
  /// of that receipt rendered wrong.
  @action
  Future<void> setTaxMode(bool inclusive) async {
    await gstService.setTaxInclusiveMode(inclusive);
    isTaxInclusive = inclusive;
    // Mark the initial load satisfied so a later ensure() can't re-read a value
    // this call has already superseded.
    _taxModeLoad ??= Future.value();
  }

  @action
  void setDiscount({DiscountType? type, double? value}) {
    if (type != null) discountType = type;
    if (value != null) discountValue = value;
  }

  @action
  void setLoyaltyRedemption(double value) {
    loyaltyRedemption = value < 0 ? 0 : value;
  }

  /// Attach [customer] (null = walk-in) to the sale. Points belong to the
  /// customer they were redeemed for, so a different customer drops the
  /// redemption (LOY-1); picking the same customer again keeps it.
  void selectSaleCustomer(Customer? customer) {
    final previous = customerStore.selectedCustomer?.customerId;
    customerStore.selectCustomer(customer);
    if (customer?.customerId != previous) setLoyaltyRedemption(0);
  }

  /// Reset the bill inputs. Must run whenever we move to a different sale —
  /// clearing the cart or switching tabs — or a discount silently carries over
  /// onto the next customer's bill.
  @action
  void resetBillingInputs() {
    discountType = DiscountType.amount;
    discountValue = 0;
    loyaltyRedemption = 0;
    // The attached customer is sale state too. `selectedCustomer` is global and
    // nothing else dropped it, so the next bill inherited the previous
    // customer — and with them their loyalty points, credit and customerId.
    customerStore.selectCustomer(null);
  }

  /// Create initial default tab
  void _createInitialTab() {
    final defaultTab = BillingTabModel(
      id: const Uuid().v4(),
      name: 'Tab 1',
      items: [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _repository.saveTab(defaultTab);
    tabs.add(defaultTab);
  }

  /// Load items from the active tab.
  ///
  /// This is the one choke point for "the active sale changed", so the bill
  /// inputs reset here too — a discount typed on Tab 1 must not follow you to
  /// Tab 2.
  void _loadActiveTabItems() {
    items.clear();
    if (tabs.isNotEmpty && activeTabIndex < tabs.length) {
      items.addAll(tabs[activeTabIndex].items);
    }
    resetBillingInputs();
  }

  @computed
  int get itemCount => items.length;

  @computed
  double get totalItems {
    double total = 0.0;
    for (var item in items) {
      total += item.qty;
    }
    return total;
  }

  @computed
  double get totalPrice {
    double total = 0.0;
    for (var item in items) {
      total += item.total;
    }
    return total;
  }

  /// Total taxable amount (before GST)
  @computed
  double get totalTaxableAmount {
    double total = 0.0;
    for (var item in items) {
      total += item.taxableAmount ?? (item.price * item.qty);
    }
    return double.parse(total.toStringAsFixed(2));
  }

  /// Total GST amount
  @computed
  double get totalGstAmount {
    double total = 0.0;
    for (var item in items) {
      total += item.gstAmount ?? 0;
    }
    return double.parse(total.toStringAsFixed(2));
  }

  /// Total CGST amount
  @computed
  double get totalCgstAmount {
    double total = 0.0;
    for (var item in items) {
      total += item.cgstAmount ?? 0;
    }
    return double.parse(total.toStringAsFixed(2));
  }

  /// Total SGST amount
  @computed
  double get totalSgstAmount {
    double total = 0.0;
    for (var item in items) {
      total += item.sgstAmount ?? 0;
    }
    return double.parse(total.toStringAsFixed(2));
  }

  /// Grand total (taxable + GST)
  @computed
  double get grandTotal {
    return double.parse((totalTaxableAmount + totalGstAmount).toStringAsFixed(2));
  }

  /// Get GST breakdown by rate
  Map<double, GstRateBreakdown> get gstBreakdown {
    final breakdown = <double, GstRateBreakdown>{};

    for (var item in items) {
      final rate = item.gstRate ?? 0;
      if (!breakdown.containsKey(rate)) {
        breakdown[rate] = GstRateBreakdown(
          gstRate: rate,
          taxableAmount: 0,
          cgstAmount: 0,
          sgstAmount: 0,
          totalGstAmount: 0,
        );
      }
      final existing = breakdown[rate]!;
      breakdown[rate] = GstRateBreakdown(
        gstRate: rate,
        taxableAmount: existing.taxableAmount + (item.taxableAmount ?? 0),
        cgstAmount: existing.cgstAmount + (item.cgstAmount ?? 0),
        sgstAmount: existing.sgstAmount + (item.sgstAmount ?? 0),
        totalGstAmount: existing.totalGstAmount + (item.gstAmount ?? 0),
      );
    }

    return breakdown;
  }

  /// Add [variant] to the cart.
  ///
  /// [priceOverride]/[gstRateOverride]/[qty] exist for restoring a parked sale:
  /// the bill was frozen when it was parked, so it must be replayed at the
  /// parked figures rather than re-priced from whatever the rates are now.
  ///
  /// [originalPrice]/[overrideReason]/[overrideNote] replay a price override
  /// that was in force when the sale was parked. For a NEW override at the
  /// till, use [overrideLinePrice] instead — this method never invents one.
  ///
  /// [lineDiscountType]/[lineDiscountValue]/[lineDiscountReason]/
  /// [lineDiscountNote] likewise replay a parked LINE discount. The amount is
  /// re-resolved here rather than replayed, so a percentage is exact for the
  /// restored quantity. For a NEW discount, use [setLineDiscount].
  ///
  /// [ignoreStock] is for restoring a parked sale only: the customer's bill
  /// comes back whole even if stock sold meanwhile, and checkout's
  /// `checkoutShortfalls` stops the sale with a named shortfall. Dropping the
  /// line here instead used to lose it for good.
  @action
  Future<CartOperationResult> addItem(
    ProductModel product,
    VarianteModel variant, {
    Category? category,
    double? priceOverride,
    double? gstRateOverride,
    double qty = 1,
    double? originalPrice,
    String? overrideReason,
    String? overrideNote,
    String? lineDiscountType,
    double? lineDiscountValue,
    String? lineDiscountReason,
    String? lineDiscountNote,
    bool ignoreStock = false,
  }) async {
    // Selling an unconfigured bundle would deduct nothing, so no policy lifts this.
    if (RetailInventoryService.isUnconfiguredBundle(product, variant)) {
      return CartOperationResult.unconfiguredBundle();
    }
    // A bundle's stock is what its components support, never its own figure.
    // Less whatever other open bills already hold — each tab used to see the
    // whole shelf, so two tabs could each take the last unit.
    final availableStock =
        RetailInventoryService.calculateAvailableToSell(product, variant) -
            _heldInOtherTabs(variant.varianteId);

    // Check if the same variant is already in the cart
    final index = items.indexWhere((item) => item.variantId == variant.varianteId);
    final currentQtyInCart = index != -1 ? items[index].qty : 0;
    final requestedQty = currentQtyInCart + qty;

    // Stock validation — both gates are lifted by the product's
    // `allowOrderWhenOutOfStock` policy (restaurant's `Items` flag, mirrored).
    // A shop whose counts have drifted can then still ring up goods that are
    // visibly on the shelf; stock simply goes negative and is reconciled later.
    final sellsWhenOut = product.sellsWhenOutOfStock || ignoreStock;

    // Check if item is out of stock
    if (availableStock <= 0 && !sellsWhenOut) {
      return CartOperationResult.outOfStock();
    }

    // Check if requested quantity exceeds available stock
    if (requestedQty > availableStock && !sellsWhenOut) {
      return CartOperationResult.insufficientStock(
        available: availableStock,
        requested: requestedQty,
      );
    }

    // Fetch category if not provided (to resolve its display name for the receipt)
    Category? effectiveCategory = category;
    if (effectiveCategory == null && product.category.isNotEmpty) {
      effectiveCategory = categoryStore.getCategoryById(product.category) ??
                          await categoryRepository.getCategoryById(product.category);
    }
    final categoryDisplayName = effectiveCategory?.name ?? product.category;

    // Get GST rate using priority: Variant > Product > Default (0%). GST/HSN
    // live on the product/variant, not the category (a category can contain
    // items with different tax classes — e.g. cotton vs synthetic garments).
    // The tax-off gate covers an override too: a sale parked while tax was on
    // must not charge tax once the business has turned tax off.
    final effectiveGstRate = !TaxFeature.enabled
        ? 0.0
        : (gstRateOverride ?? await _getEffectiveGstRate(variant, product));
    final effectiveHsnCode = _getEffectiveHsnCode(variant, product);

    // Check if tax inclusive mode is enabled
    final taxInclusive = await _taxMode();

    if (index != -1) {
      // Update quantity for existing item
      final item = items[index];
      final updatedQty = item.qty + qty;
      // Re-scanning an overridden line bumps the quantity at the OVERRIDDEN
      // price — the cashier already agreed a price with this customer, so
      // reverting to the catalogue price on the second unit would be wrong and
      // silent. The override fields ride along for the same reason.
      // A percentage line discount follows the new gross; a flat one is kept.
      final ld = _reResolveLineDiscount(item, item.price * updatedQty);
      final updatedItem = await _withPriceGst(CartItemModel.create(
        cartItemId: item.cartItemId,
        variantId: item.variantId,
        productId: item.productId,
        productName: item.productName,
        attributes: item.attributes,
        price: item.price,
        qty: updatedQty,
        barcode: item.barcode,
        gstRate: item.gstRate,
        hsnCode: item.hsnCode,
        categoryName: item.categoryName,
        taxInclusive: taxInclusive,
        originalPrice: item.originalPrice,
        overrideReason: item.overrideReason,
        overrideNote: item.overrideNote,
        lineDiscountType: ld.type,
        lineDiscountValue: ld.value,
        lineDiscountAmount: ld.amount,
        lineDiscountReason: ld.reason,
        lineDiscountNote: ld.note,
      ));

      await _repository.saveCartItem(updatedItem);

      // Update in observable list - use removeAt + insert for better reactivity
      items.removeAt(index);
      items.insert(index, updatedItem);
      return CartOperationResult.success();
    }

    // If not, add it as a new item
    final cartItemId = '${variant.varianteId}_${DateTime.now().millisecondsSinceEpoch}';
    final price = priceOverride ?? variant.sellingPrice ?? variant.mrp ?? 0.0;

    // A line discount being replayed from a parked sale. Zero when there is none.
    final replayedDiscount = LineDiscountService.resolveAmount(
      type: lineDiscountType == DiscountType.percentage.name
          ? DiscountType.percentage
          : DiscountType.amount,
      value: lineDiscountValue ?? 0,
      gross: price * qty,
    );

    final newItem = await _withPriceGst(CartItemModel.create(
      cartItemId: cartItemId,
      variantId: variant.varianteId,
      productId: product.productId,
      productName: product.productName,
      // Capture ALL descriptors, not just the three legacy columns, so a
      // configured attribute (Flavour, Storage…) survives into the sale.
      attributes: attributeStore.attributesOf(variant),
      price: price,
      qty: qty,
      barcode: variant.barcode,
      gstRate: effectiveGstRate,
      hsnCode: effectiveHsnCode,
      categoryName: categoryDisplayName,
      taxInclusive: taxInclusive,
      originalPrice: originalPrice,
      overrideReason: overrideReason,
      overrideNote: overrideNote,
      // Replayed from a parked sale. Resolved against THIS line's gross rather
      // than trusting the parked amount, so a percentage is exact.
      lineDiscountType: replayedDiscount > 0 ? lineDiscountType : null,
      lineDiscountValue: replayedDiscount > 0 ? lineDiscountValue : null,
      lineDiscountAmount: replayedDiscount > 0 ? replayedDiscount : null,
      lineDiscountReason: replayedDiscount > 0 ? lineDiscountReason : null,
      lineDiscountNote: replayedDiscount > 0 ? lineDiscountNote : null,
    ));

    await _repository.saveCartItem(newItem);

    // Add to observable list at the top
    items.insert(0, newItem);
    return CartOperationResult.success();
  }

  /// Add an ad-hoc "quick item" — something the catalogue does not carry, typed
  /// at the POS.
  ///
  /// Separate from [addItem] rather than folded into it, because [addItem]'s
  /// first act is a stock gate (`variant.stockQty <= 0` → out of stock) and a
  /// quick item has no stock to check. Everything AFTER the gate is shared: the
  /// line is built by [CartItemModel.create], the same factory every catalogue
  /// line goes through, so total/taxable/GST/CGST/SGST and the tax-inclusive
  /// branch are computed identically.
  ///
  /// **A fresh identity every call, never a merge.** [addItem] deliberately
  /// bumps the quantity when the same variant is re-scanned; a quick item must
  /// do the opposite — two "Local Bread" lines at different prices are two
  /// different things — so it mints a new id and always inserts.
  ///
  /// **No catalogue row is created.** The ids resolve to nothing, which every
  /// downstream lookup already tolerates: stock deduction skips the line,
  /// checkout stores a null cost, and the profit reports treat that cost as
  /// unknown rather than zero.
  @action
  Future<CartOperationResult> addQuickItem({
    required String name,
    required double price,
    double gstRate = 0,
    int qty = 1,
  }) async {
    final cleanName = name.trim();
    if (QuickItemService.validateName(cleanName) != null) {
      return CartOperationResult(
        success: false,
        errorMessage: 'Enter an item name',
      );
    }
    if (QuickItemService.validatePrice(price) != null) {
      return CartOperationResult(
        success: false,
        errorMessage: 'Price must be greater than 0',
      );
    }
    if (QuickItemService.validateQty(qty) != null) {
      return CartOperationResult(
        success: false,
        errorMessage: 'Quantity must be at least 1',
      );
    }

    // Same gate [_getEffectiveGstRate] applies: a business not registered for
    // tax bills at 0 no matter what was picked.
    final effectiveGstRate = TaxFeature.enabled ? gstRate : 0.0;
    final taxInclusive = await _taxMode();

    final variantId = QuickItemService.newVariantId();
    final newItem = CartItemModel.create(
      cartItemId: '${variantId}_${DateTime.now().millisecondsSinceEpoch}',
      variantId: variantId,
      productId: QuickItemService.newProductId(),
      productName: cleanName,
      // No barcode, HSN, category or attributes: a quick item has none of them
      // and inventing blanks would put empty descriptors on the receipt.
      price: price,
      qty: qty.toDouble(),
      gstRate: effectiveGstRate,
      taxInclusive: taxInclusive,
    );

    await _repository.saveCartItem(newItem);

    items.insert(0, newItem);
    return CartOperationResult.success();
  }

  /// Change one cart line's charged unit price.
  ///
  /// Writes the new figure to [CartItemModel.price] — which is already the sole
  /// per-line money input to `RetailBillingService` — so subtotal, discount
  /// share, taxable amount, GST, grand total, the sale line, the receipt and
  /// every report follow automatically with no other change.
  ///
  /// **The variant master is never written.** [CartItemModel.originalPrice]
  /// records what the catalogue said, so a squeezed margin stays explainable.
  ///
  /// [newPrice] equal to the catalogue price REVERTS the line: the override
  /// fields are cleared rather than storing an override that changed nothing.
  /// That is the only way back, and it is deliberate — one code path, so a
  /// revert can never leave a stale reason behind.
  ///
  /// Quantity, tax rate, HSN and descriptors are preserved exactly; only the
  /// money is recomputed (via [CartItemModel.create], honouring the current
  /// tax-inclusive mode).
  ///
  /// Permission and price validation are the CALLER's job
  /// (`PriceOverrideService.canOverride` / `.validate`) — this action is the
  /// write, not the gate, matching how `updateVariantStock` trusts
  /// `StockAdjustmentService`.
  @action
  Future<CartOperationResult> overrideLinePrice({
    required String variantId,
    required double newPrice,
    required String reason,
    String? note,
  }) async {
    final index = items.indexWhere((item) => item.variantId == variantId);
    if (index == -1) {
      return CartOperationResult(
        success: false,
        errorMessage: 'Item not found in cart',
      );
    }

    if (newPrice <= 0) {
      return CartOperationResult(
        success: false,
        errorMessage: 'Price must be greater than zero',
      );
    }

    final item = items[index];

    // The catalogue price is read from the variant, NOT from the line — a
    // second override of an already-overridden line must still record the
    // catalogue figure, otherwise originalPrice would decay towards the
    // overridden one on each edit.
    final variant = await variantRepository.getVariantById(variantId);
    final cataloguePrice = variant?.effectivePrice ?? item.originalPrice ?? item.price;

    final isRevert = newPrice == cataloguePrice;
    final trimmedNote = (note ?? '').trim();

    final taxInclusive = await _taxMode();

    // The override changes the line's gross, so a percentage line discount must
    // be re-resolved against the new price — and a flat one re-capped to it.
    final ld = _reResolveLineDiscount(item, newPrice * item.qty);

    final updatedItem = await _withPriceGst(CartItemModel.create(
      cartItemId: item.cartItemId,
      variantId: item.variantId,
      productId: item.productId,
      productName: item.productName,
      attributes: item.attributes,
      price: newPrice,
      qty: item.qty,
      barcode: item.barcode,
      gstRate: item.gstRate,
      hsnCode: item.hsnCode,
      categoryName: item.categoryName,
      taxInclusive: taxInclusive,
      originalPrice: isRevert ? null : cataloguePrice,
      overrideReason: isRevert ? null : reason,
      overrideNote: isRevert || trimmedNote.isEmpty ? null : trimmedNote,
      lineDiscountType: ld.type,
      lineDiscountValue: ld.value,
      lineDiscountAmount: ld.amount,
      lineDiscountReason: ld.reason,
      lineDiscountNote: ld.note,
    ));

    await _repository.saveCartItem(updatedItem);

    // removeAt + insert, matching every other mutation here — an in-place
    // assignment does not always fire the observable.
    items.removeAt(index);
    items.insert(index, updatedItem);
    return CartOperationResult.success();
  }


  /// Re-resolve a line's discount for a NEW gross (quantity or unit price
  /// changed), and hand back the five fields ready to pass to
  /// [CartItemModel.create].
  ///
  /// **A percentage is recomputed from the new gross; a flat amount is carried
  /// forward untouched.** Blindly carrying the resolved amount would let a
  /// 10%-off line decay to 2% by the time the cashier reached quantity 5, with
  /// nothing on screen to say so. This is the single reason the type and raw value
  /// are persisted alongside the amount.
  ///
  /// Returns all-null when the line carries no discount, so it is safe to spread
  /// unconditionally at every rebuild site.
  ({
    String? type,
    double? value,
    double? amount,
    String? reason,
    String? note,
  }) _reResolveLineDiscount(CartItemModel item, double newGross) {
    final type = item.lineDiscountType;
    final value = item.lineDiscountValue;
    if (type == null || value == null || value <= 0) {
      return (type: null, value: null, amount: null, reason: null, note: null);
    }

    final discountType = type == DiscountType.percentage.name
        ? DiscountType.percentage
        : DiscountType.amount;

    final amount = LineDiscountService.resolveAmount(
      type: discountType,
      value: value,
      gross: newGross,
    );

    // A flat discount that no longer fits the (smaller) line is capped by
    // resolveAmount; if it caps to nothing there is no discount left to keep.
    if (amount <= 0) {
      return (type: null, value: null, amount: null, reason: null, note: null);
    }

    return (
      type: type,
      value: value,
      amount: amount,
      reason: item.lineDiscountReason,
      note: item.lineDiscountNote,
    );
  }

  /// Set (or clear) a discount on one cart line.
  ///
  /// Writes the resolved currency amount plus the raw type/value/reason/note onto
  /// the line. The engine (`CartCalculationService`) then takes the line discount
  /// off this line FIRST and prorates the order-level discount over what remains,
  /// so a discount on one item never moves another item's taxable base.
  ///
  /// **The variant master is never written.** `CartItemModel.price` keeps carrying
  /// any price override; this is a separate, additional reduction.
  ///
  /// Passing [value] `<= 0` CLEARS the discount — all five fields go null. That is
  /// the only way back, deliberately, so a cleared line can never keep a stale
  /// reason.
  ///
  /// The raw type and value are stored so a percentage can be re-resolved when the
  /// quantity or unit price changes; see [_reResolveLineDiscount].
  ///
  /// Permission and validation are the CALLER's job
  /// (`LineDiscountService.canDiscount` / `.validate`) — this action is the write,
  /// not the gate, matching how [overrideLinePrice] trusts `PriceOverrideService`.
  @action
  Future<CartOperationResult> setLineDiscount({
    required String variantId,
    required DiscountType type,
    required double value,
    required String reason,
    String? note,
  }) async {
    final index = items.indexWhere((item) => item.variantId == variantId);
    if (index == -1) {
      return CartOperationResult(
        success: false,
        errorMessage: 'Item not found in cart',
      );
    }

    final item = items[index];
    final gross = item.price * item.qty;
    final clearing = value <= 0;

    final amount = clearing
        ? 0.0
        : LineDiscountService.resolveAmount(
            type: type,
            value: value,
            gross: gross,
          );

    // A free line is refused rather than clamped: "100% off" and "more than the
    // line" are both a deliberate no, not a silent zero.
    if (!clearing && amount >= gross) {
      return CartOperationResult(
        success: false,
        errorMessage: 'Discount cannot equal or exceed the line total',
      );
    }

    final trimmedNote = (note ?? '').trim();
    final taxInclusive = await _taxMode();

    final updatedItem = await _withPriceGst(CartItemModel.create(
      cartItemId: item.cartItemId,
      variantId: item.variantId,
      productId: item.productId,
      productName: item.productName,
      attributes: item.attributes,
      // price still carries any override — a discount stacks on top of it.
      price: item.price,
      qty: item.qty,
      barcode: item.barcode,
      gstRate: item.gstRate,
      hsnCode: item.hsnCode,
      categoryName: item.categoryName,
      taxInclusive: taxInclusive,
      originalPrice: item.originalPrice,
      overrideReason: item.overrideReason,
      overrideNote: item.overrideNote,
      lineDiscountType: clearing ? null : type.name,
      lineDiscountValue: clearing ? null : value,
      lineDiscountAmount: clearing ? null : amount,
      lineDiscountReason: clearing ? null : reason,
      lineDiscountNote: clearing || trimmedNote.isEmpty ? null : trimmedNote,
    ));

    await _repository.saveCartItem(updatedItem);

    // removeAt + insert, matching every other mutation here — an in-place
    // assignment does not always fire the observable.
    items.removeAt(index);
    items.insert(index, updatedItem);
    return CartOperationResult.success();
  }

  PriceGstRule? _priceRule;

  /// The price-based GST rule, read once and kept. [setPriceRule] is the only
  /// writer, so the cache can never go stale.
  Future<PriceGstRule> _loadPriceRule() async =>
      _priceRule ??= await gstService.getPriceRule();

  Future<PriceGstRule> getPriceRule() => _loadPriceRule();

  /// The ONLY way to change the price-based GST rule (Settings › Tax).
  Future<void> setPriceRule(PriceGstRule rule) async {
    if (!rule.isValid) return;
    await gstService.setPriceRule(rule);
    _priceRule = rule;
  }

  /// See [GstService.priceGstApplies].
  bool isGstByPrice(String productId) =>
      GstService.priceGstApplies(productStore.getProductById(productId));

  /// Gives [line] the rate its price per unit earns, after its own discount
  /// (decisions R1, R5, R8). Every cart write goes through here, so a price
  /// edit, line discount or quantity change moves the rate as it happens.
  /// Lines of fixed-rate products come back untouched. A bill discount is not
  /// counted here — that is the checkout pass (Phase 2).
  Future<CartItemModel> _withPriceGst(CartItemModel line) async {
    if (!isGstByPrice(line.productId)) return line;
    await _loadPriceRule();
    final p = GstService.priceGstFor(line.productId);
    if (p == null) return line;
    final taxInclusive = await _taxMode();
    final unit = PriceGstRule.unitValue(
          price: line.price,
          qty: line.qty,
          lineDiscount: line.lineDiscountAmount ?? 0,
        ) /
        p.pieces;
    final rate = p.rule.rateFor(unit, isTaxInclusive: taxInclusive);
    if (rate == line.gstRate) return line;
    return CartItemModel.create(
      cartItemId: line.cartItemId,
      variantId: line.variantId,
      productId: line.productId,
      productName: line.productName,
      attributes: line.attributes,
      price: line.price,
      qty: line.qty,
      barcode: line.barcode,
      gstRate: rate,
      hsnCode: line.hsnCode,
      discountAmount: line.discountAmount,
      categoryName: line.categoryName,
      taxInclusive: taxInclusive,
      tabIndex: line.tabIndex,
      originalPrice: line.originalPrice,
      overrideReason: line.overrideReason,
      overrideNote: line.overrideNote,
      lineDiscountType: line.lineDiscountType,
      lineDiscountValue: line.lineDiscountValue,
      lineDiscountAmount: line.lineDiscountAmount,
      lineDiscountReason: line.lineDiscountReason,
      lineDiscountNote: line.lineDiscountNote,
    );
  }

  /// Get effective GST rate using priority: Variant > Product > Default (0%)
  Future<double> _getEffectiveGstRate(VarianteModel variant, ProductModel product) async {
    if (!TaxFeature.enabled) return 0;

    // 1. Check variant level GST
    if (variant.taxRate != null && variant.taxRate! > 0) {
      return variant.taxRate!;
    }

    // 2. Check product level GST
    if (product.gstRate != null && product.gstRate! > 0) {
      return product.gstRate!;
    }

    // 3. Return default GST (0%)
    return await gstService.getDefaultGstRate();
  }

  /// Get effective HSN code using priority: Variant > Product
  String? _getEffectiveHsnCode(VarianteModel variant, ProductModel product) {
    // 1. Check variant level HSN
    if (variant.hsnCode != null && variant.hsnCode!.isNotEmpty) {
      return variant.hsnCode;
    }

    // 2. Check product level HSN
    if (product.hsnCode != null && product.hsnCode!.isNotEmpty) {
      return product.hsnCode;
    }

    return null;
  }

  @action
  Future<void> removeItem(String variantId) async {
    // Idempotent: if the item is already gone (rapid double-tap, or
    // decrementQuantity removing the last unit), no-op instead of throwing.
    final index = items.indexWhere((item) => item.variantId == variantId);
    if (index == -1) return;

    final item = items[index];

    await _repository.deleteCartItem(item.cartItemId);

    // Remove from observable list
    items.removeWhere((item) => item.variantId == variantId);
  }

  /// Set a cart line to an absolute quantity, as typed at the till.
  ///
  /// The absolute counterpart to [incrementQuantity] / [decrementQuantity],
  /// which are delta-only. Stock rules are IDENTICAL to [incrementQuantity] —
  /// the variant is re-read from the repository (another till or a GRN may have
  /// moved stock since this line was added) and a request over the ceiling is
  /// refused with the same [CartOperationResult.insufficientStock].
  ///
  /// `quantity == 0` REMOVES the line, matching what [decrementQuantity] does
  /// at a quantity of 1. Callers must only pass 0 on an explicit confirmation —
  /// an empty field mid-typing is not a zero.
  ///
  /// Rebuilds through [CartItemModel.create] so every derived figure (total,
  /// taxable, GST, CGST/SGST, tax-inclusive handling) comes from the one source
  /// of truth, and carries forward everything that must survive a quantity
  /// change — including the price override and its audit trail.
  @action
  Future<CartOperationResult> setQuantity(String variantId, double quantity) async {
    final index = items.indexWhere((item) => item.variantId == variantId);
    if (index == -1) {
      return CartOperationResult(
        success: false,
        errorMessage: 'Item not found in cart',
      );
    }

    if (quantity < 0) {
      return CartOperationResult(
        success: false,
        errorMessage: 'Quantity cannot be negative',
      );
    }

    // Zero means "take it off the bill", the same as decrementing from 1.
    if (quantity == 0) {
      await removeItem(variantId);
      return CartOperationResult.success();
    }

    // Typo guard, not a business rule — stock below is the real limit.
    if (quantity > kMaxCartLineQuantity) {
      return CartOperationResult(
        success: false,
        errorMessage: 'Maximum quantity is $kMaxCartLineQuantity',
      );
    }

    final item = items[index];
    if (quantity == item.qty) return CartOperationResult.success();

    // Re-read the variant for live stock, exactly as incrementQuantity does.
    final variant = await variantRepository.getVariantById(variantId);

    final availableStock =
        variant == null ? null : _stockLimit(item.productId, variant);
    if (availableStock != null) {
      if (quantity > availableStock) {
        return CartOperationResult.insufficientStock(
          available: availableStock,
          requested: quantity,
        );
      }
    }

    final taxInclusive = await _taxMode();

    // Percentage discounts follow the new quantity; flat ones are carried.
    final ld = _reResolveLineDiscount(item, item.price * quantity);

    final updatedItem = await _withPriceGst(CartItemModel.create(
      cartItemId: item.cartItemId,
      variantId: item.variantId,
      productId: item.productId,
      productName: item.productName,
      attributes: item.attributes,
      // Everything below must survive a quantity change. `price` carries any
      // override, and the three audit fields carry why — dropping them here
      // would silently reprice the line to catalogue on the first typed qty.
      price: item.price,
      qty: quantity,
      barcode: item.barcode,
      gstRate: item.gstRate,
      hsnCode: item.hsnCode,
      categoryName: item.categoryName,
      taxInclusive: taxInclusive,
      originalPrice: item.originalPrice,
      overrideReason: item.overrideReason,
      overrideNote: item.overrideNote,
      lineDiscountType: ld.type,
      lineDiscountValue: ld.value,
      lineDiscountAmount: ld.amount,
      lineDiscountReason: ld.reason,
      lineDiscountNote: ld.note,
    ));

    await _repository.saveCartItem(updatedItem);

    // removeAt + insert, matching every other mutation here — an in-place
    // assignment does not always fire the observable.
    items.removeAt(index);
    items.insert(index, updatedItem);
    return CartOperationResult.success();
  }

  /// The stock ceiling for a cart line, or `null` when there is none because
  /// the product sells on past zero (`allowOrderWhenOutOfStock`) — the same
  /// policy [addItem] applies, so `+`, a typed quantity and the first tap all
  /// agree. For a bundle the ceiling is what its components support.
  double? _stockLimit(String productId, VarianteModel variant) {
    final product = productStore.getProductById(productId);
    final held = _heldInOtherTabs(variant.varianteId);
    if (product == null) return variant.stockQty - held;
    if (product.sellsWhenOutOfStock) return null;
    return RetailInventoryService.calculateAvailableToSell(product, variant) -
        held;
  }

  /// Units of [variantId] sitting in open bills OTHER than the active one.
  /// The active tab's own lines are in [items]; its entry in [tabs] can lag.
  double _heldInOtherTabs(String variantId) {
    var held = 0.0;
    for (var i = 0; i < tabs.length; i++) {
      if (i == activeTabIndex) continue;
      for (final line in tabs[i].items) {
        if (line.variantId == variantId) held += line.qty;
      }
    }
    return held;
  }

  /// Lines this cart cannot be checked out with, as "name: need X, Y in
  /// stock" — the last stock check before a sale is written.
  ///
  /// The cart gates guard each line as it is added, but not two open bills
  /// taking the same shelf, a parked sale restored after its stock sold, or a
  /// bundle and its own component in one cart. So demand is summed per
  /// STOCK-HOLDING variant (a bundle line expands into its components; a quick
  /// item needs none) and compared with live stock. Variants whose product
  /// sells past zero are exempt. Empty means the cart can be sold.
  Future<List<String>> checkoutShortfalls() async {
    final need = <String, double>{};
    for (final line in items) {
      final product = productStore.getProductById(line.productId);
      if (product == null) continue; // quick item — no stock
      if (product.isBundle) {
        final components =
            bundleRepository.getBundleForVariant(line.variantId)?.components;
        if (components == null) continue;
        for (final c in components) {
          need[c.componentVariantId] =
              (need[c.componentVariantId] ?? 0) + line.qty * c.quantity;
        }
      } else {
        need[line.variantId] = (need[line.variantId] ?? 0) + line.qty;
      }
    }

    final shortfalls = <String>[];
    for (final entry in need.entries) {
      final variant = await productStore.getVariantById(entry.key);
      if (variant == null) continue;
      final product = productStore.getProductById(variant.productId);
      if (product?.sellsWhenOutOfStock ?? false) continue;
      if (entry.value > variant.stockQty + 1e-9) {
        final name = product?.productName ?? 'Item';
        final label = variant.hasAttributes
            ? '$name (${variant.variantDescription})'
            : name;
        final onHand = variant.stockQty < 0 ? 0.0 : variant.stockQty;
        shortfalls.add('$label: need ${CartOperationResult.formatQty(entry.value)}, '
            '${CartOperationResult.formatQty(onHand)} in stock');
      }
    }
    return shortfalls;
  }

  @action
  Future<CartOperationResult> incrementQuantity(String variantId) async {
    final index = items.indexWhere((item) => item.variantId == variantId);
    if (index == -1) {
      return CartOperationResult(success: false, errorMessage: 'Item not found in cart');
    }

    final item = items[index];

    // Fetch current variant stock from repository for validation
    final variant = await variantRepository.getVariantById(variantId);

    // A loose-goods line steps by a fraction (0.25 kg), a piece line by 1.
    final requestedQty = item.qty + (variant?.quantityStep ?? 1.0);

    // Validate stock if variant is found
    final availableStock =
        variant == null ? null : _stockLimit(item.productId, variant);
    if (availableStock != null) {
      if (requestedQty > availableStock) {
        return CartOperationResult.insufficientStock(
          available: availableStock,
          requested: requestedQty,
        );
      }
    }

    // Check if tax inclusive mode is enabled
    final taxInclusive = await _taxMode();

    final ld = _reResolveLineDiscount(item, item.price * requestedQty);

    final updatedItem = await _withPriceGst(CartItemModel.create(
      cartItemId: item.cartItemId,
      variantId: item.variantId,
      productId: item.productId,
      productName: item.productName,
      attributes: item.attributes,
      price: item.price,
      qty: requestedQty,
      barcode: item.barcode,
      gstRate: item.gstRate,
      hsnCode: item.hsnCode,
      categoryName: item.categoryName,
      taxInclusive: taxInclusive,
      originalPrice: item.originalPrice,
      overrideReason: item.overrideReason,
      overrideNote: item.overrideNote,
      lineDiscountType: ld.type,
      lineDiscountValue: ld.value,
      lineDiscountAmount: ld.amount,
      lineDiscountReason: ld.reason,
      lineDiscountNote: ld.note,
    ));

    await _repository.saveCartItem(updatedItem);

    // Update in observable list - use removeAt + insert for better reactivity
    items.removeAt(index);
    items.insert(index, updatedItem);
    return CartOperationResult.success();
  }

  @action
  Future<void> decrementQuantity(String variantId) async {
    final index = items.indexWhere((item) => item.variantId == variantId);
    if (index != -1) {
      final item = items[index];
      final variant = await variantRepository.getVariantById(variantId);
      final step = variant?.quantityStep ?? 1.0;
      if (item.qty > step) {
        final updatedQty = item.qty - step;

        // Check if tax inclusive mode is enabled
        final taxInclusive = await _taxMode();

        final ld = _reResolveLineDiscount(item, item.price * updatedQty);

        final updatedItem = await _withPriceGst(CartItemModel.create(
          cartItemId: item.cartItemId,
          variantId: item.variantId,
          productId: item.productId,
          productName: item.productName,
          attributes: item.attributes,
          price: item.price,
          qty: updatedQty,
          barcode: item.barcode,
          gstRate: item.gstRate,
          hsnCode: item.hsnCode,
          categoryName: item.categoryName,
          taxInclusive: taxInclusive,
          originalPrice: item.originalPrice,
          overrideReason: item.overrideReason,
          overrideNote: item.overrideNote,
          lineDiscountType: ld.type,
          lineDiscountValue: ld.value,
          lineDiscountAmount: ld.amount,
          lineDiscountReason: ld.reason,
          lineDiscountNote: ld.note,
        ));

        await _repository.saveCartItem(updatedItem);

        // Update in observable list - use removeAt + insert for better reactivity
        items.removeAt(index);
        items.insert(index, updatedItem);
      } else {
        await removeItem(variantId);
      }
    }
  }

  @action
  Future<void> clearCart() async {
    await _repository.clearCartItems();
    items.clear();
    // The sale is over — drop the discount/loyalty so they can't leak onto
    // the next customer.
    resetBillingInputs();
  }

  /// Check if a variant is in cart
  bool isInCart(String variantId) {
    return items.any((item) => item.variantId == variantId);
  }

  /// Get quantity of a variant in cart
  double getQuantity(String variantId) {
    for (var item in items) {
      if (item.variantId == variantId) {
        return item.qty;
      }
    }
    return 0;
  }

  /// Get display name for cart item (with variant details).
  ///
  /// Reads the item's own stored attributes, falling back to the legacy
  /// columns for lines added before generic attributes existed.
  String getDisplayName(CartItemModel item) {
    final descriptor = attributeStore.describeAttributes(
      item.attributes,
      separator: ' - ',
    );
    return descriptor.isEmpty
        ? item.productName
        : '${item.productName} - $descriptor';
  }

  /// Get available stock for a variant
  Future<double> getAvailableStock(String variantId) async {
    final variant = await variantRepository.getVariantById(variantId);
    return variant?.stockQty ?? 0;
  }

  /// Check if can add more of a variant to cart
  Future<bool> canAddMore(String variantId) async {
    final currentQty = getQuantity(variantId);
    final availableStock = await getAvailableStock(variantId);
    return currentQty < availableStock;
  }
  @action
  setactiveTab(int index){
    activeTabIndex = index;
  }

  // ==================== TAB MANAGEMENT METHODS ====================

  /// Get current active tab
  @computed
  BillingTabModel? get activeTab {
    if (tabs.isEmpty || activeTabIndex >= tabs.length) return null;
    return tabs[activeTabIndex];
  }

  /// Label for the tab at [index] — a customer name once one is attached,
  /// otherwise its 1-based position.
  ///
  /// Derived from POSITION rather than the stored `name`, because that name is
  /// stamped once at creation and never revisited. Closing a middle tab left
  /// "Tab 1, Tab 3" on screen, and since [createNewTab] numbers by
  /// `tabs.length + 1` the next New button then minted a SECOND "Tab 3".
  /// Numbering is a function of order, so it is computed, not stored.
  String tabLabel(int index) {
    if (index >= 0 && index < tabs.length) {
      final customer = tabs[index].customerName;
      if (customer != null && customer.isNotEmpty) return customer;
    }
    return 'Tab ${index + 1}';
  }

  /// Create a new tab
  @action
  Future<void> createNewTab() async {
    // Persist the current tab's cart before switching away from it,
    // otherwise its items never make it into its BillingTabModel and
    // _loadActiveTabItems() below wipes them from view.
    await _saveCurrentTabItems();

    final tabNumber = tabs.length + 1;
    final newTab = BillingTabModel(
      id: const Uuid().v4(),
      name: 'Tab $tabNumber',
      items: [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    await _repository.saveTab(newTab);

    // Add to tabs list
    tabs.add(newTab);

    // Switch to the new tab
    activeTabIndex = tabs.length - 1;
    _loadActiveTabItems();
  }

  /// Switch to a different tab
  @action
  Future<void> switchTab(int index) async {
    if (index < 0 || index >= tabs.length) return;

    // Save current tab items before switching
    await _saveCurrentTabItems();

    // Switch to new tab
    activeTabIndex = index;
    _loadActiveTabItems();
  }

  /// Close a tab
  @action
  Future<void> closeTab(int index) async {
    if (index < 0 || index >= tabs.length) return;
    if (tabs.length <= 1) {
      // Don't allow closing the last tab, just clear it instead
      await clearCart();
      return;
    }

    final tabToClose = tabs[index];

    await _repository.deleteTab(tabToClose.id);

    // Remove from tabs list
    tabs.removeAt(index);

    // Adjust active tab index if necessary
    if (activeTabIndex >= tabs.length) {
      activeTabIndex = tabs.length - 1;
    } else if (activeTabIndex > index) {
      activeTabIndex--;
    }

    // Load items for the new active tab
    _loadActiveTabItems();
  }

  /// Save current tab items to tab model and Hive
  Future<void> _saveCurrentTabItems() async {
    if (tabs.isEmpty || activeTabIndex >= tabs.length) return;

    final currentTab = tabs[activeTabIndex];
    final updatedTab = currentTab.copyWith(
      items: List<CartItemModel>.from(items),
      updatedAt: DateTime.now(),
    );

    await _repository.saveTab(updatedTab);

    // Update in observable list
    tabs[activeTabIndex] = updatedTab;
  }

  // ==================== TAB-PERSISTING WRAPPERS ====================
  //
  // Every cart mutation the POS makes must go through one of these, NOT the
  // bare method. The bare methods save the line to the cart box, but
  // [_loadActiveTabItems] restores from the ACTIVE TAB's snapshot — so a change
  // that never refreshed the snapshot is lost if the app dies before the next
  // tab switch (which is the only other thing that saves it). These wrappers
  // are the single place that closes that gap; do not inline
  // [_saveCurrentTabItems] at a call site instead.

  @action
  Future<CartOperationResult> addItemToTab(
    ProductModel product,
    VarianteModel variant, {
    Category? category,
    double? priceOverride,
    double? gstRateOverride,
    double qty = 1,
    double? originalPrice,
    String? overrideReason,
    String? overrideNote,
    String? lineDiscountType,
    double? lineDiscountValue,
    String? lineDiscountReason,
    String? lineDiscountNote,
    bool ignoreStock = false,
  }) async {
    final result = await addItem(
      product,
      variant,
      category: category,
      priceOverride: priceOverride,
      gstRateOverride: gstRateOverride,
      qty: qty,
      originalPrice: originalPrice,
      overrideReason: overrideReason,
      overrideNote: overrideNote,
      lineDiscountType: lineDiscountType,
      lineDiscountValue: lineDiscountValue,
      lineDiscountReason: lineDiscountReason,
      lineDiscountNote: lineDiscountNote,
      ignoreStock: ignoreStock,
    );
    if (result.success) {
      await _saveCurrentTabItems();
    }
    return result;
  }

  /// Ad-hoc line, persisted to the active tab. See [addQuickItem].
  @action
  Future<CartOperationResult> addQuickItemToTab({
    required String name,
    required double price,
    double gstRate = 0,
    int qty = 1,
  }) async {
    final result = await addQuickItem(
      name: name,
      price: price,
      gstRate: gstRate,
      qty: qty,
    );
    if (result.success) {
      await _saveCurrentTabItems();
    }
    return result;
  }

  @action
  Future<void> removeItemFromTab(String variantId) async {
    await removeItem(variantId);
    await _saveCurrentTabItems();
  }

  @action
  Future<CartOperationResult> incrementQuantityInTab(String variantId) async {
    final result = await incrementQuantity(variantId);
    if (result.success) {
      await _saveCurrentTabItems();
    }
    return result;
  }

  @action
  Future<void> decrementQuantityInTab(String variantId) async {
    await decrementQuantity(variantId);
    await _saveCurrentTabItems();
  }

  /// Absolute quantity, persisted to the active tab.
  ///
  /// Saves on success AND on a zero (which removes the line) — [setQuantity]
  /// reports success for both, and a removal that is not snapshotted comes back
  /// from the dead on restart.
  @action
  Future<CartOperationResult> setQuantityInTab(
    String variantId,
    double quantity,
  ) async {
    final result = await setQuantity(variantId, quantity);
    if (result.success) {
      await _saveCurrentTabItems();
    }
    return result;
  }

  /// Line discount, persisted to the active tab.
  ///
  /// Same durability reason as the quantity wrappers above: a discount that only
  /// reached the cart box would vanish on restart.
  @action
  Future<CartOperationResult> setLineDiscountInTab({
    required String variantId,
    required DiscountType type,
    required double value,
    required String reason,
    String? note,
  }) async {
    final result = await setLineDiscount(
      variantId: variantId,
      type: type,
      value: value,
      reason: reason,
      note: note,
    );
    if (result.success) {
      await _saveCurrentTabItems();
    }
    return result;
  }

  /// Price override, persisted to the active tab.
  ///
  /// Same durability reason as the quantity wrappers above: an override that
  /// only reached the cart box would revert to catalogue price on restart.
  @action
  Future<CartOperationResult> overrideLinePriceInTab({
    required String variantId,
    required double newPrice,
    required String reason,
    String? note,
  }) async {
    final result = await overrideLinePrice(
      variantId: variantId,
      newPrice: newPrice,
      reason: reason,
      note: note,
    );
    if (result.success) {
      await _saveCurrentTabItems();
    }
    return result;
  }

  @action
  Future<void> clearCartAndSave() async {
    await clearCart();
    await _saveCurrentTabItems();
  }

  /// Id of the billing tab being worked on, or null with no tabs.
  String? get activeTabId =>
      tabs.isEmpty || activeTabIndex >= tabs.length
          ? null
          : tabs[activeTabIndex].id;

  /// Takes the lines of a sale that is already saved off the tab it was
  /// billed from (BLK-13B recovery), so that cart can never be checked out
  /// again. Only those lines: anything else on the tab, and every other tab,
  /// is left alone. Running it again changes nothing.
  Future<void> removeSoldLines(String? tabId, Set<String> cartItemIds) async {
    for (final id in cartItemIds) {
      await _repository.deleteCartItem(id);
    }
    final index = tabs.indexWhere((t) => t.id == tabId);
    if (index < 0) return;
    final tab = tabs[index];
    final kept =
        tab.items.where((i) => !cartItemIds.contains(i.cartItemId)).toList();
    if (kept.length == tab.items.length) return;
    final updated = tab.copyWith(items: kept, updatedAt: DateTime.now());
    await _repository.saveTab(updated);
    runInAction(() {
      tabs[index] = updated;
      if (index == activeTabIndex) {
        items
          ..clear()
          ..addAll(kept);
        resetBillingInputs();
      }
    });
  }

  /// Update tab customer info
  @action
  Future<void> updateTabCustomerInfo(String? name, String? phone) async {
    if (tabs.isEmpty || activeTabIndex >= tabs.length) return;

    final currentTab = tabs[activeTabIndex];
    final updatedTab = currentTab.copyWith(
      customerName: name,
      customerPhone: phone,
      updatedAt: DateTime.now(),
    );

    await _repository.saveTab(updatedTab);

    // Update in observable list
    tabs[activeTabIndex] = updatedTab;
  }

  /// Clear all tabs
  @action
  Future<void> clearAllTabs() async {
    await _repository.clearTabs();
    tabs.clear();
    _createInitialTab();
    activeTabIndex = 0;
    _loadActiveTabItems();
  }


}