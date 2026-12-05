import '../../data/models/transaction_model.dart';
import '../../providers/app_provider.dart';
import '../utils/formatters.dart';
import 'logging_streak.dart';

/// Plain spending summaries + rule-based advice, computed on the phone.
/// Used by notifications (no internet or AI needed).
class SpendingInsights {
  static bool _isTransfer(TransactionModel tx) =>
      tx.categoryId == null &&
      (tx.payee.startsWith('Transfer to:') || tx.payee.startsWith('Transfer from:') || tx.payee.startsWith('Market Value Adjustment'));

  static Iterable<TransactionModel> _spend(AppProvider p, DateTime from, DateTime to) =>
      p.transactions.where((t) => !t.isIncome && !_isTransfer(t) && !t.date.isBefore(from) && t.date.isBefore(to));

  /// Spending grouped by envelope name, biggest first.
  static List<MapEntry<String, double>> byCategory(AppProvider p, DateTime from, DateTime to) {
    final m = <String, double>{};
    for (final t in _spend(p, from, to)) {
      final name = p.getCategoryById(t.categoryId)?.name ?? 'Uncategorized';
      m[name] = (m[name] ?? 0) + t.amount;
    }
    return m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }

  static double total(AppProvider p, DateTime from, DateTime to) => _spend(p, from, to).fold(0.0, (s, t) => s + t.amount);

  static double income(AppProvider p, DateTime from, DateTime to) => p.transactions
      .where((t) => t.isIncome && !_isTransfer(t) && !t.date.isBefore(from) && t.date.isBefore(to))
      .fold(0.0, (s, t) => s + t.amount);

  static String _split(List<MapEntry<String, double>> cats, {int max = 3}) =>
      cats.take(max).map((e) => '${e.key} ${Formatters.currency(e.value)}').join(' · ');

  /// Envelope spending for the *current* calendar month (independent of the month the user is viewing).
  static double _monthSpent(AppProvider p, String categoryId, DateTime now) {
    final start = DateTime(now.year, now.month, 1);
    final end = DateTime(now.year, now.month + 1, 1);
    final resetAt = p.envelopeResetAt(categoryId);
    var from = p.autoMonthlyReset ? start : DateTime(1970);
    if (resetAt != null && resetAt.isAfter(from)) from = resetAt;
    return _spend(p, from, end).where((t) => t.categoryId == categoryId).fold(0.0, (s, t) => s + t.amount);
  }

  /// Envelope fill ratio this month, by envelope id.
  static Map<String, double> envelopeRatios(AppProvider p, DateTime now) => {
        for (final c in p.categories)
          if (c.budgeted > 0) c.id: _monthSpent(p, c.id, now) / c.budgeted,
      };

  /// The single most useful tip right now.
  static String advice(AppProvider p, DateTime now) {
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final daysLeft = daysInMonth - now.day + 1;

    // 1. Over budget envelopes.
    final over = <(String, double)>[];
    final tight = <(String, double, double)>[];
    for (final c in p.categories.where((c) => c.budgeted > 0)) {
      final spent = _monthSpent(p, c.id, now);
      if (spent > c.budgeted) {
        over.add((c.name, spent - c.budgeted));
      } else if (spent / c.budgeted >= 0.8) {
        tight.add((c.name, spent / c.budgeted, c.budgeted - spent));
      }
    }
    if (over.isNotEmpty) {
      over.sort((a, b) => b.$2.compareTo(a.$2));
      return '${over.first.$1} is ${Formatters.currency(over.first.$2)} over budget. Pause it for the rest of the month or move money from another envelope.';
    }
    if (tight.isNotEmpty) {
      tight.sort((a, b) => b.$2.compareTo(a.$2));
      final t = tight.first;
      return '${t.$1} is at ${(t.$2 * 100).round()}% with $daysLeft days left: keep it under ${Formatters.currency(t.$3 / daysLeft)} a day.';
    }

    // 2. Pace vs last month at the same day.
    final monthStart = DateTime(now.year, now.month, 1);
    final thisMonth = total(p, monthStart, now.add(const Duration(days: 1)));
    final lastStart = DateTime(now.year, now.month - 1, 1);
    final lastSameDay = DateTime(now.year, now.month - 1, now.day + 1);
    final lastMonth = total(p, lastStart, lastSameDay.isAfter(monthStart) ? monthStart : lastSameDay);
    if (lastMonth > 0 && thisMonth > lastMonth * 1.15) {
      final pct = ((thisMonth / lastMonth - 1) * 100).round();
      final top = byCategory(p, monthStart, now.add(const Duration(days: 1)));
      return 'You\'re spending $pct% faster than last month${top.isNotEmpty ? ', mostly on ${top.first.key}' : ''}. Slow down a little this week.';
    }

    // 3. Savings rate.
    final income = p.transactions
        .where((t) => t.isIncome && !_isTransfer(t) && !t.date.isBefore(monthStart))
        .fold(0.0, (s, t) => s + t.amount);
    if (income > 0) {
      final rate = (income - thisMonth) / income;
      if (rate < 0.1) return 'You\'ve saved only ${(rate * 100).clamp(0, 100).round()}% of this month\'s income so far. Aim for at least 20%.';
      return 'Nice: you\'ve kept ${(rate * 100).round()}% of this month\'s income. Move some of it to savings now.';
    }
    if (lastMonth > 0 && thisMonth < lastMonth * 0.85) return 'You\'re spending less than last month. Great going, keep it up!';
    return 'Log every expense today. Small ones add up the most.';
  }

  /// Notification text for one day's spending.
  static ({String title, String body}) daily(AppProvider p, DateTime day) {
    final from = DateTime(day.year, day.month, day.day);
    final to = from.add(const Duration(days: 1));
    final spent = total(p, from, to);
    if (spent == 0) {
      final streak = LoggingStreak.of(p.transactions, day);
      final keep = streak.current > 1 && !streak.loggedToday
          ? 'Log it to keep your ${streak.current}-day streak 🔥'
          : 'Tap to add it.';
      return (title: 'Sikka here: nothing logged today', body: 'Spent anything? $keep\n🪙 Sikka: ${advice(p, day)}');
    }
    return (
      title: 'You spent ${Formatters.currency(spent)} today',
      body: '${_split(byCategory(p, from, to))}\n🪙 Sikka: ${advice(p, day)}',
    );
  }

  /// Notification text for the 7 days ending on [day], compared with the week before.
  static ({String title, String body}) weekly(AppProvider p, DateTime day) {
    final end = DateTime(day.year, day.month, day.day).add(const Duration(days: 1));
    final start = end.subtract(const Duration(days: 7));
    final prevStart = start.subtract(const Duration(days: 7));
    final spent = total(p, start, end);
    final prev = total(p, prevStart, start);
    final change = prev > 0 ? ' (${spent >= prev ? '+' : '−'}${((spent - prev).abs() / prev * 100).round()}% vs last week)' : '';
    return (
      title: 'This week: ${Formatters.currency(spent)} spent$change',
      body: '${spent > 0 ? _split(byCategory(p, start, end), max: 4) : 'No spending logged this week.'}\n🪙 Sikka: ${advice(p, day)}',
    );
  }
}
