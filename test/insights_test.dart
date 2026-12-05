import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:expense_tracker/core/services/spending_insights.dart';
import 'package:expense_tracker/providers/app_provider.dart';
import 'package:expense_tracker/presentation/widgets/mascot/coin_mascot.dart';
import 'package:expense_tracker/presentation/widgets/mascot/mascot_state.dart';

final _dir = Directory.systemTemp.createTempSync('insights_test').path;

class _Paths extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  @override
  Future<String?> getApplicationSupportPath() async => _dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => _dir;
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    PathProviderPlatform.instance = _Paths();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('daily summary splits by category and advice flags over-budget envelopes', () async {
    final p = AppProvider();
    await p.init();
    await p.clearAllData();
    await p.addAccount(name: 'Bank', type: 'savings', balance: 10000, colorValue: 0, iconCode: 0);
    await p.addCategory(groupName: 'Lifestyle', name: 'Dining Out', budgeted: 1000, colorValue: 0, iconCode: 0);
    await p.addCategory(groupName: 'Essentials', name: 'Groceries', budgeted: 5000, colorValue: 0, iconCode: 0);
    final acc = p.accounts.first.id;
    final dining = p.categories.firstWhere((c) => c.name == 'Dining Out').id;
    final groc = p.categories.firstWhere((c) => c.name == 'Groceries').id;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);

    var d = SpendingInsights.daily(p, today);
    expect(d.title, 'Sikka here: nothing logged today');

    await p.addTransaction(payee: 'Swiggy', amount: 1200, accountId: acc, categoryId: dining, isIncome: false, date: today);
    await p.addTransaction(payee: 'DMart', amount: 300, accountId: acc, categoryId: groc, isIncome: false, date: today);

    d = SpendingInsights.daily(p, today);
    expect(d.title, contains('1,500'));
    expect(d.body, contains('Dining Out'));
    expect(d.body, contains('Groceries'));
    expect(d.body, contains('over budget'));

    final ratios = SpendingInsights.envelopeRatios(p, today);
    expect(ratios[dining]!, closeTo(1.2, 0.001));
    expect(SpendingInsights.weekly(p, today).title, contains('1,500'));
  });

  test('mascot mood follows the budget', () async {
    final p = AppProvider();
    await p.init();
    await p.clearAllData();
    final now = DateTime.now();
    final noon = DateTime(now.year, now.month, now.day, 12);
    final evening = DateTime(now.year, now.month, now.day, 20);

    expect(MascotState.of(p, noon).mood, MascotMood.happy); // empty ledger: intro

    await p.addAccount(name: 'Bank', type: 'savings', balance: 10000, colorValue: 0, iconCode: 0);
    await p.addCategory(groupName: 'Lifestyle', name: 'Dining Out', budgeted: 1000, colorValue: 0, iconCode: 0);
    final acc = p.accounts.first.id;
    final dining = p.categories.first.id;
    final yesterday = noon.subtract(const Duration(days: 1));
    final monthStart = DateTime(now.year, now.month, 1, 9);

    await p.addTransaction(payee: 'Salary', amount: 50000, accountId: acc, categoryId: null, isIncome: true, date: monthStart);
    await p.addTransaction(payee: 'Cafe', amount: 200, accountId: acc, categoryId: dining, isIncome: false, date: monthStart);
    if (now.day > 1) expect(MascotState.of(p, evening).mood, MascotMood.sleepy); // nothing logged today, evening

    await p.addTransaction(payee: 'Lunch', amount: 100, accountId: acc, categoryId: dining, isIncome: false, date: noon);
    expect(MascotState.of(p, evening).mood, MascotMood.proud); // kept > 20% of income

    await p.addTransaction(payee: 'Party', amount: 900, accountId: acc, categoryId: dining, isIncome: false, date: yesterday.isBefore(monthStart) ? noon : yesterday);
    final s = MascotState.of(p, evening);
    expect(s.mood, MascotMood.worried);
    expect(s.title, contains('Dining Out'));
  });
}
