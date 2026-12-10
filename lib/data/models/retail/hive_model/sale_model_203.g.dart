// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sale_model_203.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class SaleModelAdapter extends TypeAdapter<SaleModel> {
  @override
  final typeId = 153;

  @override
  SaleModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return SaleModel(
      saleId: fields[0] as String,
      customerId: fields[1] as String?,
      totalItems: (fields[2] as num).toDouble(),
      subtotal: (fields[3] as num).toDouble(),
      discountAmount: (fields[4] as num).toDouble(),
      taxAmount: (fields[5] as num).toDouble(),
      totalAmount: (fields[6] as num).toDouble(),
      paymentType: fields[7] as String,
      date: fields[8] as String,
      createdAt: fields[9] as String,
      updatedAt: fields[10] as String,
      isReturn: fields[11] == null ? false : fields[11] as bool?,
      originalSaleId: fields[12] as String?,
      totalTaxableAmount: (fields[13] as num?)?.toDouble(),
      totalGstAmount: (fields[14] as num?)?.toDouble(),
      totalCgstAmount: (fields[15] as num?)?.toDouble(),
      totalSgstAmount: (fields[16] as num?)?.toDouble(),
      grandTotal: (fields[17] as num?)?.toDouble(),
      paymentListJson: fields[18] as String?,
      changeReturn: (fields[19] as num?)?.toDouble(),
      totalPaid: (fields[20] as num?)?.toDouble(),
      isSplitPayment: fields[21] as bool?,
      paidAmount: fields[22] == null ? 0.0 : (fields[22] as num?)?.toDouble(),
      dueAmount: fields[23] == null ? 0.0 : (fields[23] as num?)?.toDouble(),
      status: fields[24] == null ? 'paid' : fields[24] as String?,
      discountType: fields[25] as String?,
      discountValue: (fields[26] as num?)?.toDouble(),
      discountReason: fields[27] as String?,
      loyaltyPointsUsed: (fields[28] as num?)?.toInt(),
      roundOff: (fields[29] as num?)?.toDouble(),
      isTaxInclusive: fields[30] as bool?,
      lineDiscountTotal: (fields[31] as num?)?.toDouble(),
      exchangeGroupId: fields[32] as String?,
      shiftId: fields[33] as String?,
      returnReason: fields[34] as String?,
      returnNote: fields[35] as String?,
      invoiceNumber: fields[36] as String?,
      taxEnabled: fields[37] as bool?,
      storeGstNumber: fields[38] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, SaleModel obj) {
    writer
      ..writeByte(39)
      ..writeByte(0)
      ..write(obj.saleId)
      ..writeByte(1)
      ..write(obj.customerId)
      ..writeByte(2)
      ..write(obj.totalItems)
      ..writeByte(3)
      ..write(obj.subtotal)
      ..writeByte(4)
      ..write(obj.discountAmount)
      ..writeByte(5)
      ..write(obj.taxAmount)
      ..writeByte(6)
      ..write(obj.totalAmount)
      ..writeByte(7)
      ..write(obj.paymentType)
      ..writeByte(8)
      ..write(obj.date)
      ..writeByte(9)
      ..write(obj.createdAt)
      ..writeByte(10)
      ..write(obj.updatedAt)
      ..writeByte(11)
      ..write(obj.isReturn)
      ..writeByte(12)
      ..write(obj.originalSaleId)
      ..writeByte(13)
      ..write(obj.totalTaxableAmount)
      ..writeByte(14)
      ..write(obj.totalGstAmount)
      ..writeByte(15)
      ..write(obj.totalCgstAmount)
      ..writeByte(16)
      ..write(obj.totalSgstAmount)
      ..writeByte(17)
      ..write(obj.grandTotal)
      ..writeByte(18)
      ..write(obj.paymentListJson)
      ..writeByte(19)
      ..write(obj.changeReturn)
      ..writeByte(20)
      ..write(obj.totalPaid)
      ..writeByte(21)
      ..write(obj.isSplitPayment)
      ..writeByte(22)
      ..write(obj.paidAmount)
      ..writeByte(23)
      ..write(obj.dueAmount)
      ..writeByte(24)
      ..write(obj.status)
      ..writeByte(25)
      ..write(obj.discountType)
      ..writeByte(26)
      ..write(obj.discountValue)
      ..writeByte(27)
      ..write(obj.discountReason)
      ..writeByte(28)
      ..write(obj.loyaltyPointsUsed)
      ..writeByte(29)
      ..write(obj.roundOff)
      ..writeByte(30)
      ..write(obj.isTaxInclusive)
      ..writeByte(31)
      ..write(obj.lineDiscountTotal)
      ..writeByte(32)
      ..write(obj.exchangeGroupId)
      ..writeByte(33)
      ..write(obj.shiftId)
      ..writeByte(34)
      ..write(obj.returnReason)
      ..writeByte(35)
      ..write(obj.returnNote)
      ..writeByte(36)
      ..write(obj.invoiceNumber)
      ..writeByte(37)
      ..write(obj.taxEnabled)
      ..writeByte(38)
      ..write(obj.storeGstNumber);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SaleModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
