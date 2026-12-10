// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'eodmodel_317.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class EndOfDayReportAdapter extends TypeAdapter<EndOfDayReport> {
  @override
  final typeId = 117;

  @override
  EndOfDayReport read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return EndOfDayReport(
      date: fields[0] as DateTime,
      openingBalance: (fields[1] as num).toDouble(),
      orderSummaries: (fields[2] as List).cast<OrderTypeSummary>(),
      totalDiscount: (fields[3] as num).toDouble(),
      totalTax: (fields[4] as num).toDouble(),
      categorySales: (fields[5] as List).cast<CategorySales>(),
      paymentSummaries: (fields[6] as List).cast<PaymentSummary>(),
      cashReconciliation: fields[7] as CashReconciliation,
      totalSales: (fields[8] as num).toDouble(),
      closingBalance: (fields[9] as num).toDouble(),
      taxSummaries: (fields[10] as List).cast<TaxSummary>(),
      totalOrderCount: (fields[11] as num).toInt(),
      totalRefunds: (fields[12] as num).toDouble(),
      reportId: fields[13] as String,
      totalExpenses: (fields[14] as num).toDouble(),
      cashExpenses: (fields[15] as num).toDouble(),
      mode: fields[16] as String?,
      roundOff: fields[17] == null ? 0 : (fields[17] as num).toDouble(),
      cancelledOrderCount: fields[18] == null ? 0 : (fields[18] as num).toInt(),
      cancelledOrderAmount: fields[19] == null
          ? 0
          : (fields[19] as num).toDouble(),
      sessionId: fields[20] as String?,
      cashCollections: fields[21] == null ? 0 : (fields[21] as num).toDouble(),
      cardCollections: fields[22] == null ? 0 : (fields[22] as num).toDouble(),
      upiCollections: fields[23] == null ? 0 : (fields[23] as num).toDouble(),
      totalCost: fields[24] == null ? 0 : (fields[24] as num).toDouble(),
      grossProfit: fields[25] == null ? 0 : (fields[25] as num).toDouble(),
      customersWithDue: fields[26] == null ? 0 : (fields[26] as num).toInt(),
      totalOutstanding: fields[27] == null ? 0 : (fields[27] as num).toDouble(),
      cashWithdrawn: fields[28] == null ? 0.0 : (fields[28] as num).toDouble(),
      unknownCostLines: fields[29] == null ? 0 : (fields[29] as num).toInt(),
      unknownCostRevenue: fields[30] == null
          ? 0.0
          : (fields[30] as num).toDouble(),
    );
  }

  @override
  void write(BinaryWriter writer, EndOfDayReport obj) {
    writer
      ..writeByte(31)
      ..writeByte(0)
      ..write(obj.date)
      ..writeByte(1)
      ..write(obj.openingBalance)
      ..writeByte(2)
      ..write(obj.orderSummaries)
      ..writeByte(3)
      ..write(obj.totalDiscount)
      ..writeByte(4)
      ..write(obj.totalTax)
      ..writeByte(5)
      ..write(obj.categorySales)
      ..writeByte(6)
      ..write(obj.paymentSummaries)
      ..writeByte(7)
      ..write(obj.cashReconciliation)
      ..writeByte(8)
      ..write(obj.totalSales)
      ..writeByte(9)
      ..write(obj.closingBalance)
      ..writeByte(10)
      ..write(obj.taxSummaries)
      ..writeByte(11)
      ..write(obj.totalOrderCount)
      ..writeByte(12)
      ..write(obj.totalRefunds)
      ..writeByte(13)
      ..write(obj.reportId)
      ..writeByte(14)
      ..write(obj.totalExpenses)
      ..writeByte(15)
      ..write(obj.cashExpenses)
      ..writeByte(16)
      ..write(obj.mode)
      ..writeByte(17)
      ..write(obj.roundOff)
      ..writeByte(18)
      ..write(obj.cancelledOrderCount)
      ..writeByte(19)
      ..write(obj.cancelledOrderAmount)
      ..writeByte(20)
      ..write(obj.sessionId)
      ..writeByte(21)
      ..write(obj.cashCollections)
      ..writeByte(22)
      ..write(obj.cardCollections)
      ..writeByte(23)
      ..write(obj.upiCollections)
      ..writeByte(24)
      ..write(obj.totalCost)
      ..writeByte(25)
      ..write(obj.grossProfit)
      ..writeByte(26)
      ..write(obj.customersWithDue)
      ..writeByte(27)
      ..write(obj.totalOutstanding)
      ..writeByte(28)
      ..write(obj.cashWithdrawn)
      ..writeByte(29)
      ..write(obj.unknownCostLines)
      ..writeByte(30)
      ..write(obj.unknownCostRevenue);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EndOfDayReportAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class OrderTypeSummaryAdapter extends TypeAdapter<OrderTypeSummary> {
  @override
  final typeId = 118;

  @override
  OrderTypeSummary read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return OrderTypeSummary(
      orderType: fields[0] as String,
      orderCount: (fields[1] as num).toInt(),
      totalAmount: (fields[2] as num).toDouble(),
      averageOrderValue: (fields[3] as num).toDouble(),
    );
  }

  @override
  void write(BinaryWriter writer, OrderTypeSummary obj) {
    writer
      ..writeByte(4)
      ..writeByte(0)
      ..write(obj.orderType)
      ..writeByte(1)
      ..write(obj.orderCount)
      ..writeByte(2)
      ..write(obj.totalAmount)
      ..writeByte(3)
      ..write(obj.averageOrderValue);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OrderTypeSummaryAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class CategorySalesAdapter extends TypeAdapter<CategorySales> {
  @override
  final typeId = 119;

  @override
  CategorySales read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return CategorySales(
      categoryName: fields[0] as String,
      totalAmount: (fields[1] as num).toDouble(),
      itemsSold: (fields[2] as num).toInt(),
      percentage: (fields[3] as num).toDouble(),
    );
  }

  @override
  void write(BinaryWriter writer, CategorySales obj) {
    writer
      ..writeByte(4)
      ..writeByte(0)
      ..write(obj.categoryName)
      ..writeByte(1)
      ..write(obj.totalAmount)
      ..writeByte(2)
      ..write(obj.itemsSold)
      ..writeByte(3)
      ..write(obj.percentage);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CategorySalesAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class PaymentSummaryAdapter extends TypeAdapter<PaymentSummary> {
  @override
  final typeId = 120;

  @override
  PaymentSummary read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return PaymentSummary(
      paymentType: fields[0] as String,
      totalAmount: (fields[1] as num).toDouble(),
      transactionCount: (fields[2] as num).toInt(),
      percentage: (fields[3] as num).toDouble(),
    );
  }

  @override
  void write(BinaryWriter writer, PaymentSummary obj) {
    writer
      ..writeByte(4)
      ..writeByte(0)
      ..write(obj.paymentType)
      ..writeByte(1)
      ..write(obj.totalAmount)
      ..writeByte(2)
      ..write(obj.transactionCount)
      ..writeByte(3)
      ..write(obj.percentage);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PaymentSummaryAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class CashReconciliationAdapter extends TypeAdapter<CashReconciliation> {
  @override
  final typeId = 121;

  @override
  CashReconciliation read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return CashReconciliation(
      systemExpectedCash: (fields[0] as num).toDouble(),
      actualCash: (fields[1] as num).toDouble(),
      difference: (fields[2] as num).toDouble(),
      reconciliationStatus: fields[3] as String,
      remarks: fields[4] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, CashReconciliation obj) {
    writer
      ..writeByte(5)
      ..writeByte(0)
      ..write(obj.systemExpectedCash)
      ..writeByte(1)
      ..write(obj.actualCash)
      ..writeByte(2)
      ..write(obj.difference)
      ..writeByte(3)
      ..write(obj.reconciliationStatus)
      ..writeByte(4)
      ..write(obj.remarks);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CashReconciliationAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class TaxSummaryAdapter extends TypeAdapter<TaxSummary> {
  @override
  final typeId = 124;

  @override
  TaxSummary read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return TaxSummary(
      taxName: fields[0] as String,
      taxRate: (fields[1] as num).toDouble(),
      taxAmount: (fields[2] as num).toDouble(),
      taxableAmount: (fields[3] as num).toDouble(),
    );
  }

  @override
  void write(BinaryWriter writer, TaxSummary obj) {
    writer
      ..writeByte(4)
      ..writeByte(0)
      ..write(obj.taxName)
      ..writeByte(1)
      ..write(obj.taxRate)
      ..writeByte(2)
      ..write(obj.taxAmount)
      ..writeByte(3)
      ..write(obj.taxableAmount);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TaxSummaryAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
