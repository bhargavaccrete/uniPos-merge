// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'itemmodel_302.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class ItemsAdapter extends TypeAdapter<Items> {
  @override
  final typeId = 102;

  @override
  Items read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return Items(
      id: fields[0] as String,
      name: fields[1] as String,
      price: (fields[3] as num?)?.toDouble(),
      description: fields[4] as String?,
      categoryOfItem: fields[5] as String?,
      imageBytes: fields[2] as Uint8List?,
      isVeg: fields[6] as String?,
      unit: fields[7] as String?,
      isSoldByWeight: fields[16] == null ? false : fields[16] as bool,
      variant: fields[8] == null
          ? const []
          : (fields[8] as List?)?.cast<ItemVariante>(),
      choiceIds: fields[9] == null
          ? const []
          : (fields[9] as List?)?.cast<String>(),
      extraId: fields[10] == null
          ? const []
          : (fields[10] as List?)?.cast<String>(),
      taxRate: (fields[11] as num?)?.toDouble(),
      isEnabled: fields[12] == null ? true : fields[12] as bool,
      trackInventory: fields[13] == null ? false : fields[13] as bool,
      stockQuantity: fields[14] == null ? 0.0 : (fields[14] as num).toDouble(),
      allowOrderWhenOutOfStock: fields[15] == null ? true : fields[15] as bool,
      createdTime: fields[17] as DateTime?,
      lastEditedTime: fields[18] as DateTime?,
      editedBy: fields[19] as String?,
      editCount: fields[20] == null ? 0 : (fields[20] as num).toInt(),
      extraConstraints: (fields[21] as Map?)?.map(
        (dynamic k, dynamic v) =>
            MapEntry(k as String, (v as Map).cast<String, int>()),
      ),
      lowStockThreshold: (fields[22] as num?)?.toDouble(),
      lowStockAlertEnabled: fields[23] == null ? false : fields[23] as bool,
      isFavorite: fields[24] == null ? false : fields[24] as bool,
      itemCode: fields[25] as String?,
      defaultChoiceOptionIds: (fields[26] as List?)?.cast<String>(),
      taxIds: (fields[27] as List?)?.cast<String>(),
      productType: fields[28] as String?,
      recipeId: fields[29] as String?,
      lastPurchaseCost: (fields[30] as num?)?.toDouble(),
      sellDirectlyAtPos: fields[31] as bool?,
      prepMode: fields[32] as String?,
      makeFreshWhenOut: fields[33] == null ? false : fields[33] as bool,
    );
  }

  @override
  void write(BinaryWriter writer, Items obj) {
    writer
      ..writeByte(34)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.imageBytes)
      ..writeByte(3)
      ..write(obj.price)
      ..writeByte(4)
      ..write(obj.description)
      ..writeByte(5)
      ..write(obj.categoryOfItem)
      ..writeByte(6)
      ..write(obj.isVeg)
      ..writeByte(7)
      ..write(obj.unit)
      ..writeByte(8)
      ..write(obj.variant)
      ..writeByte(9)
      ..write(obj.choiceIds)
      ..writeByte(10)
      ..write(obj.extraId)
      ..writeByte(11)
      ..write(obj.taxRate)
      ..writeByte(12)
      ..write(obj.isEnabled)
      ..writeByte(13)
      ..write(obj.trackInventory)
      ..writeByte(14)
      ..write(obj.stockQuantity)
      ..writeByte(15)
      ..write(obj.allowOrderWhenOutOfStock)
      ..writeByte(16)
      ..write(obj.isSoldByWeight)
      ..writeByte(17)
      ..write(obj.createdTime)
      ..writeByte(18)
      ..write(obj.lastEditedTime)
      ..writeByte(19)
      ..write(obj.editedBy)
      ..writeByte(20)
      ..write(obj.editCount)
      ..writeByte(21)
      ..write(obj.extraConstraints)
      ..writeByte(22)
      ..write(obj.lowStockThreshold)
      ..writeByte(23)
      ..write(obj.lowStockAlertEnabled)
      ..writeByte(24)
      ..write(obj.isFavorite)
      ..writeByte(25)
      ..write(obj.itemCode)
      ..writeByte(26)
      ..write(obj.defaultChoiceOptionIds)
      ..writeByte(27)
      ..write(obj.taxIds)
      ..writeByte(28)
      ..write(obj.productType)
      ..writeByte(29)
      ..write(obj.recipeId)
      ..writeByte(30)
      ..write(obj.lastPurchaseCost)
      ..writeByte(31)
      ..write(obj.sellDirectlyAtPos)
      ..writeByte(32)
      ..write(obj.prepMode)
      ..writeByte(33)
      ..write(obj.makeFreshWhenOut);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ItemsAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
