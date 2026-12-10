import 'package:flutter/material.dart';
import 'package:billberrylite/domain/services/restaurant/customer_display_service.dart';
import 'package:flutter/services.dart';

import 'package:google_fonts/google_fonts.dart';
import 'package:billberrylite/presentation/screens/restaurant/start%20order/cart/cart.dart';
import 'package:uuid/uuid.dart';
import 'package:billberrylite/util/color.dart';
import 'package:billberrylite/util/common/app_responsive.dart';
import '../../../../../data/models/restaurant/db/cartmodel_308.dart';
import '../../../../../data/models/restaurant/db/ordermodel_309.dart';
import '../../../../../data/models/restaurant/db/pastordermodel_313.dart';
import '../../../../../domain/services/restaurant/cart_calculation_service.dart';
import '../../../../../domain/services/restaurant/day_management_service.dart';
import '../../../../widget/restaurant/opening_balance_dialog.dart';
import '../../../../../domain/services/restaurant/stock_gate.dart';
import '../../../../../domain/services/restaurant/place_new_order.dart';
import '../../../../../domain/services/restaurant/settle_new_order.dart';
import '../../../../../domain/services/restaurant/existing_order_update.dart';
import '../../../../../domain/services/restaurant/active_line_cancel.dart';
import '../../../../../domain/services/restaurant/kot_status_rule.dart';
import '../../../../../domain/services/restaurant/line_stock.dart';
import '../../../../../domain/services/restaurant/saved_service_charge.dart';
import '../../../../../domain/services/restaurant/notification_service.dart';
import '../../../../../util/common/currency_helper.dart';
import '../../../../../util/restaurant/staticswitch.dart';
import '../../../../../util/restaurant/restaurant_session.dart';

import '../../../../../data/models/common/customer_model_125.dart';
import '../../../../../core/di/service_locator.dart';
import '../../../../../core/config/tax_feature.dart';
import '../../../../../domain/services/retail/store_settings_service.dart';
import '../../../../../core/plan/plan_enforcement.dart';
import '../../../../../core/plan/plan_guard.dart';
import '../../../../../core/plan/entitlement_keys.dart';
import '../../../../../data/models/restaurant/db/item_cancellation_model_134.dart';
import '../../../../../data/repositories/restaurant/item_cancellation_repository.dart';
import '../../../../widget/componets/common/app_text_field.dart';
import '../../../../widget/componets/common/dialog_dispose_scope.dart';
import '../../tabbar/table.dart';
import '../startorder.dart';
import 'customerdetails.dart';
import '../../util/restaurant_print_helper.dart';
import '../../../../../server/websocket.dart' as ws;
import 'package:billberrylite/util/common/decimal_settings.dart';
import 'package:billberrylite/stores/payment_method_store.dart';

class Takeaway extends StatefulWidget {
  bool isexisting = false;
  final OrderModel? existingModel;
  String? selectedTableNo;
  final bool isdelivery;
  final bool isDineIn;
  final List<CartItemStatus> cartItems;
  final String? tableid;
  final VoidCallback? onAddItems;
  final Function(CartItem) onAddtoCart;
  final Function(CartItem) onIncreseQty;
  final Function(CartItem) onDecreseQty;
  final Function(CartItem, int)?
  onSetQty; // Set quantity directly (typed input)
  // Called AFTER an active item's cancellation is committed immediately, so the
  // parent can drop it from both the working list and the diff baseline.
  final void Function(CartItem item, int qty)? onCommitCancel;
  final int? Function(CartItem)? availableStockOf; // null = unlimited stock
  final List<CartItem>? originalActiveItems;
  final Map<String, int>? originalQuantities;
  final List<int>? currentKotBoundaries;
  final List<int>? currentKotNumbers;

  Takeaway({
    super.key,
    this.tableid,
    this.existingModel,
    required this.isexisting,
    required this.isdelivery,
    required this.cartItems,
    this.onAddItems,
    required this.onAddtoCart,
    required this.onIncreseQty,
    required this.onDecreseQty,
    this.onSetQty,
    this.onCommitCancel,
    this.availableStockOf,
    required this.isDineIn,
    this.selectedTableNo,
    this.originalActiveItems,
    this.originalQuantities,
    this.currentKotBoundaries,
    this.currentKotNumbers,
  });

  @override
  State<Takeaway> createState() => _TakeawayState();
}

class _TakeawayState extends State<Takeaway> {
  // One controller + focus node per cart item, so the quantity is an inline
  // editable field that stays in sync with − / + changes.
  final Map<String, TextEditingController> _qtyControllers = {};
  final Map<String, FocusNode> _qtyFocusNodes = {};
  // itemId → available stock, for items whose typed qty exceeds it. Kept visible
  // (not reverted) and used to DISABLE Place Order / Quick Settle until fixed.
  final Map<String, int> _overStock = {};

  // itemId → reason entered when cancelling an active (KOT'd) item. Read at
  // commit time (_updateExistingOrder) to write the item-cancellation audit.
  final Map<String, String> _cancelReasons = {};

  TextEditingController _qtyController(CartItem item) {
    final c = _qtyControllers.putIfAbsent(
      item.id,
      () => TextEditingController(text: item.quantity.toString()),
    );
    // Re-sync to the live quantity (e.g. after − / +), but never while the user
    // is mid-edit, or has an over-stock value we want to keep on screen.
    final focused = _qtyFocusNodes[item.id]?.hasFocus ?? false;
    if (!focused &&
        !_overStock.containsKey(item.id) &&
        c.text != item.quantity.toString()) {
      c.text = item.quantity.toString();
    }
    return c;
  }

  FocusNode _qtyFocusNode(CartItem item) =>
      _qtyFocusNodes.putIfAbsent(item.id, () => FocusNode());

  /// Live check on every keystroke — flags over-stock so the order buttons
  /// disable immediately (no need to tap away first). Does NOT change the cart.
  void _onQtyChanged(CartItem item, String text) {
    final n = int.tryParse(text.trim());
    final avail = widget.availableStockOf?.call(item); // null = unlimited
    final bool nowOver = n != null && avail != null && n > avail;
    final bool wasOver = _overStock.containsKey(item.id);
    setState(() {
      if (nowOver) {
        _overStock[item.id] = avail!;
      } else {
        _overStock.remove(item.id);
      }
    });
    // Warn once, when it first goes over (not on every keystroke).
    if (nowOver && !wasOver) {
      NotificationService.instance.showError(
        'Only $avail ${item.title} in stock',
      );
    }
  }

  /// Commit a typed quantity. Blank/invalid reverts. A value over available
  /// stock is KEPT visible and left flagged (orders stay blocked) — never
  /// silently clamped or auto-corrected.
  void _commitQty(CartItem item, String text) {
    final n = int.tryParse(text.trim());
    if (n == null || n < 1) {
      setState(() => _overStock.remove(item.id));
      _qtyController(item).text = item.quantity.toString();
      return;
    }
    final avail = widget.availableStockOf?.call(item); // null = unlimited
    if (avail != null && n > avail) {
      setState(() => _overStock[item.id] = avail); // keep typed value + flagged
      return;
    }
    setState(() => _overStock.remove(item.id));
    if (n != item.quantity && widget.onSetQty != null) {
      widget.onSetQty!(item, n);
    }
  }

  /// Gate for order actions — blocks if any item's typed qty exceeds stock,
  /// naming each item with its available stock and the entered amount.
  bool _stockOkToOrder() {
    if (_overStock.isEmpty) return true;
    final lines = <String>[];
    for (final w in widget.cartItems) {
      final it = w.item;
      if (_overStock.containsKey(it.id)) {
        final avail = _overStock[it.id]!;
        final entered = _qtyControllers[it.id]?.text.trim() ?? '';
        lines.add(
          entered.isEmpty
              ? '${it.title}: only $avail in stock'
              : '${it.title}: only $avail in stock, you entered $entered',
        );
      }
    }
    NotificationService.instance.showError(lines.join('\n'));
    return false;
  }

  // Active/NEW Label
  Widget _buildGroupedCartItems() {
    // If viewing an existing order, group by KOT number
    if (widget.isexisting && widget.existingModel != null) {
      return _buildKotGroupedItems();
    }

    // Otherwise, use the active/new grouping for new orders
    final activeItems = widget.cartItems
        .where((item) => item.isActive)
        .toList();
    final newItems = widget.cartItems.where((item) => !item.isActive).toList();

    return ListView(
      children: [
        // Active Items Section (always at top)
        if (activeItems.isNotEmpty)
          _buildItemSection('ACTIVE', AppColors.success, activeItems),

        // Add spacing between sections
        if (activeItems.isNotEmpty && newItems.isNotEmpty) SizedBox(height: 16),

        // New Items Section
        if (newItems.isNotEmpty)
          _buildItemSection('NEW', AppColors.info, newItems),
      ],
    );
  }

  // Group items by KOT number for existing orders
  Widget _buildKotGroupedItems() {
    if (widget.existingModel == null) return SizedBox();

    final existingModel = widget.existingModel!;
    final List<int> kotNumbers =
        widget.currentKotNumbers ?? existingModel.kotNumbers;
    final List<int> kotBoundaries =
        widget.currentKotBoundaries ?? existingModel.kotBoundaries;

    List<List<Widget>> kotGroups = []; // one entry per KOT, built oldest→newest
    final allItems = widget.cartItems;

    int startIndex = 0;
    for (int i = 0; i < kotNumbers.length; i++) {
      int endIndex = kotBoundaries[i];
      int kotNum = kotNumbers[i];

      // Get items for this KOT
      if (startIndex < allItems.length) {
        int actualEndIndex = endIndex > allItems.length
            ? allItems.length
            : endIndex;
        List<CartItemStatus> kotItems = allItems.sublist(
          startIndex,
          actualEndIndex,
        );

        if (kotItems.isNotEmpty) {
          // Separate active and new items within this KOT
          final activeKotItems = kotItems
              .where((item) => item.isActive)
              .toList();
          final newKotItems = kotItems.where((item) => !item.isActive).toList();

          final isCooked = KotStatusRule.isConsumed(
            existingModel.getKotStatus(kotNum),
          );

          final group = <Widget>[];

          // Show ACTIVE items for this KOT
          if (activeKotItems.isNotEmpty) {
            group.add(
              _buildItemSection(
                'KOT #$kotNum - ACTIVE${isCooked ? ' (Cooked)' : ''}',
                isCooked ? AppColors.warning : AppColors.success,
                activeKotItems,
                isCooked: isCooked,
              ),
            );
            group.add(SizedBox(height: 16));
          }

          // Show NEW items for this KOT
          if (newKotItems.isNotEmpty) {
            group.add(
              _buildItemSection('KOT #$kotNum - NEW', Colors.blue, newKotItems),
            );
            group.add(SizedBox(height: 16));
          }

          if (group.isNotEmpty) kotGroups.add(group);
        }

        startIndex = endIndex;
      }
    }

    // New items added beyond the last KOT — show them at the TOP so the cashier
    // sees what's being added without scrolling past the already-placed order.
    List<Widget> pendingSection = [];
    if (startIndex < allItems.length) {
      List<CartItemStatus> newItems = allItems.sublist(startIndex);
      if (newItems.isNotEmpty) {
        pendingSection.add(
          _buildItemSection(
            'NEW ITEMS (Pending KOT)',
            AppColors.warning,
            newItems,
          ),
        );
        pendingSection.add(SizedBox(height: 16));
      }
    }

    return ListView(
      // Pending items first, then KOTs newest→oldest so the latest order is on top.
      children: [...pendingSection, ...kotGroups.reversed.expand((g) => g)],
    );
  }

  Widget _buildItemSection(
    String title,
    Color color,
    List<CartItemStatus> items, {
    bool isCooked = false,
  }) {
    final sectionFs = AppResponsive.getValue<double>(
      context,
      mobile: 11,
      tablet: 13,
      desktop: 14,
    );
    final countFs = AppResponsive.getValue<double>(
      context,
      mobile: 10,
      tablet: 12,
      desktop: 13,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Container(
                width: 3,
                height: 14,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              SizedBox(width: 6),
              Text(
                title,
                style: GoogleFonts.poppins(
                  fontSize: sectionFs,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
              SizedBox(width: 6),
              Text(
                '${items.length}',
                style: GoogleFonts.poppins(
                  fontSize: countFs,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        ...items
            .map((item) => buildCartItemRow(item, isCooked: isCooked))
            .toList(),
      ],
    );
  }

  Widget buildCartItemRow(CartItemStatus wrapped, {bool isCooked = false}) {
    final item = wrapped.item;

    // Variant + weight on their own line, e.g. "Medium • 12 Inch"
    final List<String> detailParts = [];
    if (item.variantName != null && item.variantName!.isNotEmpty)
      detailParts.add(item.variantName!);
    if (item.weightDisplay != null && item.weightDisplay!.isNotEmpty)
      detailParts.add(item.weightDisplay!);
    final String? detailLine = detailParts.isNotEmpty
        ? detailParts.join(' • ')
        : null;

    // Choices — deduplicated, on a labeled line
    String? choiceLine;
    if (item.choiceNames != null && item.choiceNames!.isNotEmpty) {
      choiceLine = 'Choice: ${item.choiceNames!.toSet().join(', ')}';
    }

    // Extras — grouped by name with price, on a labeled line
    String? extraLine;
    if (item.extras != null && item.extras!.isNotEmpty) {
      Map<String, Map<String, dynamic>> groupedExtras = {};
      for (var extra in item.extras!) {
        String displayName;
        if (extra['displayName'] != null &&
            extra['displayName'].toString().isNotEmpty) {
          displayName = extra['displayName'];
        } else if (extra['categoryName'] != null &&
            extra['categoryName'].toString().isNotEmpty) {
          displayName = '${extra['categoryName']} - ${extra['name']}';
        } else {
          displayName = extra['name'] ?? 'Unknown';
        }
        final double price = extra['price']?.toDouble() ?? 0.0;
        final int itemQuantity = extra['quantity']?.toInt() ?? 1;
        String key = '$displayName-${price.toStringAsFixed(2)}';
        if (groupedExtras.containsKey(key)) {
          groupedExtras[key]!['quantity'] =
              (groupedExtras[key]!['quantity'] as int) + itemQuantity;
        } else {
          groupedExtras[key] = {
            'displayName': displayName,
            'price': price,
            'quantity': itemQuantity,
          };
        }
      }
      final parts = groupedExtras.entries.map((e) {
        final d = e.value;
        final qty = d['quantity'] as int;
        final name = d['displayName'] as String;
        final price = d['price'] as double;
        return qty > 1
            ? '${qty}x $name(${CurrencyHelper.currentSymbol}${DecimalSettings.formatAmount(price)})'
            : '$name(${CurrencyHelper.currentSymbol}${DecimalSettings.formatAmount(price)})';
      }).toList();
      if (parts.isNotEmpty) extraLine = 'Extra: ${parts.join(', ')}';
    }

    final nameFs = AppResponsive.getValue<double>(
      context,
      mobile: 14,
      tablet: 16,
      desktop: 17,
    );
    final variantFs = AppResponsive.getValue<double>(
      context,
      mobile: 12,
      tablet: 14,
      desktop: 15,
    );
    final modFs = AppResponsive.getValue<double>(
      context,
      mobile: 11,
      tablet: 13,
      desktop: 14,
    );
    final qtyFs = AppResponsive.getValue<double>(
      context,
      mobile: 15,
      tablet: 17,
      desktop: 18,
    );
    final priceFs = AppResponsive.getValue<double>(
      context,
      mobile: 14,
      tablet: 16,
      desktop: 17,
    );
    final iconSize = AppResponsive.getValue<double>(
      context,
      mobile: 16,
      tablet: 18,
      desktop: 20,
    );
    final btnPad = AppResponsive.getValue<double>(
      context,
      mobile: 5,
      tablet: 7,
      desktop: 8,
    );
    final priceWidth = AppResponsive.getValue<double>(
      context,
      mobile: 75,
      tablet: 95,
      desktop: 115,
    );
    final hPad = AppResponsive.getValue<double>(
      context,
      mobile: 12,
      tablet: 16,
      desktop: 20,
    );
    final vPad = AppResponsive.getValue<double>(
      context,
      mobile: 5,
      tablet: 7,
      desktop: 8,
    );

    return Container(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad + 3),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      child: Row(
        children: [
          // Item name + variant + modifiers
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Item name
                Text(
                  item.title,
                  style: GoogleFonts.poppins(
                    fontSize: nameFs,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                // Variant • weight on its own line
                if (detailLine != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      detailLine,
                      style: GoogleFonts.poppins(
                        fontSize: variantFs,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                // Choices — labeled line
                if (choiceLine != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      choiceLine,
                      style: GoogleFonts.poppins(
                        fontSize: modFs,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                // Extras — labeled line
                if (extraLine != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      extraLine,
                      style: GoogleFonts.poppins(
                        fontSize: modFs,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(width: 8),
          // Qty controls
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!wrapped.isActive) ...[
                InkWell(
                  onTap: () {
                    _overStock.remove(
                      item.id,
                    ); // adjusting via buttons clears the flag
                    widget.onDecreseQty(item);
                  },
                  child: Container(
                    padding: EdgeInsets.all(btnPad),
                    decoration: BoxDecoration(
                      border: Border.all(color: AppColors.divider),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(
                      Icons.remove,
                      size: iconSize,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                Container(
                  width: 48,
                  margin: EdgeInsets.symmetric(horizontal: 6),
                  child: TextField(
                    controller: _qtyController(item),
                    focusNode: _qtyFocusNode(item),
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: GoogleFonts.poppins(
                      fontSize: qtyFs,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 8,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: BorderSide(color: AppColors.divider),
                      ),
                    ),
                    onChanged: (v) => _onQtyChanged(item, v),
                    onSubmitted: (v) {
                      _commitQty(item, v);
                      _qtyFocusNode(item).unfocus();
                    },
                    onTapOutside: (_) {
                      _commitQty(item, _qtyController(item).text);
                      _qtyFocusNode(item).unfocus();
                    },
                  ),
                ),
                InkWell(
                  onTap: () {
                    _overStock.remove(
                      item.id,
                    ); // adjusting via buttons clears the flag
                    widget.onIncreseQty(item);
                  },
                  child: Container(
                    padding: EdgeInsets.all(btnPad),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(Icons.add, size: iconSize, color: Colors.white),
                  ),
                ),
              ] else ...[
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    '${item.quantity}x',
                    style: GoogleFonts.poppins(
                      fontSize: qtyFs,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                SizedBox(width: 8),
                if (isCooked || (widget.existingModel?.isFullyPaid ?? false))
                  Tooltip(
                    message: isCooked
                        ? 'Cannot cancel cooked items'
                        : 'Order is paid — start a new order to change items',
                    child: Container(
                      padding: EdgeInsets.all(btnPad),
                      decoration: BoxDecoration(
                        color: AppColors.divider,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Icon(
                        Icons.cancel_outlined,
                        size: iconSize,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  )
                else
                  InkWell(
                    onTap: () => _showCancelDialog(context, item),
                    child: Container(
                      padding: EdgeInsets.all(btnPad),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Icon(
                        Icons.cancel_outlined,
                        size: iconSize,
                        color: Colors.red,
                      ),
                    ),
                  ),
              ],
            ],
          ),
          SizedBox(width: 12),
          // Price
          SizedBox(
            width: priceWidth,
            child: Text(
              '${CurrencyHelper.currentSymbol}${DecimalSettings.formatAmount(item.totalPrice)}',
              style: GoogleFonts.poppins(
                fontSize: priceFs,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }

  void _showCancelDialog(BuildContext context, CartItem item) {
    int cancelQty = 1;
    final reasonController = TextEditingController();
    String? reasonError;
    final quickReasons = [
      'Wrong Selection',
      'Change of Mind',
      'Kitchen Delayed',
      'Out of Stock',
    ];
    final hInset = !AppResponsive.isMobile(context)
        ? ((AppResponsive.screenWidth(context) -
                      AppResponsive.dialogWidth(context)) /
                  2)
              .clamp(40.0, double.infinity)
        : 24.0;
    showDialog(
      context: context,
      builder: (ctx) {
        return DialogDisposeScope(
          disposables: [reasonController],
          child: StatefulBuilder(
            builder: (context, setState) {
              return Dialog(
                insetPadding: EdgeInsets.symmetric(
                  horizontal: hInset,
                  vertical: 24,
                ),
                backgroundColor: AppColors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.08),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.delete_sweep_rounded,
                              color: AppColors.primary,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            'Cancel Item',
                            style: GoogleFonts.poppins(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceLight,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.divider),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item.title,
                                    style: GoogleFonts.poppins(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                ),
                                if (item.quantity == 1)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.primary.withValues(
                                        alpha: 0.1,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'Qty: 1',
                                      style: GoogleFonts.poppins(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (item.quantity > 1) ...[
                            Text(
                              'Select quantity to cancel:',
                              style: GoogleFonts.poppins(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            Center(
                              child: Container(
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceMedium,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      onPressed: cancelQty > 1
                                          ? () => setState(() => cancelQty--)
                                          : null,
                                      icon: Icon(Icons.remove, size: 20),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                      ),
                                      child: Text(
                                        '$cancelQty',
                                        style: GoogleFonts.poppins(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: cancelQty < item.quantity
                                          ? () => setState(() => cancelQty++)
                                          : null,
                                      icon: Icon(Icons.add, size: 20),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                          Text(
                            'Select or enter cancellation reason:',
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: quickReasons.map((reason) {
                              final isSelected =
                                  reasonController.text == reason;
                              return InkWell(
                                onTap: () {
                                  setState(() {
                                    reasonController.text = reason;
                                    reasonError = null;
                                  });
                                },
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? AppColors.primary.withValues(
                                            alpha: 0.1,
                                          )
                                        : Colors.transparent,
                                    border: Border.all(
                                      color: isSelected
                                          ? AppColors.primary
                                          : AppColors.divider,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    reason,
                                    style: GoogleFonts.poppins(
                                      fontSize: 11,
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.normal,
                                      color: isSelected
                                          ? AppColors.primary
                                          : AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: reasonController,
                            minLines: 1,
                            maxLines: 2,
                            textCapitalization: TextCapitalization.sentences,
                            style: GoogleFonts.poppins(fontSize: 14),
                            decoration: InputDecoration(
                              hintText: 'Or enter custom reason...',
                              hintStyle: GoogleFonts.poppins(
                                fontSize: 13,
                                color: AppColors.textSecondary.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                              errorText: reasonError,
                              filled: true,
                              fillColor: AppColors.surfaceLight,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(
                                  color: AppColors.divider,
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(
                                  color: AppColors.divider,
                                ),
                              ),
                            ),
                            onChanged: (_) {
                              if (reasonError != null) {
                                setState(() => reasonError = null);
                              }
                            },
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.print_outlined,
                                size: 14,
                                color: AppColors.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'This will print a Cancel KOT for the kitchen.',
                                style: GoogleFonts.poppins(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(ctx),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.textSecondary,
                                side: BorderSide(color: AppColors.divider),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              child: Text(
                                'Keep Item',
                                style: GoogleFonts.poppins(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.danger,
                                foregroundColor: AppColors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              onPressed: () {
                                final reason = reasonController.text.trim();
                                if (reason.isEmpty) {
                                  setState(
                                    () => reasonError = 'Reason is required',
                                  );
                                  return;
                                }
                                Navigator.pop(ctx);
                                // Commit the cancellation now — no separate Place Order.
                                _cancelItemImmediately(item, cancelQty, reason);
                              },
                              child: Text(
                                'Confirm Cancel',
                                style: GoogleFonts.poppins(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  /// Commits a single active-item cancellation immediately (no Place Order):
  /// updates the saved order, restores stock, logs the audit, prints a Cancel
  /// KOT, notifies the KDS — then asks the parent to drop it from the working
  /// list AND the diff baseline so a later Place Order can't re-cancel it. Any
  /// newly-added (unplaced) items stay pending.
  Future<void> _cancelItemImmediately(
    CartItem item,
    int cancelQty,
    String reason,
  ) async {
    if (widget.existingModel == null) return;
    // If the last active item is being cancelled AND nothing new is pending,
    // the order is empty → remove it entirely instead of leaving a blank active
    // order. Otherwise just save the reduced order.
    final bool hasPendingNew = widget.cartItems.any((w) => !w.isActive);

    // Read, checked, written and its stock returned against the order as
    // SAVED, inside the stock gate (another device may have changed it).
    final ActiveLineCancelResult result;
    try {
      result = await ActiveLineCancel.commit(
        orderId: widget.existingModel!.id,
        lineId: item.id,
        qty: cancelQty,
        whenEmpty: hasPendingNew ? WhenEmpty.keep : WhenEmpty.delete,
        isDelivery: widget.isdelivery,
      );
    } on ActiveLineCancelRefused catch (e) {
      NotificationService.instance.showError(e.message);
      return;
    } catch (e) {
      NotificationService.instance.showError('Could not cancel the item: $e');
      return;
    }
    final existing = result.before;
    final kot = result.kotNumber ?? 0;
    final bool orderEmpty = result.orderDeleted;
    final cancelledPortion = result.cancelled;
    if (result.stockWarning != null) {
      NotificationService.instance.showWarning(result.stockWarning!);
    }

    // Audit for the Item Cancellation Report.
    try {
      final repo = locator<ItemCancellationRepository>();
      final staff =
          RestaurantSession.staffName ??
          (RestaurantSession.isAdmin ? 'Admin' : 'Staff');
      final sessionId = await DayManagementService.getCurrentSessionId();
      await repo.add(
        ItemCancellationModel(
          id: const Uuid().v4(),
          itemName: item.title,
          variantName: item.variantName,
          quantity: cancelQty,
          amount: item.price * cancelQty,
          reason: reason,
          orderId: existing.id,
          kotNumber: kot == 0 ? null : kot,
          staffName: staff,
          timestamp: DateTime.now(),
          sessionId: sessionId,
          orderType: existing.orderType,
          tableNo: existing.tableNo,
        ),
      );
    } catch (e) {
      debugPrint('Item-cancellation audit failed: $e');
    }

    // Print a Cancel KOT for the kitchen.
    if (mounted && AppSettings.generateKOT) {
      try {
        final correctionKot = await orderStore.getNextKotNumber();
        final correctionOrder = existing.copyWith(
          items: [
            cancelledPortion.copyWith(instruction: 'Cancelled from KOT #$kot'),
          ],
          kotNumbers: [correctionKot],
          kotBoundaries: [1],
          kotStatuses: {correctionKot: 'CANCEL'},
        );
        await RestaurantPrintHelper.printKOT(
          context: context,
          order: correctionOrder,
          kotNumber: correctionKot,
          autoPrint: true,
          cancelReference: kot == 0 ? null : 'KOT #$kot',
        );
      } catch (e) {}
    }

    // Notify the KDS.
    try {
      ws.broadcastEvent({
        'type': 'ORDER_MODIFIED',
        'orderId': existing.id,
        'orderNumber': existing.orderNumber,
        'kotNumbers': kot == 0 ? [] : [kot],
        'tableNo': existing.tableNo,
        'removedItems': [
          {'id': item.id, 'title': item.title, 'quantity': cancelQty},
        ],
        'reducedItems': [],
      });
    } catch (e) {}

    // Table: free it when the order is gone, else update its running total.
    if (existing.tableNo != null && existing.tableNo!.isNotEmpty) {
      if (orderEmpty) {
        await tableStore.updateTableStatus(existing.tableNo!, 'Available');
      } else {
        await tableStore.updateTableStatus(
          existing.tableNo!,
          existing.status,
          total: result.order!.totalPrice,
          orderId: existing.id,
          orderTime: existing.timeStamp,
        );
      }
    }

    // Order fully cancelled — nothing left to edit; leave the screen.
    if (orderEmpty) {
      if (mounted) {
        returnToStartOrder(context);
        NotificationService.instance.showSuccess(
          'Order cancelled — no items left',
        );
      }
      return;
    }

    // Sync the working list + diff baseline (drops the line, prevents re-cancel).
    widget.onCommitCancel?.call(item, cancelQty);

    if (mounted) {
      NotificationService.instance.showSuccess('Item cancelled');
    }
  }

  Future<void> clearCart() async {
    try {
      await restaurantCartStore.clearCart();
      // await loadCartItems();
      if (mounted) {
        NotificationService.instance.showInfo('Cart cleared');

        // ScaffoldMessenger.of(context).showSnackBar(
        //   SnackBar(
        //     content: Text('Cart cleared'),
        //     duration: Duration(seconds: 2),
        //   ),
        // );
      }
    } catch (e) {
      if (mounted) {
        NotificationService.instance.showError('Error clearing cart');

        // ScaffoldMessenger.of(context).showSnackBar(
        //   SnackBar(
        //     content: Text('Error clearing cart'),
        //     backgroundColor: Colors.red,
        //   ),
        // );
      }
    }
  }

  Future<void> DineinCart() async {
    if (!PlanEnforce.allows(EntKeys.billingTables)) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => TableScreen()),
    );
  }

  // Handle customer selection from autocomplete
  void _onCustomerSelected(Customer customer) {
    setState(() {
      selectedCustomer = customer;
      nameController.text = customer.name ?? '';
      emailController.text = ''; // Email not stored in customer model
      mobileController.text = customer.phone ?? '';
    });
  }

  // Update customer statistics (visits, loyalty points, last visit, etc.)
  Future<void> _updateCustomerStats(
    Customer customer,
    String orderType, {
    int pointsToEarn = 0,
  }) async {
    if (!PlanEnforce.allows(EntKeys.customers)) return;
    try {
      await customerStore.updateCustomerVisit(
        customerId: customer.customerId,
        orderType: orderType,
        pointsToAdd: pointsToEarn,
      );

      // Verify the update
      final updatedCustomer = await customerStore.getCustomerById(
        customer.customerId,
      );
      if (updatedCustomer != null) {
      } else {}
    } catch (e) {}
  }

  // Check if customer exists or create new customer
  Future<Customer?> _getOrCreateCustomer(
    String name,
    String phone,
    String orderType,
  ) async {
    // Customers not in plan → never search, create, or link a customer.
    if (!PlanEnforce.allows(EntKeys.customers)) return null;
    try {
      // If customer is already selected, return it
      if (selectedCustomer != null) {
        return selectedCustomer;
      }

      // Skip if both name and phone are empty
      if (name.trim().isEmpty && phone.trim().isEmpty) {
        return null;
      }

      // Search for existing customer by phone number (phone is more unique than name)
      if (phone.trim().isNotEmpty) {
        final searchResults = await customerStore.searchCustomers(phone.trim());

        // Check if we have an exact phone match
        for (var customer in searchResults) {
          if (customer.phone?.trim().toLowerCase() ==
              phone.trim().toLowerCase()) {
            return customer;
          }
        }
      }

      // If not found and we have at least phone or name, create new customer
      if (phone.trim().isNotEmpty || name.trim().isNotEmpty) {
        final newCustomer = Customer.create(
          customerId: Uuid().v4(),
          name: name.trim().isEmpty ? null : name.trim(),
          phone: phone.trim().isEmpty ? null : phone.trim(),
        );

        await customerStore.addCustomer(newCustomer);

        return newCustomer;
      }

      return null;
    } catch (e) {
      return null;
    }
  }

  late final PaymentMethodStore _paymentMethodStore;

  TextEditingController nameController = TextEditingController();
  TextEditingController mobileController = TextEditingController();
  TextEditingController emailController = TextEditingController();
  TextEditingController remarkController = TextEditingController();

  // Customer selection
  Customer? selectedCustomer;
  List<Customer> nameSuggestions = [];
  List<Customer> phoneSuggestions = [];
  bool showNameSuggestions = false;
  bool showPhoneSuggestions = false;

  /// Set synchronously by the first tap, before any await (SALE-5): a second
  /// tap on Place Order / Quick Settle while the first is still running
  /// returns at once instead of creating a second order and KOT.
  bool _submitting = false;

  Future<void> _oneAtATime(Future<void> Function() body) async {
    if (_submitting) return;
    _submitting = true;
    try {
      await body();
    } finally {
      _submitting = false;
    }
  }

  // NEW ORDER
  Future<void> _placeOrder(CartCalculationService calculations) =>
      _oneAtATime(() => _runPlaceOrder(calculations));

  Future<void> _runPlaceOrder(CartCalculationService calculations) async {
    if (!_stockOkToOrder()) return;
    // Plan gate — placing an order is a billing entrance, so cap it here (not
    // only at settle). todaysBillLoad counts active + settled orders so this
    // can't be dodged by placing many orders and settling them elsewhere.
    if (!PlanGuard.allowedOr(
      context,
      EntKeys.billingInvoiceCreate,
      featureName: 'Billing',
    )) {
      return;
    }
    final billsToday = await pastOrderStore.todaysBillLoad();
    if (!mounted) return;
    if (!PlanGuard.withinLimitOr(
      context,
      EntKeys.billingInvoicePerDayMax,
      billsToday,
      unit: 'bills per day',
    )) {
      return;
    }
    final strictlyPending = await DayManagementService.isEodStrictlyPending();
    if (strictlyPending) {
      NotificationService.instance.showError(
        'Day has ended. Complete End of Day to unlock.',
      );
      return;
    }
    // No active day session yet → start the day right here (opening balance),
    // then continue placing this order. The day begins at the first order.
    final bool sessionOpen = await DayManagementService.isSessionOpen();
    if (!sessionOpen) {
      final started = await promptStartDay(context);
      if (!started) {
        if (mounted) {
          NotificationService.instance.showError(
            'Start the day to place the order',
          );
        }
        return;
      }
    }

    final plainItems = widget.cartItems.map((w) => w.item).toList();

    // Validate mobile number if entered
    final phone = mobileController.text.trim();
    if (phone.isNotEmpty) {
      final digitsOnly = phone.replaceAll(RegExp(r'\D'), '');
      if (digitsOnly.length != 10) {
        NotificationService.instance.showError(
          'Mobile number must be exactly 10 digits',
        );
        return;
      }
    }

    // S-04A: the stock check, the order write and the stock deduction run as
    // ONE operation in the app-wide StockGate, so a Captain order (or another
    // POS order) cannot take the same stock between them. Same rule as the
    // Captain endpoint (InventoryService.stockShortfalls). The KOT prints
    // after the gate — never hold other orders on a printer.
    late final OrderModel neworder;
    late final int newKotNumber;
    final GatedSale sale;
    try {
      sale = await PlaceNewOrder.commit(items: plainItems, build: (stampedLines) async {
      // Get or create customer BEFORE creating the order so we can link them
      final customer = await _getOrCreateCustomer(
        nameController.text.trim(),
        mobileController.text.trim(),
        widget.isDineIn ? 'Dine In' : 'Take Away',
      );

      newKotNumber = await orderStore.getNextKotNumber();

      // Generate daily order number
      final int orderNumber = await orderStore.getNextOrderNumber();

      // Get current session ID
      final currentSessionId = await DayManagementService.getCurrentSessionId();

      // The plan's stamped lines are saved, so every later restore reads what
      // each sale took (prepared stock vs made fresh).
      neworder = OrderModel(
        id: Uuid().v4(),
        customerName: nameController.text.trim(),
        customerNumber: mobileController.text.trim(),
        customerEmail: emailController.text.trim(),
        items: stampedLines,
        status: 'Processing',
        timeStamp: DateTime.now(),
        orderType: widget.isDineIn ? 'Dine In' : 'Take Away',
        // kotNumber removed - using kotNumbers only
        tableNo: widget.selectedTableNo ?? '',
        // widget.selectedTableNo.toString()
        remark: remarkController.text.trim(),

        // ✅ Use the service as the single source of truth for ALL financial data
        // The engine's subtotal is already the pre-tax base in both tax modes;
        // taking GST off again understated taxable sales (M5).
        subTotal: calculations.subtotal,
        gstAmount: calculations.totalGST,
        totalPrice: calculations
            .grandTotal, // This is the final, correct amount to be paid
        gstRate: 0, // You can enhance your service to provide this if needed
        // Initialize KOT tracking fields - single source of truth
        kotNumbers: [newKotNumber],
        itemCountAtLastKot: plainItems.length,
        kotBoundaries: [plainItems.length], // First KOT boundary at item count
        kotStatuses: {newKotNumber: 'Processing'}, // Initialize first KOT status
        orderNumber: orderNumber, // Daily order number
        customerId: customer?.customerId, // Link to customer (now properly set)
        isTaxInclusive:
            AppSettings.isTaxInclusive, // Store tax mode at order creation
        sessionId: currentSessionId, // Link to POS session
      );

      // Saved by PlaceNewOrder, which refuses to deduct when the save fails.
      // NOTE: Customer stats (visits + points) are updated only at settlement, not here.
      // Adding points on order placement would double-count when the order is later settled.
      return neworder;
    });
    } on OrderSaveFailedException catch (e) {
      // Nothing deducted, no KOT, no success — the cart stays (SALE-3).
      if (mounted) NotificationService.instance.showError(e.message);
      return;
    }
    if (sale.refused) {
      if (mounted) {
        Navigator.pop(context);
        NotificationService.instance.showError(
          'Cannot place order: insufficient stock — ${sale.message}',
        );
      }
      return; // Stop order placement — nothing was written
    }

    // Auto-print KOT directly to printer (only if Generate KOT setting is enabled)
    if (mounted && AppSettings.generateKOT) {
      try {
        await RestaurantPrintHelper.printKOT(
          context: context,
          order: neworder,
          kotNumber: newKotNumber,
          autoPrint: true, // Direct print without preview
        );
      } catch (e) {
        // Don't block order placement if print fails
      }
    } else if (!AppSettings.generateKOT) {}

    // print("")
    if (widget.isDineIn && widget.selectedTableNo != null) {
      // Also use the correct total here
      await tableStore.updateTableStatus(
        widget.selectedTableNo!,
        'Running',
        total: neworder.totalPrice,
        orderId: neworder.id,
        orderTime: neworder.timeStamp,
      );
    }

    await clearCart();

    if (mounted) {
      Navigator.of(context).pop(); // Pop the dialog first
      returnToStartOrder(context);
      NotificationService.instance.showSuccess('Order Placed Successfully');

      // ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Order Placed Successfully')));
    }
  }

  @override
  void dispose() {
    CustomerDisplayService.instance
      ..releaseOrder()
      ..posScreenClosed();
    nameController.dispose();
    mobileController.dispose();
    emailController.dispose();
    remarkController.dispose();
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    for (final f in _qtyFocusNodes.values) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    CustomerDisplayService.instance
      ..beginOrder()
      ..posScreenOpened();
    _paymentMethodStore = locator<PaymentMethodStore>();
    if (_paymentMethodStore.paymentMethods.isEmpty) {
      _paymentMethodStore.init();
    }
    if (widget.isexisting && widget.existingModel != null) {
      final m = widget.existingModel!;
      nameController.text = m.customerName ?? '';
      mobileController.text = m.customerNumber ?? '';
      emailController.text = m.customerEmail ?? '';
      remarkController.text = m.remark ?? '';
      // Restore the linked customer so _getOrCreateCustomer skips search/create
      if (m.customerId != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          final customer = await customerStore.getCustomerById(m.customerId!);
          if (mounted && customer != null) {
            setState(() => selectedCustomer = customer);
          }
        });
      }
    }
  }

  Future<void> _updateExistingOrder(CartCalculationService calculations) =>
      _oneAtATime(() => _runUpdateExistingOrder(calculations));

  Future<void> _runUpdateExistingOrder(CartCalculationService calculations) async {
    if (!_stockOkToOrder()) return;
    if (!widget.isexisting || widget.existingModel == null) return;
    final existingModel = widget.existingModel!;

    final List<CartItem> currentActiveItems = widget.cartItems
        .where((w) => w.isActive)
        .map((w) => w.item)
        .toList();
    final List<CartItem> newlyAddedItems = widget.cartItems
        .where((w) => !w.isActive)
        .map((w) => w.item)
        .toList();
    final List<CartItem> allCurrentItems = [
      ...currentActiveItems,
      ...newlyAddedItems,
    ];

    if (allCurrentItems.isEmpty) {
      NotificationService.instance.showError(
        'Cannot place order: cart is empty',
      );
      return;
    }

    // Snapshot of original state (passed from cart.dart)
    final List<CartItem> originalItems =
        widget.originalActiveItems ?? existingModel.items;
    final Map<String, int> origQtyMap =
        widget.originalQuantities ??
        {for (final i in originalItems) i.id: i.quantity};

    int getKotNumberForItem(String itemId) {
      final int idx = originalItems.indexWhere((orig) => orig.id == itemId);
      if (idx == -1) return 0;
      final boundaries = existingModel.kotBoundaries;
      final kotNums = existingModel.getKotNumbers();
      for (int i = 0; i < boundaries.length; i++) {
        if (idx < boundaries[i]) {
          return i < kotNums.length ? kotNums[i] : 0;
        }
      }
      return 0;
    }

    // Items removed entirely from the active list
    final List<CartItem> removedItems = originalItems
        .where((orig) => !currentActiveItems.any((curr) => curr.id == orig.id))
        .map(
          (orig) => orig.copyWith(
            instruction: 'Cancelled from KOT #${getKotNumberForItem(orig.id)}',
          ),
        )
        .toList();

    // Items still present but with changed quantity → inventory delta items
    final List<CartItem> stockToDeduct = [];
    final List<CartItem> stockToRestore = [];
    for (final curr in currentActiveItems) {
      final origQty = origQtyMap[curr.id];
      if (origQty == null) continue;
      final delta = curr.quantity - origQty;
      if (delta > 0) {
        stockToDeduct.add(
          CartItem(
            id: curr.id,
            title: curr.title,
            price: curr.price,
            productId: curr.productId,
            quantity: delta,
            variantName: curr.variantName,
            weightDisplay: curr.weightDisplay,
            discount: curr.discount,
          ),
        );
      } else if (delta < 0) {
        stockToRestore.add(
          CartItem(
            id: curr.id,
            title: curr.title,
            price: curr.price,
            productId: curr.productId,
            quantity: -delta,
            variantName: curr.variantName,
            weightDisplay: curr.weightDisplay,
            discount: curr.discount,
            instruction: 'Reduced from KOT #${getKotNumberForItem(curr.id)}',
          ),
        );
      }
    }

    final bool hasNewItems = newlyAddedItems.isNotEmpty;
    final bool hasCorrection =
        removedItems.isNotEmpty || stockToRestore.isNotEmpty;

    // Items to include in correction KOT (removed + reduced)
    final List<CartItem> correctionItems = [...removedItems, ...stockToRestore];

    // Build KOT structure from staged local state
    List<int> updatedKotNumbers = List<int>.from(
      widget.currentKotNumbers ?? existingModel.getKotNumbers(),
    );
    List<int> updatedKotBoundaries = List<int>.from(
      widget.currentKotBoundaries ?? existingModel.kotBoundaries,
    );
    Map<int, String> updatedKotStatuses = Map<int, String>.from(
      existingModel.kotStatuses ?? {},
    );

    // Per-KOT creation times — stamp the new add-on KOT with "now" so the KDS
    // timer reflects when these items were actually added, not the order time.
    final updatedKotTimestamps = Map<int, DateTime>.from(
      existingModel.kotTimestamps ?? {},
    );

    // S-04D: stock check, add-on KOT number, order save, restores and stock
    // deduction run as ONE operation in the app-wide StockGate (same rule as
    // every other order path). Units this update hands back (removed /
    // reduced lines) are credited in the check. Refused → nothing written;
    // a failed save → no stock moves.
    final origById = {for (final o in originalItems) o.id: o};
    final ExistingOrderUpdateResult commit;
    try {
      commit = await ExistingOrderUpdate.commit(
        // INVX-1: refused, nothing written, if the saved lines no longer
        // match the baseline the diff above was computed from.
        orderId: existingModel.id,
        baseline: origQtyMap,
        deduct: [...stockToDeduct, ...newlyAddedItems],
        returning: [...removedItems, ...stockToRestore],
        // Restores read the SAVED line's stamp; deductions apply the plan the
        // saved stamps came from.
        restores: [
          for (final item in removedItems) (line: item, qty: item.quantity),
          for (final r in stockToRestore)
            (line: origById[r.id] ?? r, qty: r.quantity),
        ],
        needsKot: hasNewItems,
        build: (salePlan, newKot) async {
          // The SAVED order (just re-read by the commit), not the screen's
          // snapshot: KOT statuses, timestamps and payments may have moved on
          // since this screen opened (INVX-1).
          final saved =
              orderStore.getOrderById(existingModel.id) ?? existingModel;
          updatedKotStatuses
            ..clear()
            ..addAll(saved.kotStatuses ?? {});
          updatedKotTimestamps
            ..clear()
            ..addAll(saved.kotTimestamps ?? {});
          if (newKot != null) {
            updatedKotNumbers.add(newKot);
            updatedKotBoundaries.add(
              currentActiveItems.length + newlyAddedItems.length,
            );
            updatedKotStatuses[newKot] = 'Processing';
            updatedKotTimestamps[newKot] = DateTime.now();
          }

          final currentSessionId =
              await DayManagementService.getCurrentSessionId();

          // Stock stamps (LineStock): the plan's increases and new lines are
          // stamped onto the saved lines; a reduced line's stamp shrinks
          // (fresh first).
          final stampedById = {for (final s in salePlan.lines) s.id: s};
          CartItem restamp(CartItem curr) {
            final orig = origById[curr.id];
            if (orig == null || !orig.hasStockStamp) return curr; // pre-Phase-1 line
            if (curr.quantity < orig.quantity) {
              final r = LineStock.reduced(orig, orig.quantity - curr.quantity);
              return curr.copyWith(ownStockQty: r.ownStockQty, freshQty: r.freshQty);
            }
            final sold = stampedById[curr.id];
            final base = curr.copyWith(
                ownStockQty: orig.ownStockQty, freshQty: orig.freshQty);
            return sold == null
                ? base
                : LineStock.withSale(base,
                    own: sold.ownStockQty ?? 0, fresh: sold.freshQty ?? 0);
          }

          final List<CartItem> savedItems = [
            for (final curr in currentActiveItems) restamp(curr),
            for (final n in newlyAddedItems) stampedById[n.id] ?? n,
          ];

          // Adding/removing items changes the total, so re-derive payment state from
          // the new balance. Existing payments (totalPaid / paymentListJson /
          // paymentMethod) are preserved by copyWith — we only recompute the flags,
          // so a settled order that gets new items correctly reopens as pending.
          final double alreadyPaid = saved.totalPaid ?? 0;
          final bool nowFullyPaid = (calculations.grandTotal - alreadyPaid) < 0.01;

          return saved.copyWith(
            items: savedItems,
            totalPrice: calculations.grandTotal,
            // Already the pre-tax base in both tax modes (M5).
            subTotal: calculations.subtotal,
            gstAmount: calculations.totalGST,
            customerName: nameController.text.isNotEmpty
                ? nameController.text
                : existingModel.customerName,
            customerNumber: mobileController.text.isNotEmpty
                ? mobileController.text
                : existingModel.customerNumber,
            tableNo: widget.selectedTableNo ?? existingModel.tableNo,
            kotNumbers: updatedKotNumbers,
            itemCountAtLastKot: allCurrentItems.length,
            kotBoundaries: updatedKotBoundaries,
            kotStatuses: updatedKotStatuses,
            kotTimestamps: updatedKotTimestamps,
            sessionId: currentSessionId ?? existingModel.sessionId,
            isPaid: nowFullyPaid,
            paymentStatus: nowFullyPaid
                ? 'Paid'
                : (alreadyPaid > 0 ? 'Partially Paid' : 'Unpaid'),
          );
        },
      );
    } catch (e) {
      NotificationService.instance.showError('Failed to update order: $e');
      return;
    }
    if (commit.refused) {
      NotificationService.instance.showError(
        commit.conflict ??
            'Cannot place order: insufficient stock — ${commit.message}',
      );
      return; // nothing was written — no KOT, order change or stock movement
    }
    final OrderModel updateOrder = commit.order!;
    final int? newAddedKotNumber = commit.newKotNumber;

    // Audit: log each cancelled/reduced item with its reason for the
    // Item Cancellation Report. Failure here must never block the order update.
    if (hasCorrection) {
      try {
        final repo = locator<ItemCancellationRepository>();
        final staff =
            RestaurantSession.staffName ??
            (RestaurantSession.isAdmin ? 'Admin' : 'Staff');
        final sessionId = await DayManagementService.getCurrentSessionId();
        final ts = DateTime.now();
        Future<void> rec(CartItem it, int qty) async {
          final kot = getKotNumberForItem(it.id);
          await repo.add(
            ItemCancellationModel(
              id: const Uuid().v4(),
              itemName: it.title,
              variantName: it.variantName,
              quantity: qty,
              amount: it.price * qty,
              reason: _cancelReasons[it.id] ?? 'No reason given',
              orderId: existingModel.id,
              kotNumber: kot == 0 ? null : kot,
              staffName: staff,
              timestamp: ts,
              sessionId: sessionId,
              orderType: existingModel.orderType,
              tableNo: existingModel.tableNo,
            ),
          );
        }

        for (final it in removedItems) await rec(it, it.quantity);
        for (final it in stockToRestore) await rec(it, it.quantity);
      } catch (e) {
        debugPrint('Item-cancellation audit failed: $e');
      }
    }

    // WebSocket: new items KOT
    if (hasNewItems && newAddedKotNumber != null) {
      try {
        final kotStatusesJson = updatedKotStatuses.map(
          (k, v) => MapEntry(k.toString(), v),
        );
        ws.broadcastEvent({
          'type': 'NEW_ITEMS_ADDED',
          'orderId': updateOrder.id,
          'status': updateOrder.status,
          'tableNo': updateOrder.tableNo,
          'kotNumber': newAddedKotNumber,
          'newItemCount': newlyAddedItems.length,
          'allKotNumbers': updatedKotNumbers,
          'kotBoundaries': updatedKotBoundaries,
          'kotStatuses': kotStatusesJson,
        });
      } catch (e) {}
    }

    // WebSocket: correction (removals / quantity reductions)
    if (hasCorrection) {
      try {
        // KOT numbers the cancelled/reduced items belonged to (parsed from the
        // "Cancelled/Reduced from KOT #X" instruction) — lets the KDS name the ticket.
        final modifiedKots = correctionItems
            .map((i) {
              final m = RegExp(r'#(\d+)').firstMatch(i.instruction ?? '');
              return m != null ? int.tryParse(m.group(1)!) : null;
            })
            .where((e) => e != null)
            .toSet()
            .toList();
        ws.broadcastEvent({
          'type': 'ORDER_MODIFIED',
          'orderId': updateOrder.id,
          'orderNumber': updateOrder.orderNumber,
          'kotNumbers': modifiedKots,
          'tableNo': updateOrder.tableNo,
          'removedItems': removedItems
              .map(
                (i) => {'id': i.id, 'title': i.title, 'quantity': i.quantity},
              )
              .toList(),
          'reducedItems': stockToRestore
              .map(
                (i) => {'id': i.id, 'title': i.title, 'reducedBy': i.quantity},
              )
              .toList(),
        });
      } catch (e) {}
    }

    // Print new-items KOT
    if (hasNewItems &&
        newAddedKotNumber != null &&
        mounted &&
        AppSettings.generateKOT) {
      try {
        await RestaurantPrintHelper.printKOT(
          context: context,
          order: updateOrder,
          kotNumber: newAddedKotNumber,
          autoPrint: true,
        );
      } catch (e) {}
    }

    // Print correction KOT for removed / reduced items
    if (correctionItems.isNotEmpty && mounted && AppSettings.generateKOT) {
      try {
        final correctionKotNumber = await orderStore.getNextKotNumber();
        final correctionOrder = existingModel.copyWith(
          items: correctionItems,
          kotNumbers: [correctionKotNumber],
          kotBoundaries: [correctionItems.length],
          kotStatuses: {correctionKotNumber: 'CANCEL'},
        );

        final uniqueKots = correctionItems
            .map((i) {
              final match = RegExp(r'#(\d+)').firstMatch(i.instruction ?? '');
              return match != null ? match.group(1) : null;
            })
            .where((e) => e != null)
            .toSet()
            .toList();
        final cancelRef = uniqueKots.isNotEmpty
            ? 'KOT #${uniqueKots.join(', ')}'
            : null;

        await RestaurantPrintHelper.printKOT(
          context: context,
          order: correctionOrder,
          kotNumber: correctionKotNumber,
          autoPrint: true,
          cancelReference: cancelRef,
        );
      } catch (e) {}
    }

    // Update table total
    if (updateOrder.tableNo != null) {
      await tableStore.updateTableStatus(
        updateOrder.tableNo!,
        updateOrder.status,
        total: calculations.grandTotal,
        orderId: updateOrder.id,
        orderTime: updateOrder.timeStamp,
      );
    }

    await clearCart();

    if (mounted) {
      returnToStartOrder(context);

      final msgParts = <String>[];
      if (hasNewItems && newAddedKotNumber != null)
        msgParts.add('New KOT #$newAddedKotNumber');
      if (hasCorrection) msgParts.add('Correction KOT printed');

      NotificationService.instance.showSuccess(
        msgParts.isNotEmpty
            ? 'Order Updated — ${msgParts.join(' • ')}'
            : 'Order Updated',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final plainItems = widget.cartItems.map((w) => w.item).toList();
    // Total unit quantity (sum of every line's qty) — distinct from the AppBar's
    // line-item count, so it's labeled "Qty" to avoid the two numbers contradicting.
    final int totalQty = widget.cartItems.fold(
      0,
      (sum, w) => sum + w.item.quantity,
    );

    // An existing order is priced with its saved discount, service charge %
    // (or delivery charge) and tax mode; a new order with none of them.
    final calculations = (widget.isexisting && widget.existingModel != null)
        ? SavedServiceCharge.calculate(widget.existingModel!, plainItems,
            isDelivery: widget.isdelivery)
        : CartCalculationService(
            items: plainItems,
            discountType: DiscountType.amount,
            discountValue: 0.0,
            isDeliveryOrder: widget.isdelivery,
            isTaxInclusive: AppSettings.isTaxInclusive,
          );
    CustomerDisplayService.instance.showOrder(
      items: plainItems,
      calc: calculations,
      baseItems: [
        for (final w in widget.cartItems)
          if (w.isActive) w.item,
      ],
    );

    final height = MediaQuery.of(context).size.height;
    final width = MediaQuery.of(context).size.width;
    final compact = AppResponsive.isCompactHeight(context);

    // Cart items
    final Widget listArea = Stack(
            children: [
              widget.cartItems.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.shopping_cart_outlined,
                            size: 48,
                            color: AppColors.divider,
                          ),
                          SizedBox(height: 8),
                          Text(
                            'Your cart is empty',
                            style: GoogleFonts.poppins(
                              fontSize: AppResponsive.getValue<double>(
                                context,
                                mobile: 14,
                                tablet: 16,
                              ),
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      children: [
                        Padding(
                          padding: compact
                              ? const EdgeInsets.fromLTRB(16, 6, 16, 2)
                              : const EdgeInsets.fromLTRB(16, 10, 16, 6),
                          child: Center(
                            child: widget.isDineIn
                                ? Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.primary.withOpacity(0.1),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.table_restaurant_rounded,
                                          size: AppResponsive.getValue<double>(
                                            context,
                                            mobile: 13,
                                            tablet: 14,
                                          ),
                                          color: AppColors.primary,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          "Table ${widget.selectedTableNo}",
                                          style: GoogleFonts.poppins(
                                            fontSize:
                                                AppResponsive.getValue<double>(
                                                  context,
                                                  mobile: 12.5,
                                                  tablet: 14,
                                                ),
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          color: AppColors.primary,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        widget.isexisting
                                            ? 'Existing Order'
                                            : 'New Order',
                                        style: GoogleFonts.poppins(
                                          fontSize:
                                              AppResponsive.getValue<double>(
                                                context,
                                                mobile: 13,
                                                tablet: 15,
                                              ),
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                        Expanded(child: _buildGroupedCartItems()),
                      ],
                    ),
              // Floating "Add Items" button — sits just above the summary bar
              // (inside the list area), so it adapts to the bar's height and can
              // never overlap the Total / action buttons.
              // Hidden once the order is fully paid: a paid order is locked —
              // to add items, start a new order (avoids balance-due/refund edge cases).
              if (widget.onAddItems != null &&
                  !(widget.existingModel?.isFullyPaid ?? false))
                Positioned(
                  bottom: 12,
                  right: 16,
                  child: FloatingActionButton(
                    heroTag: 'addItemsFab',
                    onPressed: widget.onAddItems,
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    tooltip: 'Add Items',
                    child: const Icon(Icons.add),
                  ),
                ),
            ],
          );

    // Bottom: total + buttons
    final Widget summary = Container(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 16),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.08),
                  blurRadius: 12,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Column(
              children: [
                // Total unit quantity — labeled "Qty" to disambiguate from the AppBar line-item count
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Total Qty',
                        style: GoogleFonts.poppins(
                          fontSize: AppResponsive.getValue<double>(
                            context,
                            mobile: 12,
                            tablet: 14,
                            desktop: 15,
                          ),
                          color: AppColors.textSecondary,
                        ),
                      ),
                      Text(
                        '$totalQty',
                        style: GoogleFonts.poppins(
                          fontSize: AppResponsive.getValue<double>(
                            context,
                            mobile: 12,
                            tablet: 14,
                            desktop: 15,
                          ),
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Total',
                      style: GoogleFonts.poppins(
                        fontSize: AppResponsive.getValue<double>(
                          context,
                          mobile: 15,
                          tablet: 17,
                          desktop: 18,
                        ),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      '${CurrencyHelper.currentSymbol}${DecimalSettings.formatAmount(calculations.grandTotal)}',
                      style: GoogleFonts.poppins(
                        fontSize: AppResponsive.getValue<double>(
                          context,
                          mobile: 17,
                          tablet: 20,
                          desktop: 22,
                        ),
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 12),
                widget.isexisting
                    ? _existingButtons(height, width, calculations)
                    : _neworderButtons(height, width, calculations),
              ],
            ),
          );

    // Short desktop screens (Landi C20 Pro): items on the left, bill and
    // actions in a fixed panel on the right, so the list gets the full height.
    if (compact) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 62, child: listArea),
          Expanded(
            flex: 38,
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.surfaceLight,
                border: Border(left: BorderSide(color: AppColors.divider)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _compactBreakdown(calculations)),
                    summary,
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        Expanded(child: listArea),
        SafeArea(top: false, child: summary),
      ],
    );
  }

  /// Bill breakdown above the totals in the compact right panel.
  Widget _compactBreakdown(CartCalculationService c) {
    final rows = <(String, String)>[
      ('Item Total', DecimalSettings.formatAmount(c.itemTotal)),
      if (c.discountAmount > 0)
        ('Discount', '- ${DecimalSettings.formatAmount(c.discountAmount)}'),
      if (c.totalGST > 0)
        (
          (c.isTaxInclusive ?? AppSettings.isTaxInclusive)
              ? 'Tax (incl.)'
              : 'Tax',
          DecimalSettings.formatAmount(c.totalGST),
        ),
      if (c.serviceChargeAmount > 0)
        ('Service Charge', DecimalSettings.formatAmount(c.serviceChargeAmount)),
      if (c.isDeliveryOrder && c.deliveryCharge > 0)
        ('Delivery Charge', DecimalSettings.formatAmount(c.deliveryCharge)),
      if (c.roundOffAmount.abs() >= 0.005)
        ('Round Off', DecimalSettings.formatAmount(c.roundOffAmount)),
    ];
    return ListView(
      padding: EdgeInsets.all(AppResponsive.mediumSpacing(context)),
      children: [
        Text(
          'Bill Summary',
          style: GoogleFonts.poppins(
            fontSize: AppResponsive.bodyFontSize(context),
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        SizedBox(height: AppResponsive.smallSpacing(context)),
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(
              vertical: 4,
            ), // sub-8 row rhythm
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: GoogleFonts.poppins(
                      fontSize: AppResponsive.smallFontSize(context),
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                Text(
                  '${CurrencyHelper.currentSymbol}$value',
                  style: GoogleFonts.poppins(
                    fontSize: AppResponsive.smallFontSize(context),
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }


  Widget _existingButtons(
    double height,
    double width,
    CartCalculationService calculations,
  ) {
    final plainItems = widget.cartItems.map((w) => w.item).toList();

    if (widget.isdelivery) {
      return SizedBox(
        width: double.infinity,
        child: _buildActionButton(
          'Place Order',
          () => _updateExistingOrder(calculations),
          icon: Icons.check_circle_outline,
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              // Once the bill is paid the order stays active (kitchen still
              // serves it) — disable Settle so it can't be settled a second time.
              child: _buildActionButton(
                (widget.existingModel?.isFullyPaid ?? false)
                    ? 'Settled'
                    : ((widget.existingModel?.hasPartialPayment ?? false)
                          ? 'Settle Balance (${CurrencyHelper.currentSymbol}${DecimalSettings.formatAmount(widget.existingModel!.amountDue)})'
                          : 'Settle (${CurrencyHelper.currentSymbol}${DecimalSettings.formatAmount(calculations.grandTotal)})'),
                () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => Customerdetails(
                      tableid: widget.tableid,
                      existingModel: widget.existingModel,
                      cartitems: plainItems,
                      totalPrice: calculations.grandTotal,
                    ),
                  ),
                ),
                icon: Icons.payments_outlined,
                enabled: !(widget.existingModel?.isFullyPaid ?? false),
              ),
            ),
            SizedBox(width: 8),
            Expanded(
              child: _buildActionButton(
                'Place Order',
                () => _updateExistingOrder(calculations),
                icon: Icons.check_circle_outline,
                // A fully-paid order is locked — no item changes.
                enabled: !(widget.existingModel?.isFullyPaid ?? false),
              ),
            ),
          ],
        ),
        SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: _buildActionButton(
            'Print Bill',
            () async {
              try {
                await RestaurantPrintHelper.printBillForActiveOrder(
                  context: context,
                  order: widget.existingModel!,
                  currentItems: plainItems,
                );
              } catch (e) {
                NotificationService.instance.showError('Failed to print bill');
              }
            },
            icon: Icons.print_outlined,
            enabled:
                !(widget.cartItems.isEmpty || widget.existingModel == null),
          ),
        ),
      ],
    );
  }

  /// Solid primary cart action button — same color for every action.
  Widget _buildActionButton(
    String label,
    VoidCallback onTap, {
    IconData? icon,
    bool enabled = true,
  }) {
    final btnFs = AppResponsive.getValue<double>(
      context,
      mobile: 13,
      tablet: 15,
      desktop: 16,
    );
    final btnPad = AppResponsive.getValue<double>(
      context,
      mobile: 12,
      tablet: 13,
      desktop: 15,
    );
    final bool blocked =
        _overStock.isNotEmpty ||
        !enabled; // a typed qty exceeds stock, or caller-disabled
    return ElevatedButton(
      onPressed: blocked ? null : onTap,
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        disabledBackgroundColor: AppColors.divider,
        disabledForegroundColor: Colors.white,
        elevation: 0,
        padding: EdgeInsets.symmetric(vertical: btnPad),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: btnFs + 4),
            SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: btnFs,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _neworderButtons(
    double height,
    double width,
    CartCalculationService calculations,
  ) {
    final plainItems = widget.cartItems.map((w) => w.item).toList();

    if (widget.isdelivery) {
      return SizedBox(
        width: double.infinity,
        child: _buildActionButton('Place Order', () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => Customerdetails(
                tableid: widget.tableid,
                cartitems: plainItems,
                totalPrice: calculations.grandTotal,
                orderType: 'Delivery',
                isSettle: true,
              ),
            ),
          );
        }, icon: Icons.check_circle_outline),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildActionButton('Place Order', () {
                nameSuggestions = [];
                phoneSuggestions = [];
                showNameSuggestions = false;
                showPhoneSuggestions = false;
                _showPlaceOrderDialog(height, calculations);
              }, icon: Icons.check_circle_outline),
            ),
            SizedBox(width: 8),
            Expanded(
              child: _buildActionButton(
                'Quick Settle',
                () => _showQuickSettleSheet(calculations),
                icon: Icons.bolt,
              ),
            ),
          ],
        ),
        SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: _buildActionButton(
            'Settle & Print Bill',
            () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => Customerdetails(
                    tableid: widget.tableid,
                    cartitems: plainItems,
                    totalPrice: calculations.grandTotal,
                    orderType: widget.isDineIn ? 'Dine In' : 'Take Away',
                    isSettle: true,
                  ),
                ),
              );
            },
            icon: Icons.print_outlined,
            enabled: !widget.cartItems.isEmpty,
          ),
        ),
      ],
    );
  }

  /// Place order dialog — extracted from inline builder
  void _showPlaceOrderDialog(
    double height,
    CartCalculationService calculations,
  ) {
    // Same idiom as _showCancelDialog: size the dialog to dialogWidth by
    // growing the inset, instead of a fixed inset that lets it stretch to the
    // full monitor width.
    final hInset = !AppResponsive.isMobile(context)
        ? ((AppResponsive.screenWidth(context) -
                      AppResponsive.dialogWidth(context)) /
                  2)
              .clamp(40.0, double.infinity)
        : 24.0;
    showDialog(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            Widget suggestionList(
              List<Customer> suggestions,
              void Function(Customer) onSelect,
            ) {
              return Container(
                constraints: const BoxConstraints(maxHeight: 140),
                margin: const EdgeInsets.only(top: 4, bottom: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.divider),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: suggestions.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: AppColors.divider),
                  itemBuilder: (_, index) {
                    final c = suggestions[index];
                    return InkWell(
                      onTap: () => onSelect(c),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 14,
                              backgroundColor: AppColors.primary.withOpacity(
                                0.1,
                              ),
                              child: Text(
                                c.name?.isNotEmpty == true
                                    ? c.name![0].toUpperCase()
                                    : '?',
                                style: GoogleFonts.poppins(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    c.name ?? 'Unknown',
                                    style: GoogleFonts.poppins(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  Text(
                                    '${c.phone ?? ''} • ${c.totalVisites} visits',
                                    style: GoogleFonts.poppins(
                                      fontSize: 10,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            }

            return Dialog(
              backgroundColor: AppColors.white,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              insetPadding: EdgeInsets.symmetric(
                horizontal: hInset,
                vertical: 24,
              ),
              child: Container(
                width: 460,
                color: AppColors.white,
                constraints: BoxConstraints(maxHeight: height * 0.85),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header — accent badge + title + close
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.06),
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(16),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.receipt_long_rounded,
                              color: AppColors.primary,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Place Order',
                              style: GoogleFonts.poppins(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: Icon(
                              Icons.close,
                              size: 20,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Body
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Customer capture only when the plan includes Customers.
                            if (PlanEnforce.allows(EntKeys.customers)) ...[
                              // Section label
                              Row(
                                children: [
                                  Icon(
                                    Icons.person_outline,
                                    size: 18,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Customer Details',
                                    style: GoogleFonts.poppins(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    'Optional',
                                    style: GoogleFonts.poppins(
                                      fontSize: 11,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),

                              // Selected customer card
                              if (selectedCustomer != null) ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.success.withValues(
                                      alpha: 0.08,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: AppColors.success.withValues(
                                        alpha: 0.25,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 16,
                                        backgroundColor: AppColors.success
                                            .withValues(alpha: 0.15),
                                        child: Text(
                                          selectedCustomer!.name?.isNotEmpty ==
                                                  true
                                              ? selectedCustomer!.name![0]
                                                    .toUpperCase()
                                              : '?',
                                          style: GoogleFonts.poppins(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.success,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              selectedCustomer!.name ??
                                                  'Unknown',
                                              style: GoogleFonts.poppins(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            Text(
                                              '${selectedCustomer!.totalVisites} previous visits',
                                              style: GoogleFonts.poppins(
                                                fontSize: 11,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      GestureDetector(
                                        onTap: () => setDialogState(() {
                                          selectedCustomer = null;
                                          nameController.clear();
                                          emailController.clear();
                                          mobileController.clear();
                                        }),
                                        child: Icon(
                                          Icons.close,
                                          size: 18,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],

                              AppTextField(
                                controller: nameController,
                                label: 'Customer Name',
                                hint: 'e.g. John Doe',
                                icon: Icons.person_outline,
                                onChanged: (value) async {
                                  if (value.isEmpty) {
                                    setDialogState(() {
                                      showNameSuggestions = false;
                                      nameSuggestions = [];
                                    });
                                  } else {
                                    final r = await customerStore
                                        .searchCustomers(value);
                                    setDialogState(() {
                                      nameSuggestions = r;
                                      showNameSuggestions = r.isNotEmpty;
                                    });
                                  }
                                },
                              ),
                              if (showNameSuggestions &&
                                  nameSuggestions.isNotEmpty)
                                suggestionList(nameSuggestions, (c) {
                                  setDialogState(() {
                                    selectedCustomer = c;
                                    nameController.text = c.name ?? '';
                                    emailController.text = '';
                                    mobileController.text = c.phone ?? '';
                                    showNameSuggestions = false;
                                    nameSuggestions = [];
                                  });
                                })
                              else
                                const SizedBox(height: 12),

                              AppTextField(
                                controller: mobileController,
                                label: 'Mobile',
                                hint: 'e.g. 9876543210',
                                icon: Icons.phone_outlined,
                                keyboardType: TextInputType.number,
                                maxLength: 10,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                onChanged: (value) async {
                                  if (value.isEmpty) {
                                    setDialogState(() {
                                      showPhoneSuggestions = false;
                                      phoneSuggestions = [];
                                    });
                                  } else {
                                    final r = await customerStore
                                        .searchCustomers(value);
                                    setDialogState(() {
                                      phoneSuggestions = r;
                                      showPhoneSuggestions = r.isNotEmpty;
                                    });
                                  }
                                },
                              ),
                              if (showPhoneSuggestions &&
                                  phoneSuggestions.isNotEmpty)
                                suggestionList(phoneSuggestions, (c) {
                                  setDialogState(() {
                                    selectedCustomer = c;
                                    nameController.text = c.name ?? '';
                                    emailController.text = '';
                                    mobileController.text = c.phone ?? '';
                                    showPhoneSuggestions = false;
                                    phoneSuggestions = [];
                                  });
                                })
                              else
                                const SizedBox(height: 12),

                              Row(
                                children: [
                                  Expanded(
                                    child: AppTextField(
                                      controller: emailController,
                                      label: 'Email',
                                      hint: 'Optional',
                                      icon: Icons.mail_outline,
                                      keyboardType: TextInputType.emailAddress,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: AppTextField(
                                      controller: remarkController,
                                      label: 'Remark',
                                      hint: 'e.g. No onions',
                                      icon: Icons.note_alt_outlined,
                                    ),
                                  ),
                                ],
                              ),
                            ] else ...[
                              // Customers off — keep the kitchen remark only.
                              AppTextField(
                                controller: remarkController,
                                label: 'Remark',
                                hint: 'e.g. No onions',
                                icon: Icons.note_alt_outlined,
                              ),
                            ],
                            const SizedBox(height: 20),

                            // Total summary card
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(
                                  alpha: 0.06,
                                ),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: AppColors.primary.withValues(
                                    alpha: 0.15,
                                  ),
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.payments_outlined,
                                        size: 18,
                                        color: AppColors.primary,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Total Payable',
                                        style: GoogleFonts.poppins(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    '${CurrencyHelper.currentSymbol}${DecimalSettings.formatAmount(calculations.grandTotal)}',
                                    style: GoogleFonts.poppins(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Actions — balanced full-width buttons
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => Navigator.of(ctx).pop(),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.textSecondary,
                                  side: BorderSide(color: AppColors.divider),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: Text(
                                  'Cancel',
                                  style: GoogleFonts.poppins(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _buildActionButton(
                                'Place Order',
                                () => _placeOrder(calculations),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> completeOrder(OrderModel activeModel) async {
    // Generate daily bill number for completed order
    final int billNumber = await orderStore.getNextBillNumber();

    // Directly convert the active order to a past order.
    // All calculations (GST, subtotal) were already done and saved on the activeModel.
    final pastOrder = PastOrderModel(
      id: activeModel.id,
      customerName: activeModel.customerName,
      totalPrice: activeModel.totalPrice,
      items: activeModel.items,
      orderAt: activeModel.timeStamp,
      orderType: activeModel.orderType,
      paymentmode:
          activeModel.paymentMethod ??
          'Cash', // Use the payment method if available
      subTotal: activeModel.subTotal,
      gstRate: activeModel.gstRate,
      gstAmount: activeModel.gstAmount,
      kotNumbers: activeModel.kotNumbers, // Always present in new orders
      kotBoundaries:
          activeModel.kotBoundaries, // KOT boundaries for grouping items
      billNumber: billNumber, // Daily bill number (resets every day)
      isTaxInclusive:
          activeModel.isTaxInclusive, // Use stored tax mode from active order
      taxEnabled: TaxFeature.enabled,
      storeGstNumber: await StoreSettingsService().gstNumberSnapshot(),
      roundOffStep: AppSettings.roundOffStepForRecord,
      discountOnItems: AppSettings.discountOnItems,
      shiftId: RestaurantSession.currentShiftId,
    );

    await pastOrderStore.addOrder(pastOrder);

    // This is the critical missing step: delete the order from the ACTIVE list.
    await orderStore.deleteOrder(activeModel.id);
  }

  void _showQuickSettleSheet(CartCalculationService calculations) {
    if (!_stockOkToOrder()) return;
    final methods = _paymentMethodStore.enabledMethods;
    String selected = methods.isNotEmpty ? methods.first.name : 'Cash';

    // Grow the inset so the dialog lands on dialogWidth — a fixed 24px inset
    // let this stretch to ~1390px on a 1440 monitor.
    final hInset = !AppResponsive.isMobile(context)
        ? ((AppResponsive.screenWidth(context) -
                      AppResponsive.dialogWidth(context)) /
                  2)
              .clamp(40.0, double.infinity)
        : 24.0;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) {
          return Dialog(
            backgroundColor: AppColors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            insetPadding: EdgeInsets.symmetric(
              horizontal: hInset,
              vertical: 40,
            ),
            child: Container(
              width: 420,
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.flash_on_rounded,
                          size: 18,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Quick Settle',
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(
                          Icons.close,
                          size: 18,
                          color: AppColors.textSecondary,
                        ),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Total amount card
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.primary.withOpacity(0.15),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Amount to Collect',
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        Text(
                          '${CurrencyHelper.currentSymbol}${DecimalSettings.formatAmount(calculations.grandTotal)}',
                          style: GoogleFonts.poppins(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Payment method label
                  Text(
                    'Select Payment Method',
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Payment chips
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: methods.map((m) {
                      final isSelected = selected == m.name;
                      return GestureDetector(
                        onTap: () => setDialog(() => selected = m.name),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? AppColors.primary
                                : Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.divider,
                              width: 1.5,
                            ),
                            boxShadow: isSelected
                                ? [
                                    BoxShadow(
                                      color: AppColors.primary.withOpacity(0.2),
                                      blurRadius: 6,
                                      offset: const Offset(0, 2),
                                    ),
                                  ]
                                : [],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _paymentIcon(m.name),
                                size: 16,
                                color: isSelected
                                    ? Colors.white
                                    : AppColors.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                m.name,
                                style: GoogleFonts.poppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: isSelected
                                      ? Colors.white
                                      : AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 24),

                  // Actions
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(ctx),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            side: BorderSide(color: AppColors.divider),
                            foregroundColor: AppColors.textSecondary,
                          ),
                          child: Text(
                            'Cancel',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _qucikSettleNewOrder(calculations, selected);
                          },
                          icon: const Icon(
                            Icons.check_circle_outline,
                            size: 16,
                          ),
                          label: Text(
                            'Settle Now',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  IconData _paymentIcon(String method) {
    final lower = method.toLowerCase();
    if (lower.contains('cash')) return Icons.payments_outlined;
    if (lower.contains('card') ||
        lower.contains('credit') ||
        lower.contains('debit'))
      return Icons.credit_card_outlined;
    if (lower.contains('upi') || lower.contains('qr'))
      return Icons.qr_code_outlined;
    if (lower.contains('wallet')) return Icons.account_balance_wallet_outlined;
    if (lower.contains('bank') ||
        lower.contains('transfer') ||
        lower.contains('neft'))
      return Icons.account_balance_outlined;
    return Icons.payment_outlined;
  }

  Future<void> _qucikSettleNewOrder(
    CartCalculationService calculations,
    String paymentMethod,
  ) =>
      _oneAtATime(() => _runQuickSettle(calculations, paymentMethod));

  Future<void> _runQuickSettle(
    CartCalculationService calculations,
    String paymentMethod,
  ) async {
    // Plan gate — Quick Settle creates a bill from nothing, so it must clear the
    // same gates as Settle & Print (customerdetails `_doSubmitOrder`). Checked
    // first, so a blocked plan can't even open a day it has no right to bill into.
    if (!PlanGuard.allowedOr(
      context,
      EntKeys.billingInvoiceCreate,
      featureName: 'Billing',
    )) {
      return;
    }
    final billsToday = await pastOrderStore.todaysBillLoad();
    if (!mounted) return;
    if (!PlanGuard.withinLimitOr(
      context,
      EntKeys.billingInvoicePerDayMax,
      billsToday,
      unit: 'bills per day',
    )) {
      return;
    }

    final strictlyPending = await DayManagementService.isEodStrictlyPending();
    if (strictlyPending) {
      NotificationService.instance.showError(
        'Day has ended. Complete End of Day to unlock.',
      );
      return;
    }
    // No active day session yet → start the day (opening balance) before the
    // sale is recorded, so it's never excluded from EOD.
    if (!await DayManagementService.isSessionOpen()) {
      final started = await promptStartDay(context);
      if (!started) {
        if (mounted) {
          NotificationService.instance.showError(
            'Start the day to settle the order',
          );
        }
        return;
      }
    }

    // Get the plain cart items
    final plainItems = widget.cartItems.map((w) => w.item).toList();

    // S-04A: check, bill write and stock deduction run as ONE operation in
    // the app-wide StockGate (same rule as the Captain endpoint), so another
    // order cannot take the same stock between them. The KOT prints after.
    late final PastOrderModel pastOrder;
    late final int quickSettleKotNumber;
    late final int billNumber;
    late final String? currentSessionId;
    final SettleNewOrderResult settled;
    try {
      // Check, numbers, bill write and deduction as one operation; a bill
      // that is not saved deducts nothing (SALE-3).
      settled = await SettleNewOrder.commit(
          items: plainItems,
          build: (stampedLines, kot, bill) async {
      // No need for a temporary OrderModel. We create the final pastOrderModel directly.
      quickSettleKotNumber = kot;

      // Generate daily bill number for quick settle
      billNumber = bill;

      // Get current session ID
      currentSessionId = await DayManagementService.getCurrentSessionId();

      // Stamped lines: a later refund restores what each sale actually took.
      pastOrder = PastOrderModel(
        id: Uuid().v4(), // Generate a unique ID for this transaction
        customerName: 'Quick Settle',
        totalPrice: calculations
            .grandTotal, // ✅ Use the final grand total from the service
        items: stampedLines,
        orderAt: DateTime.now(),
        orderType: widget.isDineIn ? 'Dine In' : 'Take Away',
        paymentmode: paymentMethod,

        // ✅ Use the CORRECT values from the calculation service
        // The engine's subtotal is already the pre-tax base in both tax modes;
        // taking GST off again understated taxable sales (M5).
        subTotal: calculations.subtotal,
        gstAmount: calculations.totalGST,
        gstRate: 0,

        // ✅ KOT tracking - REQUIRED
        kotNumbers: [quickSettleKotNumber],
        kotBoundaries: [plainItems.length], // Single KOT with all items
        billNumber: billNumber, // Daily bill number (resets every day)
        isTaxInclusive:
            AppSettings.isTaxInclusive, // Store tax mode at order creation
        taxEnabled: TaxFeature.enabled,
        storeGstNumber: await StoreSettingsService().gstNumberSnapshot(),
        roundOffStep: AppSettings.roundOffStepForRecord,
        discountOnItems: AppSettings.discountOnItems,
        tableNo: widget.isDineIn
            ? (widget.selectedTableNo ?? widget.tableid)
            : null,
        shiftId: RestaurantSession.currentShiftId,
        sessionId: currentSessionId, // Link to POS session
      );

      // 1. SettleNewOrder saves it to history; 2. the gate deducts stock
      //    right after, only when the save succeeded.
      return pastOrder;
    });
    } on OrderSaveFailedException catch (e) {
      if (mounted) NotificationService.instance.showError(e.message);
      return; // Nothing deducted, no KOT, no success — the cart stays
    }
    final sale = settled.sale;
    if (sale.refused) {
      if (mounted) {
        NotificationService.instance.showError(
          'Cannot process order: insufficient stock — ${sale.message}',
        );
      }
      return; // Stop order processing — nothing was written
    }
    // 1b. Auto-print the KOT (same as Place Order) — Quick Settle still sends the
    // order to the kitchen. Non-blocking: a print failure must not fail settle.
    if (mounted && AppSettings.generateKOT) {
      try {
        final kotOrder = OrderModel(
          id: pastOrder.id,
          customerName: 'Quick Settle',
          customerNumber: '',
          customerEmail: '',
          items: plainItems,
          status: 'Processing',
          timeStamp: pastOrder.orderAt ?? DateTime.now(),
          orderType: widget.isDineIn ? 'Dine In' : 'Take Away',
          tableNo:
              (widget.isDineIn
                  ? (widget.selectedTableNo ?? widget.tableid)
                  : null) ??
              '',
          // Already the pre-tax base in both tax modes (M5).
          subTotal: calculations.subtotal,
          gstAmount: calculations.totalGST,
          totalPrice: calculations.grandTotal,
          gstRate: 0,
          kotNumbers: [quickSettleKotNumber],
          itemCountAtLastKot: plainItems.length,
          kotBoundaries: [plainItems.length],
          kotStatuses: {quickSettleKotNumber: 'Processing'},
          orderNumber: billNumber,
          isTaxInclusive: AppSettings.isTaxInclusive,
          sessionId: currentSessionId,
        );
        await RestaurantPrintHelper.printKOT(
          context: context,
          order: kotOrder,
          kotNumber: quickSettleKotNumber,
          autoPrint: true,
        );
      } catch (e) {
        // Don't block settle if KOT print fails.
      }
    }


    // 3. Free the table for Dine In quick settle
    final String? tableForQuickSettle = widget.isDineIn
        ? (widget.selectedTableNo ?? widget.tableid)
        : null;
    if (tableForQuickSettle != null && tableForQuickSettle.isNotEmpty) {
      await tableStore.updateTableStatus(tableForQuickSettle, 'Available');
    }

    // 4. Clear the user's cart
    await restaurantCartStore.clearCart();

    // 5. Show success notification and print dialog
    CustomerDisplayService.instance.showPaid(calculations.grandTotal);

    if (mounted) {
      NotificationService.instance.showSuccess('Quick Settle Successful');
      await _showOrderSuccessDialogWithBillNumber(
        pastOrder,
        calculations,
        billNumber,
      );
    }
  }

  // Success dialog for settled orders (with bill number)
  Future<void> _showOrderSuccessDialogWithBillNumber(
    PastOrderModel pastOrder,
    CartCalculationService calculations,
    int billNumber,
  ) async {
    if (!mounted) return;

    // Convert pastOrderModel to OrderModel for printing
    final orderForPrint = OrderModel(
      id: pastOrder.id,
      customerName: pastOrder.customerName,
      customerNumber: '',
      customerEmail: '',
      items: pastOrder.items,
      status: 'Completed',
      timeStamp: pastOrder.orderAt ?? DateTime.now(),
      orderType: pastOrder.orderType ?? 'Take Away',
      tableNo: pastOrder.tableNo,
      totalPrice: pastOrder.totalPrice,
      kotNumbers: pastOrder.kotNumbers,
      itemCountAtLastKot: pastOrder.items.length,
      kotBoundaries: pastOrder.kotBoundaries,
      subTotal: pastOrder.subTotal,
      gstAmount: pastOrder.gstAmount,
      gstRate: pastOrder.gstRate,
      discount: pastOrder.Discount,
      paymentMethod: pastOrder.paymentmode,
      isPaid: true,
      paymentStatus: 'Paid',
      completedAt: DateTime.now(),
      isTaxInclusive:
          pastOrder.isTaxInclusive, // Use stored tax mode from past order
      isSplitPayment: pastOrder.isSplitPayment,
      paymentListJson: pastOrder.paymentListJson,
      totalPaid: pastOrder.totalPaid,
      changeReturn: pastOrder.changeReturn,
    );

    await _showSuccessDialog(
      order: orderForPrint,
      calculations: calculations,
      billNumber: billNumber,
      pointsUsed: 0,
      title: 'Order Settled!',
      printLabel: 'Print Bill',
    );
  }

  void _navigateToHome() {
    returnToStartOrder(context);
  }

  /// Shared success dialog for both newly placed and settled orders.
  /// Green header band + order summary + Done / Print actions.
  Future<void> _showSuccessDialog({
    required OrderModel order,
    required CartCalculationService calculations,
    required int? billNumber,
    required int pointsUsed,
    required String title,
    required String printLabel,
  }) async {
    if (!mounted) return;

    final sym = CurrencyHelper.currentSymbol;
    final paid = order.totalPaid ?? 0;
    final change = order.changeReturn ?? 0;
    final method = (order.isSplitPayment ?? false)
        ? 'Split'
        : (order.paymentMethod ?? '').trim();
    final noun = printLabel.toLowerCase().contains('bill') ? 'bill' : 'receipt';
    String cap(String s) =>
        s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 28,
            vertical: 24,
          ),
          backgroundColor: AppColors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ── Green header band ────────────────────────────────
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Colors.green.shade400, Colors.green.shade600],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          color: Colors.white,
                          size: 38,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        title,
                        style: GoogleFonts.poppins(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      if (billNumber != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            'Bill #INV$billNumber',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // ── Body ─────────────────────────────────────────────
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Order summary
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceLight,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.divider),
                        ),
                        child: Column(
                          children: [
                            _summaryRow(
                              'Total',
                              '$sym${DecimalSettings.formatAmount(order.totalPrice)}',
                              emphasize: true,
                            ),
                            if (paid > 0) ...[
                              const SizedBox(height: 10),
                              _summaryRow(
                                'Paid',
                                '$sym${DecimalSettings.formatAmount(paid)}',
                              ),
                            ],
                            if (change > 0) ...[
                              const SizedBox(height: 10),
                              _summaryRow(
                                'Change',
                                '$sym${DecimalSettings.formatAmount(change)}',
                              ),
                            ],
                            if (method.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              _summaryRow('Payment', cap(method)),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Would you like to print the $noun?',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          fontSize: 13.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 18),
                      // Action buttons
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                Navigator.pop(context);
                                _navigateToHome();
                              },
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 13,
                                ),
                                side: BorderSide(color: AppColors.divider),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: Text(
                                'Done',
                                style: GoogleFonts.poppins(
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              onPressed: () async {
                                await RestaurantPrintHelper.printOrderReceipt(
                                  context: context,
                                  order: order,
                                  calculations: calculations,
                                  billNumber: billNumber,
                                  loyaltyPointsDiscount: pointsUsed,
                                );
                                // User stays on dialog — press Done to go home
                              },
                              icon: const Icon(Icons.print_rounded, size: 20),
                              label: Text(
                                printLabel,
                                style: GoogleFonts.poppins(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 13,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value, {bool emphasize = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.poppins(
            fontSize: emphasize ? 14 : 13,
            fontWeight: emphasize ? FontWeight.w600 : FontWeight.w500,
            color: emphasize ? AppColors.primary : AppColors.textSecondary,
          ),
        ),
        Text(
          value,
          style: GoogleFonts.poppins(
            fontSize: emphasize ? 15 : 13.5,
            fontWeight: emphasize ? FontWeight.bold : FontWeight.w600,
            color: emphasize ? AppColors.primary : AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
