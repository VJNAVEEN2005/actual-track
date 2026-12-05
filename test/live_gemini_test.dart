// Live check of the AI chat against the real Gemini API.
// Skipped unless a key is given:  $env:GEMINI_KEY='...'; flutter test test/live_gemini_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:expense_tracker/core/ai/ai_models.dart';
import 'package:expense_tracker/core/ai/statement_import.dart';
import 'package:expense_tracker/providers/ai_chat_provider.dart';
import 'package:expense_tracker/providers/app_provider.dart';

final _key = Platform.environment['GEMINI_KEY'];
final _dir = Directory.systemTemp.createTempSync('live_gemini').path;

class _Paths extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  @override
  Future<String?> getApplicationSupportPath() async => _dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => _dir;
}

void main() {
  late AppProvider app;
  late AiChatProvider ai;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null; // the test binding blocks real HTTP; this test needs it
    PathProviderPlatform.instance = _Paths();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    FlutterSecureStorage.setMockInitialValues({});
    if (_key == null) return;
    app = AppProvider();
    await app.init();
    await app.clearAllData();
    await app.loadSampleData();
    ai = AiChatProvider()..attach(app);
    await ai.init();
  });

  Future<ChatEntry> ask(String text, {List<AiAttachment> files = const []}) async {
    final sw = Stopwatch()..start();
    await ai.send(text, attachments: files);
    final r = ai.entries.last;
    print('\n>>> $text  (${sw.elapsedMilliseconds} ms, model ${ai.model})\n${r.text}'
        '${r.proposals.isEmpty ? '' : '\n[proposals: ${r.proposals.map((p) => '${p.type} ${jsonEncode(p.args)}').join(' | ')}]'}'
        '${r.charts.isEmpty ? '' : '\n[charts: ${r.charts.join(', ')}]'}');
    expect(r.isError, isFalse, reason: r.text);
    return r;
  }

  test('key connects and lists models', () async {
    final sw = Stopwatch()..start();
    await ai.connectKey(AiProviderId.gemini, _key!);
    print('models (${sw.elapsedMilliseconds} ms): ${ai.modelsFor(AiProviderId.gemini).join(', ')}');
    print('picked: ${ai.model}');
    expect(ai.isConnected(AiProviderId.gemini), isTrue);
    expect(ai.provider, AiProviderId.gemini);
  }, skip: _key == null);

  test('answers a question from real data (busy model falls back)', () async {
    await ai.setModel(AiProviderId.gemini, 'gemini-3.8-flash'); // overloaded at the time of writing
    final r = await ask('How much did I spend this month, and on what most?');
    expect(r.text.trim(), isNotEmpty);
    await ai.setModel(AiProviderId.gemini, AiProviderId.gemini.defaultModel);
  }, skip: _key == null, timeout: const Timeout(Duration(minutes: 2)));

  test('adds a transaction only after confirm', () async {
    final before = app.transactions.length;
    final r = await ask('I spent 450 on Swiggy today from my HDFC account');
    expect(r.proposals, isNotEmpty);
    expect(app.transactions.length, before);
    print('confirm: ${await ai.confirmProposal(r.proposals.first)}');
    expect(app.transactions.length, before + 1);
    expect(app.transactions.any((t) => t.payee.toLowerCase().contains('swiggy') && t.amount == 450), isTrue);
  }, skip: _key == null, timeout: const Timeout(Duration(minutes: 2)));

  test('edits that transaction', () async {
    final r = await ask('Change that Swiggy one to 520');
    expect(r.proposals, isNotEmpty);
    print('confirm: ${await ai.confirmProposal(r.proposals.first)}');
    expect(app.transactions.any((t) => t.payee.toLowerCase().contains('swiggy') && t.amount == 520), isTrue);
  }, skip: _key == null, timeout: const Timeout(Duration(minutes: 2)));

  test('shows a chart', () async {
    final r = await ask('Show my spending by category as a chart');
    expect(r.charts, isNotEmpty);
  }, skip: _key == null, timeout: const Timeout(Duration(minutes: 2)));

  test('reads a statement and saves nothing', () async {
    final before = app.transactions.length;
    const csv = 'Date,Narration,Withdrawal,Deposit\n'
        '02/11/2026,UPI-ZOMATO LTD,385.00,\n'
        '03/11/2026,NEFT SALARY ACME PVT LTD,,65000.00\n'
        '05/11/2026,UPI-INDIAN OIL PETROL,1500.00,\n';
    final f = attachmentFromFile('hdfc_nov.csv', Uint8List.fromList(utf8.encode(csv)));
    final r = await ask('', files: [f]);
    final rows = r.statement!.rows;
    for (final x in rows) {
      print('  ${x.date.toIso8601String().substring(0, 10)} ${x.payee} ${x.isIncome ? '+' : '-'}${x.amount} [${x.category}] ${x.dup.name}');
    }
    expect(rows.length, 3);
    expect(rows.where((x) => x.isIncome).single.amount, 65000);
    expect(app.transactions.length, before);
  }, skip: _key == null, timeout: const Timeout(Duration(minutes: 2)));
}
