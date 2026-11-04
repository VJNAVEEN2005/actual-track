import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/category_model.dart';
import '../../providers/app_provider.dart';

/// Monthly (last 6 months) and daily (selected month) spending for one envelope.
/// Built straight from the ledger, so every past month is always visible.
class EnvelopeHistorySheet extends StatelessWidget {
  final CategoryModel category;

  const EnvelopeHistorySheet({super.key, required this.category});

  static Future<void> show(BuildContext context, CategoryModel category) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => EnvelopeHistorySheet(category: category),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final color = Color(category.colorValue);
    final month = provider.selectedMonth;

    final spending = provider.transactions
        .where((tx) => tx.categoryId == category.id && !tx.isIncome)
        .toList();

    // Monthly totals: 6 months ending at the selected month.
    final months = List.generate(6, (i) => DateTime(month.year, month.month - 5 + i, 1));
    final monthly = {
      for (final m in months)
        m: spending
            .where((tx) => tx.date.year == m.year && tx.date.month == m.month)
            .fold(0.0, (s, tx) => s + tx.amount),
    };
    final maxMonthly = [category.budgeted, ...monthly.values].fold(1.0, (a, b) => b > a ? b : a);

    // Daily totals for the selected month.
    final daily = <int, double>{};
    for (final tx in spending) {
      if (tx.date.year == month.year && tx.date.month == month.month) {
        daily[tx.date.day] = (daily[tx.date.day] ?? 0) + tx.amount;
      }
    }
    final days = daily.keys.toList()..sort((a, b) => b.compareTo(a));
    final resetAt = provider.envelopeResetAt(category.id);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Icon(IconData(category.iconCode, fontFamily: 'MaterialIcons'), color: color),
              const SizedBox(width: 10),
              Expanded(child: Text('${category.name} history', style: AppTypography.heading2.copyWith(fontSize: 18))),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Budget ${Formatters.currency(category.budgeted)} / month',
            style: AppTypography.caption.copyWith(color: AppColors.textMuted),
          ),
          if (resetAt != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Manually reset on ${Formatters.date(resetAt)} ${Formatters.shortTime(resetAt)}',
                    style: AppTypography.caption.copyWith(color: AppColors.cobalt, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: () => provider.undoEnvelopeReset(category.id),
                  child: const Text('Undo reset'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          Text('Monthly', style: AppTypography.heading3.copyWith(fontSize: 15)),
          const SizedBox(height: 10),
          ...months.reversed.map((m) {
            final spent = monthly[m]!;
            final over = category.budgeted > 0 && spent > category.budgeted;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(DateFormat('MMM yyyy').format(m), style: AppTypography.body)),
                      Text(
                        Formatters.currency(spent),
                        style: AppTypography.caption.copyWith(
                          fontWeight: FontWeight.w700,
                          color: over ? AppColors.coral : AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (spent / maxMonthly).clamp(0.0, 1.0),
                      minHeight: 6,
                      backgroundColor: AppColors.surfaceSecondary,
                      valueColor: AlwaysStoppedAnimation(over ? AppColors.coral : color),
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 16),
          Text('Daily — ${Formatters.monthYear(month)}', style: AppTypography.heading3.copyWith(fontSize: 15)),
          const SizedBox(height: 8),
          if (days.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('No spending this month.', style: AppTypography.caption),
            )
          else
            ...days.map((d) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(Formatters.date(DateTime(month.year, month.month, d)), style: AppTypography.body),
                  trailing: Text(
                    Formatters.currency(daily[d]!),
                    style: AppTypography.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  ),
                )),
        ],
      ),
    );
  }
}
