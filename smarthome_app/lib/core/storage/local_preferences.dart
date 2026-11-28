import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Per-device app settings. Not secrets, kept across sign-out.
class LocalPreferences {
  const LocalPreferences({
    FlutterSecureStorage storage = const FlutterSecureStorage(),
  }) : _storage = storage;

  final FlutterSecureStorage _storage;

  static const String _themeModeKey = 'PREF_THEME_MODE';
  static const String _assistantAutoSpeakKey = 'PREF_ASSISTANT_AUTO_SPEAK';

  /// The app looked light-only before this setting existed; keep that default.
  static const ThemeMode defaultThemeMode = ThemeMode.light;

  Future<ThemeMode> readThemeMode() async {
    try {
      final stored = await _storage.read(key: _themeModeKey);
      return ThemeMode.values.firstWhere(
        (mode) => mode.name == stored,
        orElse: () => defaultThemeMode,
      );
    } catch (_) {
      return defaultThemeMode;
    }
  }

  Future<void> writeThemeMode(ThemeMode mode) =>
      _storage.write(key: _themeModeKey, value: mode.name);

  /// The assistant reads its replies aloud by itself; off unless the user turned it on.
  Future<bool> readAssistantAutoSpeak() async {
    try {
      return await _storage.read(key: _assistantAutoSpeakKey) == 'on';
    } catch (_) {
      return false;
    }
  }

  Future<void> writeAssistantAutoSpeak(bool on) =>
      _storage.write(key: _assistantAutoSpeakKey, value: on ? 'on' : 'off');
}
