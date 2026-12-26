// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'settings.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class AppSettingsDataAdapter extends TypeAdapter<AppSettingsData> {
  @override
  final typeId = 0;

  @override
  AppSettingsData read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return AppSettingsData(
      themeMode: fields[0] == null ? 'light' : fields[0] as String,
      soundEnabled: fields[1] == null ? true : fields[1] as bool,
      vibrationEnabled: fields[2] == null ? true : fields[2] as bool,
      themeColor:
          fields[3] == null
              ? AppSettings.defaultThemeColorValue
              : (fields[3] as num).toInt(),
      defaultAlarmSound: fields[4] == null ? 'beep' : fields[4] as String,
      themeStyle: fields[5] == null ? 'coffee' : fields[5] as String,
      countdownBeepsEnabled: fields[6] == null ? true : fields[6] as bool,
      halfwayWarningEnabled: fields[7] == null ? false : fields[7] as bool,
      voiceCoachingEnabled: fields[8] == null ? false : fields[8] as bool,
      voiceSpeechRate: fields[9] == null ? 0.5 : (fields[9] as num).toDouble(),
      visualPulseEnabled: fields[10] == null ? false : fields[10] as bool,
    );
  }

  @override
  void write(BinaryWriter writer, AppSettingsData obj) {
    writer
      ..writeByte(11)
      ..writeByte(0)
      ..write(obj.themeMode)
      ..writeByte(1)
      ..write(obj.soundEnabled)
      ..writeByte(2)
      ..write(obj.vibrationEnabled)
      ..writeByte(3)
      ..write(obj.themeColor)
      ..writeByte(4)
      ..write(obj.defaultAlarmSound)
      ..writeByte(5)
      ..write(obj.themeStyle)
      ..writeByte(6)
      ..write(obj.countdownBeepsEnabled)
      ..writeByte(7)
      ..write(obj.halfwayWarningEnabled)
      ..writeByte(8)
      ..write(obj.voiceCoachingEnabled)
      ..writeByte(9)
      ..write(obj.voiceSpeechRate)
      ..writeByte(10)
      ..write(obj.visualPulseEnabled);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppSettingsDataAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
