
import 'dart:convert';
import 'package:hive_ce/hive.dart';
import 'package:billberrylite/core/constants/hive_type_ids.dart';
import 'package:billberrylite/data/models/restaurant/db/cartmodel_308.dart';
part 'ordermodel_309.g.dart';

@HiveType(typeId: HiveTypeIds.restaurantOrder)
class OrderModel extends HiveObject {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final String customerName;

  @HiveField(2)
  final String customerNumber;

  @HiveField(3)
  final String customerEmail;

  @HiveField(4)
  final List<CartItem> items;

  @HiveField(5)
  final String status;

  @HiveField(6)
  final DateTime timeStamp;

  @HiveField(7)
  final String orderType;

  @HiveField(8)
  final String? tableNo;

  @HiveField(9)
  final double totalPrice;

  @HiveField(10)
  final int? kotNumber; // Deprecated - no longer used (kept for Hive schema compatibility)

  // --- NEW FIELDS TO STORE FINAL TRANSACTION DETAILS ---
  @HiveField(11)
  final double? discount;

  @HiveField(12)
  final double? serviceCharge;

  @HiveField(13)
  final String? paymentMethod;

  @HiveField(14)
  final DateTime? completedAt;

  @HiveField(15)
  final String? paymentStatus;

  @HiveField(16)
  final double? subTotal;

  @HiveField(17)
  final bool? isPaid;

  @HiveField(18)
  final double? gstRate;

  @HiveField(19)
  final double? gstAmount;

  @HiveField(20)
  final String? remark;

  // --- MULTIPLE KOT SUPPORT ---
  @HiveField(21)
  final List<int> kotNumbers; // List of all KOT numbers - REQUIRED [1, 2, 3...]

  @HiveField(22)
  final int itemCountAtLastKot; // Number of items when last KOT was generated - REQUIRED

  @HiveField(23)
  final List<int> kotBoundaries; // Item count at each KOT [3, 5, 6] means items 0-2 in KOT1, 3-4 in KOT2, 5-5 in KOT3

  @HiveField(24)
  final Map<int, String>? kotStatuses; // Status for each KOT number {1: 'Ready', 2: 'Processing'}

  @HiveField(25)
  final int? orderNumber; // Daily order number (resets every day, starts from 1)

  @HiveField(26)
  final String? customerId; // Customer ID linking to Customer

  // --- SPLIT PAYMENT SUPPORT ---
  @HiveField(27)
  final String? paymentListJson; // JSON serialized list of payment entries

  @HiveField(28)
  final bool? isSplitPayment; // Flag indicating if split payment was used

  @HiveField(29)
  final double? totalPaid; // Total amount paid across all payment methods

  @HiveField(30)
  final double? changeReturn; // Total change to return to customer

  @HiveField(31)
  final bool? isTaxInclusive; // Whether tax was inclusive when order was created

  @HiveField(32)
  final int? billNumber; // Daily bill number — generated when payment is recorded

  @HiveField(33)
  final String? sessionId; // Links order to a specific POS session

  @HiveField(34)
  final String? lastModifiedBy; // Staff who last modified this order

  @HiveField(35)
  final DateTime? lastModifiedAt; // When the order was last modified

  @HiveField(36)
  final Map<int, DateTime>? kotTimestamps; // When each KOT was created; add-on
  // KOTs differ from the order's timeStamp. First KOT falls back to timeStamp.

  // Recorded when a payment is taken on an order that stays active (Dine In
  // paid before served), so the past order keeps them.
  @HiveField(37)
  final int? loyaltyPointsUsed; // Loyalty points redeemed at payment

  @HiveField(38)
  final String? discountAppliedBy; // Staff name/role who applied the discount

  @HiveField(39)
  final String? shiftId; // Shift that took the payment

  OrderModel( {
    required this.id,
    required this.customerName,
    required this.customerNumber,
    required this.customerEmail,
    required this.items,
    required this.status,
    required this.timeStamp,
    required this.orderType,
    this.tableNo,
    required this.totalPrice,
    this.kotNumber, // Deprecated - kept for Hive schema
    // Add new fields to constructor (as optional)
    this.discount,
    this.serviceCharge,
    this.paymentMethod,
    this.completedAt,
    this.paymentStatus,
    this.subTotal,
    this.isPaid,
    this.gstRate,
    this.gstAmount,
    this.remark,
    // KOT tracking - REQUIRED for all orders
    required this.kotNumbers,
    required this.itemCountAtLastKot,
    required this.kotBoundaries,
    this.kotStatuses,
    this.orderNumber, // Optional - assigned when order is placed
    this.customerId, // Optional - customer ID
    // Split payment fields
    this.paymentListJson,
    this.isSplitPayment,
    this.totalPaid,
    this.changeReturn,
    // Tax settings at order creation
    this.isTaxInclusive,
    this.billNumber,
    this.sessionId,
    this.lastModifiedBy,
    this.lastModifiedAt,
    this.kotTimestamps,
    this.loyaltyPointsUsed,
    this.discountAppliedBy,
    this.shiftId,
  }) : assert(kotNumbers.isNotEmpty, 'Order must have at least one KOT number'),
        assert(kotBoundaries.isNotEmpty, 'Order must have at least one KOT boundary'),
        assert(kotNumbers.length == kotBoundaries.length, 'KOT numbers and boundaries must match');

  // --- Payment completion is derived from totalPaid vs totalPrice ---
  // `isPaid` is a convenience flag; the source of truth is the outstanding
  // balance, so adding items to a settled order correctly reopens it.
  double get amountDue {
    // Legacy safety: an order flagged paid before totalPaid was tracked counts as settled.
    if (isPaid == true && (totalPaid ?? 0) == 0) return 0;
    return (totalPrice - (totalPaid ?? 0)).clamp(0, double.infinity);
  }
  bool get isFullyPaid => amountDue < 0.01;
  bool get hasPartialPayment => (totalPaid ?? 0) > 0 && !isFullyPaid;

  // --- A COMPLETE AND MORE FLEXIBLE copyWith METHOD ---
  OrderModel copyWith({
    String? id,
    String? customerName,
    String? customerNumber,
    String? customerEmail,
    List<CartItem>? items,
    String? status,
    DateTime? timeStamp,
    String? orderType,
    String? tableNo,
    double? totalPrice,
    int? kotNumber,
    double? discount,
    double? serviceCharge,
    String? paymentMethod,
    DateTime? completedAt,
    String ? paymentStatus,
    double? subTotal,
    bool? isPaid,
    double? gstRate,
    double? gstAmount,
    String? remark,
    List<int>? kotNumbers,
    int? itemCountAtLastKot,
    List<int>? kotBoundaries,
    Map<int, String>? kotStatuses,
    int? orderNumber,
    String? customerId,
    String? paymentListJson,
    bool? isSplitPayment,
    double? totalPaid,
    double? changeReturn,
    bool? isTaxInclusive,
    int? billNumber,
    String? sessionId,
    String? lastModifiedBy,
    DateTime? lastModifiedAt,
    Map<int, DateTime>? kotTimestamps,
    int? loyaltyPointsUsed,
    String? discountAppliedBy,
    String? shiftId,
  }) {
    return OrderModel(
      id: id ?? this.id,
      customerName: customerName ?? this.customerName,
      customerNumber: customerNumber ?? this.customerNumber,
      customerEmail: customerEmail ?? this.customerEmail,
      items: items ?? this.items,
      status: status ?? this.status,
      timeStamp: timeStamp ?? this.timeStamp,
      orderType: orderType ?? this.orderType,
      tableNo: tableNo ?? this.tableNo,
      totalPrice: totalPrice ?? this.totalPrice,
      kotNumber: kotNumber ?? this.kotNumber,
      discount: discount ?? this.discount,
      serviceCharge: serviceCharge ?? this.serviceCharge,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      completedAt: completedAt ?? this.completedAt,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      subTotal: subTotal ?? this.subTotal,
      isPaid: isPaid?? this.isPaid,
      gstAmount: gstAmount ?? this.gstAmount,
      gstRate:  gstRate ?? this.gstRate,
      remark: remark ?? this.remark,
      kotNumbers: kotNumbers ?? this.kotNumbers,
      itemCountAtLastKot: itemCountAtLastKot ?? this.itemCountAtLastKot,
      kotBoundaries: kotBoundaries ?? this.kotBoundaries,
      kotStatuses: kotStatuses ?? this.kotStatuses,
      orderNumber: orderNumber ?? this.orderNumber,
      customerId: customerId ?? this.customerId,
      paymentListJson: paymentListJson ?? this.paymentListJson,
      isSplitPayment: isSplitPayment ?? this.isSplitPayment,
      totalPaid: totalPaid ?? this.totalPaid,
      changeReturn: changeReturn ?? this.changeReturn,
      isTaxInclusive: isTaxInclusive ?? this.isTaxInclusive,
      billNumber: billNumber ?? this.billNumber,
      sessionId: sessionId ?? this.sessionId,
      lastModifiedBy: lastModifiedBy ?? this.lastModifiedBy,
      lastModifiedAt: lastModifiedAt ?? this.lastModifiedAt,
      kotTimestamps: kotTimestamps ?? this.kotTimestamps,
      loyaltyPointsUsed: loyaltyPointsUsed ?? this.loyaltyPointsUsed,
      discountAppliedBy: discountAppliedBy ?? this.discountAppliedBy,
      shiftId: shiftId ?? this.shiftId,
    );
  }

  // Helper method to get newly added items since last KOT
  List<CartItem> getNewlyAddedItems() {
    if (itemCountAtLastKot >= items.length) {
      return [];
    }
    return items.sublist(itemCountAtLastKot);
  }

  // Helper method to get KOT numbers
  List<int> getKotNumbers() {
    return kotNumbers; // Always present, no fallback needed
  }

  // Helper method to get items grouped by KOT number
  Map<int, List<CartItem>> getItemsByKot() {
    Map<int, List<CartItem>> itemsByKot = {};

    int startIndex = 0;
    for (int i = 0; i < kotNumbers.length; i++) {
      int endIndex = kotBoundaries[i];
      int kotNum = kotNumbers[i];

      // Get items for this KOT
      List<CartItem> kotItems = items.sublist(startIndex, endIndex);
      itemsByKot[kotNum] = kotItems;

      startIndex = endIndex;
    }

    return itemsByKot;
  }

  // Helper method to get status for a specific KOT
  String getKotStatus(int kotNumber) {
    // If KOT-level statuses exist, use them
    if (kotStatuses != null && kotStatuses!.containsKey(kotNumber)) {
      return kotStatuses![kotNumber]!;
    }
    // Otherwise fall back to order-level status
    return status;
  }

  // Serialization methods for backup/restore
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'customerName': customerName,
      'customerNumber': customerNumber,
      'customerEmail': customerEmail,
      'items': items.map((item) => item.toMap()).toList(),
      'status': status,
      'timeStamp': timeStamp.toIso8601String(),
      'orderType': orderType,
      'tableNo': tableNo,
      'totalPrice': totalPrice,
      'kotNumber': kotNumber,
      'discount': discount,
      'serviceCharge': serviceCharge,
      'paymentMethod': paymentMethod,
      'completedAt': completedAt?.toIso8601String(),
      'paymentStatus': paymentStatus,
      'subTotal': subTotal,
      'isPaid': isPaid,
      'gstRate': gstRate,
      'gstAmount': gstAmount,
      'remark': remark,
      'kotNumbers': kotNumbers,
      'itemCountAtLastKot': itemCountAtLastKot,
      'kotBoundaries': kotBoundaries,
      'kotStatuses': kotStatuses,
      if (orderNumber != null) 'orderNumber': orderNumber,
      'customerId': customerId,
      'paymentListJson': paymentListJson,
      'isSplitPayment': isSplitPayment,
      'totalPaid': totalPaid,
      'changeReturn': changeReturn,
      'isTaxInclusive': isTaxInclusive,
      'loyaltyPointsUsed': loyaltyPointsUsed,
      'discountAppliedBy': discountAppliedBy,
      'shiftId': shiftId,
      // BKP-3: every Hive field travels with the backup. kotTimestamps as
      // {"<kot number>": ISO time} so it is JSON on every export path.
      'billNumber': billNumber,
      'sessionId': sessionId,
      'lastModifiedBy': lastModifiedBy,
      'lastModifiedAt': lastModifiedAt?.toIso8601String(),
      'kotTimestamps': kotTimestamps?.map(
          (kot, at) => MapEntry(kot.toString(), at.toIso8601String())),
    };
  }

  static OrderModel fromMap(Map<String, dynamic> map) {
    // Helper to safely convert dynamic values to int
    int _toInt(dynamic value) {
      if (value is int) return value;
      if (value is String) return int.tryParse(value) ?? 0;
      if (value is num) return value.toInt();
      return 0;
    }

    return OrderModel(
      id: map['id'] as String,
      customerName: map['customerName'] as String,
      customerNumber: map['customerNumber'] as String,
      customerEmail: map['customerEmail'] as String,
      items: (map['items'] as List<dynamic>)
          .map((item) => CartItem.fromMap(item as Map<String, dynamic>))
          .toList(),
      status: map['status'] as String,
      timeStamp: DateTime.parse(map['timeStamp'] as String),
      orderType: map['orderType'] as String,
      tableNo: map['tableNo'] as String?,
      totalPrice: (map['totalPrice'] as num).toDouble(),
      kotNumber: map['kotNumber'] != null ? _toInt(map['kotNumber']) : null,
      discount: map['discount'] != null ? (map['discount'] as num).toDouble() : null,
      serviceCharge: map['serviceCharge'] != null ? (map['serviceCharge'] as num).toDouble() : null,
      paymentMethod: map['paymentMethod'] as String?,
      completedAt: map['completedAt'] != null ? DateTime.parse(map['completedAt'] as String) : null,
      paymentStatus: map['paymentStatus'] as String?,
      subTotal: map['subTotal'] != null ? (map['subTotal'] as num).toDouble() : null,
      isPaid: map['isPaid'] as bool?,
      gstRate: map['gstRate'] != null ? (map['gstRate'] as num).toDouble() : null,
      gstAmount: map['gstAmount'] != null ? (map['gstAmount'] as num).toDouble() : null,
      remark: map['remark'] as String?,

      // SAFE LIST PARSING
      kotNumbers: (map['kotNumbers'] as List<dynamic>).map((e) => _toInt(e)).toList(),
      itemCountAtLastKot: _toInt(map['itemCountAtLastKot']),
      kotBoundaries: (map['kotBoundaries'] as List<dynamic>).map((e) => _toInt(e)).toList(),

      // SAFE MAP PARSING (The most likely culprit)
      kotStatuses: map['kotStatuses'] != null
          ? (map['kotStatuses'] as Map).map(
            (key, value) => MapEntry(_toInt(key), value.toString()),
      )
          : null,
      orderNumber: map['orderNumber'] != null ? _toInt(map['orderNumber']) : null,
      customerId: map['customerId'] as String?,
      paymentListJson: map['paymentListJson'] as String?,
      isSplitPayment: map['isSplitPayment'] as bool?,
      totalPaid: map['totalPaid'] != null ? (map['totalPaid'] as num).toDouble() : null,
      changeReturn: map['changeReturn'] != null ? (map['changeReturn'] as num).toDouble() : null,
      isTaxInclusive: map['isTaxInclusive'] as bool?,
      loyaltyPointsUsed: map['loyaltyPointsUsed'] != null
          ? _toInt(map['loyaltyPointsUsed'])
          : null,
      discountAppliedBy: map['discountAppliedBy'] as String?,
      shiftId: map['shiftId'] as String?,
      // BKP-3: absent in older backups, which restore them as null. A value
      // that cannot be read is dropped rather than refusing the restore.
      billNumber:
          map['billNumber'] != null ? _toInt(map['billNumber']) : null,
      sessionId: map['sessionId'] as String?,
      lastModifiedBy: map['lastModifiedBy'] as String?,
      lastModifiedAt: map['lastModifiedAt'] != null
          ? DateTime.tryParse(map['lastModifiedAt'].toString())
          : null,
      kotTimestamps: map['kotTimestamps'] is Map
          ? {
              for (final e in (map['kotTimestamps'] as Map).entries)
                _toInt(e.key): ?DateTime.tryParse(e.value.toString()),
            }
          : null,
    );
  }

  // Helper method to get payment list from JSON
  List<Map<String, dynamic>> get paymentList {
    if (paymentListJson == null || paymentListJson!.isEmpty) {
      // Fallback to single payment method for backward compatibility
      return [
        {'method': paymentMethod ?? 'cash', 'amount': totalPrice}
      ];
    }
    try {
      final List<dynamic> decoded = jsonDecode(paymentListJson!);
      return decoded.map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (e) {
      return [
        {'method': paymentMethod ?? 'cash', 'amount': totalPrice}
      ];
    }
  }
}