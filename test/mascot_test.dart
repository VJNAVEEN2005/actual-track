import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:expense_tracker/core/services/logging_streak.dart';
import 'package:expense_tracker/data/models/transaction_model.dart';
import 'package:expense_tracker/presentation/widgets/mascot/celebration_host.dart';
import 'package:expense_tracker/presentation/widgets/mascot/coin_mascot.dart';
import 'package:expense_tracker/presentation/widgets/mascot/confetti.dart';
import 'package:expense_tracker/presentation/widgets/mascot/streak_flame.dart';

TransactionModel _tx(DateTime d) => TransactionModel(id: '$d', date: d, payee: 'x', amount: 1, accountId: 'a');

void main() {
  test('logging streak counts days in a row', () {
    final now = DateTime(2026, 3, 10, 20);
    DateTime day(int n) => DateTime(2026, 3, n, 10);

    expect(LoggingStreak.of([], now).current, 0);

    // 8, 9, 10 March: 3 days including today.
    var s = LoggingStreak.of([_tx(day(8)), _tx(day(9)), _tx(day(10)), _tx(day(10))], now);
    expect((s.current, s.best, s.loggedToday), (3, 3, true));

    // Nothing today yet: streak still alive from yesterday, flagged at risk.
    s = LoggingStreak.of([_tx(day(8)), _tx(day(9))], now);
    expect((s.current, s.loggedToday), (2, false));

    // A gap breaks it; best remembers the longer run. Future-dated entries don't count.
    s = LoggingStreak.of([_tx(day(1)), _tx(day(2)), _tx(day(3)), _tx(day(4)), _tx(day(7)), _tx(day(12))], now);
    expect((s.current, s.best), (0, 4));

    // Runs across a month boundary.
    s = LoggingStreak.of([_tx(DateTime(2026, 2, 28)), _tx(DateTime(2026, 3, 1))], DateTime(2026, 3, 1, 9));
    expect(s.current, 2);
  });

  testWidgets('coin mascot draws every mood', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1060, 220));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: const Color(0xFFFFF7D6),
          body: RepaintBoundary(
            key: const Key('moods'),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final m in MascotMood.values) CoinMascot(mood: m, size: 160, animate: false),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(CoinMascot), findsNWidgets(MascotMood.values.length));
    await expectLater(find.byKey(const Key('moods')), matchesGoldenFile('goldens/mascot_moods.png'));
  });

  testWidgets('celebration toast, streak flames and confetti', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 420));
    var burst = 0;
    late StateSetter set;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: StatefulBuilder(builder: (context, setter) {
          set = setter;
          return Scaffold(
            backgroundColor: const Color(0xFFF8FAFC),
            body: RepaintBoundary(
              key: const Key('celebrate'),
              child: Stack(children: [
                Positioned.fill(child: ConfettiBurst(burst: burst, seed: 7)),
                const Positioned(
                  left: 12,
                  right: 12,
                  top: 40,
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    StreakFlame(days: 0, animate: false),
                    StreakFlame(days: 4, atRisk: true, animate: false),
                    StreakFlame(days: 12, animate: false),
                  ]),
                ),
                const Positioned(
                  left: 12,
                  right: 12,
                  bottom: 30,
                  child: CelebrationToast(
                    title: '7-day streak!',
                    subtitle: "Your best ever. I'm so proud of you!",
                    streak: LoggingStreak(7, 7, true),
                    cheering: false,
                  ),
                ),
              ]),
            ),
          );
        }),
      ),
    );
    set(() => burst = 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await expectLater(find.byKey(const Key('celebrate')), matchesGoldenFile('goldens/celebration.png'));
    await tester.pump(const Duration(seconds: 2)); // let the burst finish
  });
}
