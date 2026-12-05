import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/services/sikka_rewards.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/formatters.dart';
import '../../providers/goals_provider.dart';
import '../widgets/mascot/celebration_host.dart';
import '../widgets/mascot/mascot_pop_in.dart';
import '../widgets/motion.dart';

/// Savings goals ("Goa trip: ₹20,000 by March") with progress and Sikka cheering.
class GoalsScreen extends StatelessWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final goals = context.watch<GoalsProvider>().goals;
    final isDesktop = MediaQuery.of(context).size.width >= 800;
    final totalSaved = goals.fold(0.0, (s, g) => s + g.saved);
    final totalTarget = goals.fold(0.0, (s, g) => s + g.target);

    return ListView(
        padding: EdgeInsets.fromLTRB(isDesktop ? 32 : 16, isDesktop ? 24 : 16, isDesktop ? 32 : 16, 100),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Savings goals', style: isDesktop ? AppTypography.heading1 : AppTypography.heading2.copyWith(fontSize: 20)),
                    const SizedBox(height: 4),
                    Text(
                      goals.isEmpty
                          ? 'Save up for something specific.'
                          : '${Formatters.money(totalSaved)} saved of ${Formatters.money(totalTarget)}',
                      style: AppTypography.caption.copyWith(color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              if (goals.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => GoalEditor.show(context),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('New goal'),
                ),
            ],
          ),
          const SizedBox(height: 18),
          if (goals.isEmpty)
            _EmptyGoals(onAdd: () => GoalEditor.show(context))
          else
            for (final (i, g) in goals.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: FadeSlideIn(index: i, child: _GoalCard(goal: g)),
              ),
        ],
    );
  }
}

class _EmptyGoals extends StatelessWidget {
  final VoidCallback onAdd;
  const _EmptyGoals({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        children: [
          const MascotPopIn(size: 104),
          const SizedBox(height: 14),
          Text('No goals yet', style: AppTypography.heading3),
          const SizedBox(height: 6),
          Text(
            'A trip, a new phone, an emergency fund. Set a target and a date,\nand you\'ll see how much to put aside each month.',
            textAlign: TextAlign.center,
            style: AppTypography.caption.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 18),
          ElevatedButton.icon(
            onPressed: onAdd,
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.emerald, foregroundColor: Colors.white),
            icon: const Icon(Icons.flag_rounded),
            label: const Text('Create a goal'),
          ),
        ],
      ),
    );
  }
}

class _GoalCard extends StatelessWidget {
  final SavingsGoal goal;
  const _GoalCard({required this.goal});

  Future<void> _move(BuildContext context, {required bool add}) async {
    final amount = await showDialog<double>(context: context, builder: (_) => _AmountDialog(goal: goal, add: add));
    if (amount == null || amount <= 0 || !context.mounted) return;
    final reached = await context.read<GoalsProvider>().contribute(goal.id, add ? amount : -amount);
    if (reached.isEmpty) return;
    final top = reached.last;
    final coins = reached.length * SikkaRewards.goalStepCoins;
    final up = await SikkaRewards.instance.earn(coins, '${goal.name}: $top% saved');
    final coinsText = '+$coins coins${up ? ' · Level ${SikkaRewards.instance.level}!' : ''}';
    CelebrationHost.show(
      top == 100 ? '${goal.emoji} ${goal.name} done!' : '${goal.emoji} $top% there!',
      top == 100
          ? 'You saved ${Formatters.money(goal.target)}. I knew you could!\n$coinsText'
          : '${Formatters.money(goal.target * (1 - top / 100))} to go. Keep it up!\n$coinsText',
      big: top == 100,
    );
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${goal.name}"?'),
        content: const Text('The goal and its saved tally are removed. Your transactions and accounts are not touched.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.coral, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) await context.read<GoalsProvider>().delete(goal.id);
  }

  @override
  Widget build(BuildContext context) {
    final g = goal;
    final monthly = g.monthlyNeeded();
    final color = g.done ? AppColors.emerald : AppColors.cobalt;
    String? when;
    if (g.deadline != null) {
      final late = !g.done && g.deadline!.isBefore(DateTime.now());
      when = late ? 'Was due ${DateFormat('d MMM yyyy').format(g.deadline!)}' : 'By ${DateFormat('d MMM yyyy').format(g.deadline!)}';
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: g.done ? AppColors.emerald : AppColors.border, width: g.done ? 2 : 1),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.surfaceSecondary, borderRadius: BorderRadius.circular(14)),
                child: Text(g.emoji, style: const TextStyle(fontSize: 24)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(g.name, style: AppTypography.bodyBold.copyWith(fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(
                      '${Formatters.money(g.saved)} of ${Formatters.money(g.target)}',
                      style: AppTypography.caption.copyWith(color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              Text('${(g.progress * 100).floor()}%', style: AppTypography.heading3.copyWith(color: color)),
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert_rounded, color: AppColors.textMuted),
                onSelected: (v) => switch (v) {
                  'edit' => GoalEditor.show(context, goal: g),
                  'take' => _move(context, add: false),
                  _ => _delete(context),
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit goal')),
                  PopupMenuItem(value: 'take', child: Text('Take money out')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: AnimatedBar(value: g.progress, color: color, minHeight: 10),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  g.done
                      ? 'Goal reached'
                      : [
                          if (monthly != null) 'Save ${Formatters.money(monthly.ceilToDouble())}/month',
                          if (when != null) when,
                          if (when == null) '${Formatters.money(g.target - g.saved)} to go',
                        ].join(' · '),
                  style: AppTypography.caption.copyWith(color: AppColors.textMuted, fontSize: 12),
                ),
              ),
              if (!g.done)
                TextButton.icon(
                  onPressed: () => _move(context, add: true),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add money'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AmountDialog extends StatefulWidget {
  final SavingsGoal goal;
  final bool add;
  const _AmountDialog({required this.goal, required this.add});

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, double.tryParse(_c.text.trim()));

  @override
  Widget build(BuildContext context) {
    final left = widget.goal.target - widget.goal.saved;
    return AlertDialog(
      title: Text(widget.add ? 'Add to ${widget.goal.name}' : 'Take out of ${widget.goal.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _c,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            decoration: InputDecoration(prefixText: Formatters.symbol, labelText: 'Amount'),
            onSubmitted: (_) => _done(),
          ),
          if (widget.add && left > 0) ...[
            const SizedBox(height: 10),
            ActionChip(
              label: Text('All ${Formatters.money(left)} left'),
              onPressed: () => _c.text = left.toStringAsFixed(left % 1 == 0 ? 0 : 2),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(onPressed: _done, child: Text(widget.add ? 'Add' : 'Take out')),
      ],
    );
  }
}

/// Bottom sheet to create or edit a goal.
class GoalEditor extends StatefulWidget {
  final SavingsGoal? goal;
  const GoalEditor({super.key, this.goal});

  static Future<void> show(BuildContext context, {SavingsGoal? goal}) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.surface,
        builder: (_) => ChangeNotifierProvider.value(value: context.read<GoalsProvider>(), child: GoalEditor(goal: goal)),
      );

  @override
  State<GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends State<GoalEditor> {
  static const _emojis = ['🎯', '✈️', '🏖️', '📱', '💻', '🏍️', '🚗', '🏠', '💍', '🎓', '🛡️', '🎁'];
  late final _name = TextEditingController(text: widget.goal?.name ?? '');
  late final _target = TextEditingController(
      text: widget.goal == null ? '' : widget.goal!.target.toStringAsFixed(widget.goal!.target % 1 == 0 ? 0 : 2));
  late String _emoji = widget.goal?.emoji ?? '🎯';
  late DateTime? _deadline = widget.goal?.deadline;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _deadline ?? DateTime(now.year, now.month + 6, now.day),
      firstDate: now,
      lastDate: DateTime(now.year + 30),
    );
    if (d != null) setState(() => _deadline = d);
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final target = double.tryParse(_target.text.trim());
    if (name.isEmpty) return setState(() => _error = 'Give the goal a name.');
    if (target == null || target <= 0) return setState(() => _error = 'Enter how much you want to save.');
    final goals = context.read<GoalsProvider>();
    final old = widget.goal;
    if (old == null) {
      await goals.add(name: name, emoji: _emoji, target: target, deadline: _deadline);
    } else {
      await goals.update(old.copyWith(name: name, emoji: _emoji, target: target, deadline: _deadline, clearDeadline: _deadline == null));
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.goal == null ? 'New savings goal' : 'Edit goal', style: AppTypography.heading3),
              const SizedBox(height: 14),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final e in _emojis)
                    GestureDetector(
                      onTap: () => setState(() => _emoji = e),
                      child: AnimatedContainer(
                        duration: Motion.fast,
                        width: 42,
                        height: 42,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: e == _emoji ? AppColors.emeraldLight : AppColors.surfaceSecondary,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: e == _emoji ? AppColors.emerald : Colors.transparent, width: 2),
                        ),
                        child: Text(e, style: const TextStyle(fontSize: 20)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'What are you saving for?', hintText: 'Goa trip'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _target,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: InputDecoration(labelText: 'Target amount', prefixText: Formatters.symbol),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.event_rounded, size: 18),
                      label: Text(_deadline == null ? 'Add a target date' : 'By ${DateFormat('d MMM yyyy').format(_deadline!)}'),
                    ),
                  ),
                  if (_deadline != null)
                    IconButton(
                      tooltip: 'No date',
                      onPressed: () => setState(() => _deadline = null),
                      icon: Icon(Icons.close_rounded, color: AppColors.textMuted),
                    ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: AppTypography.caption.copyWith(color: AppColors.coral)),
              ],
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _save,
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.emerald, foregroundColor: Colors.white),
                  child: Text(widget.goal == null ? 'Create goal' : 'Save'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
