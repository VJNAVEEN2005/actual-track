import 'package:flutter/material.dart';

/// App palette. Neutrals (surfaces, borders, text, tints) follow [dark];
/// brand accents are the same in both themes.
class AppColors {
  /// Set by ThemeController; every neutral below reads it.
  static bool dark = false;

  static Color _p(int light, int night) => Color(dark ? night : light);

  // Canvas ("Snow & Emerald" / "Slate night")
  static Color get background => _p(0xFFF8FAFC, 0xFF0B1120);
  static Color get surface => _p(0xFFFFFFFF, 0xFF141C2B);
  static Color get surfaceSecondary => _p(0xFFF1F5F9, 0xFF1C2638);
  static Color get surfaceTertiary => _p(0xFFE2E8F0, 0xFF263247);

  // Borders & Dividers
  static Color get border => _p(0xFFE2E8F0, 0xFF2A3649);
  static Color get borderSubtle => _p(0xFFEDF2F7, 0xFF212B3C);

  // Typography
  static Color get textPrimary => _p(0xFF0F172A, 0xFFF1F5F9);
  static Color get textSecondary => _p(0xFF475569, 0xFFB6C2D2);
  static Color get textMuted => _p(0xFF94A3B8, 0xFF7D8BA1);

  // Brand Accents
  static const Color emerald = Color(0xFF1FAA59);
  static Color get emeraldLight => _p(0xFFDDF7E6, 0xFF123A26);
  static const Color emeraldAccent = Color(0xFF2ECC71);

  static const Color cobalt = Color(0xFF2F80FF);
  static Color get cobaltLight => _p(0xFFDDEBFF, 0xFF132A4D);

  static const Color violet = Color(0xFF8A4DFF);
  static Color get violetLight => _p(0xFFF0E8FF, 0xFF2A1E4D);
  static const Color purple = Color(0xFF8A4DFF);
  static Color get purpleLight => _p(0xFFF0E8FF, 0xFF2A1E4D);

  static const Color coral = Color(0xFFFF4B5C);
  static Color get coralLight => _p(0xFFFFE4E6, 0xFF45171E);

  static const Color amber = Color(0xFFE88A00);
  static Color get amberLight => _p(0xFFFFF1CC, 0xFF3E2C0B);

  // Flat "lip" under cards instead of blurry shadows: a solid 3px edge.
  static Color get lip => _p(0xFFE2E8F0, 0xFF070B14);
  static List<BoxShadow> get softShadow => [BoxShadow(color: lip, offset: const Offset(0, 3))];
  static List<BoxShadow> get hoverShadow => [BoxShadow(color: _p(0xFFD3DAE3, 0xFF05080F), offset: const Offset(0, 5))];
}
