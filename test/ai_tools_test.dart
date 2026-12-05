import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:expense_tracker/core/ai/finance_tools.dart';
import 'package:expense_tracker/core/ai/statement_import.dart';
import 'package:expense_tracker/providers/app_provider.dart';

final _dir = Directory.systemTemp.createTempSync('ai_tools_test').path;

class _Paths extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  @override
  Future<String?> getApplicationSupportPath() async => _dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => _dir;
}

void main() {
  late AppProvider p;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    PathProviderPlatform.instance = _Paths();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    p = AppProvider();
    await p.init();
    await p.clearAllData();
    await p.addAccount(name: 'Cash Wallet', type: 'cash', balance: 5000, colorValue: 0, iconCode: 0);
    await p.addAccount(name: 'Cashback Card', type: 'credit', balance: 0, colorValue: 0, iconCode: 0);
    await p.addAccount(name: 'HDFC Savings', type: 'savings', balance: 20000, colorValue: 0, iconCode: 0);
    await p.addCategory(groupName: 'Lifestyle', name: 'Dining Out', budgeted: 3000, colorValue: 0, iconCode: 0);
    await p.addCategory(groupName: 'Essentials', name: 'Groceries', budgeted: 6000, colorValue: 0, iconCode: 0);
  });

  test('name matching never guesses between similar names', () {
    expect(findAccount(p, 'hdfc')?.name, 'HDFC Savings');
    expect(findAccount(p, 'cash wallet')?.name, 'Cash Wallet');
    // "cash" starts both "Cash Wallet" and "Cashback Card": ambiguous, so no match.
    expect(findAccount(p, 'cash'), isNull);
    expect(findCategory(p, 'dining')?.name, 'Dining Out');
    expect(findCategory(p, 'Fuel'), isNull);
  });

  test('proposals change nothing until applied, then create new envelope/account', () async {
    final pr = Proposal(id: '1', type: 'add_transactions', args: {
      'items': [
        {'payee': 'Shell', 'amount': 1200, 'type': 'expense', 'account': 'ICICI Card', 'category': 'Fuel', 'date': '2026-12-01'},
        {'payee': 'Swiggy', 'amount': 450, 'type': 'expense', 'account': 'HDFC Savings', 'category': 'dining'},
      ],
    });
    expect(validateProposal(p, pr.type, pr.args), isNull);
    final lines = describeProposal(p, pr);
    expect(lines.any((l) => l.contains('New account "ICICI Card"')), isTrue);
    expect(lines.any((l) => l.contains('New envelope "Fuel"')), isTrue);
    expect(p.transactions, isEmpty); // nothing written yet

    await applyProposal(p, pr);
    expect(p.transactions.length, 2);
    expect(findAccount(p, 'ICICI Card'), isNotNull);
    final fuel = findCategory(p, 'Fuel')!;
    expect(p.transactions.firstWhere((t) => t.payee == 'Shell').categoryId, fuel.id);
    expect(findAccount(p, 'HDFC Savings')!.balance, 20000 - 450);
    expect(p.transactions.firstWhere((t) => t.payee == 'Swiggy').categoryId, findCategory(p, 'Dining Out')!.id);
  });

  test('validation rejects unknown ids and accounts', () {
    expect(validateProposal(p, 'delete_transaction', {'id': 'nope'}), isNotNull);
    expect(validateProposal(p, 'transfer', {'from_account': 'Cash Wallet', 'to_account': 'Nowhere', 'amount': 10}), isNotNull);
  });

  test('statement rows: duplicates detected and unticked, import creates what is needed', () async {
    final acc = findAccount(p, 'HDFC Savings')!.id;
    await p.addTransaction(payee: 'AMAZON PAY INDIA', amount: 999, accountId: acc, isIncome: false, date: DateTime(2026, 11, 20));

    final rows = [
      ImportRow(date: DateTime(2026, 11, 20), payee: 'Amazon Pay', amount: 999, isIncome: false, category: 'Shopping', account: 'HDFC Savings'),
      ImportRow(date: DateTime(2026, 11, 22), payee: 'Big Basket', amount: 999, isIncome: false, category: 'Groceries', account: 'HDFC Savings'),
      ImportRow(date: DateTime(2026, 11, 25), payee: 'Salary', amount: 50000, isIncome: true, account: 'HDFC Savings'),
    ];
    checkDuplicates(p, rows);
    expect(rows[0].dup, DupStatus.duplicate);
    expect(rows[0].selected, isFalse);
    expect(rows[1].dup, DupStatus.possible);
    expect(rows[1].selected, isFalse);
    expect(rows[2].dup, DupStatus.newItem);
    expect(rows[2].selected, isTrue);

    rows[1].selected = true; // user decides it's real
    final before = p.transactions.length;
    final summary = await importRows(p, rows);
    expect(p.transactions.length, before + 2);
    expect(summary, contains('Imported 2'));
    expect(findAccount(p, 'HDFC Savings')!.balance, 20000 - 999 - 999 + 50000);
  });

  test('CSV attachment is read on the device', () {
    final a = attachmentFromFile('stmt.csv', Uint8List.fromList(utf8.encode('Date,Desc,Amount\n01/11/2026,Swiggy,450')));
    expect(a.isText, isTrue);
    expect(a.extractedText, contains('Swiggy'));
    expect(() => attachmentFromFile('old.xls', Uint8List(0)), throwsA(anything));
  });
}
