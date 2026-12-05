import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/subscription_tracker.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/formatters.dart';
import '../../providers/app_provider.dart';
import '../widgets/mascot/mascot_pop_in.dart';
import '../widgets/motion.dart';

/// Repeating payments found in the ledger, with renewal reminders.
class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  State<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen> {
  bool _showIgnored = false;

  Future<void> _toggleReminder(Subscription s, bool v) async {
    final app = context.read<AppProvider>();
    await SubscriptionTracker.instance.setReminder(s.key, v);
    if (v) await NotificationService.instance.requestPermission();
    NotificationService.instance.scheduleUpdate(app);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final tracker = context.watch<SubscriptionTracker>();
    final isDesktop = MediaQuery.of(context).size.width >= 800;
    final all = SubscriptionTracker.detect(app.transactions);
    final active = all.where((s) => !tracker.isIgnored(s.key)).toList();
    final ignored = all.where((s) => tracker.isIgnored(s.key)).toList();
    final monthly = active.fold(0.0, (t, s) => t + s.monthlyCost);

    return ListView(
      padding: EdgeInsets.fromLTRB(isDesktop ? 32 : 16, isDesktop ? 24 : 16, isDesktop ? 32 : 16, 100),
      children: [
        Text('Subscriptions', style: isDesktop ? AppTypography.heading1 : AppTypography.heading2.copyWith(fontSize: 20)),
        const SizedBox(height: 4),
        Text(
          'Found from payments that repeat every week, month, quarter or year.',
          style: AppTypography.caption.copyWith(color: AppColors.textMuted),
        ),
        const SizedBox(height: 16),
        if (active.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.violetLight,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                const Icon(Icons.autorenew_rounded, color: AppColors.violet, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${Formatters.money(monthly)} a month', style: AppTypography.heading3),
                      Text(
                        '${active.length} subscription${active.length == 1 ? '' : 's'} · ${Formatters.money(monthly * 12)} a year',
                        style: AppTypography.caption.copyWith(color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        if (active.isEmpty)
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.border),
              boxShadow: AppColors.softShadow,
            ),
            child: Column(
              children: [
                const MascotPopIn(size: 100),
                const SizedBox(height: 12),
                Text('No subscriptions spotted yet', style: AppTypography.heading3),
                const SizedBox(height: 6),
                Text(
                  'When the same payee charges you about the same amount every month\n(Netflix, Jio, the gym...), it shows up here after the second payment.',
                  textAlign: TextAlign.center,
                  style: AppTypography.caption.copyWith(color: AppColors.textSecondary),
                ),
              ],
            ),
          )
        else
          for (final (i, s) in active.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: FadeSlideIn(
                index: i,
                child: _SubscriptionCard(
                  sub: s,
                  remind: tracker.remindsFor(s.key),
                  onRemind: (v) => _toggleReminder(s, v),
                  onIgnore: () => tracker.setIgnored(s.key, true),
                ),
              ),
            ),
        if (ignored.isNotEmpty) ...[
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () => setState(() => _showIgnored = !_showIgnored),
            icon: Icon(_showIgnored ? Icons.expand_less : Icons.expand_more),
            label: Text('Not subscriptions (${ignored.length})'),
          ),
          if (_showIgnored)
            for (final s in ignored)
              ListTile(
                title: Text(s.name),
                subtitle: Text('${Formatters.money(s.amount)} every ${s.period}'),
                trailing: TextButton(onPressed: () => tracker.setIgnored(s.key, false), child: const Text('Restore')),
              ),
        ],
      ],
    );
  }
}

class _SubscriptionCard extends StatelessWidget {
  final Subscription sub;
  final bool remind;
  final ValueChanged<bool> onRemind;
  final VoidCallback onIgnore;

  const _SubscriptionCard({required this.sub, required this.remind, required this.onRemind, required this.onIgnore});

  @override
  Widget build(BuildContext context) {
    final next = sub.nextDate;
    final today = DateTime.now();
    final days = DateTime(next.year, next.month, next.day).difference(DateTime(today.year, today.month, today.day)).inDays;
    final dueText = days < 0
        ? 'Was due ${DateFormat('d MMM').format(next)}'
        : days == 0
            ? 'Renews today'
            : days == 1
                ? 'Renews tomorrow'
                : 'Renews ${DateFormat('d MMM').format(next)} · in $days days';
    final soon = days >= 0 && days <= 3;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: soon ? AppColors.amber : AppColors.border, width: soon ? 2 : 1),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: AppColors.violetLight,
                child: Text(sub.name.isEmpty ? '?' : sub.name[0].toUpperCase(),
                    style: AppTypography.heading3.copyWith(color: AppColors.violet)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(sub.name, style: AppTypography.bodyBold.copyWith(fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(dueText,
                        style: AppTypography.caption.copyWith(color: soon ? AppColors.amber : AppColors.textMuted, fontSize: 12)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(Formatters.money(sub.amount), style: AppTypography.bodyBold.copyWith(fontSize: 15)),
                  Text('per ${sub.period}', style: AppTypography.caption.copyWith(color: AppColors.textMuted, fontSize: 11)),
                ],
              ),
              const SizedBox(width: 8),
            ],
          ),
          Row(
            children: [
              const SizedBox(width: 4),
              Icon(Icons.notifications_active_outlined, size: 18, color: AppColors.textSecondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text('Remind me ${SubscriptionTracker.remindDaysBefore} days before',
                    style: AppTypography.caption.copyWith(color: AppColors.textSecondary)),
              ),
              Switch(value: remind, onChanged: onRemind, activeThumbColor: AppColors.emerald),
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert_rounded, color: AppColors.textMuted),
                onSelected: (_) => onIgnore(),
                itemBuilder: (_) => const [PopupMenuItem(value: 'ignore', child: Text('Not a subscription'))],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
