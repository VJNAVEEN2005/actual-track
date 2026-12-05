import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/services/spending_insights.dart';
import '../../core/utils/formatters.dart';
import '../../providers/app_provider.dart';
import 'add_transaction_modal.dart';

/// Keeps the Android home-screen widget's numbers current, and opens the
/// add-transaction sheet when its "+ Add" button launched the app.
class HomeWidgetHost extends StatefulWidget {
  final Widget child;
  const HomeWidgetHost({super.key, required this.child});

  @override
  State<HomeWidgetHost> createState() => _HomeWidgetHostState();
}

class _HomeWidgetHostState extends State<HomeWidgetHost> {
  late final AppProvider _app;
  StreamSubscription<Uri?>? _clicks;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _app = context.read<AppProvider>();
    if (!Platform.isAndroid) return;
    _app.addListener(_schedule);
    _push();
    _clicks = HomeWidget.widgetClicked.listen(_open);
    HomeWidget.initiallyLaunchedFromHomeWidget().then(_open).catchError((_) {});
  }

  void _open(Uri? uri) {
    if (uri?.host != 'add' || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AddTransactionModal.show(context);
    });
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), _push);
  }

  Future<void> _push() async {
    if (_app.isLoading) return;
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, 1);
    final to = DateTime(now.year, now.month + 1, 1);
    final spent = SpendingInsights.total(_app, from, to);
    final budget = _app.categories.fold(0.0, (s, c) => s + c.budgeted);
    final left = budget - spent;
    try {
      await HomeWidget.saveWidgetData<String>('month', '${DateFormat('MMMM').format(now)} spending');
      await HomeWidget.saveWidgetData<String>('spent', Formatters.currency(spent));
      await HomeWidget.saveWidgetData<String>(
          'left', budget <= 0 ? '' : left >= 0 ? '${Formatters.currency(left)} left to spend' : '${Formatters.currency(-left)} over budget');
      await HomeWidget.updateWidget(androidName: 'SpendWidgetProvider');
    } catch (e) {
      debugPrint('Home widget update failed: $e');
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _clicks?.cancel();
    _app.removeListener(_schedule);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
