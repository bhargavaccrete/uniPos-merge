import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppSettings {
  // Private constructor (no instance creation)
  AppSettings._();

  /// ---- Default Values ----
  static const String _roundOffPrefKey = 'selectedRoundOffValue';
  static const String _roundOffDefault = '1.00';

  static final Map<String, bool> _defaultSettingValues = {
    // Layout Settings
    "Item Image": true,
    "Item Price": true,
    "Round Off": false,
    // Menu tab layout: false = list (default), true = grid view.
    "Menu Grid View": false,
    // List view only: keep every opened category expanded (don't auto-collapse
    // the previous). OFF (default) = accordion, one category open at a time.
    "Keep Categories Open": false,

    // Input & Interaction
    "Visual Keyboard": false,

    // Order Processing
    // "Auto Print KOT On Delete Item": false, // ❌ NOT IMPLEMENTED - Commented out
    // "Estimate": false, // ✅ WORKING
    "Generate KOT": false, // ✅ WORKING
    // "Show Payment Method": false, // ❌ NOT IMPLEMENTED - Commented out
    "Tax Is Inclusive": false, // ✅ WORKING
    "Discount On Items": false, // ✅ WORKING
    "Decimal Precision": true, // 🔢 Decimal places control
    // When ON, paying a dine-in table instantly serves + completes it (settle →
    // past COMPLETED). OFF (default) = current settle-then-serve behavior.
    "Auto Serve Dine In On Payment": false,
    // Show the live cart on a customer-facing second screen (dual-screen POS).
    "Customer Display": false,
    // Customer screen idle view: list accepted payment methods.
    "Customer Display Payments": true,

    // Staff & Shifts
    "Shift Handover": true, // Enable 2-step cash handover between staff shifts
    "Auto Close Stale Shift": true,

    // Inventory
    "Low Stock Alerts": true, // Master switch for low-stock badge + toast

    // Refunds
    "Allow Refunds": true, // Master switch — when off, the Refund option is hidden everywhere



    // Printing
    // "Label Printer": false, // ❌ NOT IMPLEMENTED - Commented out
    // "Section Wise Print": false, // ❌ NOT IMPLEMENTED - Commented out
    // "auto Print End Day Summary": false, // ❌ NOT IMPLEMENTED - Commented out
    // "Print End Day Extra Details": false,
    // "Print Qr Code For E-Incoice": false, // ❌ NOT IMPLEMENTED - Commented out
    // "Show Payment Method (Quick Settle)": false, // ❌ NOT IMPLEMENTED - Commented out
    // "Auto Print Kot of New Local Other": false, // ❌ NOT IMPLEMENTED - Commented out

    // // Online Order Settings
    // "Online Order Notification": false,
    // "Online Order Bill Auto Print": false,
    // "Online Order Auto Kot Print": false,
  };

  /// ---- Grouped Settings for UI ----
  static final Map<String, List<String>> groupedSettings = {
    "Layout Settings": [
      "Item Image",
      "Item Price",
      "Menu Grid View",
      "Keep Categories Open",
      "Round Off",
    ],
    "Input & Interaction": [
      "Visual Keyboard",
    ],
    "Order Processing": [
      // "Auto Print KOT On Delete Item", // ❌ NOT IMPLEMENTED - Commented out
      // "Estimate", // ✅ WORKING
      "Generate KOT", // ✅ WORKING
      // "Show Payment Method", // ❌ NOT IMPLEMENTED - Commented out
      "Tax Is Inclusive", // ✅ WORKING
      // "Discount On Items", // ❌ NOT SHOWING IN UI - Commented out
    ],
    "Inventory": [
      "Low Stock Alerts",
    ],
    // "Printing": [
    //   // "Label Printer", // ❌ NOT IMPLEMENTED - Commented out
    //   // "Section Wise Print", // ❌ NOT IMPLEMENTED - Commented out
    //   // "auto Print End Day Summary", // ❌ NOT IMPLEMENTED - Commented out
    //   "Print End Day Extra Details",
    //   // "Print Qr Code For E-Incoice", // ❌ NOT IMPLEMENTED - Commented out
    //   // "Show Payment Method (Quick Settle)", // ❌ NOT IMPLEMENTED - Commented out
    //   // "Auto Print Kot of New Local Other", // ❌ NOT IMPLEMENTED - Commented out
    // ],
    // "Online Order Settings": [
    //   "Online Order Notification",
    //   "Online Order Bill Auto Print",
    //   "Online Order Auto Kot Print",
    // ],
  };

  /// ---- Notifiers ----
  static final ValueNotifier<Map<String, bool>> settingsNotifier =
  ValueNotifier(Map.from(_defaultSettingValues));

  static final ValueNotifier<String> roundOffNotifier =
  ValueNotifier(_roundOffDefault);

  static const String _refundWindowKey = 'refundWindowMinutes';
  static const int _refundWindowDefault = 60;
  static final ValueNotifier<int> refundWindowNotifier =
      ValueNotifier(_refundWindowDefault);

  /// Host character on the customer-facing screen: `ava` or `arjun`.
  static const String _customerCharacterKey = 'customerDisplayCharacter';
  static const String _customerCharacterDefault = 'ava';
  static final ValueNotifier<String> customerCharacterNotifier =
      ValueNotifier(_customerCharacterDefault);

  static const String _lowStockThresholdKey = 'lowStockThreshold';
  static const double _lowStockThresholdDefault = 5.0;
  static final ValueNotifier<double> lowStockThresholdNotifier =
      ValueNotifier(_lowStockThresholdDefault);

  static const String _maxSessionDurationHoursKey = 'maxSessionDurationHours';
  static const int _maxSessionDurationHoursDefault = 24;
  static final ValueNotifier<int> maxSessionDurationHoursNotifier =
      ValueNotifier(_maxSessionDurationHoursDefault);

  /// ---- Public Getters ----
  static Map<String, bool> get values => settingsNotifier.value;
  static String get selectedRoundOffValue => roundOffNotifier.value;
  static int get refundWindowMinutes => refundWindowNotifier.value;

  /// Master switch + global default threshold for low-stock alerts.
  static bool get lowStockAlertsEnabled => values["Low Stock Alerts"] ?? true;

  /// Master switch for refunds. When false, refunds are not offered anywhere.
  static bool get refundsEnabled => values["Allow Refunds"] ?? true;
  static double get lowStockThreshold => lowStockThresholdNotifier.value;

  static bool get autoCloseStaleShift => values["Auto Close Stale Shift"] ?? true;
  static int get maxSessionDurationHours => maxSessionDurationHoursNotifier.value;

  static Future<void> updateLowStockThreshold(double value) async {
    lowStockThresholdNotifier.value = value;
    await _save();
  }

  static bool getSetting(String key) => values[key] ?? false;

  /// ---- Update Methods ----
  static Future<void> updateSetting(String key, bool newValue) async {
    final updated = Map<String, bool>.from(values);
    updated[key] = newValue;
    settingsNotifier.value = updated;
    await _save();
  }

  static Future<void> updateCustomerCharacter(String id) async {
    customerCharacterNotifier.value = id;
    await _save();
  }

  static Future<void> updateRoundOffValue(String newValue) async {
    roundOffNotifier.value = newValue;
    await _save();
  }

  static Future<void> updateRefundWindow(int minutes) async {
    refundWindowNotifier.value = minutes;
    await _save();
  }

  static Future<void> updateMaxSessionDurationHours(int hours) async {
    maxSessionDurationHoursNotifier.value = hours;
    await _save();
  }

  static Future<void> resetToDefaults() async {
    settingsNotifier.value = Map.from(_defaultSettingValues);
    roundOffNotifier.value = _roundOffDefault;
    customerCharacterNotifier.value = _customerCharacterDefault;
    refundWindowNotifier.value = _refundWindowDefault;
    lowStockThresholdNotifier.value = _lowStockThresholdDefault;
    maxSessionDurationHoursNotifier.value = _maxSessionDurationHoursDefault;
    await _save();
  }

  /// ---- Persistence ----
  static Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    values.forEach((key, value) => prefs.setBool(key, value));
    await prefs.setString(_roundOffPrefKey, selectedRoundOffValue);
    await prefs.setString(_customerCharacterKey, customerCharacter);
    await prefs.setInt(_refundWindowKey, refundWindowMinutes);
    await prefs.setDouble(_lowStockThresholdKey, lowStockThreshold);
    await prefs.setInt(_maxSessionDurationHoursKey, maxSessionDurationHours);
  }

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final loaded = Map<String, bool>.from(_defaultSettingValues);

    for (var key in loaded.keys) {
      loaded[key] = prefs.getBool(key) ?? loaded[key]!;
    }

    settingsNotifier.value = loaded;
    roundOffNotifier.value =
        prefs.getString(_roundOffPrefKey) ?? _roundOffDefault;
    customerCharacterNotifier.value =
        prefs.getString(_customerCharacterKey) ?? _customerCharacterDefault;
    refundWindowNotifier.value =
        prefs.getInt(_refundWindowKey) ?? _refundWindowDefault;
    lowStockThresholdNotifier.value =
        prefs.getDouble(_lowStockThresholdKey) ?? _lowStockThresholdDefault;
    maxSessionDurationHoursNotifier.value =
        prefs.getInt(_maxSessionDurationHoursKey) ?? _maxSessionDurationHoursDefault;
  }


// -------- Optional: Individual Getters --------
  static bool get showItemImage => values["Item Image"] ?? true;
  static bool get showItemPrice => values["Item Price"] ?? true;
  // static bool get showDefaultItemImage => values["Item Default Image"] ?? false;
  // `values` always holds every default key, so this fallback is never hit; it
  // matches the stored default (OFF) so the code states the real behaviour.
  static bool get roundOff => values["Round Off"] ?? false;

  /// The round-off step in force right now, 0 when rounding is off. Stamped on
  /// a settled order so a reprint rounds the way the bill was rounded.
  static double get roundOffStepForRecord =>
      roundOff ? (double.tryParse(selectedRoundOffValue) ?? 0) : 0;

  static bool get visualKeyboard => values["Visual Keyboard"] ?? false;
  static bool get shiftHandover => values["Shift Handover"] ?? true;

  // static bool get  sepratedQuantity => values["Separate Quantity"] ?? false;
  // static bool get autoPrintKotOnDelete => values["Auto Print KOT On Delete Item"] ?? false;
  // static bool get  estimate=> values["Estimate"] ?? false;
  static bool get generateKOT => values["Generate KOT"] ?? false;
  static bool get autoServeDineInOnPayment =>
      values["Auto Serve Dine In On Payment"] ?? false;
  static bool get customerDisplayEnabled =>
      values["Customer Display"] ?? false;
  static bool get customerDisplayPayments =>
      values["Customer Display Payments"] ?? true;
  static String get customerCharacter => customerCharacterNotifier.value;
  static bool get menuGridView => values["Menu Grid View"] ?? false;
  static bool get keepCategoriesOpen =>
      values["Keep Categories Open"] ?? false;

  static bool get showPaymentMethod => values["Show Payment Method"] ?? false;
  static bool get isTaxInclusive => values["Tax Is Inclusive"] ?? false;
  static bool get discountOnItems => values["Discount On Items"] ?? false;




 //  static bool get  labelPrinter => values["Label Printer"] ?? false;
 //  static bool get sectionWisePrint => values["Section Wise Print"] ?? false;
 //  static bool get  autoPrintEndDaySummary=> values["auto Print End Day Summary"] ?? false;
 //  static bool get printEndDayExtraDetails => values["Print End Day Extra Details"] ?? false;
 //  static bool get printQrCodeForEIncoice => values["Print Qr Code For E-Incoice"] ?? false;
 // static bool get showPaymentMethodQuickSettle => values["Show Payment Method (Quick Settle)"] ?? false;
 //  static bool get  printKotofNewLocalOther => values["Auto Print Kot of New Local Other"] ?? false;



  // static bool get onlineOrderNotification =>
  //     values["Online Order Notification"] ?? false;
  // static bool get onlineOrderAutoPrint =>
  //     values["Online Order Bill Auto Print"] ?? true;
  // static bool get onlineOrderKotPrint =>
  //     values["Online Order Auto Kot Print"] ?? true;
  //

}
