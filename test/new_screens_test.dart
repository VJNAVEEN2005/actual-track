import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:expense_tracker/core/services/notification_service.dart';
import 'package:expense_tracker/core/services/receipt_store.dart';
import 'package:expense_tracker/core/services/sikka_rewards.dart';
import 'package:expense_tracker/core/services/subscription_tracker.dart';
import 'package:expense_tracker/core/theme/app_colors.dart';
import 'package:expense_tracker/core/theme/app_theme.dart';
import 'package:expense_tracker/presentation/screens/goals_screen.dart';
import 'package:expense_tracker/presentation/screens/settings_screen.dart';
import 'package:expense_tracker/presentation/screens/sikka_screen.dart';
import 'package:expense_tracker/presentation/screens/subscriptions_screen.dart';
import 'package:expense_tracker/presentation/widgets/feature_shortcuts.dart';
import 'package:expense_tracker/providers/app_provider.dart';
import 'package:expense_tracker/providers/goals_provider.dart';
import 'package:expense_tracker/providers/navigation_provider.dart';

final _dir = Directory.systemTemp.createTempSync('new_screens_test').path;

class _Paths extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  @override
  Future<String?> getApplicationSupportPath() async => _dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => _dir;
  @override
  Future<String?> getTemporaryPath() async => _dir;
}

void main() {
  late AppProvider app;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    GoogleFonts.config.allowRuntimeFetching = true;
    PathProviderPlatform.instance = _Paths();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  final screens = <String, Widget Function()>{
    'shortcuts': () => const FeatureShortcuts(),
    'goals': () => const GoalsScreen(),
    'subscriptions': () => const SubscriptionsScreen(),
    'sikka': () => const SikkaScreen(),
    'settings': () => const SettingsScreen(),
  };

  for (final dark in [false, true]) {
    for (final e in screens.entries) {
      testWidgets('${e.key} renders on a phone (${dark ? 'dark' : 'light'})', (t) async {
        t.view.physicalSize = const Size(360, 740);
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.resetPhysicalSize);
        await t.runAsync(() async {
          app = AppProvider();
          await app.init();
          await app.clearAllData();
          await app.loadSampleData();
          await SikkaRewards.instance.load();
          await GoalsProvider.instance.load();
          if (GoalsProvider.instance.goals.isEmpty) {
            await GoalsProvider.instance.add(name: 'Goa trip', emoji: '🏖️', target: 20000, deadline: DateTime(2027, 3, 1));
            await GoalsProvider.instance.contribute(GoalsProvider.instance.goals.first.id, 6000);
          }
          await ReceiptStore.instance.load();
          await SubscriptionTracker.instance.load();
        });
        AppColors.dark = dark;
        addTearDown(() => AppColors.dark = false);
        await t.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: app),
            ChangeNotifierProvider(create: (_) => NavigationProvider()),
            ChangeNotifierProvider.value(value: SikkaRewards.instance),
            ChangeNotifierProvider.value(value: GoalsProvider.instance),
            ChangeNotifierProvider.value(value: ReceiptStore.instance),
            ChangeNotifierProvider.value(value: SubscriptionTracker.instance),
            ChangeNotifierProvider.value(value: NotificationService.instance),
          ],
          child: MaterialApp(theme: AppTheme.theme, home: Scaffold(body: e.value())),
        ));
        await t.pump(const Duration(seconds: 2));
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
      });
    }
  }
}
