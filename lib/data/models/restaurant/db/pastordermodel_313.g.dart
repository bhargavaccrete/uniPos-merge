// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'pastordermodel_313.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class PastOrderModelAdapter extends TypeAdapter<PastOrderModel> {
  @override
  final typeId = 113;

  @override
  PastOrderModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return PastOrderModel(
      id: fields[0] as String,
      customerName: fields[1] as String,
      totalPrice: (fields[2] as num).toDouble(),
      items: (fields[3] as List).cast<CartItem>(),
      orderAt: fields[4] as DateTime?,
      kotNumber: (fields[5] as num?)?.toInt(),
      orderType: fields[6] as String?,
      paymentmode: fields[7] as String?,
      remark: fields[8] as String?,
      subTotal: (fields[9] as num?)?.toDouble(),
      Discount: (fields[10] as num?)?.toDouble(),
      gstRate: (fields[11] as num?)?.toDouble(),
      gstAmount: (fields[12] as num?)?.toDouble(),
      isRefunded: fields[13] as bool?,
      refundReason: fields[14] as String?,
      refundAmount: (fields[15] as num?)?.toDouble(),
      refundedAt: fields[16] as DateTime?,
      orderStatus: fields[17] == null ? 'COMPLETED' : fields[17] as String?,
      kotNumbers: (fields[18] as List).cast<int>(),
      kotBoundaries: (fields[19] as List).cast<int>(),
      billNumber: (fields[20] as num?)?.toInt(),
      paymentListJson: fields[21] as String?,
      isSplitPayment: fields[22] as bool?,
      totalPaid: (fields[23] as num?)?.toDouble(),
      changeReturn: (fields[24] as num?)?.toDouble(),
      isTaxInclusive: fields[25] as bool?,
      tableNo: fields[26] as String?,
      loyaltyPointsUsed: (fields[27] as num?)?.toInt(),
      shiftId: fields[28] as String?,
      sessionId: fields[29] as String?,
      discountAppliedBy: fields[30] as String?,
      voidedBy: fields[31] as String?,
      voidReason: fields[35] as String?,
      refundedBy: fields[32] as String?,
      customerId: fields[33] as String?,
      serviceCharge: (fields[34] as num?)?.toDouble(),
      taxEnabled: fields[36] as bool?,
      storeGstNumber: fields[37] as String?,
      roundOffStep: (fields[38] as num?)?.toDouble(),
      discountOnItems: fields[39] as bool?,
      refundEventsJson: fields[40] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, PastOrderModel obj) {
    writer
      ..writeByte(41)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.customerName)
      ..writeByte(2)
      ..write(obj.totalPrice)
      ..writeByte(3)
      ..write(obj.items)
      ..writeByte(4)
      ..write(obj.orderAt)
      ..writeByte(5)
      ..write(obj.kotNumber)
      ..writeByte(6)
      ..write(obj.orderType)
      ..writeByte(7)
      ..write(obj.paymentmode)
      ..writeByte(8)
      ..write(obj.remark)
      ..writeByte(9)
      ..write(obj.subTotal)
      ..writeByte(10)
      ..write(obj.Discount)
      ..writeByte(11)
      ..write(obj.gstRate)
      ..writeByte(12)
      ..write(obj.gstAmount)
      ..writeByte(13)
      ..write(obj.isRefunded)
      ..writeByte(14)
      ..write(obj.refundReason)
      ..writeByte(15)
      ..write(obj.refundAmount)
      ..writeByte(16)
      ..write(obj.refundedAt)
      ..writeByte(17)
      ..write(obj.orderStatus)
      ..writeByte(18)
      ..write(obj.kotNumbers)
      ..writeByte(19)
      ..write(obj.kotBoundaries)
      ..writeByte(20)
      ..write(obj.billNumber)
      ..writeByte(21)
      ..write(obj.paymentListJson)
      ..writeByte(22)
      ..write(obj.isSplitPayment)
      ..writeByte(23)
      ..write(obj.totalPaid)
      ..writeByte(24)
      ..write(obj.changeReturn)
      ..writeByte(25)
      ..write(obj.isTaxInclusive)
      ..writeByte(26)
      ..write(obj.tableNo)
      ..writeByte(27)
      ..write(obj.loyaltyPointsUsed)
      ..writeByte(28)
      ..write(obj.shiftId)
      ..writeByte(29)
      ..write(obj.sessionId)
      ..writeByte(30)
      ..write(obj.discountAppliedBy)
      ..writeByte(31)
      ..write(obj.voidedBy)
      ..writeByte(32)
      ..write(obj.refundedBy)
      ..writeByte(33)
      ..write(obj.customerId)
      ..writeByte(34)
      ..write(obj.serviceCharge)
      ..writeByte(35)
      ..write(obj.voidReason)
      ..writeByte(36)
      ..write(obj.taxEnabled)
      ..writeByte(37)
      ..write(obj.storeGstNumber)
      ..writeByte(38)
      ..write(obj.roundOffStep)
      ..writeByte(39)
      ..write(obj.discountOnItems)
      ..writeByte(40)
      ..write(obj.refundEventsJson);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PastOrderModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
