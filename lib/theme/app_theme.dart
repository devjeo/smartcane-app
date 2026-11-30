import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_colors.dart';

/// User choice "High contrast" (Account > Display). The phone's own
/// high-contrast / bold-text setting is honoured too (see [effective]).
class DisplaySettings {
  DisplaySettings._();

  static const _key = 'high_contrast';
  static final ValueNotifier<bool> highContrast = ValueNotifier<bool>(false);

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      highContrast.value = p.getBool(_key) ?? false;
    } catch (_) {}
  }

  static Future<void> setHighContrast(bool v) async {
    highContrast.value = v;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_key, v);
    } catch (_) {}
  }

  /// Manual setting OR the phone's own high-contrast setting.
  static bool effective(BuildContext context) =>
      highContrast.value || MediaQuery.maybeHighContrastOf(context) == true;
}

class AppTheme {
  AppTheme._();

  static ThemeData standard() => ThemeData(
        scaffoldBackgroundColor: AppColors.bg,
        colorScheme: ColorScheme.fromSeed(seedColor: AppColors.primary),
        fontFamily: 'Roboto',
        useMaterial3: true,
      );

  /// Same app, stronger edges and darker accents. Screens keep the standard
  /// palette (already AA); this strengthens Material parts (buttons, fields,
  /// dividers, focus) and the app turns on bold text (see main.dart).
  static ThemeData highContrast() {
    final base = standard();
    const ink = Color(0xFF000000);
    return base.copyWith(
      colorScheme: base.colorScheme.copyWith(
        primary: const Color(0xFF0047B3),
        onPrimary: Colors.white,
        onSurface: ink,
        outline: const Color(0xFF1F2937),
      ),
      dividerTheme: const DividerThemeData(color: Color(0xFF475569), thickness: 1.5),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          side: const BorderSide(color: ink, width: 2),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: ink, width: 1.5)),
        focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: ink, width: 3)),
      ),
    );
  }
}
