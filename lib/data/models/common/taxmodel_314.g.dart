// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'taxmodel_314.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class TaxAdapter extends TypeAdapter<Tax> {
  @override
  final typeId = 114;

  @override
  Tax read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return Tax(
      id: fields[0] as String,
      taxname: fields[1] as String,
      taxperecentage: (fields[2] as num?)?.toDouble(),
    );
  }

  @override
  void write(BinaryWriter writer, Tax obj) {
    writer
      ..writeByte(3)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.taxname)
      ..writeByte(2)
      ..write(obj.taxperecentage);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TaxAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
