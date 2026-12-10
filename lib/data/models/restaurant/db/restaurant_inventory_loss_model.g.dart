// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'restaurant_inventory_loss_model.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class RestaurantInventoryLossModelAdapter
    extends TypeAdapter<RestaurantInventoryLossModel> {
  @override
  final typeId = 147;

  @override
  RestaurantInventoryLossModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return RestaurantInventoryLossModel(
      lossId: fields[0] as String,
      lossNumber: fields[1] as String,
      source: fields[2] as String,
      grnId: fields[3] as String?,
      grnNumber: fields[4] as String?,
      grnItemId: fields[5] as String?,
      poId: fields[6] as String?,
      supplierId: fields[7] as String?,
      supplierName: fields[8] as String?,
      itemId: fields[9] as String,
      itemName: fields[10] as String?,
      quantity: (fields[11] as num).toDouble(),
      costPrice: (fields[12] as num?)?.toDouble(),
      lossValue: fields[13] == null ? 0 : (fields[13] as num).toDouble(),
      reason: fields[14] as String,
      note: fields[15] as String?,
      recordedAt: fields[16] as String,
    );
  }

  @override
  void write(BinaryWriter writer, RestaurantInventoryLossModel obj) {
    writer
      ..writeByte(17)
      ..writeByte(0)
      ..write(obj.lossId)
      ..writeByte(1)
      ..write(obj.lossNumber)
      ..writeByte(2)
      ..write(obj.source)
      ..writeByte(3)
      ..write(obj.grnId)
      ..writeByte(4)
      ..write(obj.grnNumber)
      ..writeByte(5)
      ..write(obj.grnItemId)
      ..writeByte(6)
      ..write(obj.poId)
      ..writeByte(7)
      ..write(obj.supplierId)
      ..writeByte(8)
      ..write(obj.supplierName)
      ..writeByte(9)
      ..write(obj.itemId)
      ..writeByte(10)
      ..write(obj.itemName)
      ..writeByte(11)
      ..write(obj.quantity)
      ..writeByte(12)
      ..write(obj.costPrice)
      ..writeByte(13)
      ..write(obj.lossValue)
      ..writeByte(14)
      ..write(obj.reason)
      ..writeByte(15)
      ..write(obj.note)
      ..writeByte(16)
      ..write(obj.recordedAt);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RestaurantInventoryLossModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
