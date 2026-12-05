import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:expense_tracker/core/services/report_service.dart';
import 'package:expense_tracker/providers/app_provider.dart';

final _dir = Directory.systemTemp.createTempSync('report_test').path;
final _out = Platform.environment['SCREENSHOTS'];

class _Paths extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  @override
  Future<String?> getApplicationSupportPath() async => _dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => _dir;
}

void main() {
  late AppProvider app;
  final nov = DateTime(2026, 11);

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    PathProviderPlatform.instance = _Paths();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    app = AppProvider();
    await app.init();
    await app.clearAllData();
    await app.addAccount(name: 'HDFC', type: 'savings', balance: 0, colorValue: 0, iconCode: 0);
    await app.addCategory(groupName: 'Food', name: 'Dining, Swiggy', budgeted: 3000, colorValue: 0, iconCode: 0);
    final acc = app.accounts.single.id;
    final cat = app.categories.single.id;
    await app.addTransaction(payee: 'Salary', amount: 50000, accountId: acc, isIncome: true, date: DateTime(2026, 11, 1));
    await app.addTransaction(payee: 'Swiggy "late night"', amount: 450.5, accountId: acc, categoryId: cat, isIncome: false, date: DateTime(2026, 11, 3));
    await app.addTransaction(payee: 'Next month', amount: 99, accountId: acc, isIncome: false, date: DateTime(2026, 12, 1));
  });

  test('CSV holds only that month, with quoting and signed amounts', () {
    final lines = ReportService.csv(app, nov).replaceFirst('﻿', '').trim().split('\r\n');
    expect(lines.first, 'Date,Payee,Envelope,Account,Type,Amount,Cleared,Notes');
    expect(lines, hasLength(3)); // header + 2 November rows
    expect(lines[1], startsWith('2026-11-01,Salary,,HDFC,Income,50000.00'));
    expect(lines[2], '2026-11-03,"Swiggy ""late night""","Dining, Swiggy",HDFC,Expense,-450.50,Yes,');
  });

  test('PDF builds with the rupee font', () async {
    final bytes = await ReportService.pdf(app, nov);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(5000));
    if (_out != null) File('$_out/report.pdf').writeAsBytesSync(bytes);
  });
}
