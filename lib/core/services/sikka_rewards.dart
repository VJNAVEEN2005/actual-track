import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../../data/local/db_helper.dart';
import '../../data/models/transaction_model.dart';
import '../../data/models/category_model.dart';
import 'logging_streak.dart';

/// Something Sikka can wear, bought with coins once the level allows it.
class SikkaLook {
  final String id;
  final String name;
  final int price;
  final int level;
  const SikkaLook(this.id, this.name, this.price, this.level);
}

/// One reason coins were earned, newest first in [SikkaRewards.history].
class CoinEvent {
  final DateTime at;
  final int coins;
  final String reason;
  const CoinEvent(this.at, this.coins, this.reason);

  Map<String, dynamic> toJson() => {'at': at.toIso8601String(), 'coins': coins, 'reason': reason};
  static CoinEvent fromJson(Map m) =>
      CoinEvent(DateTime.tryParse('${m['at']}') ?? DateTime.now(), (m['coins'] as num).toInt(), '${m['reason']}');
}

/// Coins, levels and Sikka's wardrobe. Saved in app_settings as 'sikka_rewards'.
///
/// Earning: 5 coins for each day you log something, a bonus on streak
/// milestones, 100 for finishing a month with no envelope over budget, and
/// 25 for each quarter of a savings goal.
class SikkaRewards extends ChangeNotifier {
  static final SikkaRewards instance = SikkaRewards._();
  SikkaRewards._();

  static const looks = [
    SikkaLook('none', 'Just Sikka', 0, 1),
    SikkaLook('shades', 'Cool shades', 50, 1),
    SikkaLook('cap', 'Emerald cap', 80, 2),
    SikkaLook('bowtie', 'Bow tie', 120, 3),
    SikkaLook('party', 'Party hat', 150, 4),
    SikkaLook('headphones', 'Headphones', 220, 5),
    SikkaLook('tophat', 'Top hat', 300, 6),
    SikkaLook('crown', 'Golden crown', 500, 8),
  ];

  static const dailyCoins = 5;
  static const monthCoins = 100;
  static const goalStepCoins = 25;

  int _coins = 0; // spendable
  int _earned = 0; // lifetime, drives the level
  Set<String> _owned = {'none'};
  String _equipped = 'none';
  Set<String> _paidDays = {}; // yyyy-mm-dd already rewarded
  Set<int> _paidStreaks = {}; // streak milestones already rewarded (reset when a streak breaks)
  Set<String> _paidMonths = {}; // yyyy-mm months checked
  List<CoinEvent> _history = [];
  bool _loaded = false;

  int get coins => _coins;
  int get earned => _earned;
  String get equipped => _equipped;
  bool owns(String id) => _owned.contains(id);
  List<CoinEvent> get history => List.unmodifiable(_history);

  /// Level n needs 50 * (n-1)^2 lifetime coins: 0, 50, 200, 450, 800...
  int get level => math.sqrt(_earned / 50).floor() + 1;
  int get levelStart => 50 * (level - 1) * (level - 1);
  int get nextLevelAt => 50 * level * level;
  double get levelProgress => (_earned - levelStart) / (nextLevelAt - levelStart);

  Future<void> load() async {
    final m = await DbHelper.instance.getJson('sikka_rewards');
    if (m is Map) {
      _coins = (m['coins'] as num?)?.toInt() ?? 0;
      _earned = (m['earned'] as num?)?.toInt() ?? 0;
      _owned = {'none', ...((m['owned'] as List?) ?? const []).map((e) => '$e')};
      _equipped = '${m['equipped'] ?? 'none'}';
      _paidDays = {...((m['days'] as List?) ?? const []).map((e) => '$e')};
      _paidStreaks = {...((m['streaks'] as List?) ?? const []).map((e) => (e as num).toInt())};
      _paidMonths = {...((m['months'] as List?) ?? const []).map((e) => '$e')};
      _history = [...((m['history'] as List?) ?? const []).whereType<Map>().map(CoinEvent.fromJson)];
    }
    if (!_owned.contains(_equipped)) _equipped = 'none';
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    // Keep the bookkeeping small: recent days and history only.
    final days = _paidDays.toList()..sort();
    if (days.length > 120) _paidDays = days.sublist(days.length - 120).toSet();
    if (_history.length > 50) _history = _history.sublist(0, 50);
    await DbHelper.instance.setJson('sikka_rewards', {
      'coins': _coins,
      'earned': _earned,
      'owned': _owned.toList(),
      'equipped': _equipped,
      'days': _paidDays.toList(),
      'streaks': _paidStreaks.toList(),
      'months': _paidMonths.toList(),
      'history': _history.map((e) => e.toJson()).toList(),
    });
  }

  /// Returns true if this pushed Sikka up a level.
  Future<bool> earn(int amount, String reason) async {
    if (amount <= 0) return false;
    final before = level;
    _coins += amount;
    _earned += amount;
    _history.insert(0, CoinEvent(DateTime.now(), amount, reason));
    await _save();
    notifyListeners();
    return level > before;
  }

  static String _day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Pays for logging today and for streak milestones. Only today counts, so
  /// importing old statements can't be farmed for coins.
  /// Returns a message for the celebration toast, or null if nothing new.
  Future<String?> checkLogging(List<TransactionModel> txs, [DateTime? at]) async {
    if (!_loaded) return null;
    final now = at ?? DateTime.now();
    final today = _day(now);
    final streak = LoggingStreak.of(txs, now);
    if (!streak.loggedToday) return null;
    final msgs = <String>[];
    var total = 0;
    if (_paidDays.add(today)) {
      total += dailyCoins;
      msgs.add('+$dailyCoins coins for logging today');
    }
    if (streak.current <= 1) _paidStreaks.clear();
    if (LoggingStreak.milestones.contains(streak.current) && _paidStreaks.add(streak.current)) {
      final bonus = streak.current * 2;
      total += bonus;
      msgs.add('+$bonus for a ${streak.current}-day streak');
    }
    if (total == 0) {
      await _save();
      return null;
    }
    final up = await earn(total, msgs.join(', '));
    return up ? '${msgs.join(' · ')} · Level $level!' : msgs.join(' · ');
  }

  /// Once per finished month: 100 coins if no envelope went over its budget.
  Future<String?> checkLastMonth(List<TransactionModel> txs, List<CategoryModel> categories, [DateTime? at]) async {
    if (!_loaded) return null;
    final now = at ?? DateTime.now();
    final start = DateTime(now.year, now.month - 1, 1);
    final end = DateTime(now.year, now.month, 1);
    final key = '${start.year}-${start.month}';
    if (_paidMonths.contains(key)) return null;
    _paidMonths.add(key);
    final inMonth = txs.where((t) => !t.isIncome && !t.date.isBefore(start) && t.date.isBefore(end)).toList();
    final budgeted = categories.where((c) => c.budgeted > 0).toList();
    if (inMonth.isEmpty || budgeted.isEmpty) {
      await _save();
      return null;
    }
    final over = budgeted.any((c) =>
        inMonth.where((t) => t.categoryId == c.id).fold(0.0, (s, t) => s + t.amount.abs()) > c.budgeted);
    if (over) {
      await _save();
      return null;
    }
    await earn(monthCoins, 'Every envelope stayed on budget last month');
    return '+$monthCoins coins: every envelope stayed on budget last month!';
  }

  /// Spends coins on a look. Returns an error message, or null on success.
  Future<String?> buy(SikkaLook look) async {
    if (owns(look.id)) return null;
    if (level < look.level) return 'Reach level ${look.level} to unlock ${look.name}.';
    if (_coins < look.price) return 'You need ${look.price - _coins} more coins.';
    _coins -= look.price;
    _owned.add(look.id);
    _equipped = look.id;
    await _save();
    notifyListeners();
    return null;
  }

  Future<void> wear(String id) async {
    if (!owns(id)) return;
    _equipped = id;
    await _save();
    notifyListeners();
  }
}
