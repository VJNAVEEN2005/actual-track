import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:expense_tracker/core/services/sikka_rewards.dart';
import 'package:expense_tracker/core/services/subscription_tracker.dart';
import 'package:expense_tracker/data/models/transaction_model.dart';
import 'package:expense_tracker/providers/app_provider.dart';
import 'package:expense_tracker/providers/goals_provider.dart';

final _dir = Directory.systemTemp.createTempSync('features_test').path;

class _Paths extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  @override
  Future<String?> getApplicationSupportPath() async => _dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => _dir;
  @override
  Future<String?> getTemporaryPath() async => _dir;
}

TransactionModel _tx(String payee, double amount, DateTime date, {bool income = false}) =>
    TransactionModel(id: '$payee$date', date: date, payee: payee, amount: amount, accountId: 'a', isIncome: income);

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    PathProviderPlatform.instance = _Paths();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('subscriptions', () {
    final now = DateTime(2026, 12, 5);

    test('finds monthly payments with similar amounts and predicts the next one', () {
      final subs = SubscriptionTracker.detect([
        _tx('NETFLIX.COM 8812', 649, DateTime(2026, 9, 12)),
        _tx('Netflix', 649, DateTime(2026, 10, 12)),
        _tx('NETFLIX', 649, DateTime(2026, 11, 12)),
        _tx('Swiggy', 320, DateTime(2026, 11, 2)), // random food orders
        _tx('Swiggy', 120, DateTime(2026, 11, 3)),
        _tx('Swiggy', 560, DateTime(2026, 11, 20)),
        _tx('Salary', 50000, DateTime(2026, 11, 1), income: true),
        _tx('Salary', 50000, DateTime(2026, 10, 1), income: true),
      ], now);
      expect(subs.map((s) => s.key), ['netflix']);
      expect(subs.single.everyDays, 30);
      expect(subs.single.nextDate, DateTime(2026, 12, 12));
      expect(subs.single.charges, 3);
    });

    test('ignores stopped subscriptions and very different amounts', () {
      expect(
        SubscriptionTracker.detect([
          _tx('Gym', 1500, DateTime(2026, 5, 1)),
          _tx('Gym', 1500, DateTime(2026, 6, 1)),
          _tx('Amazon', 199, DateTime(2026, 10, 3)),
          _tx('Amazon', 4999, DateTime(2026, 11, 3)),
        ], now),
        isEmpty,
      );
    });
  });

  test('goal milestones are paid once, even after taking money out', () async {
    final goals = GoalsProvider.instance;
    await goals.load();
    await goals.add(name: 'Goa trip', emoji: '🏖️', target: 20000);
    final id = goals.goals.last.id;
    expect(await goals.contribute(id, 5000), [25]);
    expect(await goals.contribute(id, 6000), [50]);
    expect(await goals.contribute(id, -8000), isEmpty);
    expect(await goals.contribute(id, 8000), isEmpty); // back to 55%: 25 and 50 already paid
    expect(await goals.contribute(id, 9000), [75, 100]);
    expect(goals.goals.last.done, isTrue);
    await goals.load(); // persisted
    expect(goals.goals.last.saved, 20000);
  });

  test('Sikka pays for logging once a day, streak bonuses and levels', () async {
    final r = SikkaRewards.instance;
    await r.load();
    final start = r.coins;
    final txs = [
      _tx('a', 10, DateTime(2026, 12, 3)),
      _tx('b', 10, DateTime(2026, 12, 4)),
      _tx('c', 10, DateTime(2026, 12, 5)),
    ];
    final msg = await r.checkLogging(txs, DateTime(2026, 12, 5, 20));
    expect(msg, contains('3-day streak'));
    expect(r.coins, start + SikkaRewards.dailyCoins + 6);
    expect(await r.checkLogging(txs, DateTime(2026, 12, 5, 21)), isNull); // same day, nothing more
    expect(r.level, greaterThanOrEqualTo(1));
    expect(await r.buy(SikkaRewards.looks.last), contains('level')); // crown is locked
  });

  test('backups carry goals and Sikka coins', () async {
    final app = AppProvider();
    await app.init();
    await GoalsProvider.instance.load();
    await GoalsProvider.instance.add(name: 'Phone', emoji: '📱', target: 30000);
    final json = await app.exportBackup();
    expect(json, contains('savings_goals'));
    expect(json, contains('Phone'));
  });
}
