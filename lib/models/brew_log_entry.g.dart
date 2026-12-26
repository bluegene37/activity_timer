// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'brew_log_entry.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class BrewLogEntryAdapter extends TypeAdapter<BrewLogEntry> {
  @override
  final typeId = 12;

  @override
  BrewLogEntry read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return BrewLogEntry(
      id: fields[0] as String?,
      recipeId: fields[1] as String,
      recipeName: fields[2] as String,
      method: fields[3] as BrewMethod,
      brewedAt: fields[4] as DateTime?,
      doseGrams: (fields[5] as num).toDouble(),
      ratio: (fields[6] as num).toDouble(),
      waterGrams: (fields[7] as num).toInt(),
      actualSeconds: (fields[8] as num).toInt(),
      targetSeconds: (fields[9] as num).toInt(),
      grindSetting: fields[10] as String?,
      waterTempC: (fields[11] as num?)?.toDouble(),
      beanName: fields[12] as String?,
      rating: fields[13] == null ? 4 : (fields[13] as num).toInt(),
      tasteDirection:
          fields[14] == null
              ? BrewTasteDirection.balanced
              : fields[14] as BrewTasteDirection,
      notes: fields[15] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, BrewLogEntry obj) {
    writer
      ..writeByte(16)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.recipeId)
      ..writeByte(2)
      ..write(obj.recipeName)
      ..writeByte(3)
      ..write(obj.method)
      ..writeByte(4)
      ..write(obj.brewedAt)
      ..writeByte(5)
      ..write(obj.doseGrams)
      ..writeByte(6)
      ..write(obj.ratio)
      ..writeByte(7)
      ..write(obj.waterGrams)
      ..writeByte(8)
      ..write(obj.actualSeconds)
      ..writeByte(9)
      ..write(obj.targetSeconds)
      ..writeByte(10)
      ..write(obj.grindSetting)
      ..writeByte(11)
      ..write(obj.waterTempC)
      ..writeByte(12)
      ..write(obj.beanName)
      ..writeByte(13)
      ..write(obj.rating)
      ..writeByte(14)
      ..write(obj.tasteDirection)
      ..writeByte(15)
      ..write(obj.notes);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BrewLogEntryAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class BrewTasteDirectionAdapter extends TypeAdapter<BrewTasteDirection> {
  @override
  final typeId = 13;

  @override
  BrewTasteDirection read(BinaryReader reader) {
    switch (reader.readByte()) {
      case 0:
        return BrewTasteDirection.underExtracted;
      case 1:
        return BrewTasteDirection.balanced;
      case 2:
        return BrewTasteDirection.overExtracted;
      default:
        return BrewTasteDirection.underExtracted;
    }
  }

  @override
  void write(BinaryWriter writer, BrewTasteDirection obj) {
    switch (obj) {
      case BrewTasteDirection.underExtracted:
        writer.writeByte(0);
      case BrewTasteDirection.balanced:
        writer.writeByte(1);
      case BrewTasteDirection.overExtracted:
        writer.writeByte(2);
    }
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BrewTasteDirectionAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
