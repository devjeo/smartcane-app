import 'package:flutter/material.dart';

/// Mirrors the `colors` object that was redefined in every RN screen
/// (index.tsx, logs.tsx, settings.tsx, _layout.tsx). Centralized here so
/// every screen/widget pulls from one source of truth.
class AppColors {
  AppColors._();

  static const bg = Color(0xFFF8FAFC); // Very light grey main background
  static const card = Color(0xFFFFFFFF); // Pure white cards
  static const textMain = Color(0xFF1E293B); // Dark grey (headings)
  // Every text/background pair below is checked by tools/contrast.py against
  // WCAG AA (4.5:1 for text). Re-run it after changing any value.
  static const textSub = Color(0xFF475569); // Medium grey (labels/subtitles), 7.6:1 on white
  static const border = Color(0xFFE2E8F0); // Light border color
  static const primary = Color(0xFF0062CC); // Guardian blue (active/connected)
  static const accent = Color(0xFF7C3AED); // Purple user initial
  static const online = Color(0xFF157A39); // Green, 5.4:1 on white (text and fill)
  static const offline = Color(0xFF475569); // Grey (offline status); text, not pale decoration
  static const alert = Color(0xFFB91C1C); // Red (alerts badge), 6.5:1
  static const warning = Color(0xFFA94C08); // Amber-brown (battery/geofence warnings), 5.6:1
  static const success = Color(0xFF157A39);
  static const chipBg = Color(0xFFF1F5F9);

  /// Edge of an input or other control. Needs 3:1 against white (WCAG 1.4.11);
  /// the pale [border] is only for decorative card outlines.
  static const controlBorder = Color(0xFF64748B);

  // Used for the small "Caregiver Access" / VIEWER pill badges
  static const viewerTagBg = Color(0xFFF3E8FF);
  static const viewerTagBorder = Color(0xFFD8B4FE);
}
