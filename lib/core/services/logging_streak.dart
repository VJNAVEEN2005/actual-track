import '../../data/models/transaction_model.dart';

/// Days in a row with at least one transaction recorded (by transaction date).
class LoggingStreak {
  /// Current run, ending today, or yesterday if nothing is logged yet today.
  final int current;
  final int best;

  /// True if today has an entry; false means the streak ends tonight unless something is logged.
  final bool loggedToday;

  const LoggingStreak(this.current, this.best, this.loggedToday);

  static const milestones = {3, 7, 14, 21, 30, 50, 75, 100, 150, 200, 365};

  static LoggingStreak of(Iterable<TransactionModel> txs, [DateTime? at]) {
    final now = at ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = <DateTime>{
      for (final t in txs)
        if (!DateTime(t.date.year, t.date.month, t.date.day).isAfter(today)) DateTime(t.date.year, t.date.month, t.date.day),
    };
    if (days.isEmpty) return const LoggingStreak(0, 0, false);

    // Calendar steps (not Duration) so daylight-saving shifts don't break a run.
    DateTime prev(DateTime d) => DateTime(d.year, d.month, d.day - 1);

    final loggedToday = days.contains(today);
    var current = 0;
    for (var d = loggedToday ? today : prev(today); days.contains(d); d = prev(d)) {
      current++;
    }

    var best = 0;
    for (final d in days) {
      if (days.contains(prev(d))) continue; // not the start of a run
      var len = 0;
      for (var x = d; days.contains(x); x = DateTime(x.year, x.month, x.day + 1)) {
        len++;
      }
      if (len > best) best = len;
    }
    return LoggingStreak(current, best, loggedToday);
  }
}
