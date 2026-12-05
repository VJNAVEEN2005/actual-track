import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/ai/finance_tools.dart';
import '../../core/services/bank_sms.dart';
import '../../core/services/sikka_rewards.dart';
import '../../core/services/subscription_tracker.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../data/local/db_helper.dart';
import '../../providers/app_provider.dart';
import '../../providers/goals_provider.dart';
import '../../providers/navigation_provider.dart';
import '../screens/statement_review_screen.dart';

/// Row of quick links on the dashboard: goals, subscriptions, Sikka, bank SMS.
class FeatureShortcuts extends StatelessWidget {
  const FeatureShortcuts({super.key});

  @override
  Widget build(BuildContext context) {
    final nav = context.read<NavigationProvider>();
    final app = context.watch<AppProvider>();
    final goals = context.watch<GoalsProvider>().goals;
    final rewards = context.watch<SikkaRewards>();
    final tracker = context.watch<SubscriptionTracker>();
    final subs = SubscriptionTracker.detect(app.transactions).where((s) => !tracker.isIgnored(s.key)).length;

    final items = [
      (Icons.flag_rounded, AppColors.emerald, AppColors.emeraldLight, 'Goals',
          goals.isEmpty ? 'Start saving' : '${goals.length} active', () => nav.setIndex(9)),
      (Icons.autorenew_rounded, AppColors.violet, AppColors.violetLight, 'Subscriptions',
          subs == 0 ? 'None found' : '$subs found', () => nav.setIndex(10)),
      (Icons.emoji_events_rounded, AppColors.amber, AppColors.amberLight, 'Sikka',
          'Level ${rewards.level}', () => nav.setIndex(11)),
      if (BankSms.supported)
        (Icons.sms_outlined, AppColors.cobalt, AppColors.cobaltLight, 'Bank SMS', 'Add spends', () => importFromSms(context)),
    ];

    return Row(
      children: [
        for (final (i, (icon, color, tint, title, sub, onTap)) in items.indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: Material(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: onTap,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                    boxShadow: AppColors.softShadow,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(10)),
                        child: Icon(icon, size: 18, color: color),
                      ),
                      const SizedBox(height: 10),
                      Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.bodyBold.copyWith(fontSize: 13)),
                      Text(sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption.copyWith(color: AppColors.textMuted, fontSize: 11.5)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Reads bank SMS from the last 30 days and opens the review screen.
Future<void> importFromSms(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final app = context.read<AppProvider>();
  void say(String m) => messenger.showSnackBar(SnackBar(content: Text(m)));

  if ((await DbHelper.instance.getSetting('sms_intro_seen')) == null) {
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add spends from bank SMS'),
        content: const Text(
          'Actual Track reads payment SMS from your bank, UPI and card from the last 30 days and lists them for you to check.\n\n'
          'Everything stays on this phone. Nothing is saved until you tap Import, and OTPs and other messages are skipped.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continue')),
        ],
      ),
    );
    if (ok != true) return;
    await DbHelper.instance.setSetting('sms_intro_seen', 'true');
  }

  try {
    if (!await BankSms.requestPermission()) {
      return say('SMS permission is needed to read bank messages. You can allow it in the phone\'s app settings.');
    }
    final (result, ids) = await BankSms.scan(app);
    if (result.rows.isEmpty) return say('No new bank payments found in the last 30 days.');
    if (!context.mounted) return;
    final summary = await StatementReviewScreen.open(context, result);
    if (summary == null) return;
    // Don't offer imported rows, or ones already in the ledger, again.
    await BankSms.markImported([
      for (final (i, r) in result.rows.indexed)
        if (r.selected || r.dup != DupStatus.newItem) ids[i],
    ]);
    say(summary);
  } catch (e) {
    say('Could not read SMS: $e');
  }
}
