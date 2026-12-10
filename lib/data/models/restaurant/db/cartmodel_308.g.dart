// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'cartmodel_308.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class CartItemAdapter extends TypeAdapter<CartItem> {
  @override
  final typeId = 108;

  @override
  CartItem read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return CartItem(
      id: fields[0] as String,
      title: fields[1] as String,
      price: (fields[3] as num).toDouble(),
      productId: fields[15] as String,
      isStockManaged: fields[16] as bool?,
      quantity: fields[4] == null ? 1 : (fields[4] as num).toInt(),
      variantName: fields[5] as String?,
      variantPrice: (fields[6] as num?)?.toDouble(),
      choiceNames: (fields[7] as List?)?.cast<String>(),
      instruction: fields[8] as String?,
      taxRate: (fields[9] as num?)?.toDouble(),
      discount: (fields[10] as num?)?.toDouble(),
      extras: (fields[12] as List?)
          ?.map((e) => (e as Map).cast<String, dynamic>())
          .toList(),
      weightDisplay: fields[11] as String?,
      categoryName: fields[13] as String?,
      refundedQuantity: (fields[14] as num?)?.toInt(),
      ownStockQty: (fields[17] as num?)?.toInt(),
      freshQty: (fields[18] as num?)?.toInt(),
      restockedQuantity: (fields[19] as num?)?.toInt(),
    );
  }

  @override
  void write(BinaryWriter writer, CartItem obj) {
    writer
      ..writeByte(19)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.title)
      ..writeByte(3)
      ..write(obj.price)
      ..writeByte(4)
      ..write(obj.quantity)
      ..writeByte(5)
      ..write(obj.variantName)
      ..writeByte(6)
      ..write(obj.variantPrice)
      ..writeByte(7)
      ..write(obj.choiceNames)
      ..writeByte(8)
      ..write(obj.instruction)
      ..writeByte(9)
      ..write(obj.taxRate)
      ..writeByte(10)
      ..write(obj.discount)
      ..writeByte(11)
      ..write(obj.weightDisplay)
      ..writeByte(12)
      ..write(obj.extras)
      ..writeByte(13)
      ..write(obj.categoryName)
      ..writeByte(14)
      ..write(obj.refundedQuantity)
      ..writeByte(15)
      ..write(obj.productId)
      ..writeByte(16)
      ..write(obj.isStockManaged)
      ..writeByte(17)
      ..write(obj.ownStockQty)
      ..writeByte(18)
      ..write(obj.freshQty)
      ..writeByte(19)
      ..write(obj.restockedQuantity);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CartItemAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
