import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/services/sikka_rewards.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../widgets/mascot/celebration_host.dart';
import '../widgets/mascot/coin_dot.dart';
import '../widgets/mascot/coin_mascot.dart';
import '../widgets/motion.dart';

/// Sikka's level, coins and wardrobe.
class SikkaScreen extends StatelessWidget {
  const SikkaScreen({super.key});

  Future<void> _tap(BuildContext context, SikkaLook look) async {
    final r = SikkaRewards.instance;
    if (r.owns(look.id)) return r.wear(look.id);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Buy ${look.name}?'),
        content: Row(
          children: [
            CoinMascot(mood: MascotMood.happy, size: 80, look: look.id),
            const SizedBox(width: 12),
            Expanded(child: Text('${look.price} coins. You have ${r.coins}.')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Buy')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final error = await r.buy(look);
    if (error != null) {
      messenger.showSnackBar(SnackBar(content: Text(error)));
    } else {
      CelebrationHost.show('New look: ${look.name}!', 'Thanks! I\'ll wear it everywhere in the app.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = context.watch<SikkaRewards>();
    final isDesktop = MediaQuery.of(context).size.width >= 800;

    return ListView(
      padding: EdgeInsets.fromLTRB(isDesktop ? 32 : 16, isDesktop ? 24 : 16, isDesktop ? 32 : 16, 100),
      children: [
        Text("Sikka's corner", style: isDesktop ? AppTypography.heading1 : AppTypography.heading2.copyWith(fontSize: 20)),
        const SizedBox(height: 4),
        Text('Earn coins by logging and staying on budget. Spend them on looks for Sikka.',
            style: AppTypography.caption.copyWith(color: AppColors.textMuted)),
        const SizedBox(height: 16),

        // Level card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.dark ? const Color(0xFF3A3212) : const Color(0xFFFFF7D6),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              const CoinMascot(mood: MascotMood.proud, size: 100),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Level ${r.level}', style: AppTypography.heading2),
                    const SizedBox(height: 2),
                    Row(children: [
                      const CoinDot(size: 15),
                      const SizedBox(width: 6),
                      Flexible(child: Text('${r.coins} coins to spend', style: AppTypography.bodyBold.copyWith(fontSize: 14))),
                    ]),
                    const SizedBox(height: 10),
                    AnimatedBar(value: r.levelProgress, color: AppColors.amber, minHeight: 10),
                    const SizedBox(height: 4),
                    Text('${r.nextLevelAt - r.earned} more to level ${r.level + 1}',
                        style: AppTypography.caption.copyWith(color: AppColors.textSecondary, fontSize: 11.5)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // How to earn
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('How to earn', style: AppTypography.bodyBold),
              const SizedBox(height: 8),
              for (final (icon, color, title, coins) in [
                (Icons.edit_note_rounded, AppColors.cobalt, 'Log a spend', '+${SikkaRewards.dailyCoins} a day'),
                (Icons.local_fire_department_rounded, AppColors.amber, 'Streak of 3, 7, 14, 30... days', '+2 per day'),
                (Icons.verified_rounded, AppColors.emerald, 'Month with no envelope over', '+${SikkaRewards.monthCoins}'),
                (Icons.flag_rounded, AppColors.violet, 'Every 25% of a savings goal', '+${SikkaRewards.goalStepCoins}'),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Icon(icon, size: 20, color: color),
                      const SizedBox(width: 10),
                      Expanded(child: Text(title, style: AppTypography.caption.copyWith(color: AppColors.textSecondary, fontSize: 13))),
                      Text(coins, style: AppTypography.bodyBold.copyWith(fontSize: 13)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        Text('Wardrobe', style: AppTypography.heading3),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 700 ? 5 : (c.maxWidth >= 300 ? 3 : 2);
            return GridView.count(
              crossAxisCount: cols,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.74,
              children: [for (final look in SikkaRewards.looks) _LookTile(look: look, onTap: () => _tap(context, look))],
            );
          },
        ),
        if (r.history.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text('Recent coins', style: AppTypography.heading3),
          const SizedBox(height: 6),
          for (final e in r.history.take(10))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Text('+${e.coins}', style: AppTypography.bodyBold.copyWith(color: AppColors.amber)),
              title: Text(e.reason, style: AppTypography.caption.copyWith(color: AppColors.textPrimary)),
              trailing: Text(DateFormat('d MMM').format(e.at), style: AppTypography.caption.copyWith(color: AppColors.textMuted)),
            ),
        ],
      ],
    );
  }
}

class _LookTile extends StatelessWidget {
  final SikkaLook look;
  final VoidCallback onTap;
  const _LookTile({required this.look, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = context.watch<SikkaRewards>();
    final owned = r.owns(look.id);
    final wearing = r.equipped == look.id;
    final locked = !owned && r.level < look.level;
    final String status;
    if (wearing) {
      status = 'Wearing';
    } else if (owned) {
      status = 'Tap to wear';
    } else if (locked) {
      status = 'Needs level ${look.level}';
    } else {
      status = '${look.price} coins';
    }

    return Material(
      color: wearing ? AppColors.emeraldLight : AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: locked ? null : onTap,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: wearing ? AppColors.emerald : AppColors.border, width: wearing ? 2 : 1),
          ),
          child: Opacity(
            opacity: locked ? 0.45 : 1,
            child: Column(
              children: [
                Expanded(child: CoinMascot(mood: MascotMood.happy, look: look.id, animate: false)),
                Text(look.name, style: AppTypography.bodyBold.copyWith(fontSize: 13), textAlign: TextAlign.center),
                const SizedBox(height: 2),
                Text(status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption.copyWith(
                      color: wearing ? AppColors.emerald : AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    )),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
