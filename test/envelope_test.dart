import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:expense_tracker/data/local/db_helper.dart';
import 'package:expense_tracker/providers/app_provider.dart';

// Own DB folder so this file doesn't race the other test files run in parallel.
final _dir = Directory.systemTemp.createTempSync('envelope_test').path;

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

  test('envelopes reset monthly, manual reset works, ledger untouched', () async {
    final p = AppProvider();
    await p.clearAllData();
    await DbHelper.instance.setSetting('envelope_resets', '{}');
    await DbHelper.instance.setSetting('envelope_auto_reset', 'true');
    await p.init();

    await p.addAccount(name: 'Cash', type: 'cash', balance: 10000, colorValue: 0, iconCode: 0);
    await p.addCategory(groupName: 'Essentials', name: 'Food', budgeted: 3000, colorValue: 0, iconCode: 0);
    final acc = p.accounts.first.id;
    final cat = p.categories.first.id;
    final now = DateTime.now();
    final lastMonth = DateTime(now.year, now.month - 1, 10);

    await p.addTransaction(payee: 'Old', amount: 500, accountId: acc, categoryId: cat, isIncome: false, date: lastMonth);
    await p.addTransaction(payee: 'New', amount: 200, accountId: acc, categoryId: cat, isIncome: false, date: now.subtract(const Duration(minutes: 1)));

    // Current month only counts this month's spending.
    expect(p.categories.first.spent, 200);
    p.prevMonth();
    expect(p.categories.first.spent, 500);
    p.nextMonth();

    // Manual reset zeroes this month without deleting anything.
    await p.resetEnvelope(cat);
    expect(p.categories.first.spent, 0);
    expect(p.transactions.length, 2);

    await p.undoEnvelopeReset(cat);
    expect(p.categories.first.spent, 200);

    // Auto reset off: spending carries over.
    await p.setAutoMonthlyReset(false);
    expect(p.categories.first.spent, 700);
    await p.setAutoMonthlyReset(true);
    await p.clearAllData();
  });
}
