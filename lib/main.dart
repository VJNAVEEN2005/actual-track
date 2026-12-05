import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'core/services/notification_service.dart';
import 'core/sync/sync_engine.dart';
import 'core/theme/app_theme.dart';
import 'data/local/db_helper.dart';
import 'presentation/widgets/home_widget_host.dart';
import 'presentation/widgets/mascot/celebration_host.dart';
import 'presentation/widgets/motion.dart';
import 'presentation/widgets/responsive_scaffold.dart';
import 'providers/ai_chat_provider.dart';
import 'providers/app_provider.dart';
import 'providers/navigation_provider.dart';

void main() async {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    FlutterError.onError = (FlutterErrorDetails details) {
      FlutterError.presentError(details);
      // Dev-machine log only; this path doesn't exist on phones.
      try {
        File('d:/project/Expence Tracker/flutter_error.log').writeAsStringSync(
          '${details.exceptionAsString()}\n${details.stack}\n',
          mode: FileMode.append,
        );
      } catch (_) {}
    };

    DbHelper.initializeFfi();

    runApp(const ActualExpenseApp());
  }, (error, stack) {
    try {
      File('d:/project/Expence Tracker/crash.log').writeAsStringSync(
        '$error\n$stack\n',
        mode: FileMode.append,
      );
    } catch (_) {}
  });
}

class ActualExpenseApp extends StatelessWidget {
  const ActualExpenseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => NavigationProvider()),
        ChangeNotifierProvider(create: (_) => AppProvider()..init()),
        ChangeNotifierProvider(
          create: (ctx) => AiChatProvider()
            ..attach(ctx.read<AppProvider>())
            ..init(),
        ),
        ChangeNotifierProvider.value(value: SyncEngine.instance..init()),
        ChangeNotifierProvider.value(value: NotificationService.instance),
      ],
      child: MaterialApp(
        title: 'Actual Track - Expense & Budget',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: Builder(
          builder: (context) => SplashGate(
            ready: !context.select<AppProvider, bool>((p) => p.isLoading),
            child: const NotificationHost(child: HomeWidgetHost(child: CelebrationHost(child: ResponsiveScaffold()))),
          ),
        ),
      ),
    );
  }
}

/// Keeps notifications in step with the ledger, and opens the AI chat with
/// advice when a notification is tapped.
class NotificationHost extends StatefulWidget {
  final Widget child;
  const NotificationHost({super.key, required this.child});

  @override
  State<NotificationHost> createState() => _NotificationHostState();
}

class _NotificationHostState extends State<NotificationHost> {
  late final AppProvider _app;
  final _service = NotificationService.instance;

  @override
  void initState() {
    super.initState();
    _app = context.read<AppProvider>();
    _service.onTap = _openAdvice;
    _app.addListener(_onLedgerChanged);
    _service.init().then((_) => _service.scheduleUpdate(_app));
  }

  void _onLedgerChanged() => _service.scheduleUpdate(_app);

  Future<void> _openAdvice(String payload) async {
    if (!mounted) return;
    context.read<NavigationProvider>().setIndex(6);
    final ai = context.read<AiChatProvider>();
    // On a cold start the saved chat may still be loading.
    for (var i = 0; i < 20 && !ai.ready; i++) {
      await Future.delayed(const Duration(milliseconds: 250));
    }
    if (!ai.hasAnyConnection || ai.busy) return;
    final prompt = switch (payload) {
      'advice_week' => 'Look at my spending this week by category and give me 3 specific tips to save money.',
      'advice_budget' => 'Which envelopes are close to or over budget? Tell me how to fix it for the rest of the month.',
      _ => 'Summarise what I spent today by category and give me one tip.',
    };
    await ai.send(prompt);
  }

  @override
  void dispose() {
    _app.removeListener(_onLedgerChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
