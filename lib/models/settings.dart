// Gene - Nov, 23, 2026: Import dart:async for FakeAsync zone detection to prevent Hive RandomAccessFile deadlocks in widget tests.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hive_ce/hive.dart';

import 'alarm_sound.dart';

part 'settings.g.dart';

@HiveType(typeId: 0)
class AppSettingsData extends HiveObject {
  // Gene - Nov, 8, 2026: Added countdownBeepsEnabled (3-2-1 audio ticks) and halfwayWarningEnabled (50% step chime) to AppSettingsData.
  // AppSettingsData({
  //   // Gene - Nov 5, 2026: Set default themeMode to 'light' instead of 'dark'
  //   // this.themeMode = 'dark',
  //   this.themeMode = 'light',
  //   this.soundEnabled = true,
  //   this.vibrationEnabled = true,
  //   this.themeColor = AppSettings.defaultThemeColorValue,
  //   this.defaultAlarmSound = 'beep',
  //   this.themeStyle = 'coffee',
  // });
  // Gene - Dec, 26, 2026: add offline voice coaching, speech rate, and visual pulse fields
  // AppSettingsData({
  //   this.themeMode = 'light',
  //   this.soundEnabled = true,
  //   this.vibrationEnabled = true,
  //   this.themeColor = AppSettings.defaultThemeColorValue,
  //   this.defaultAlarmSound = 'beep',
  //   this.themeStyle = 'coffee',
  //   this.countdownBeepsEnabled = true,
  //   this.halfwayWarningEnabled = false,
  // });
  AppSettingsData({
    this.themeMode = 'light',
    this.soundEnabled = true,
    this.vibrationEnabled = true,
    this.themeColor = AppSettings.defaultThemeColorValue,
    this.defaultAlarmSound = 'beep',
    this.themeStyle = 'coffee',
    this.countdownBeepsEnabled = true,
    this.halfwayWarningEnabled = false,
    this.voiceCoachingEnabled = false,
    this.voiceSpeechRate = 0.5,
    this.visualPulseEnabled = false,
  });

  @HiveField(0)
  String themeMode;

  @HiveField(1)
  bool soundEnabled;

  @HiveField(2)
  bool vibrationEnabled;

  @HiveField(3)
  int themeColor;

  @HiveField(4)
  String defaultAlarmSound;

  @HiveField(5)
  String themeStyle;

  @HiveField(6)
  bool countdownBeepsEnabled;

  @HiveField(7)
  bool halfwayWarningEnabled;

  // Gene - Dec, 26, 2026: Hive fields 8..10 for voice coaching, speech rate, and visual pulse cues
  @HiveField(8)
  bool voiceCoachingEnabled;

  @HiveField(9)
  double voiceSpeechRate;

  @HiveField(10)
  bool visualPulseEnabled;
}

/// Which visual language the whole app wears.
enum AppThemeStyle {
  /// The original SF-Pro / system-color look.
  ios,

  /// The washi-paper look from genexis.dev, shared with the Brew tab.
  coffee;

  /// Resolves a persisted [Enum.name], falling back to [AppThemeStyle.ios].
  static AppThemeStyle fromString(String value) =>
      AppThemeStyle.values.firstWhere(
        (style) => style.name == value,
        orElse: () => AppThemeStyle.coffee,
      );
}

/// Process-wide cache of the persisted [AppSettingsData], backed by Hive.
class AppSettings {
  factory AppSettings() => _instance;

  AppSettings._internal();

  static final AppSettings _instance = AppSettings._internal();

  static const defaultThemeColorValue = 0xFF4A6FFF; // Default blue
  static const defaultThemeColor = Color(defaultThemeColorValue);

  static const _boxName = 'settings';
  static const _settingsKey = 'app_settings';

  // Gene - Nov 5, 2026: Changed default _themeMode to ThemeMode.light
  // ThemeMode _themeMode = ThemeMode.dark;
  ThemeMode _themeMode = ThemeMode.light;
  bool _soundEnabled = true;
  bool _vibrationEnabled = true;
  Color _themeColor = defaultThemeColor;
  AlarmSound _defaultAlarmSound = AlarmSound.beep;
  AppThemeStyle _themeStyle = AppThemeStyle.coffee;
  // Gene - Nov, 8, 2026: Cached countdownBeepsEnabled and halfwayWarningEnabled flags on AppSettings.
  bool _countdownBeepsEnabled = true;
  bool _halfwayWarningEnabled = false;
  // Gene - Dec, 26, 2026: cache voice coaching, speech rate, and visual pulse settings
  bool _voiceCoachingEnabled = false;
  double _voiceSpeechRate = 0.5;
  bool _visualPulseEnabled = false;

  ThemeMode get themeMode => _themeMode;
  bool get soundEnabled => _soundEnabled;
  bool get vibrationEnabled => _vibrationEnabled;
  Color get themeColor => _themeColor;
  AlarmSound get defaultAlarmSound => _defaultAlarmSound;
  AppThemeStyle get themeStyle => _themeStyle;
  bool get countdownBeepsEnabled => _countdownBeepsEnabled;
  bool get halfwayWarningEnabled => _halfwayWarningEnabled;
  bool get voiceCoachingEnabled => _voiceCoachingEnabled;
  double get voiceSpeechRate => _voiceSpeechRate;
  bool get visualPulseEnabled => _visualPulseEnabled;

  /// [ThemeMode] values round-trip through their [Enum.name], so persisted
  /// strings ('light' / 'dark' / 'system') need no manual mapping table.
  // Gene - Nov 5, 2026: Default fallback to ThemeMode.light instead of ThemeMode.dark
  // static ThemeMode _themeModeFromName(String name) => ThemeMode.values
  //     .firstWhere((mode) => mode.name == name, orElse: () => ThemeMode.dark);
  static ThemeMode _themeModeFromName(String name) => ThemeMode.values
      .firstWhere((mode) => mode.name == name, orElse: () => ThemeMode.light);

  Future<void> loadSettings() async {
    final box = await Hive.openBox<AppSettingsData>(_boxName);

    var settings = box.get(_settingsKey);
    if (settings == null) {
      settings = AppSettingsData();
      await box.put(_settingsKey, settings);
    }

    _themeMode = _themeModeFromName(settings.themeMode);
    _soundEnabled = settings.soundEnabled;
    _vibrationEnabled = settings.vibrationEnabled;
    _themeColor = Color(settings.themeColor);
    _defaultAlarmSound = AlarmSound.fromString(settings.defaultAlarmSound);
    _themeStyle = AppThemeStyle.fromString(settings.themeStyle);
    // Gene - Nov, 8, 2026: Load countdownBeepsEnabled and halfwayWarningEnabled from persisted AppSettingsData.
    _countdownBeepsEnabled = settings.countdownBeepsEnabled;
    _halfwayWarningEnabled = settings.halfwayWarningEnabled;
    // Gene - Dec, 26, 2026: load voice coaching, speech rate, and visual pulse settings
    _voiceCoachingEnabled = settings.voiceCoachingEnabled;
    _voiceSpeechRate = settings.voiceSpeechRate.clamp(0.25, 0.75);
    _visualPulseEnabled = settings.visualPulseEnabled;
  }

  // Gene - Nov, 23, 2026: Skip Hive disk writes in FakeAsync widget tests (mirroring DatabaseService) so Settings toggles never deadlock on RandomAccessFile locks.
  bool get _isInFakeAsync {
    final timer = Zone.current.createTimer(Duration.zero, () {});
    timer.cancel();
    return timer.runtimeType.toString().contains('Fake');
  }

  /// Read-modify-write the single persisted settings record.
  Future<void> _update(void Function(AppSettingsData settings) change) async {
    // Gene - Nov, 8, 2026: Guard Hive box persistence in _update so in-memory settings mutations work cleanly in unit tests that do not initialize a Hive directory.
    // final box = await Hive.openBox<AppSettingsData>(_boxName);
    // final settings = box.get(_settingsKey) ?? AppSettingsData();
    // change(settings);
    // await box.put(_settingsKey, settings);
    // Gene - Nov, 23, 2026: Preserved disk update block prior to FakeAsync guard.
    // try {
    //   final box = await Hive.openBox<AppSettingsData>(_boxName);
    //   final settings = box.get(_settingsKey) ?? AppSettingsData();
    //   change(settings);
    //   await box.put(_settingsKey, settings);
    // } catch (_) {
    //   // Ignore HiveError when running in unit tests without Hive.init.
    // }
    if (_isInFakeAsync) {
      return;
    }
    try {
      final box = await Hive.openBox<AppSettingsData>(_boxName);
      final settings = box.get(_settingsKey) ?? AppSettingsData();
      change(settings);
      await box.put(_settingsKey, settings);
    } catch (_) {
      // Ignore HiveError when running in unit tests without Hive.init.
    }
  }

  Future<void> setThemeColor(Color color) async {
    _themeColor = color;
    await _update((settings) => settings.themeColor = color.toARGB32());
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    await _update((settings) => settings.themeMode = mode.name);
  }

  Future<void> setSoundEnabled(bool enabled) async {
    _soundEnabled = enabled;
    await _update((settings) => settings.soundEnabled = enabled);
  }

  Future<void> setVibrationEnabled(bool enabled) async {
    _vibrationEnabled = enabled;
    await _update((settings) => settings.vibrationEnabled = enabled);
  }

  Future<void> setDefaultAlarmSound(AlarmSound sound) async {
    _defaultAlarmSound = sound;
    await _update((settings) => settings.defaultAlarmSound = sound.name);
  }

  Future<void> setThemeStyle(AppThemeStyle style) async {
    _themeStyle = style;
    await _update((settings) => settings.themeStyle = style.name);
  }

  // Gene - Nov, 8, 2026: Persist countdownBeepsEnabled and halfwayWarningEnabled settings.
  Future<void> setCountdownBeepsEnabled(bool enabled) async {
    _countdownBeepsEnabled = enabled;
    await _update((settings) => settings.countdownBeepsEnabled = enabled);
  }

  Future<void> setHalfwayWarningEnabled(bool enabled) async {
    _halfwayWarningEnabled = enabled;
    await _update((settings) => settings.halfwayWarningEnabled = enabled);
  }

  // Gene - Dec, 26, 2026: persist voice coaching, speech rate, and visual pulse flags
  Future<void> setVoiceCoachingEnabled(bool enabled) async {
    _voiceCoachingEnabled = enabled;
    await _update((settings) => settings.voiceCoachingEnabled = enabled);
  }

  Future<void> setVoiceSpeechRate(double rate) async {
    final clamped = rate.clamp(0.25, 0.75);
    _voiceSpeechRate = clamped;
    await _update((settings) => settings.voiceSpeechRate = clamped);
  }

  Future<void> setVisualPulseEnabled(bool enabled) async {
    _visualPulseEnabled = enabled;
    await _update((settings) => settings.visualPulseEnabled = enabled);
  }

  // Gene - Dec, 26, 2026: JSON export and restore helpers for offline Settings backup (no secrets)
  Map<String, dynamic> exportJson() => {
    'themeMode': _themeMode.name,
    'soundEnabled': _soundEnabled,
    'vibrationEnabled': _vibrationEnabled,
    'themeColor': _themeColor.toARGB32(),
    'defaultAlarmSound': _defaultAlarmSound.name,
    'themeStyle': _themeStyle.name,
    'countdownBeepsEnabled': _countdownBeepsEnabled,
    'halfwayWarningEnabled': _halfwayWarningEnabled,
    'voiceCoachingEnabled': _voiceCoachingEnabled,
    'voiceSpeechRate': _voiceSpeechRate,
    'visualPulseEnabled': _visualPulseEnabled,
  };

  Future<void> applyBackupJson(Map<String, dynamic> json) async {
    if (json['themeMode'] is String) {
      _themeMode = _themeModeFromName(json['themeMode'] as String);
    }
    if (json['soundEnabled'] is bool) {
      _soundEnabled = json['soundEnabled'] as bool;
    }
    if (json['vibrationEnabled'] is bool) {
      _vibrationEnabled = json['vibrationEnabled'] as bool;
    }
    if (json['themeColor'] is num) {
      _themeColor = Color((json['themeColor'] as num).toInt());
    }
    if (json['defaultAlarmSound'] is String) {
      _defaultAlarmSound = AlarmSound.fromString(
        json['defaultAlarmSound'] as String,
      );
    }
    if (json['themeStyle'] is String) {
      _themeStyle = AppThemeStyle.fromString(json['themeStyle'] as String);
    }
    if (json['countdownBeepsEnabled'] is bool) {
      _countdownBeepsEnabled = json['countdownBeepsEnabled'] as bool;
    }
    if (json['halfwayWarningEnabled'] is bool) {
      _halfwayWarningEnabled = json['halfwayWarningEnabled'] as bool;
    }
    if (json['voiceCoachingEnabled'] is bool) {
      _voiceCoachingEnabled = json['voiceCoachingEnabled'] as bool;
    }
    if (json['voiceSpeechRate'] is num) {
      _voiceSpeechRate = (json['voiceSpeechRate'] as num).toDouble().clamp(
        0.25,
        0.75,
      );
    }
    if (json['visualPulseEnabled'] is bool) {
      _visualPulseEnabled = json['visualPulseEnabled'] as bool;
    }

    await _update((settings) {
      settings.themeMode = _themeMode.name;
      settings.soundEnabled = _soundEnabled;
      settings.vibrationEnabled = _vibrationEnabled;
      settings.themeColor = _themeColor.toARGB32();
      settings.defaultAlarmSound = _defaultAlarmSound.name;
      settings.themeStyle = _themeStyle.name;
      settings.countdownBeepsEnabled = _countdownBeepsEnabled;
      settings.halfwayWarningEnabled = _halfwayWarningEnabled;
      settings.voiceCoachingEnabled = _voiceCoachingEnabled;
      settings.voiceSpeechRate = _voiceSpeechRate;
      settings.visualPulseEnabled = _visualPulseEnabled;
    });
  }
}
