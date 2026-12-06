import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:expense_tracker/presentation/widgets/motion.dart';

void main() {
  testWidgets('splash logo and title are centred on a phone', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: SplashGate(ready: false, child: SizedBox())));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final screen = t.view.physicalSize / t.view.devicePixelRatio;
    final logo = t.getCenter(find.byType(ClipRRect).first);
    debugPrint('screen $screen logo $logo');
    expect(logo.dx, closeTo(screen.width / 2, 1));
    expect(logo.dy, greaterThan(screen.height * 0.3));
    expect(logo.dy, lessThan(screen.height * 0.6));
  });
}
