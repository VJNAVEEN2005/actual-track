import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:expense_tracker/core/services/backup_service.dart';
import 'package:expense_tracker/providers/app_provider.dart';

final _dir = Directory.systemTemp.createTempSync('backup_test').path;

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

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    PathProviderPlatform.instance = _Paths();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    app = AppProvider();
    await app.init();
  });

  setUp(() async {
    final d = Directory(p.join(_dir, 'backups'));
    if (d.existsSync()) d.deleteSync(recursive: true);
    await app.clearAllData();
  });

  test('daily backup: one per day, never of an empty ledger, keeps 7', () async {
    await BackupService.autoBackupIfDue(app, DateTime(2026, 12, 1));
    expect(await BackupService.list(), isEmpty); // empty ledger is not backed up

    await app.addAccount(name: 'Cash', type: 'cash', balance: 100, colorValue: 0, iconCode: 0);
    for (var day = 1; day <= 10; day++) {
      await BackupService.autoBackupIfDue(app, DateTime(2026, 12, day));
      await BackupService.autoBackupIfDue(app, DateTime(2026, 12, day, 18)); // same day again: no new file
    }
    final names = (await BackupService.list()).map((b) => p.basename(b.file.path)).toSet();
    expect(names.length, BackupService.keepDaily);
    expect(names, contains('auto_2026-12-10.json'));
    expect(names, isNot(contains('auto_2026-12-01.json')));
  });

  test('restore keeps a safety copy that undoes it', () async {
    await app.addAccount(name: 'HDFC', type: 'savings', balance: 5000, colorValue: 0, iconCode: 0);
    final acc = app.accounts.single.id;
    await app.addTransaction(payee: 'Swiggy', amount: 450, accountId: acc, isIncome: false, date: DateTime(2026, 12, 2));
    final mine = await app.exportBackup();

    await app.clearAllData();
    await app.addAccount(name: 'Other', type: 'cash', balance: 1, colorValue: 0, iconCode: 0);

    await BackupService.restore(app, mine);
    expect(app.transactions.single.payee, 'Swiggy');
    expect(app.accounts.single.name, 'HDFC');

    final safety = (await BackupService.list()).where((b) => b.isSafetyCopy).toList();
    expect(safety, hasLength(1));
    final copy = await safety.single.file.readAsString();
    expect(copy, contains('"Other"'));
    expect(BackupService.inspect(copy).transactions, 0);
  });

  test('a file that is not a backup changes nothing', () async {
    await app.addAccount(name: 'Keep me', type: 'cash', balance: 1, colorValue: 0, iconCode: 0);
    expect(() => BackupService.inspect('not json'), throwsFormatException);
    expect(() => BackupService.inspect('{"hello": 1}'), throwsFormatException);
    await expectLater(BackupService.restore(app, '{"accounts": 3}'), throwsFormatException);
    expect(app.accounts.single.name, 'Keep me');
    expect(BackupService.inspect(await app.exportBackup()).accounts, 1);
  });
}
