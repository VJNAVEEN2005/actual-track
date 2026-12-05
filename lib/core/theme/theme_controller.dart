import 'package:flutter/material.dart';
import '../../data/local/db_helper.dart';
import 'app_colors.dart';

/// Light, dark or follow the phone. Saved in app_settings as 'theme_mode'.
class ThemeController extends ChangeNotifier {
  static final ThemeController instance = ThemeController._();
  ThemeController._();

  ThemeMode _mode = ThemeMode.system;
  ThemeMode get mode => _mode;

  /// Call once before runApp so the first frame already has the right colours.
  Future<void> load() async {
    try {
      final saved = await DbHelper.instance.getSetting('theme_mode');
      _mode = ThemeMode.values.firstWhere((m) => m.name == saved, orElse: () => ThemeMode.system);
    } catch (_) {}
    WidgetsBinding.instance.platformDispatcher.onPlatformBrightnessChanged = _apply;
    _apply();
  }

  Future<void> setMode(ThemeMode mode) async {
    _mode = mode;
    _apply();
    await DbHelper.instance.setSetting('theme_mode', mode.name);
  }

  void _apply() {
    final dark = switch (_mode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system => WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark,
    };
    if (dark == AppColors.dark && hasListeners) return;
    AppColors.dark = dark;
    notifyListeners();
    // Colours are read in build methods (many in const widgets that never
    // rebuild on their own), so rebuild the whole tree once.
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }
    WidgetsBinding.instance.rootElement?.visitChildren(mark);
  }
}
