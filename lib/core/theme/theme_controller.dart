import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Global, persisted appearance settings.
class ThemeController {
  ThemeController._();

  static const double minScale = 1.0;
  static const double maxScale = 1.8;

  static final ValueNotifier<ThemeMode> mode =
  ValueNotifier<ThemeMode>(ThemeMode.dark);
  static final ValueNotifier<bool> highContrast = ValueNotifier<bool>(false);
  static final ValueNotifier<double> textScale = ValueNotifier<double>(1.0);

  /// Listen to all settings at once.
  static Listenable get listenable =>
      Listenable.merge([mode, highContrast, textScale]);

  static const _kMode = 'theme_mode';
  static const _kContrast = 'theme_high_contrast';
  static const _kScale = 'theme_text_scale';

  /// Call once in main() before runApp().
  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      mode.value = (p.getBool(_kMode) ?? true) ? ThemeMode.dark : ThemeMode.light;
      highContrast.value = p.getBool(_kContrast) ?? false;
      textScale.value =
          (p.getDouble(_kScale) ?? 1.0).clamp(minScale, maxScale).toDouble();
    } catch (_) {/* keep defaults */}
  }

  static void toggle() {
    mode.value =
    mode.value == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    _save();
  }

  static void toggleHighContrast() {
    highContrast.value = !highContrast.value;
    _save();
  }

  static void setTextScale(double value) {
    textScale.value = value.clamp(minScale, maxScale).toDouble();
    _save();
  }

  static Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_kMode, mode.value == ThemeMode.dark);
      await p.setBool(_kContrast, highContrast.value);
      await p.setDouble(_kScale, textScale.value);
    } catch (_) {}
  }
}