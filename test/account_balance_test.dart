import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:expense_tracker/providers/app_provider.dart';

final _dir = Directory.systemTemp.createTempSync('account_balance_test').path;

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

  test('updating an account balance sets exactly the new value', () async {
    final p = AppProvider();
    await p.init();
    await p.clearAllData();
    await p.addAccount(name: 'Bank', type: 'savings', balance: 1000, colorValue: 0, iconCode: 0);
    final id = p.accounts.first.id;

    await p.updateAccountBalance(id, 1500);
    expect(p.getAccountById(id)!.balance, 1500);

    await p.updateAccountBalance(id, 400);
    expect(p.getAccountById(id)!.balance, 400);

    // Deleting the adjustment rolls the balance back correctly.
    final adj = p.transactions.firstWhere((t) => t.amount == 1100);
    await p.deleteTransaction(adj);
    expect(p.getAccountById(id)!.balance, 1500);
  });
}
