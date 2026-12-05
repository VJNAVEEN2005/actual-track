import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:expense_tracker/core/ai/finance_tools.dart';
import 'package:expense_tracker/core/ai/statement_import.dart';
import 'package:expense_tracker/presentation/screens/ai_advisor_screen.dart';
import 'package:expense_tracker/presentation/screens/ai_settings_screen.dart';
import 'package:expense_tracker/presentation/screens/statement_review_screen.dart';
import 'package:expense_tracker/providers/ai_chat_provider.dart';
import 'package:expense_tracker/providers/app_provider.dart';

final _dir = Directory.systemTemp.createTempSync('ai_screens_test').path;

class _Paths extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  @override
  Future<String?> getApplicationSupportPath() async => _dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => _dir;
}

/// Small Android phone.
void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(360, 740);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.resetPhysicalSize);
}

void main() {
  late AppProvider app;
  late AiChatProvider ai;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    // flutter_test blocks HTTP, which makes google_fonts throw. Let the font
    // request go out; under the fake test clock it simply never finishes.
    HttpOverrides.global = null;
    GoogleFonts.config.allowRuntimeFetching = true;
    PathProviderPlatform.instance = _Paths();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Widget wrap(Widget child) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: app),
          ChangeNotifierProvider.value(value: ai),
        ],
        child: MaterialApp(home: child),
      );

  Future<void> setup(WidgetTester t) async {
    await t.runAsync(() async {
      app = AppProvider();
      await app.init();
      await app.clearAllData();
      await app.addAccount(name: 'HDFC Savings', type: 'savings', balance: 20000, colorValue: 0xFF2563EB, iconCode: Icons.account_balance.codePoint);
      await app.addCategory(groupName: 'Lifestyle', name: 'Dining Out', budgeted: 3000, colorValue: 0xFF059669, iconCode: Icons.restaurant_outlined.codePoint);
      ai = AiChatProvider()..attach(app);
      await ai.init();
      await ai.clearChat();
    });
  }

  testWidgets('chat with proposal and statement renders on a small phone', (t) async {
    _phone(t);
    await setup(t);
    ai.entries.addAll([
      ChatEntry(id: 'u1', role: 'user', text: 'I spent 450 on Swiggy and 1200 on petrol from my ICICI card'),
      ChatEntry(id: 'a1', role: 'assistant', text: "Here's what I'll do. Check it and tap **Confirm** to save.", proposals: [
        Proposal(id: 'p1', type: 'add_transactions', args: {
          'items': [
            {'payee': 'Swiggy', 'amount': 450, 'type': 'expense', 'account': 'HDFC Savings', 'category': 'Dining Out'},
            {'payee': 'Indian Oil Petrol Pump Long Merchant Name', 'amount': 1200, 'type': 'expense', 'account': 'ICICI Credit Card', 'category': 'Fuel'},
          ],
        }),
      ], charts: ['spending']),
      ChatEntry(id: 'u2', role: 'user', files: ['hdfc_statement_november_2026.pdf']),
      ChatEntry(id: 'a2', role: 'assistant', text: 'I found **2 transactions**.', statement: StatementResult('hdfc.pdf', null, [
        ImportRow(date: DateTime(2026, 11, 2), payee: 'Amazon', amount: 999, isIncome: false, category: 'Shopping', account: 'HDFC Savings'),
      ])),
    ]);
    await t.pumpWidget(wrap(const AiAdvisorScreen()));
    await t.pump(const Duration(milliseconds: 300));

    final list = find.byType(Scrollable).first;
    await t.scrollUntilVisible(find.text('Add 2 transactions'), -200, scrollable: list);
    expect(find.text('Add 2 transactions'), findsOneWidget);
    expect(find.textContaining('New envelope "Fuel"'), findsOneWidget);
    expect(find.text('Confirm'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Review & import'), 200, scrollable: list);
    expect(find.text('Review & import'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('empty chat and AI settings render on a small phone', (t) async {
    _phone(t);
    await setup(t);
    await t.pumpWidget(wrap(const AiAdvisorScreen()));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Connect an AI'), findsOneWidget);
    expect(t.takeException(), isNull);

    await t.pumpWidget(wrap(const AiSettingsScreen()));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Continue with ChatGPT'), findsOneWidget);
    expect(find.text('Gemini'), findsOneWidget);
    expect(find.text('OpenRouter'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('statement review lists rows, new items and import button', (t) async {
    _phone(t);
    await setup(t);
    final rows = [
      ImportRow(date: DateTime(2026, 11, 2), payee: 'Amazon Pay India Private Limited Bangalore', amount: 12999.5, isIncome: false, category: 'Shopping', account: 'HDFC Savings'),
      ImportRow(date: DateTime(2026, 11, 5), payee: 'Salary', amount: 85000, isIncome: true, account: 'HDFC Savings'),
    ];
    checkDuplicates(app, rows);
    await t.pumpWidget(wrap(StatementReviewScreen(result: StatementResult('hdfc.pdf', null, rows))));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Shopping'), findsOneWidget); // new envelope chip
    expect(find.text('Import 2 transactions'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
