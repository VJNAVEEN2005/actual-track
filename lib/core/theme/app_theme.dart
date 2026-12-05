import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_colors.dart';
import 'app_typography.dart';

class AppTheme {
  /// Chunky 3D buttons: a darker lip along the bottom edge that the button
  /// "presses into" (lip hides, content drops 3px). Applied to every
  /// Elevated/Filled button through the theme, whatever colour it is.
  static const double lip = 4;

  static Widget chunky(BuildContext context, Set<WidgetState> states, Widget? child) {
    final disabled = states.contains(WidgetState.disabled);
    final pressed = states.contains(WidgetState.pressed) && !disabled;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        AnimatedPadding(
          duration: const Duration(milliseconds: 70),
          padding: EdgeInsets.only(top: pressed ? lip - 1 : 0, bottom: pressed ? 1 : lip),
          child: child,
        ),
        if (!disabled)
          // .icon buttons don't clip to their shape, so clip the lip here. A
          // 14px rounding sits inside every button shape used (6-14px).
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 70),
                  height: pressed ? 1 : lip,
                  color: Colors.black.withValues(alpha: 0.18),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// The theme for the current mode ([AppColors.dark]).
  static ThemeData get theme {
    final dark = AppColors.dark;
    final brightness = dark ? Brightness.dark : Brightness.light;
    final base = ThemeData(useMaterial3: true, brightness: brightness);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    final label = WidgetStatePropertyAll(GoogleFonts.nunito(fontWeight: FontWeight.w800, fontSize: 15));
    return ThemeData(
      textTheme: GoogleFonts.nunitoTextTheme(base.textTheme).apply(
        bodyColor: AppColors.textPrimary,
        displayColor: AppColors.textPrimary,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
          elevation: const WidgetStatePropertyAll(0),
          shape: WidgetStatePropertyAll(shape),
          textStyle: label,
          backgroundBuilder: chunky,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(shape),
          textStyle: label,
          backgroundBuilder: chunky,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(shape),
          textStyle: label,
          side: WidgetStatePropertyAll(BorderSide(color: AppColors.border, width: 2)),
          backgroundBuilder: chunky,
        ),
      ),
      textButtonTheme: TextButtonThemeData(style: ButtonStyle(textStyle: label)),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        elevation: 0,
        highlightElevation: 0,
        shape: CircleBorder(side: BorderSide(color: Color(0x2E000000), width: 0)),
      ),
      chipTheme: ChipThemeData(
        labelStyle: GoogleFonts.nunito(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: AppColors.border, width: 2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.cobalt, width: 2),
        ),
      ),
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: AppColors.background,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      colorScheme: (dark ? ColorScheme.dark : ColorScheme.light)(
        primary: AppColors.emerald,
        secondary: AppColors.cobalt,
        surface: AppColors.surface,
        error: AppColors.coral,
        onPrimary: Colors.white,
        onSecondary: Colors.white,
        onSurface: AppColors.textPrimary,
        onError: Colors.white,
        surfaceContainerLowest: AppColors.surface,
        surfaceContainerLow: AppColors.surface,
        surfaceContainer: AppColors.surface,
        surfaceContainerHigh: AppColors.surface,
        surfaceContainerHighest: AppColors.surfaceSecondary,
        onSurfaceVariant: AppColors.textSecondary,
        outline: AppColors.border,
        outlineVariant: AppColors.borderSubtle,
      ),
      dialogTheme: DialogThemeData(backgroundColor: AppColors.surface),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: AppColors.surface, surfaceTintColor: Colors.transparent),
      popupMenuTheme: PopupMenuThemeData(color: AppColors.surface),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: AppColors.border, width: 2),
        ),
        margin: EdgeInsets.zero,
      ),
      dividerTheme: DividerThemeData(
        color: AppColors.border,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.surface,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: AppTypography.heading3,
        iconTheme: IconThemeData(color: AppColors.textPrimary),
      ),
    );
  }
}
