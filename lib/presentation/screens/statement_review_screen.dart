import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/ai/finance_tools.dart';
import '../../core/ai/statement_import.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/formatters.dart';
import '../../providers/app_provider.dart';

/// Review rows read from a statement. Nothing is saved until "Import".
/// Returns a summary string when rows were imported, otherwise null.
class StatementReviewScreen extends StatefulWidget {
  final StatementResult result;
  const StatementReviewScreen({super.key, required this.result});

  static Future<String?> open(BuildContext context, StatementResult result) =>
      Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => StatementReviewScreen(result: result)));

  @override
  State<StatementReviewScreen> createState() => _StatementReviewScreenState();
}

class _StatementReviewScreenState extends State<StatementReviewScreen> {
  bool _saving = false;
  List<ImportRow> get rows => widget.result.rows;

  String _d(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// Names the import will create (not yet in the app).
  Set<String> _newAccounts(AppProvider p) =>
      rows.where((r) => r.selected && r.account != null && r.account!.isNotEmpty && findAccount(p, r.account) == null).map((r) => r.account!).toSet();
  Set<String> _newCategories(AppProvider p) => rows
      .where((r) => r.selected && !r.isIncome && r.category != null && r.category!.isNotEmpty && findCategory(p, r.category) == null)
      .map((r) => r.category!)
      .toSet();

  /// Point every row using [from] at another name (existing or new).
  void _renameAll({required bool account, required String from, required String to}) {
    setState(() {
      for (final r in rows) {
        if (account && r.account == from) r.account = to;
        if (!account && r.category == from) r.category = to;
      }
      checkDuplicates(context.read<AppProvider>(), rows);
    });
  }

  Future<void> _mapNew({required bool account, required String name}) async {
    final p = context.read<AppProvider>();
    final existing = account ? p.accounts.map((a) => a.name).toList() : p.categories.map((c) => c.name).toList();
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text('Keep "$name" (create new ${account ? 'account' : 'envelope'})', style: const TextStyle(fontWeight: FontWeight.w700)),
              leading: const Icon(Icons.add_circle_outline, color: AppColors.emerald),
              onTap: () => Navigator.pop(ctx, name),
            ),
            ListTile(
              title: const Text('Rename...'),
              leading: const Icon(Icons.edit_outlined),
              onTap: () async {
                final ctrl = TextEditingController(text: name);
                final v = await showDialog<String>(
                  context: ctx,
                  builder: (d) => AlertDialog(
                    title: const Text('New name'),
                    content: TextField(controller: ctrl, autofocus: true),
                    actions: [TextButton(onPressed: () => Navigator.pop(d, ctrl.text.trim()), child: const Text('OK'))],
                  ),
                );
                if (ctx.mounted) Navigator.pop(ctx, (v == null || v.isEmpty) ? null : v);
              },
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text('Use an existing ${account ? 'account' : 'envelope'}', style: AppTypography.caption),
            ),
            for (final e in existing) ListTile(dense: true, title: Text(e), onTap: () => Navigator.pop(ctx, e)),
          ],
        ),
      ),
    );
    if (picked != null && picked != name) _renameAll(account: account, from: name, to: picked);
  }

  Future<void> _editRow(ImportRow r) async {
    final p = context.read<AppProvider>();
    final payee = TextEditingController(text: r.payee);
    final amount = TextEditingController(text: r.amount.toStringAsFixed(2));
    var isIncome = r.isIncome;
    var date = r.date;
    var category = r.category;
    var account = r.account;
    final cats = {...p.categories.map((c) => c.name), if (category != null && category.isNotEmpty) category}.toList();
    final accs = {...p.accounts.map((a) => a.name), if (account != null && account.isNotEmpty) account}.toList();

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Edit row', style: AppTypography.heading3),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Expense')),
                    ButtonSegment(value: true, label: Text('Income')),
                  ],
                  selected: {isIncome},
                  onSelectionChanged: (s) => set(() => isIncome = s.first),
                ),
                const SizedBox(height: 10),
                TextField(controller: payee, decoration: const InputDecoration(labelText: 'Payee')),
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: 'Amount', prefixText: '${Formatters.symbol} '),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.event, size: 18),
                  label: Text(_d(date)),
                  onPressed: () async {
                    final d = await showDatePicker(context: ctx, initialDate: date, firstDate: DateTime(2000), lastDate: DateTime(2100));
                    if (d != null) set(() => date = d);
                  },
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: account,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Account'),
                  items: [for (final a in accs) DropdownMenuItem(value: a, child: Text(findAccount(p, a) == null ? '$a (new)' : a))],
                  onChanged: (v) => set(() => account = v),
                ),
                if (!isIncome)
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Envelope'),
                    items: [
                      const DropdownMenuItem<String>(value: null, child: Text('Uncategorized')),
                      for (final c in cats) DropdownMenuItem(value: c, child: Text(findCategory(p, c) == null ? '$c (new)' : c)),
                    ],
                    onChanged: (v) => set(() => category = v),
                  ),
                const SizedBox(height: 16),
                ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Done')),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved == true) {
      setState(() {
        r.payee = payee.text.trim().isEmpty ? r.payee : payee.text.trim();
        r.amount = double.tryParse(amount.text.replaceAll(',', '')) ?? r.amount;
        r.isIncome = isIncome;
        r.date = date;
        r.account = account;
        r.category = isIncome ? null : category;
        checkDuplicates(p, [r]);
        r.selected = true; // the user just reviewed it
      });
    }
  }

  Future<void> _import() async {
    final p = context.read<AppProvider>();
    final chosen = rows.where((r) => r.selected).toList();
    if (chosen.isEmpty) return;
    final dups = chosen.where((r) => r.dup != DupStatus.newItem).length;
    final newAcc = _newAccounts(p);
    final newCat = _newCategories(p);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Import ${chosen.length} transactions?'),
        content: Text([
          if (newAcc.isNotEmpty) 'New accounts: ${newAcc.join(', ')}',
          if (newCat.isNotEmpty) 'New envelopes: ${newCat.join(', ')}',
          if (dups > 0) '⚠ $dups of them look like entries you already have.',
          'Account balances will update. You can edit or delete any of them later.',
        ].join('\n\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Back')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Import')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _saving = true);
    try {
      final summary = await importRows(p, rows);
      if (mounted) Navigator.pop(context, summary);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Import failed: $e'), backgroundColor: AppColors.coral));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AppProvider>();
    final selected = rows.where((r) => r.selected).toList();
    final newAcc = _newAccounts(p);
    final newCat = _newCategories(p);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Review statement'),
        backgroundColor: AppColors.surface,
        elevation: 0,
        actions: [
          TextButton(
            onPressed: () => setState(() {
              final all = rows.every((r) => r.selected);
              for (final r in rows) {
                r.selected = !all;
              }
            }),
            child: Text(rows.every((r) => r.selected) ? 'None' : 'All'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
        children: [
          Text(widget.result.fileName, style: AppTypography.caption.copyWith(color: AppColors.textMuted)),
          const SizedBox(height: 8),
          if (newAcc.isNotEmpty || newCat.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(color: AppColors.cobaltLight, borderRadius: BorderRadius.circular(12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Will be created (tap to rename or use an existing one)',
                      style: AppTypography.caption.copyWith(color: AppColors.cobalt, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final a in newAcc)
                      ActionChip(
                        avatar: const Icon(Icons.account_balance, size: 16),
                        label: Text(a),
                        onPressed: () => _mapNew(account: true, name: a),
                      ),
                    for (final c in newCat)
                      ActionChip(
                        avatar: const Icon(Icons.all_inbox_outlined, size: 16),
                        label: Text(c),
                        onPressed: () => _mapNew(account: false, name: c),
                      ),
                  ]),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Rows already in your ledger are unticked. Tap a row to edit it.',
              style: AppTypography.caption.copyWith(color: AppColors.textSecondary),
            ),
          ),
          for (final r in rows) _rowTile(p, r),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: ElevatedButton(
            onPressed: _saving || selected.isEmpty ? null : _import,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.emerald,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: _saving
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text('Import ${selected.length} transaction${selected.length == 1 ? '' : 's'}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }

  Widget _rowTile(AppProvider p, ImportRow r) {
    final (badge, color) = switch (r.dup) {
      DupStatus.duplicate => ('Already in ledger', AppColors.coral),
      DupStatus.possible => ('Possible duplicate', const Color(0xFFD97706)),
      DupStatus.newItem => ('New', AppColors.emerald),
    };
    final catName = r.isIncome ? 'Income' : (r.category ?? 'Uncategorized');
    final catIsNew = !r.isIncome && r.category != null && findCategory(p, r.category) == null;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppColors.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _editRow(r),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
          child: Row(
            children: [
              Checkbox(value: r.selected, onChanged: (v) => setState(() => r.selected = v ?? false)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.payee, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTypography.bodyBold.copyWith(fontSize: 14)),
                    const SizedBox(height: 2),
                    Text(
                      '${_d(r.date)} · $catName${catIsNew ? ' (new)' : ''}${r.account != null ? ' · ${r.account}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption.copyWith(color: AppColors.textMuted, fontSize: 11),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                      child: Text(badge, style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w700)),
                    ),
                    if (r.match != null && r.dup != DupStatus.newItem)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          'Matches: ${r.match!.payee} on ${_d(r.match!.date)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption.copyWith(fontSize: 10, color: AppColors.textMuted),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${r.isIncome ? '+' : '−'}${Formatters.currency(r.amount)}',
                style: TextStyle(fontWeight: FontWeight.w700, color: r.isIncome ? AppColors.emerald : AppColors.textPrimary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
