import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/services/logging_streak.dart';
import '../../../core/services/sikka_rewards.dart';
import '../../../core/theme/app_colors.dart';
import '../../../providers/app_provider.dart';
import 'coin_mascot.dart';
import 'confetti.dart';
import 'streak_flame.dart';

/// Wraps the app: when new transactions appear (from any screen), Sikka pops up
/// cheering with the streak, and confetti falls. Bigger burst on streak milestones.
class CelebrationHost extends StatefulWidget {
  final Widget child;
  const CelebrationHost({super.key, required this.child});

  static _CelebrationHostState? _current;

  /// Pops Sikka up with a custom message (goals, rewards, level ups).
  static void show(String title, String subtitle, {bool big = false}) => _current?._showCustom(title, subtitle, big);

  @override
  State<CelebrationHost> createState() => _CelebrationHostState();
}

class _CelebrationHostState extends State<CelebrationHost> {
  late final AppProvider _app;
  int? _baseline;
  int _burst = 0;
  int _pieces = 40;
  bool _show = false;
  String _title = '';
  String _subtitle = '';
  LoggingStreak _streak = const LoggingStreak(0, 0, false);
  Timer? _hide;
  int? _lastMilestone;

  @override
  void initState() {
    super.initState();
    CelebrationHost._current = this;
    _app = context.read<AppProvider>();
    _app.addListener(_onChange);
    _onChange();
  }

  void _showCustom(String title, String subtitle, bool big) {
    if (!mounted) return;
    _hide?.cancel();
    setState(() {
      _streak = LoggingStreak.of(_app.transactions);
      _pieces = big ? 120 : 40;
      _burst++;
      _show = true;
      _title = title;
      _subtitle = subtitle;
    });
    _hide = Timer(Duration(milliseconds: big ? 3600 : 2800), () {
      if (mounted) setState(() => _show = false);
    });
  }

  void _onChange() {
    if (_app.isLoading) {
      _baseline = null;
      return;
    }
    final count = _app.transactions.length;
    final before = _baseline;
    _baseline = count;
    if (before == null) {
      // App just loaded: pay out last month's on-budget bonus once.
      SikkaRewards.instance.checkLastMonth(_app.transactions, _app.categories).then((msg) {
        if (msg != null) Timer(const Duration(seconds: 3), () => _showCustom('Great month!', msg, true));
      });
      return;
    }
    if (count <= before) return;
    _celebrate();
  }

  void _celebrate() {
    final s = LoggingStreak.of(_app.transactions);
    final milestone = LoggingStreak.milestones.contains(s.current) && _lastMilestone != s.current;
    if (milestone) _lastMilestone = s.current;

    _hide?.cancel();
    setState(() {
      _streak = s;
      _pieces = milestone ? 120 : 40;
      _burst++;
      _show = true;
      if (milestone) {
        _title = '${s.current}-day streak!';
        _subtitle = s.current == s.best ? 'Your best ever. I\'m so proud of you!' : 'You\'re on fire. Keep it going!';
      } else if (s.current <= 1) {
        _title = 'Nice, logged!';
        _subtitle = 'Day 1 of your streak. Log tomorrow to keep it going.';
      } else {
        _title = 'Nice, logged!';
        _subtitle = '${s.current} days in a row. See you tomorrow!';
      }
    });
    _hide = Timer(Duration(milliseconds: milestone ? 3400 : 2400), () {
      if (mounted) setState(() => _show = false);
    });
    SikkaRewards.instance.checkLogging(_app.transactions).then((msg) {
      if (msg != null && mounted && _show) setState(() => _subtitle = '$_subtitle · $msg');
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    if (CelebrationHost._current == this) CelebrationHost._current = null;
    _app.removeListener(_onChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom + (MediaQuery.sizeOf(context).width < 900 ? 96 : 28);
    return Stack(
      children: [
        widget.child,
        Positioned.fill(child: ConfettiBurst(burst: _burst, pieces: _pieces)),
        Positioned(
          left: 16,
          right: 16,
          bottom: bottom,
          child: IgnorePointer(
            ignoring: !_show,
            child: AnimatedSlide(
              offset: _show ? Offset.zero : const Offset(0, 1.6),
              duration: const Duration(milliseconds: 520),
              curve: _show ? Curves.elasticOut : Curves.easeInCubic,
              child: AnimatedOpacity(
                opacity: _show ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: GestureDetector(
                      onTap: () => setState(() => _show = false),
                      child: CelebrationToast(title: _title, subtitle: _subtitle, streak: _streak, cheering: _show),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class CelebrationToast extends StatelessWidget {
  final String title;
  final String subtitle;
  final LoggingStreak streak;
  final bool cheering;
  const CelebrationToast({required this.title, required this.subtitle, required this.streak, required this.cheering});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.fromLTRB(4, 6, 14, 6),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFFFD84D), width: 2),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 24, offset: const Offset(0, 8)),
          ],
        ),
        child: Row(
          children: [
            CoinMascot(mood: cheering ? MascotMood.cheering : MascotMood.happy, size: 64, animate: cheering),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: AppColors.textPrimary)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.3)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            StreakFlame(days: streak.current, animate: cheering),
          ],
        ),
      ),
    );
  }
}
