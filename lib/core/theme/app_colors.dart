import 'package:flutter/material.dart';

class AppColors {
  // Light Theme Canvas ("Snow & Emerald")
  static const Color background = Color(0xFFF8FAFC);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceSecondary = Color(0xFFF1F5F9);
  static const Color surfaceTertiary = Color(0xFFE2E8F0);

  // Borders & Dividers
  static const Color border = Color(0xFFE2E8F0);
  static const Color borderSubtle = Color(0xFFEDF2F7);

  // Typography
  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF475569);
  static const Color textMuted = Color(0xFF94A3B8);

  // Brand Accents
  static const Color emerald = Color(0xFF1FAA59);
  static const Color emeraldLight = Color(0xFFDDF7E6);
  static const Color emeraldAccent = Color(0xFF2ECC71);

  static const Color cobalt = Color(0xFF2F80FF);
  static const Color cobaltLight = Color(0xFFDDEBFF);

  static const Color violet = Color(0xFF8A4DFF);
  static const Color violetLight = Color(0xFFF0E8FF);
  static const Color purple = Color(0xFF8A4DFF);
  static const Color purpleLight = Color(0xFFF0E8FF);

  static const Color coral = Color(0xFFFF4B5C);
  static const Color coralLight = Color(0xFFFFE4E6);

  static const Color amber = Color(0xFFE88A00);
  static const Color amberLight = Color(0xFFFFF1CC);

  // Flat "lip" under cards instead of blurry shadows: a solid 3px edge.
  static const Color lip = Color(0xFFE2E8F0);
  static List<BoxShadow> softShadow = const [
    BoxShadow(color: lip, offset: Offset(0, 3)),
  ];

  static List<BoxShadow> hoverShadow = const [
    BoxShadow(color: Color(0xFFD3DAE3), offset: Offset(0, 5)),
  ];
}
