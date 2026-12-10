// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'hold_sale_model_209.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class HoldSaleModelAdapter extends TypeAdapter<HoldSaleModel> {
  @override
  final typeId = 159;

  @override
  HoldSaleModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return HoldSaleModel(
      holdSaleId: fields[0] as String,
      customerId: fields[1] as String?,
      customerName: fields[2] as String?,
      note: fields[3] as String?,
      totalItems: (fields[4] as num).toDouble(),
      subtotal: (fields[5] as num).toDouble(),
      createdAt: fields[6] as String,
      updatedAt: fields[7] as String,
      itemTotal: (fields[8] as num?)?.toDouble(),
      discountAmount: (fields[9] as num?)?.toDouble(),
      taxableAmount: (fields[10] as num?)?.toDouble(),
      gstAmount: (fields[11] as num?)?.toDouble(),
      isTaxInclusive: fields[12] as bool?,
    );
  }

  @override
  void write(BinaryWriter writer, HoldSaleModel obj) {
    writer
      ..writeByte(13)
      ..writeByte(0)
      ..write(obj.holdSaleId)
      ..writeByte(1)
      ..write(obj.customerId)
      ..writeByte(2)
      ..write(obj.customerName)
      ..writeByte(3)
      ..write(obj.note)
      ..writeByte(4)
      ..write(obj.totalItems)
      ..writeByte(5)
      ..write(obj.subtotal)
      ..writeByte(6)
      ..write(obj.createdAt)
      ..writeByte(7)
      ..write(obj.updatedAt)
      ..writeByte(8)
      ..write(obj.itemTotal)
      ..writeByte(9)
      ..write(obj.discountAmount)
      ..writeByte(10)
      ..write(obj.taxableAmount)
      ..writeByte(11)
      ..write(obj.gstAmount)
      ..writeByte(12)
      ..write(obj.isTaxInclusive);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HoldSaleModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
