import 'dart:convert';
import 'dart:typed_data';
import 'package:excel/excel.dart';
import '../../data/models/transaction_model.dart';
import '../../providers/app_provider.dart';
import 'ai_models.dart';
import 'finance_tools.dart';
import 'llm_client.dart';

/// Turns a picked file into something a model can read.
/// Spreadsheets/CSV are converted to text on the phone; photos/PDFs go as-is.
AiAttachment attachmentFromFile(String name, Uint8List bytes) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  switch (ext) {
    case 'jpg':
    case 'jpeg':
      return AiAttachment(name: name, mimeType: 'image/jpeg', bytes: bytes);
    case 'png':
      return AiAttachment(name: name, mimeType: 'image/png', bytes: bytes);
    case 'webp':
      return AiAttachment(name: name, mimeType: 'image/webp', bytes: bytes);
    case 'heic':
    case 'heif':
      return AiAttachment(name: name, mimeType: 'image/heic', bytes: bytes);
    case 'pdf':
      return AiAttachment(name: name, mimeType: 'application/pdf', bytes: bytes);
    case 'xlsx':
      return AiAttachment(name: name, mimeType: 'text/csv', bytes: bytes, extractedText: _xlsxToText(bytes));
    case 'xls':
      throw AiException('Old .xls files can\'t be read. Open it and save as .xlsx or .csv, then upload again.');
    case 'csv':
    case 'txt':
    case 'tsv':
      return AiAttachment(name: name, mimeType: 'text/plain', bytes: bytes, extractedText: utf8.decode(bytes, allowMalformed: true));
    default:
      throw AiException('Unsupported file type ".$ext". Use a photo, PDF, Excel (.xlsx) or CSV.');
  }
}

String _xlsxToText(Uint8List bytes) {
  try {
    final book = Excel.decodeBytes(bytes);
    final out = StringBuffer();
    for (final sheet in book.tables.entries) {
      out.writeln('# Sheet: ${sheet.key}');
      for (final row in sheet.value.rows) {
        final cells = row.map((c) {
          final v = c?.value;
          if (v == null) return '';
          final s = v.toString().replaceAll('\n', ' ');
          return s.contains(',') ? '"${s.replaceAll('"', '""')}"' : s;
        }).toList();
        while (cells.isNotEmpty && cells.last.isEmpty) {
          cells.removeLast();
        }
        if (cells.isNotEmpty) out.writeln(cells.join(','));
      }
    }
    return out.toString();
  } catch (e) {
    throw AiException('Could not read this Excel file. Try saving it as .csv.');
  }
}

/// One row found in a statement, editable on the review screen.
class ImportRow {
  DateTime date;
  String payee;
  double amount;
  bool isIncome;
  String? category; // name; may be new
  String? account; // name; may be new
  bool selected;
  DupStatus dup;
  TransactionModel? match;

  ImportRow({
    required this.date,
    required this.payee,
    required this.amount,
    required this.isIncome,
    this.category,
    this.account,
    this.selected = true,
    this.dup = DupStatus.newItem,
    this.match,
  });
}

class StatementResult {
  final String fileName;
  final String? accountHint;
  final List<ImportRow> rows;
  StatementResult(this.fileName, this.accountHint, this.rows);
}

const _extractInstructions = '''
You read bank/credit-card statements, receipts and spreadsheets and return ONLY JSON:
{"account": "<bank/card name with last 4 digits if shown, or null>",
 "rows": [{"date": "YYYY-MM-DD", "payee": "<clean merchant name>", "amount": <positive number>,
           "type": "expense" | "income", "category": "<envelope name>", "account": "<account name or null>"}]}
Rules:
- One row per transaction. Skip opening/closing balance lines, totals and headers.
- Debits/withdrawals/purchases are "expense"; credits/deposits/refunds/salary are "income".
- amount is always positive. Remove currency symbols and thousands separators.
- Clean payees: "UPI/SWIGGY/12345" -> "Swiggy", "POS AMAZON PAY" -> "Amazon".
- category: pick the best EXISTING envelope from the list given. Only invent a new short name (e.g. "Fuel", "Pharmacy") if none fits. Income rows: category null.
- account: use an EXISTING account name if the statement clearly belongs to it, otherwise the bank/card name from the statement.
- Dates: if the year is missing, use the statement year or the current year. Use DD/MM order for Indian statements.
''';

Map<String, dynamic> _parseJson(String text) {
  var t = text.trim();
  final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(t);
  if (fence != null) t = fence.group(1)!.trim();
  final start = t.indexOf('{');
  final end = t.lastIndexOf('}');
  if (start < 0 || end <= start) throw AiException('The AI did not return readable rows. Try again or use another model.');
  try {
    return jsonDecode(t.substring(start, end + 1)) as Map<String, dynamic>;
  } catch (_) {
    throw AiException('The AI returned rows that could not be read (the file may be too long). Try a shorter statement or another model.');
  }
}

/// Splits long text so each request stays small.
List<String> _chunks(String text, {int size = 24000}) {
  if (text.length <= size) return [text];
  final lines = text.split('\n');
  final header = lines.take(3).join('\n');
  final out = <String>[];
  final buf = StringBuffer();
  for (final l in lines) {
    if (buf.length + l.length > size && buf.isNotEmpty) {
      out.add(buf.toString());
      buf
        ..clear()
        ..writeln(header);
    }
    buf.writeln(l);
  }
  if (buf.isNotEmpty) out.add(buf.toString());
  return out;
}

/// Reads a statement with the AI and compares every row with the ledger.
/// Nothing is saved here.
Future<StatementResult> extractStatement({
  required LlmClient client,
  required String model,
  required AppProvider provider,
  required AiAttachment file,
  String userNote = '',
  void Function(String)? onProgress,
}) async {
  final context = 'Today: ${DateTime.now().toIso8601String().substring(0, 10)}\n'
      'Existing envelopes: ${provider.categories.map((c) => c.name).join(', ')}\n'
      'Existing accounts: ${provider.accounts.map((a) => '${a.name} (${a.type})').join(', ')}\n'
      '${userNote.isNotEmpty ? 'User note: $userNote\n' : ''}';

  final parts = file.isText ? _chunks(file.extractedText!) : [''];
  String? accountHint;
  final rows = <ImportRow>[];

  for (var i = 0; i < parts.length; i++) {
    onProgress?.call(parts.length > 1 ? 'Reading part ${i + 1} of ${parts.length}...' : 'Reading ${file.name}...');
    final attachment = file.isText
        ? AiAttachment(name: file.name, mimeType: file.mimeType, bytes: Uint8List(0), extractedText: parts[i])
        : file;
    final reply = await client.send(
      model: model,
      system: _extractInstructions,
      turns: [AiTurn.user('$context\nExtract every transaction from this file as JSON.', attachments: [attachment])],
      jsonOutput: true,
      maxTokens: 16000,
    );
    final j = _parseJson(reply.text);
    accountHint ??= j['account'] as String?;
    for (final r in (j['rows'] as List? ?? const [])) {
      if (r is! Map) continue;
      final amount = (r['amount'] is num) ? (r['amount'] as num).toDouble() : double.tryParse('${r['amount']}'.replaceAll(RegExp(r'[^0-9.]'), ''));
      final date = DateTime.tryParse('${r['date']}');
      if (amount == null || amount <= 0 || date == null) continue;
      final isIncome = r['type'] == 'income';
      rows.add(ImportRow(
        date: date,
        payee: '${r['payee'] ?? 'Transaction'}'.trim(),
        amount: amount.abs(),
        isIncome: isIncome,
        category: isIncome ? null : (r['category'] as String?)?.trim(),
        account: ((r['account'] as String?) ?? accountHint)?.trim(),
      ));
    }
  }

  if (rows.isEmpty) throw AiException('No transactions found in ${file.name}.');
  checkDuplicates(provider, rows);
  return StatementResult(file.name, accountHint, rows);
}

/// Marks each row as new / possible duplicate / duplicate. Duplicates start unticked.
void checkDuplicates(AppProvider provider, List<ImportRow> rows) {
  for (final r in rows) {
    final accId = findAccount(provider, r.account)?.id;
    final d = findDuplicate(provider, amount: r.amount, isIncome: r.isIncome, date: r.date, payee: r.payee, accountId: accId);
    r.dup = d.status;
    r.match = d.match;
    r.selected = d.status == DupStatus.newItem;
  }
}

/// Saves the ticked rows: creates any new accounts/envelopes first, then
/// inserts all transactions in one batch.
Future<String> importRows(AppProvider p, List<ImportRow> rows) async {
  final chosen = rows.where((r) => r.selected).toList();
  final accIds = <String, String>{};
  final catIds = <String, String?>{};
  final createdAcc = <String>[];
  final createdCat = <String>[];
  for (final r in chosen) {
    final ak = r.account ?? '';
    if (!accIds.containsKey(ak)) {
      if (findAccount(p, r.account) == null && ak.isNotEmpty) createdAcc.add(ak);
      accIds[ak] = await ensureAccount(p, r.account);
    }
    if (!r.isIncome) {
      final ck = r.category ?? '';
      if (!catIds.containsKey(ck)) {
        if (findCategory(p, r.category) == null && ck.isNotEmpty) createdCat.add(ck);
        catIds[ck] = await ensureCategory(p, r.category);
      }
    }
  }
  await p.addTransactionsBatch([
    for (final r in chosen)
      TransactionModel(
        id: '',
        date: r.date,
        payee: r.payee,
        amount: r.amount,
        accountId: accIds[r.account ?? '']!,
        categoryId: r.isIncome ? null : catIds[r.category ?? ''],
        notes: 'Imported from statement',
        isIncome: r.isIncome,
      ),
  ]);
  return [
    'Imported ${chosen.length} transaction${chosen.length == 1 ? '' : 's'}',
    if (createdAcc.isNotEmpty) 'new account${createdAcc.length > 1 ? 's' : ''}: ${createdAcc.join(', ')}',
    if (createdCat.isNotEmpty) 'new envelope${createdCat.length > 1 ? 's' : ''}: ${createdCat.join(', ')}',
  ].join(' · ');
}
