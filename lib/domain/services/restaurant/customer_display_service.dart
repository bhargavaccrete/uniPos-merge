import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mobx/mobx.dart';

import 'package:billberrylite/core/config/app_config.dart';
import 'package:billberrylite/core/di/service_locator.dart';
import 'package:billberrylite/data/models/restaurant/db/cartmodel_308.dart';
import 'package:billberrylite/domain/services/restaurant/cart_calculation_service.dart';
import 'package:billberrylite/domain/services/restaurant/customer_display_snapshot.dart';
import 'package:billberrylite/domain/services/retail/store_settings_service.dart';
import 'package:billberrylite/stores/payment_method_store.dart';
import 'package:billberrylite/presentation/widget/componets/common/money_scope.dart';
import 'package:billberrylite/util/common/upi_qr_helper.dart';
import 'package:billberrylite/util/restaurant/print_settings.dart';
import 'package:billberrylite/util/restaurant/staticswitch.dart';

/// Drives the customer-facing second screen (restaurant).
///
/// Source of what is shown, most specific first:
///  1. an order a cart/checkout screen pushed with [showOrder] (it has the
///     real discount / service charge and a reopened order's earlier items);
///  2. otherwise the live restaurant cart, priced with no discount.
/// A cart change drops (1) but keeps its earlier items, so a reopened order
/// still shows in full while the cashier adds to it.
class CustomerDisplayService {
  CustomerDisplayService._();
  static final CustomerDisplayService instance = CustomerDisplayService._();

  static const MethodChannel _channel =
      MethodChannel('billberry/customer_display');
  static const Duration _paidHold = Duration(seconds: 5);

  bool? _hasDisplay;
  bool _active = false;
  ReactionDisposer? _cartReaction;
  ReactionDisposer? _paymentReaction;
  Timer? _debounce;
  Timer? _paidTimer;

  String _storeName = '';
  Uint8List? _logo;
  bool _logoSent = false;

  List<CartItem> _baseItems = const [];
  List<CartItem>? _orderItems;
  CartCalculationService? _orderCalc;
  // Set on payment: closing checkout screens rebuild and would re-push the
  // paid order. Cleared by new cart activity or a cart screen opening.
  bool _orderPushBlocked = false;
  // Open order-taking screens (Start Order, cart, settle). The cart is kept
  // between visits, so with none open the customer sees the welcome screen.
  int _posScreens = 0;
  String? _lastSignature;

  // UPI "scan to pay" at settle. Config mirrors the printed bill's UPI box.
  String _upiId = '';
  String _upiPayee = '';
  Uint8List? _upiImage;
  double? _upiAmount;
  String? _upiQrKey;
  Uint8List? _upiQrPng;
  String _upiCaption = '';

  /// Whether this device has a customer-facing screen. Android only.
  Future<bool> hasDisplay() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    if (_hasDisplay != null) return _hasDisplay!;
    try {
      _hasDisplay =
          await _channel.invokeMethod<bool>('hasDisplay') ?? false;
    } catch (_) {
      _hasDisplay = false;
    }
    return _hasDisplay!;
  }

  /// Starts or stops to match the setting. Safe to call repeatedly (startup,
  /// setting toggled, business-mode reset — it re-attaches to the new store).
  Future<void> sync() async {
    final want = AppConfig.isRestaurant &&
        AppSettings.customerDisplayEnabled &&
        await hasDisplay();
    if (!want) return _stop();

    _cartReaction?.call();
    _cartReaction = reaction<String>(
      (_) => _cartSignature(restaurantCartStore.cartItems),
      (_) {
        _orderPushBlocked = false;
        _orderItems = null;
        _orderCalc = null;
        _clearUpi();
        _schedule();
      },
    );

    // A payment method added, removed, renamed or toggled updates the idle
    // screen's list.
    _paymentReaction?.call();
    _paymentReaction = reaction<String>(
      (_) => _paymentNames.join('|'),
      (_) => refresh(),
    );

    if (_active) return _schedule();
    _active = true;
    await _loadBranding();
    try {
      await _channel.invokeMethod('show');
    } catch (e) {
      debugPrint('[CustomerDisplay] show failed: $e');
    }
    _lastSignature = null;
    _schedule();
  }

  Future<void> _stop() async {
    _cartReaction?.call();
    _cartReaction = null;
    _paymentReaction?.call();
    _paymentReaction = null;
    _debounce?.cancel();
    _paidTimer?.cancel();
    _paidTimer = null;
    if (!_active) return;
    _active = false;
    _logoSent = false;
    _lastSignature = null;
    try {
      await _channel.invokeMethod('hide');
    } catch (_) {}
  }

  /// A cart/checkout screen shows its full order. [baseItems] are the
  /// already-ordered lines of a reopened order (kept if the cart changes).
  void showOrder({
    required List<CartItem> items,
    required CartCalculationService calc,
    List<CartItem> baseItems = const [],
    double? upiAmount,
  }) {
    if (!_active || _orderPushBlocked) return;
    _orderItems = List.of(items);
    _orderCalc = calc;
    _baseItems = List.of(baseItems);
    _setUpiAmount(upiAmount);
    _schedule();
  }

  void _clearUpi() {
    _upiAmount = null;
    _upiQrKey = null;
    _upiQrPng = null;
    _upiCaption = '';
  }

  /// UPI selected at settle → build (or reuse) the QR for [amount].
  void _setUpiAmount(double? amount) {
    if (amount == null || amount <= 0) {
      if (_upiAmount != null) _clearUpi();
      return;
    }
    final firstAppearance = _upiAmount == null;
    _upiAmount = amount;
    unawaited(_refreshUpiQr(reloadConfig: firstAppearance));
  }

  Future<void> _refreshUpiQr({required bool reloadConfig}) async {
    if (reloadConfig) await _loadUpiConfig();
    final amount = _upiAmount;
    if (amount == null) return;
    final embedAmount = PrintSettings.showUpiQrAmount && _upiId.isNotEmpty;
    final String? key = embedAmount
        ? 'amt|$_upiId|${amount.toStringAsFixed(2)}'
        : _upiImage != null
            ? 'img'
            : _upiId.isNotEmpty
                ? 'plain|$_upiId'
                : null;
    if (key == null) {
      _clearUpi();
      _upiAmount = amount; // keep: UPI still selected, just nothing to show
      _schedule();
      return;
    }
    if (key == _upiQrKey) return;
    final payee = _upiPayee.isNotEmpty ? _upiPayee : _storeName;
    Uint8List? png;
    try {
      png = key == 'img'
          ? _upiImage
          : await UpiQrHelper.generateQrBytes(_upiId,
              payee: payee, amount: embedAmount ? amount : null);
    } catch (e) {
      debugPrint('[CustomerDisplay] UPI QR failed: $e');
    }
    if (_upiAmount == null) return; // UPI deselected meanwhile
    _upiQrKey = key;
    _upiQrPng = png;
    _upiCaption = embedAmount ? 'Scan to pay ${formatMoney(amount)}' : 'Scan to pay';
    _schedule();
  }

  Future<void> _loadUpiConfig() async {
    try {
      final settings = StoreSettingsService();
      _upiId = (await settings.getUpiId())?.trim() ?? '';
      _upiPayee = (await settings.getUpiPayeeName())?.trim() ?? '';
      _upiImage = await settings.getUpiQrImage();
    } catch (e) {
      debugPrint('[CustomerDisplay] UPI config load failed: $e');
    }
  }

  void posScreenOpened() {
    _posScreens++;
    _schedule();
  }

  void posScreenClosed() {
    if (_posScreens > 0) _posScreens--;
    _schedule();
  }

  /// A cart screen opened for a new or reopened order.
  void beginOrder() {
    _orderPushBlocked = false;
  }

  /// The order screen closed: back to the live cart only.
  void releaseOrder() {
    if (!_active) return;
    _orderItems = null;
    _orderCalc = null;
    _baseItems = const [];
    _clearUpi();
    _schedule();
  }

  /// Payment done: "Thank you" with [amount] for 5 s, then the current state.
  void showPaid(double amount) {
    if (!_active) return;
    _orderPushBlocked = true;
    _orderItems = null;
    _orderCalc = null;
    _baseItems = const [];
    _clearUpi();
    _paidTimer?.cancel();
    _paidTimer = Timer(_paidHold, () {
      _paidTimer = null;
      _lastSignature = null;
      _schedule();
    });
    _send(CustomerDisplaySnapshot(
      mode: CustomerDisplayMode.paid,
      storeName: _storeName,
      paidAmount: formatMoney(amount),
      character: AppSettings.customerCharacter,
      showPayments: AppSettings.customerDisplayPayments,
    ));
  }

  Future<void> _loadBranding() async {
    try {
      final settings = StoreSettingsService();
      _storeName = (await settings.getStoreName()) ?? '';
      _logo = await settings.getStoreLogo();
    } catch (e) {
      debugPrint('[CustomerDisplay] branding load failed: $e');
    }
  }

  void _schedule() {
    if (!_active || _paidTimer != null) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 100), _publish);
  }

  void _publish() {
    if (!_active || _paidTimer != null) return;
    final List<CartItem> items = _posScreens == 0
        ? const []
        : _orderItems ?? [..._baseItems, ...restaurantCartStore.cartItems];
    if (items.isEmpty) {
      _send(CustomerDisplaySnapshot(
        mode: CustomerDisplayMode.idle,
        storeName: _storeName,
        character: AppSettings.customerCharacter,
        showPayments: AppSettings.customerDisplayPayments,
        paymentMethods: _paymentNames,
      ));
      return;
    }
    final calc = _orderCalc ??
        CartCalculationService(
          items: items,
          discountType: DiscountType.amount,
          discountValue: 0,
          isTaxInclusive: AppSettings.isTaxInclusive,
        );
    _send(CustomerDisplaySnapshot(
      mode: CustomerDisplayMode.cart,
      storeName: _storeName,
      lines: [for (final i in items) _line(i)],
      totals: _totals(calc),
      upiQr: _orderItems != null ? _upiQrPng : null,
      upiCaption: _orderItems != null && _upiQrPng != null ? _upiCaption : '',
      character: AppSettings.customerCharacter,
      showPayments: AppSettings.customerDisplayPayments,
    ));
  }

  /// Enabled payment methods, in their saved order. Reads observables, so a
  /// MobX reaction on it re-runs when the list changes.
  List<String> get _paymentNames {
    try {
      final enabled = [...locator<PaymentMethodStore>().enabledMethods]
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      return [for (final m in enabled) m.name];
    } catch (_) {
      return const [];
    }
  }

  /// A customer-screen setting (character, payment list) changed: republish.
  void refresh() {
    _lastSignature = null;
    _schedule();
  }

  void _send(CustomerDisplaySnapshot snapshot) {
    final map = snapshot.toMap();
    // QR bytes are large; the key identifies them for change detection.
    final signature = ({...map, 'upiQr': _upiQrKey}).toString();
    if (signature == _lastSignature) return;
    _lastSignature = signature;
    if (!_logoSent && _logo != null) {
      map['logo'] = _logo;
      _logoSent = true;
    }
    _channel.invokeMethod('update', map).catchError((Object e) {
      debugPrint('[CustomerDisplay] update failed: $e');
    });
  }

  static String _cartSignature(List<CartItem> items) =>
      items.map((i) => '${i.id}:${i.quantity}:${i.price}').join('|');

  static CustomerDisplayLine _line(CartItem item) {
    final detail = <String>[
      if ((item.variantName ?? '').isNotEmpty) item.variantName!,
      if ((item.weightDisplay ?? '').isNotEmpty) item.weightDisplay!,
      ...?item.choiceNames,
      ..._extras(item),
    ].join(' · ');
    return CustomerDisplayLine(
      name: item.title,
      detail: detail,
      quantity: item.quantity,
      amount: formatMoney(item.totalPrice),
    );
  }

  /// Extras grouped like the cashier's cart pane (`menu.dart`
  /// `_cartPaneExtras`): repeats collapse into `3x Olives(₹15.00)`.
  static List<String> _extras(CartItem item) {
    final extras = item.extras;
    if (extras == null || extras.isEmpty) return const [];
    final grouped = <String, (String, double, int)>{};
    for (final e in extras) {
      final name = (e['displayName'] ?? e['name'] ?? '').toString();
      if (name.isEmpty) continue;
      final price = (e['price'] as num?)?.toDouble() ?? 0.0;
      final qty = (e['quantity'] as num?)?.toInt() ?? 1;
      final key = '$name-${price.toStringAsFixed(2)}';
      final prev = grouped[key];
      grouped[key] = (name, price, (prev?.$3 ?? 0) + qty);
    }
    return [
      for (final (name, price, qty) in grouped.values)
        qty > 1
            ? '${qty}x $name(${formatMoney(price)})'
            : '$name(${formatMoney(price)})',
    ];
  }

  static List<CustomerDisplayTotal> _totals(CartCalculationService c) {
    final inclusive = c.isTaxInclusive ?? AppSettings.isTaxInclusive;
    return [
      CustomerDisplayTotal('Item Total', formatMoney(c.itemTotal)),
      if (c.discountAmount > 0)
        CustomerDisplayTotal('Discount', '- ${formatMoney(c.discountAmount)}'),
      if (c.totalGST > 0)
        CustomerDisplayTotal(
            inclusive ? 'Tax (incl.)' : 'Tax', formatMoney(c.totalGST)),
      if (c.serviceChargeAmount > 0)
        CustomerDisplayTotal(
            'Service Charge', formatMoney(c.serviceChargeAmount)),
      if (c.isDeliveryOrder && c.deliveryCharge > 0)
        CustomerDisplayTotal('Delivery Charge', formatMoney(c.deliveryCharge)),
      if (c.loyaltyRedemptionAmount > 0)
        CustomerDisplayTotal(
            'Points Redeemed', '- ${formatMoney(c.loyaltyRedemptionAmount)}'),
      if (c.roundOffAmount.abs() >= 0.005)
        CustomerDisplayTotal('Round Off', formatMoney(c.roundOffAmount)),
      CustomerDisplayTotal('Total', formatMoney(c.grandTotal),
          isGrandTotal: true),
    ];
  }
}
