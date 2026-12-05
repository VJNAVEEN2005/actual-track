// Phone screenshots with real fonts, for reviewing the look.
// Skipped by default. Run:  $env:SCREENSHOTS='C:/some/folder'; flutter test test/screenshots_test.dart
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:expense_tracker/core/ai/finance_tools.dart';
import 'package:expense_tracker/core/ai/statement_import.dart';
import 'package:expense_tracker/main.dart';
import 'package:expense_tracker/presentation/widgets/chunky_fab.dart';
import 'package:expense_tracker/providers/ai_chat_provider.dart';
import 'package:expense_tracker/providers/app_provider.dart';
import 'package:expense_tracker/providers/navigation_provider.dart';

final _out = Platform.environment['SCREENSHOTS'];
final _dir = Directory.systemTemp.createTempSync('screens_test').path;

class _Paths extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  @override
  Future<String?> getApplicationSupportPath() async => _dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => _dir;
  @override
  Future<String?> getTemporaryPath() async => _dir;
}

Future<void> _loadFonts() async {
  final sdk = Platform.environment['FLUTTER_ROOT']!;
  final icons = File('$sdk/bin/cache/artifacts/material_fonts/materialicons-regular.otf');
  final loader = FontLoader('MaterialIcons')..addFont(icons.readAsBytes().then((b) => ByteData.view(b.buffer)));
  await loader.load();
  // Fonts can't be downloaded inside tests: stand in the SDK's Roboto under
  // google_fonts' Nunito family names (layout and weights only, not the glyphs).
  final fonts = '$sdk/bin/cache/artifacts/material_fonts';
  const files = {400: 'regular', 500: 'medium', 600: 'medium', 700: 'bold', 800: 'black', 900: 'black'};
  for (final e in files.entries) {
    final name = e.key == 400 ? 'Nunito_regular' : 'Nunito_${e.key}';
    final l = FontLoader(name)..addFont(File('$fonts/roboto-${e.value}.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
    await l.load();
  }
}

void main() {
  setUpAll(() {
    PathProviderPlatform.instance = _Paths();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('phone screens', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.runAsync(_loadFonts);
    debugPrint('fonts loaded');

    await tester.pumpWidget(const ActualExpenseApp());
    final ctx = tester.element(find.byType(MaterialApp));
    final app = ctx.read<AppProvider>();
    // DB work runs on a real isolate; alternate real waits with frame pumps.
    Future<void> settle(Future<void> Function() work) async {
      var done = false;
      work().whenComplete(() => done = true);
      for (var i = 0; i < 300 && !done; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }
    }

    await settle(() async {
      while (app.isLoading) {
        await Future.delayed(const Duration(milliseconds: 20));
      }
    });
    final ai = ctx.read<AiChatProvider>();
    await settle(() async {
      while (!ai.ready) {
        await Future.delayed(const Duration(milliseconds: 20));
      }
    });
    debugPrint('app loading: ${app.isLoading}, ai ready: ${ai.ready}');
    await settle(app.clearAllData);
    await settle(app.loadSampleData);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100)); // splash hand-over
    }

    Future<void> shot(int tab, String name) async {
      ctx.read<NavigationProvider>().setIndex(tab);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump(const Duration(milliseconds: 100));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('$_out/$name.png')));
      debugPrint('shot $name');
    }

    await shot(0, 'dashboard');
    await shot(1, 'envelopes');
    await shot(4, 'transactions');
    await shot(3, 'accounts');

    await shot(5, 'analytics');
    await shot(7, 'settings');
    await shot(6, 'ai');

    // A busy chat: markdown, a chart, a proposal card, an uploaded statement.
    ai.entries.addAll([
      ChatEntry(id: 'u0', role: 'user', text: 'How much did I spend on food this month?'),
      ChatEntry(
          id: 'a0',
          role: 'assistant',
          text: 'You spent **₹4,690** on food so far:\n\n- Groceries ₹3,450\n- Swiggy / Zomato ₹1,240\n\nThat is 68% of the food budget with 26 days left. Try to keep it under ₹180 a day.',
          charts: ['spending']),
      ChatEntry(id: 'u1', role: 'user', text: 'I spent 450 on Swiggy and 1200 on petrol from my ICICI card'),
      ChatEntry(id: 'a1', role: 'assistant', text: "Here's what I'll do. Check it and tap **Confirm** to save.", proposals: [
        Proposal(id: 'p1', type: 'add_transactions', args: {
          'items': [
            {'payee': 'Swiggy', 'amount': 450, 'type': 'expense', 'account': 'HDFC Salary Checking', 'category': 'Dining & Swiggy/Zomato'},
            {'payee': 'Indian Oil Petrol Pump', 'amount': 1200, 'type': 'expense', 'account': 'ICICI Credit Card', 'category': 'Fuel & Commute'},
          ],
        }),
      ]),
      ChatEntry(id: 'u2', role: 'user', files: ['hdfc_statement_november_2026.pdf']),
      ChatEntry(id: 'a2', role: 'assistant', text: 'I found **2 transactions**. 1 looks like one you already have.', statement: StatementResult('hdfc.pdf', null, [
        ImportRow(date: DateTime(2026, 11, 2), payee: 'Amazon', amount: 999, isIncome: false, category: 'Shopping', account: 'HDFC Salary Checking'),
      ])),
    ]);
    ai.notifyListeners();
    await shot(6, 'ai_chat_bottom');
    final chatList = find.byType(Scrollable).at(1);
    await tester.drag(chatList, const Offset(0, 700));
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('$_out/ai_chat_mid.png')));
    await tester.drag(chatList, const Offset(0, 900));
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('$_out/ai_chat_top.png')));

    // Add-transaction sheet, typing an amount.
    await shot(0, 'dashboard_top');
    await tester.tap(find.byType(ChunkyFab));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.enterText(find.byType(TextField).first, '99999');
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('$_out/add_sheet.png')));
    Navigator.of(tester.element(find.byType(TextField).first)).pop();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Empty state with Sikka.
    await settle(app.clearAllData);
    await shot(0, 'dashboard_empty');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  }, skip: _out == null, timeout: const Timeout(Duration(minutes: 3)));
}
