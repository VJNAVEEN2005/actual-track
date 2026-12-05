import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/services/logging_streak.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../providers/app_provider.dart';
import 'coin_mascot.dart';
import 'mascot_state.dart';
import 'streak_flame.dart';

/// Dashboard greeting: Sikka plus a speech bubble about the budget right now.
/// Cheers when a new transaction is added or when tapped.
class MascotGreetingCard extends StatefulWidget {
  const MascotGreetingCard({super.key});

  @override
  State<MascotGreetingCard> createState() => _MascotGreetingCardState();
}

class _MascotGreetingCardState extends State<MascotGreetingCard> {
  int? _lastCount;
  bool _cheer = false;
  Timer? _timer;

  void _celebrate() {
    _timer?.cancel();
    setState(() => _cheer = true);
    _timer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _cheer = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AppProvider>();
    final count = p.transactions.length;
    if (_lastCount != null && count > _lastCount!) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _celebrate());
    }
    _lastCount = count;

    final s = MascotState.of(p);
    final streak = LoggingStreak.of(p.transactions);
    final mood = _cheer ? MascotMood.cheering : s.mood;
    final tint = switch (s.mood) {
      MascotMood.worried => AppColors.amberLight,
      MascotMood.proud => AppColors.emeraldLight,
      _ => AppColors.dark ? const Color(0xFF3A3212) : const Color(0xFFFFF7D6),
    };

    return Container(
      padding: const EdgeInsets.fromLTRB(6, 10, 14, 10),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          GestureDetector(
            onTap: _celebrate,
            child: CoinMascot(mood: mood, size: 86),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: CustomPaint(
              painter: _BubbleTail(),
              child: Container(
                margin: const EdgeInsets.only(left: 8),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.black.withValues(alpha: 0.06), width: 1.5),
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Column(
                    key: ValueKey(s.title + s.message),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              _cheer ? 'Nice, logged!' : s.title,
                              style: AppTypography.bodyBold.copyWith(fontSize: 15, fontWeight: FontWeight.w800),
                            ),
                          ),
                          const SizedBox(width: 6),
                          StreakFlame(days: streak.current, atRisk: !streak.loggedToday, size: 18),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        s.message,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.caption.copyWith(color: AppColors.textSecondary, fontSize: 12.5, height: 1.35),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small triangle on the bubble's left edge, pointing at the coin.
class _BubbleTail extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final path = Path()
      ..moveTo(9.5, y - 8)
      ..lineTo(0, y)
      ..lineTo(9.5, y + 8)
      ..close();
    canvas.drawPath(path, Paint()..color = AppColors.surface);
  }

  @override
  bool shouldRepaint(_BubbleTail old) => true;
}
