import '../../../core/services/spending_insights.dart';
import '../../../core/utils/formatters.dart';
import '../../../providers/app_provider.dart';
import 'coin_mascot.dart';

/// What Sikka feels and says right now, worked out from the ledger (no AI).
class MascotState {
  final MascotMood mood;
  final String title;
  final String message;
  const MascotState(this.mood, this.title, this.message);

  static MascotState of(AppProvider p, [DateTime? at]) {
    final now = at ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final hello = now.hour < 12 ? 'Good morning!' : (now.hour < 17 ? 'Good afternoon!' : 'Good evening!');

    if (p.transactions.isEmpty) {
      return MascotState(MascotMood.happy, "Hi, I'm Sikka!", 'Add your first expense and I\'ll keep an eye on your money.');
    }

    final ratios = SpendingInsights.envelopeRatios(p, now);
    final over = p.categories.where((c) => (ratios[c.id] ?? 0) > 1).toList();
    final tight = p.categories.where((c) => (ratios[c.id] ?? 0) >= 0.8 && (ratios[c.id] ?? 0) <= 1).toList();

    if (over.isNotEmpty) {
      return MascotState(
        MascotMood.worried,
        over.length == 1 ? 'Uh oh, ${over.first.name} is over!' : 'Uh oh, ${over.length} envelopes are over!',
        SpendingInsights.advice(p, now),
      );
    }
    if (tight.isNotEmpty) {
      return MascotState(MascotMood.worried, 'Careful with ${tight.first.name}', SpendingInsights.advice(p, now));
    }

    final spentToday = SpendingInsights.total(p, today, tomorrow);
    final loggedToday = p.transactions.any((t) => !t.date.isBefore(today) && t.date.isBefore(tomorrow));
    if (!loggedToday && now.hour >= 18) {
      return const MascotState(MascotMood.sleepy, 'Quiet day?', 'Nothing logged today. Spent anything? Add it before you forget.');
    }

    final monthStart = DateTime(now.year, now.month, 1);
    final income = SpendingInsights.income(p, monthStart, tomorrow);
    final spentMonth = SpendingInsights.total(p, monthStart, tomorrow);
    if (income > 0 && (income - spentMonth) / income >= 0.2) {
      return MascotState(
        MascotMood.proud,
        'You kept ${((income - spentMonth) / income * 100).round()}% this month!',
        'Every envelope is on track. Move some to savings while it\'s there.',
      );
    }

    return MascotState(
      MascotMood.happy,
      hello,
      loggedToday ? 'You spent ${Formatters.currency(spentToday)} today. ${SpendingInsights.advice(p, now)}' : SpendingInsights.advice(p, now),
    );
  }
}
