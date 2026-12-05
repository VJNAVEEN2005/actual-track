import 'package:flutter/foundation.dart';
import '../../data/local/db_helper.dart';
import '../../data/models/transaction_model.dart';

/// A repeating payment found in the ledger (Netflix, Jio, gym...).
class Subscription {
  final String key; // normalised payee
  final String name; // payee as last written
  final double amount; // latest charge
  final int everyDays; // 7, 30, 91 or 365
  final DateTime lastDate;
  final int charges;
  final String? categoryId;

  const Subscription({
    required this.key,
    required this.name,
    required this.amount,
    required this.everyDays,
    required this.lastDate,
    required this.charges,
    this.categoryId,
  });

  /// Next expected charge: same day of month for monthly and longer plans.
  DateTime get nextDate => switch (everyDays) {
        7 => lastDate.add(const Duration(days: 7)),
        30 => DateTime(lastDate.year, lastDate.month + 1, lastDate.day),
        91 => DateTime(lastDate.year, lastDate.month + 3, lastDate.day),
        _ => DateTime(lastDate.year + 1, lastDate.month, lastDate.day),
      };

  String get period => switch (everyDays) { 7 => 'week', 30 => 'month', 91 => 'quarter', _ => 'year' };

  double get monthlyCost => amount * 30 / everyDays;
}

/// Finds subscriptions in the ledger and remembers which ones the user
/// ignored or wants reminders for ('subscriptions' in app_settings).
class SubscriptionTracker extends ChangeNotifier {
  static final SubscriptionTracker instance = SubscriptionTracker._();
  SubscriptionTracker._();

  /// How many days before a renewal the reminder fires.
  static const remindDaysBefore = 2;

  Set<String> _ignored = {};
  Set<String> _reminders = {};

  bool isIgnored(String key) => _ignored.contains(key);
  bool remindsFor(String key) => _reminders.contains(key);

  Future<void> load() async {
    final m = await DbHelper.instance.getJson('subscriptions');
    if (m is Map) {
      _ignored = {...((m['ignored'] as List?) ?? const []).map((e) => '$e')};
      _reminders = {...((m['reminders'] as List?) ?? const []).map((e) => '$e')};
    }
    notifyListeners();
  }

  Future<void> _save() async {
    await DbHelper.instance.setJson('subscriptions', {'ignored': _ignored.toList(), 'reminders': _reminders.toList()});
    notifyListeners();
  }

  Future<void> setIgnored(String key, bool v) async {
    v ? _ignored.add(key) : _ignored.remove(key);
    if (v) _reminders.remove(key);
    await _save();
  }

  Future<void> setReminder(String key, bool v) async {
    v ? _reminders.add(key) : _reminders.remove(key);
    await _save();
  }

  static final _skip = RegExp(r'transfer|reconcil|balance adjust|opening balance', caseSensitive: false);

  /// "NETFLIX.COM 1234" and "Netflix" both become "netflix".
  static String normalise(String payee) => payee
      .toLowerCase()
      .replaceAll(RegExp(r'\.(com|in|net|co)\b'), '')
      .replaceAll(RegExp(r'[^a-z ]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.length > 1 && !const {'upi', 'pos', 'ach', 'nach', 'ecs', 'si', 'autopay', 'pvt', 'ltd', 'india'}.contains(w))
      .take(2)
      .join(' ');

  static const _periods = [(7, 5, 9), (30, 26, 35), (91, 84, 98), (365, 350, 380)];

  /// Payees charged at a steady rhythm with similar amounts, still active.
  /// Needs at least two charges (three for weekly ones).
  static List<Subscription> detect(List<TransactionModel> txs, [DateTime? at]) {
    final now = at ?? DateTime.now();
    final groups = <String, List<TransactionModel>>{};
    for (final t in txs) {
      if (t.isIncome || t.amount == 0 || _skip.hasMatch(t.payee)) continue;
      final k = normalise(t.payee);
      if (k.isEmpty) continue;
      (groups[k] ??= []).add(t);
    }
    final found = <Subscription>[];
    for (final e in groups.entries) {
      final list = e.value..sort((a, b) => a.date.compareTo(b.date));
      // One charge per day at most (split bills or duplicates).
      final days = <TransactionModel>[];
      for (final t in list) {
        if (days.isEmpty || t.date.difference(days.last.date).inDays >= 3) days.add(t);
      }
      if (days.length < 2) continue;
      final gaps = [for (var i = 1; i < days.length; i++) days[i].date.difference(days[i - 1].date).inDays];
      final sorted = [...gaps]..sort();
      final median = sorted[sorted.length ~/ 2];
      final period = _periods.where((p) => median >= p.$2 && median <= p.$3).firstOrNull;
      if (period == null) continue;
      if (period.$1 == 7 && days.length < 3) continue;
      // Most gaps must fit the rhythm (one missed or late month is fine).
      final fit = gaps.where((g) => g >= period.$2 && g <= period.$3 * 2 + 3).length;
      if (fit < (gaps.length * 0.75).ceil()) continue;
      // Amounts within 25% of each other (prices change a little).
      final amounts = days.map((t) => t.amount.abs()).toList()..sort();
      final mid = amounts[amounts.length ~/ 2];
      if (amounts.any((a) => (a - mid).abs() > mid * 0.25)) continue;
      // Still active: last charge no more than two periods ago.
      final last = days.last;
      if (now.difference(last.date).inDays > period.$1 * 2 + 5) continue;
      found.add(Subscription(
        key: e.key,
        name: last.payee,
        amount: last.amount.abs(),
        everyDays: period.$1,
        lastDate: last.date,
        charges: days.length,
        categoryId: last.categoryId,
      ));
    }
    found.sort((a, b) => a.nextDate.compareTo(b.nextDate));
    return found;
  }
}
