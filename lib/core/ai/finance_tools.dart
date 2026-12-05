import 'dart:convert';
import 'package:flutter/material.dart';
import '../../data/models/account_model.dart';
import '../../data/models/category_model.dart';
import '../../data/models/transaction_model.dart';
import '../../providers/app_provider.dart';
import '../utils/category_style.dart';
import '../utils/formatters.dart';
import 'ai_models.dart';

// ---------------------------------------------------------------- name matching

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

/// Exact → starts-with → contains (only if exactly one match). Never guesses.
T? matchByName<T>(Iterable<T> items, String Function(T) name, String? query) {
  if (query == null || query.trim().isEmpty) return null;
  final q = _norm(query);
  final list = items.toList();
  for (final i in list) {
    if (_norm(name(i)) == q) return i;
  }
  final starts = list.where((i) => _norm(name(i)).startsWith(q) || q.startsWith(_norm(name(i)))).toList();
  if (starts.length == 1) return starts.first;
  final contains = list.where((i) => _norm(name(i)).contains(q)).toList();
  if (contains.length == 1) return contains.first;
  return null;
}

AccountModel? findAccount(AppProvider p, String? name) => matchByName(p.accounts, (a) => a.name, name);
CategoryModel? findCategory(AppProvider p, String? name) => matchByName(p.categories, (c) => c.name, name);

double? _num(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(RegExp(r'[^0-9.\-]'), ''));
  return null;
}

DateTime? _date(dynamic v) {
  if (v is! String || v.isEmpty) return null;
  return DateTime.tryParse(v);
}

String _d(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

bool isTransferTx(TransactionModel tx) =>
    tx.categoryId == null &&
    (tx.payee.startsWith('Transfer to:') || tx.payee.startsWith('Transfer from:') || tx.payee.startsWith('Market Value Adjustment'));

// ---------------------------------------------------------------- duplicates

enum DupStatus { newItem, possible, duplicate }

double _payeeSimilarity(String a, String b) {
  final ta = _norm(a).split(' ').where((w) => w.length > 2).toSet();
  final tb = _norm(b).split(' ').where((w) => w.length > 2).toSet();
  if (ta.isEmpty || tb.isEmpty) return 0;
  return ta.intersection(tb).length / (ta.length < tb.length ? ta.length : tb.length);
}

/// Compares a statement/chat row with the ledger.
/// duplicate: same amount, same type, same day ±1, similar payee (or same account).
/// possible: same amount and type within ±3 days.
({DupStatus status, TransactionModel? match}) findDuplicate(
  AppProvider p, {
  required double amount,
  required bool isIncome,
  required DateTime date,
  required String payee,
  String? accountId,
  Iterable<TransactionModel> extra = const [],
}) {
  TransactionModel? possible;
  for (final tx in [...p.transactions, ...extra]) {
    if (tx.isIncome != isIncome) continue;
    if ((tx.amount - amount).abs() > 0.99) continue;
    final days = tx.date.difference(date).inHours.abs() / 24.0;
    if (days > 3.5) continue;
    final sameAccount = accountId != null && tx.accountId == accountId;
    final similar = _payeeSimilarity(tx.payee, payee) >= 0.5;
    if (days <= 1.5 && (similar || sameAccount)) return (status: DupStatus.duplicate, match: tx);
    possible ??= tx;
  }
  return possible != null ? (status: DupStatus.possible, match: possible) : (status: DupStatus.newItem, match: null);
}

// ---------------------------------------------------------------- proposals

enum ProposalStatus { pending, confirmed, cancelled, failed }

/// A change the AI wants to make. Nothing is written until the user confirms.
class Proposal {
  final String id;
  final String type;
  final Map<String, dynamic> args;
  ProposalStatus status;
  String? resultNote;

  Proposal({required this.id, required this.type, required this.args, this.status = ProposalStatus.pending, this.resultNote});

  Map<String, dynamic> toJson() => {'id': id, 'type': type, 'args': args, 'status': status.name, 'note': resultNote};

  factory Proposal.fromJson(Map<String, dynamic> j) => Proposal(
        id: j['id'] as String,
        type: j['type'] as String,
        args: Map<String, dynamic>.from(j['args'] as Map),
        status: ProposalStatus.values.byName(j['status'] as String),
        resultNote: j['note'] as String?,
      );

  String get title => switch (type) {
        'add_transactions' => (args['items'] as List).length == 1 ? 'Add transaction' : 'Add ${(args['items'] as List).length} transactions',
        'edit_transaction' => 'Edit transaction',
        'delete_transaction' => 'Delete transaction',
        'transfer' => 'Transfer money',
        'create_envelope' => 'Create envelope',
        'update_envelope' => 'Update envelope',
        'create_account' => 'Create account',
        'set_account_balance' => 'Update account balance',
        'add_schedule' => 'Add recurring bill',
        _ => type,
      };
}

// ---------------------------------------------------------------- tool specs

Map<String, dynamic> _obj(Map<String, dynamic> props, [List<String> required = const []]) =>
    {'type': 'object', 'properties': props, if (required.isNotEmpty) 'required': required};
Map<String, dynamic> _s(String d) => {'type': 'string', 'description': d};
Map<String, dynamic> _n(String d) => {'type': 'number', 'description': d};

final _txItem = _obj({
  'payee': _s('Merchant / person / description'),
  'amount': _n('Positive amount'),
  'type': {'type': 'string', 'enum': ['expense', 'income'], 'description': 'expense or income'},
  'date': _s('YYYY-MM-DD; omit for today'),
  'account': _s('Account name. Use an existing one if it fits; a new name creates a new account after the user agrees.'),
  'category': _s('Envelope name for expenses. Use an existing one if it fits; a new name creates a new envelope after the user agrees.'),
  'notes': _s('Optional notes'),
}, ['payee', 'amount', 'type']);

/// Tools available to the chat model.
final List<AiToolSpec> financeTools = [
  AiToolSpec('get_overview', 'Balances of every account, net worth, this month\'s income/spending, and every envelope with budget/spent/left. Call this before answering questions about money.', _obj({})),
  AiToolSpec(
    'search_transactions',
    'Find transactions. Returns ids needed to edit or delete.',
    _obj({
      'text': _s('Text to match in payee or notes'),
      'category': _s('Envelope name'),
      'account': _s('Account name'),
      'from': _s('Start date YYYY-MM-DD'),
      'to': _s('End date YYYY-MM-DD'),
      'type': {'type': 'string', 'enum': ['expense', 'income', 'any']},
      'limit': {'type': 'integer', 'description': 'Max rows, default 25'},
    }),
  ),
  AiToolSpec(
    'spending_breakdown',
    'Totals of spending grouped by category, payee, account or month for a date range.',
    _obj({
      'from': _s('Start date YYYY-MM-DD (default: start of current month)'),
      'to': _s('End date YYYY-MM-DD (default: today)'),
      'group_by': {'type': 'string', 'enum': ['category', 'payee', 'account', 'month']},
    }),
  ),
  AiToolSpec('list_schedules', 'Upcoming recurring bills and income.', _obj({})),
  AiToolSpec(
    'show_chart',
    'Show a chart in the chat.',
    _obj({'kind': {'type': 'string', 'enum': ['cashflow', 'spending', 'envelopes', 'investments']}}, ['kind']),
  ),
  // ---- changes (shown to the user as a card to confirm)
  AiToolSpec('add_transactions', 'Propose adding one or more transactions. The user reviews and confirms.', _obj({'items': {'type': 'array', 'items': _txItem}}, ['items'])),
  AiToolSpec(
    'edit_transaction',
    'Propose changing a transaction (get its id from search_transactions).',
    _obj({
      'id': _s('Transaction id'),
      'payee': _s('New payee'),
      'amount': _n('New amount'),
      'date': _s('New date YYYY-MM-DD'),
      'account': _s('New account name'),
      'category': _s('New envelope name'),
      'notes': _s('New notes'),
    }, ['id']),
  ),
  AiToolSpec('delete_transaction', 'Propose deleting a transaction by id.', _obj({'id': _s('Transaction id')}, ['id'])),
  AiToolSpec(
    'transfer',
    'Propose moving money between two of the user\'s accounts.',
    _obj({'from_account': _s('Source'), 'to_account': _s('Destination'), 'amount': _n('Amount'), 'date': _s('YYYY-MM-DD'), 'notes': _s('Notes')},
        ['from_account', 'to_account', 'amount']),
  ),
  AiToolSpec(
    'create_envelope',
    'Propose a new budget envelope (category).',
    _obj({'name': _s('Envelope name'), 'group': _s('Group, e.g. Essentials, Lifestyle, Savings & Goals'), 'monthly_budget': _n('Monthly budget')}, ['name']),
  ),
  AiToolSpec(
    'update_envelope',
    'Propose changing an envelope\'s budget, name or group.',
    _obj({'name': _s('Current envelope name'), 'new_name': _s('New name'), 'monthly_budget': _n('New monthly budget'), 'group': _s('New group')}, ['name']),
  ),
  AiToolSpec(
    'create_account',
    'Propose a new account.',
    _obj({
      'name': _s('Account name, e.g. HDFC Savings'),
      'type': {'type': 'string', 'enum': ['checking', 'savings', 'credit', 'cash', 'investment']},
      'opening_balance': _n('Starting balance'),
    }, ['name', 'type']),
  ),
  AiToolSpec(
    'set_account_balance',
    'Propose setting an account to its real current balance (adds an adjustment entry).',
    _obj({'account': _s('Account name'), 'balance': _n('New balance'), 'notes': _s('Reason')}, ['account', 'balance']),
  ),
  AiToolSpec(
    'add_schedule',
    'Propose a recurring bill or income.',
    _obj({
      'name': _s('Name, e.g. Netflix'),
      'amount': _n('Amount'),
      'type': {'type': 'string', 'enum': ['expense', 'income']},
      'frequency': {'type': 'string', 'enum': ['weekly', 'bi-weekly', 'monthly', 'yearly']},
      'next_date': _s('Next due date YYYY-MM-DD'),
      'account': _s('Account name'),
      'category': _s('Envelope name'),
    }, ['name', 'amount', 'next_date']),
  ),
];

const _writeTools = {
  'add_transactions', 'edit_transaction', 'delete_transaction', 'transfer', 'create_envelope',
  'update_envelope', 'create_account', 'set_account_balance', 'add_schedule',
};

bool isWriteTool(String name) => _writeTools.contains(name);

// ---------------------------------------------------------------- read tools

String runReadTool(AppProvider p, String name, Map<String, dynamic> a) {
  final sym = p.currencySymbol;
  switch (name) {
    case 'get_overview':
      return jsonEncode({
        'currency': sym,
        'today': _d(DateTime.now()),
        'liquid_cash': p.liquidNetWorth,
        'investments': p.totalInvestments,
        'net_worth': p.totalNetWorth,
        'selected_month': '${p.selectedMonth.year}-${p.selectedMonth.month.toString().padLeft(2, '0')}',
        'month_income': p.monthlyInflow,
        'month_spending': p.monthlyOutflow,
        'available_to_budget': p.availableToBudget,
        'accounts': [for (final x in p.accounts) {'name': x.name, 'type': x.type, 'balance': x.balance}],
        'envelopes': [
          for (final c in p.categories) {'name': c.name, 'group': c.groupName, 'budget': c.budgeted, 'spent': c.spent, 'left': c.remaining},
        ],
      });

    case 'search_transactions':
      final text = (a['text'] as String?)?.toLowerCase();
      final cat = findCategory(p, a['category'] as String?);
      final acc = findAccount(p, a['account'] as String?);
      final from = _date(a['from']);
      final to = _date(a['to']);
      final type = a['type'] as String? ?? 'any';
      final limit = (_num(a['limit']) ?? 25).toInt().clamp(1, 100);
      final rows = p.transactions.where((t) {
        if (text != null && text.isNotEmpty && !t.payee.toLowerCase().contains(text) && !(t.notes?.toLowerCase().contains(text) ?? false)) return false;
        if (a['category'] != null && t.categoryId != cat?.id) return false;
        if (a['account'] != null && t.accountId != acc?.id) return false;
        if (from != null && t.date.isBefore(from)) return false;
        if (to != null && t.date.isAfter(to.add(const Duration(days: 1)))) return false;
        if (type == 'expense' && t.isIncome) return false;
        if (type == 'income' && !t.isIncome) return false;
        return true;
      }).take(limit);
      return jsonEncode([
        for (final t in rows)
          {
            'id': t.id,
            'date': _d(t.date),
            'payee': t.payee,
            'amount': t.amount,
            'type': t.isIncome ? 'income' : 'expense',
            'account': p.getAccountById(t.accountId)?.name,
            'category': p.getCategoryById(t.categoryId)?.name,
            if (t.notes != null && t.notes!.isNotEmpty) 'notes': t.notes,
          },
      ]);

    case 'spending_breakdown':
      final now = DateTime.now();
      final from = _date(a['from']) ?? DateTime(now.year, now.month, 1);
      final to = (_date(a['to']) ?? now).add(const Duration(days: 1));
      final by = a['group_by'] as String? ?? 'category';
      final totals = <String, double>{};
      var total = 0.0;
      for (final t in p.transactions) {
        if (t.isIncome || isTransferTx(t) || t.date.isBefore(from) || !t.date.isBefore(to)) continue;
        final key = switch (by) {
          'payee' => t.payee,
          'account' => p.getAccountById(t.accountId)?.name ?? 'Unknown',
          'month' => '${t.date.year}-${t.date.month.toString().padLeft(2, '0')}',
          _ => p.getCategoryById(t.categoryId)?.name ?? 'Uncategorized',
        };
        totals[key] = (totals[key] ?? 0) + t.amount;
        total += t.amount;
      }
      final sorted = totals.entries.toList()..sort((x, y) => y.value.compareTo(x.value));
      return jsonEncode({
        'from': _d(from),
        'to': _d(to.subtract(const Duration(days: 1))),
        'total_spent': total,
        'groups': [for (final e in sorted.take(30)) {'name': e.key, 'amount': e.value}],
      });

    case 'list_schedules':
      return jsonEncode([
        for (final s in p.schedules)
          {
            'name': s.name,
            'amount': s.amount,
            'type': s.isIncome ? 'income' : 'expense',
            'frequency': s.frequency,
            'next_date': _d(s.nextDate),
            'account': p.getAccountById(s.accountId)?.name,
            'category': p.getCategoryById(s.categoryId)?.name,
          },
      ]);
  }
  return jsonEncode({'error': 'unknown tool $name'});
}

/// Checks a proposal before showing it; returns an error the model can fix, or null.
String? validateProposal(AppProvider p, String type, Map<String, dynamic> a) {
  switch (type) {
    case 'add_transactions':
      final items = a['items'];
      if (items is! List || items.isEmpty) return 'items is empty';
      for (final i in items) {
        if (_num((i as Map)['amount']) == null || _num(i['amount'])! <= 0) return 'each item needs a positive amount';
      }
    case 'edit_transaction':
    case 'delete_transaction':
      if (!p.transactions.any((t) => t.id == a['id'])) return 'No transaction with id ${a['id']}. Use search_transactions first.';
    case 'transfer':
      if (findAccount(p, a['from_account'] as String?) == null) return 'Unknown account "${a['from_account']}". Accounts: ${p.accounts.map((x) => x.name).join(', ')}';
      if (findAccount(p, a['to_account'] as String?) == null) return 'Unknown account "${a['to_account']}". Accounts: ${p.accounts.map((x) => x.name).join(', ')}';
      if ((_num(a['amount']) ?? 0) <= 0) return 'amount must be positive';
    case 'update_envelope':
      if (findCategory(p, a['name'] as String?) == null) return 'Unknown envelope "${a['name']}". Envelopes: ${p.categories.map((c) => c.name).join(', ')}';
    case 'set_account_balance':
      if (findAccount(p, a['account'] as String?) == null) return 'Unknown account "${a['account']}". Accounts: ${p.accounts.map((x) => x.name).join(', ')}';
  }
  return null;
}

/// Plain-language lines describing what a proposal will do (for the card).
List<String> describeProposal(AppProvider p, Proposal pr) {
  final a = pr.args;
  String m(dynamic v) => Formatters.currency(_num(v) ?? 0);
  switch (pr.type) {
    case 'add_transactions':
      final lines = <String>[];
      final newAccounts = <String>{};
      final newCats = <String>{};
      for (final raw in (a['items'] as List)) {
        final i = Map<String, dynamic>.from(raw as Map);
        final isIncome = i['type'] == 'income';
        final acc = i['account'] as String?;
        final cat = i['category'] as String?;
        if (acc != null && acc.isNotEmpty && findAccount(p, acc) == null) newAccounts.add(acc);
        if (!isIncome && cat != null && cat.isNotEmpty && findCategory(p, cat) == null) newCats.add(cat);
        final date = _date(i['date']) ?? DateTime.now();
        final dup = findDuplicate(p, amount: _num(i['amount']) ?? 0, isIncome: isIncome, date: date, payee: i['payee']?.toString() ?? '');
        final dupTag = dup.status == DupStatus.duplicate
            ? '  ⚠ already in ledger'
            : dup.status == DupStatus.possible
                ? '  ⚠ similar entry exists'
                : '';
        lines.add('${isIncome ? '+' : '−'}${m(i['amount'])}  ${i['payee']}  · ${Formatters.shortDate(date)}'
            '${acc != null ? ' · ${findAccount(p, acc)?.name ?? acc}' : ''}'
            '${!isIncome && cat != null ? ' · ${findCategory(p, cat)?.name ?? cat}' : ''}$dupTag');
      }
      for (final n in newAccounts) {
        lines.add('➕ New account "$n" will be created');
      }
      for (final n in newCats) {
        lines.add('➕ New envelope "$n" will be created');
      }
      return lines;
    case 'edit_transaction':
      final tx = p.transactions.where((t) => t.id == a['id']).firstOrNull;
      if (tx == null) return ['Transaction not found'];
      return [
        'Was: ${tx.payee} · ${m(tx.amount)} · ${Formatters.shortDate(tx.date)} · ${p.getCategoryById(tx.categoryId)?.name ?? 'Uncategorized'}',
        if (a['payee'] != null) 'Payee → ${a['payee']}',
        if (a['amount'] != null) 'Amount → ${m(a['amount'])}',
        if (a['date'] != null) 'Date → ${a['date']}',
        if (a['account'] != null) 'Account → ${findAccount(p, a['account'])?.name ?? '${a['account']} (new)'}',
        if (a['category'] != null) 'Envelope → ${findCategory(p, a['category'])?.name ?? '${a['category']} (new)'}',
        if (a['notes'] != null) 'Notes → ${a['notes']}',
      ];
    case 'delete_transaction':
      final tx = p.transactions.where((t) => t.id == a['id']).firstOrNull;
      return tx == null ? ['Transaction not found'] : ['${tx.payee} · ${m(tx.amount)} · ${Formatters.shortDate(tx.date)}', 'This removes it from the ledger and restores the account balance.'];
    case 'transfer':
      return ['${m(a['amount'])} from ${findAccount(p, a['from_account'])?.name} → ${findAccount(p, a['to_account'])?.name}'];
    case 'create_envelope':
      final existing = findCategory(p, a['name'] as String?);
      return [
        '${a['name']} · ${a['group'] ?? 'Other'} · ${m(a['monthly_budget'] ?? 0)}/month',
        if (existing != null) '⚠ An envelope "${existing.name}" already exists',
      ];
    case 'update_envelope':
      final c = findCategory(p, a['name'] as String?);
      return [
        c?.name ?? '${a['name']}',
        if (a['new_name'] != null) 'Name → ${a['new_name']}',
        if (a['monthly_budget'] != null) 'Budget ${m(c?.budgeted)} → ${m(a['monthly_budget'])}',
        if (a['group'] != null) 'Group → ${a['group']}',
      ];
    case 'create_account':
      final existing = findAccount(p, a['name'] as String?);
      return [
        '${a['name']} · ${a['type'] ?? 'checking'} · opening ${m(a['opening_balance'] ?? 0)}',
        if (existing != null) '⚠ An account "${existing.name}" already exists',
      ];
    case 'set_account_balance':
      final acc = findAccount(p, a['account'] as String?);
      return ['${acc?.name}: ${m(acc?.balance)} → ${m(a['balance'])}'];
    case 'add_schedule':
      return ['${a['name']} · ${m(a['amount'])} · ${a['frequency'] ?? 'monthly'} · next ${a['next_date']}'];
  }
  return [];
}

// ---------------------------------------------------------------- applying proposals

String _accountType(String name) {
  final n = name.toLowerCase();
  if (n.contains('credit') || n.contains('card')) return 'credit';
  if (n.contains('cash') || n.contains('wallet')) return 'cash';
  if (n.contains('saving')) return 'savings';
  if (n.contains('zerodha') || n.contains('groww') || n.contains('demat') || n.contains('invest') || n.contains('mutual')) return 'investment';
  return 'checking';
}

Future<String> ensureAccount(AppProvider p, String? name, {String? type}) async {
  final found = findAccount(p, name);
  if (found != null) return found.id;
  if (name == null || name.trim().isEmpty) {
    if (p.accounts.isNotEmpty) return p.accounts.first.id;
    name = 'Cash';
  }
  final t = type ?? _accountType(name);
  return p.addAccount(
    name: name.trim(),
    type: t,
    balance: 0,
    colorValue: t == 'investment' ? Colors.purple.toARGB32() : CategoryStyle.colorForName(name).toARGB32(),
    iconCode: switch (t) {
      'credit' => Icons.credit_card.codePoint,
      'cash' => Icons.account_balance_wallet.codePoint,
      'investment' => Icons.trending_up.codePoint,
      _ => Icons.account_balance.codePoint,
    },
  );
}

Future<String?> ensureCategory(AppProvider p, String? name, {String group = 'Other', double budget = 0}) async {
  if (name == null || name.trim().isEmpty) return null;
  final found = findCategory(p, name);
  if (found != null) return found.id;
  return p.addCategory(
    groupName: group,
    name: name.trim(),
    budgeted: budget,
    colorValue: CategoryStyle.colorForName(name).toARGB32(),
    iconCode: CategoryStyle.iconForName(name).codePoint,
  );
}

/// Applies a confirmed proposal through the same provider methods the manual UI uses.
Future<String> applyProposal(AppProvider p, Proposal pr) async {
  final a = pr.args;
  switch (pr.type) {
    case 'add_transactions':
      final drafts = <TransactionModel>[];
      for (final raw in (a['items'] as List)) {
        final i = Map<String, dynamic>.from(raw as Map);
        final isIncome = i['type'] == 'income';
        final accId = await ensureAccount(p, i['account'] as String?);
        final catId = isIncome ? null : await ensureCategory(p, i['category'] as String?);
        drafts.add(TransactionModel(
          id: '',
          date: _date(i['date']) ?? DateTime.now(),
          payee: (i['payee'] ?? 'Transaction').toString(),
          amount: _num(i['amount'])!.abs(),
          accountId: accId,
          categoryId: catId,
          notes: i['notes']?.toString(),
          isIncome: isIncome,
        ));
      }
      await p.addTransactionsBatch(drafts);
      return 'Added ${drafts.length} transaction${drafts.length == 1 ? '' : 's'}.';

    case 'edit_transaction':
      final tx = p.transactions.firstWhere((t) => t.id == a['id']);
      final accId = a['account'] != null ? await ensureAccount(p, a['account'] as String) : tx.accountId;
      final catId = a['category'] != null ? await ensureCategory(p, a['category'] as String) : tx.categoryId;
      await p.updateTransaction(
        oldTx: tx,
        payee: a['payee']?.toString() ?? tx.payee,
        amount: _num(a['amount']) ?? tx.amount,
        accountId: accId,
        categoryId: tx.isIncome ? null : catId,
        notes: a['notes']?.toString() ?? tx.notes,
        isIncome: tx.isIncome,
        date: _date(a['date']) ?? tx.date,
      );
      return 'Updated "${a['payee'] ?? tx.payee}".';

    case 'delete_transaction':
      final tx = p.transactions.firstWhere((t) => t.id == a['id']);
      await p.deleteTransaction(tx);
      return 'Deleted "${tx.payee}".';

    case 'transfer':
      await p.transferBetweenAccounts(
        fromAccountId: findAccount(p, a['from_account'] as String)!.id,
        toAccountId: findAccount(p, a['to_account'] as String)!.id,
        amount: _num(a['amount'])!,
        notes: a['notes']?.toString(),
        date: _date(a['date']),
      );
      return 'Transfer done.';

    case 'create_envelope':
      await ensureCategory(p, a['name'] as String, group: (a['group'] as String?) ?? 'Other', budget: _num(a['monthly_budget']) ?? 0);
      return 'Envelope "${a['name']}" ready.';

    case 'update_envelope':
      final c = findCategory(p, a['name'] as String)!;
      await p.updateCategory(c.copyWith(
        name: a['new_name']?.toString(),
        budgeted: _num(a['monthly_budget']),
        groupName: a['group']?.toString(),
      ));
      return 'Envelope "${a['new_name'] ?? c.name}" updated.';

    case 'create_account':
      final existing = findAccount(p, a['name'] as String);
      if (existing != null) return 'Account "${existing.name}" already exists, nothing created.';
      final t = (a['type'] as String?) ?? _accountType(a['name'] as String);
      await p.addAccount(
        name: (a['name'] as String).trim(),
        type: t,
        balance: _num(a['opening_balance']) ?? 0,
        colorValue: t == 'investment' ? Colors.purple.toARGB32() : CategoryStyle.colorForName(a['name'] as String).toARGB32(),
        iconCode: t == 'investment' ? Icons.trending_up.codePoint : Icons.account_balance.codePoint,
      );
      return 'Account "${a['name']}" created.';

    case 'set_account_balance':
      final acc = findAccount(p, a['account'] as String)!;
      await p.updateAccountBalance(acc.id, _num(a['balance'])!, notes: a['notes']?.toString());
      return '${acc.name} balance updated.';

    case 'add_schedule':
      final isIncome = a['type'] == 'income';
      await p.addSchedule(
        name: a['name'].toString(),
        amount: _num(a['amount'])!,
        accountId: await ensureAccount(p, a['account'] as String?),
        categoryId: isIncome ? null : await ensureCategory(p, a['category'] as String?),
        nextDate: _date(a['next_date']) ?? DateTime.now(),
        frequency: (a['frequency'] as String?) ?? 'monthly',
        isIncome: isIncome,
      );
      return 'Recurring "${a['name']}" scheduled.';
  }
  throw StateError('Unknown proposal ${pr.type}');
}
