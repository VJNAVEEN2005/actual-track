import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Flickering flame + day count. Grey when the streak is 0, faded when today
/// isn't logged yet (streak at risk).
class StreakFlame extends StatefulWidget {
  final int days;
  final bool atRisk;
  final double size;
  final bool animate;

  const StreakFlame({super.key, required this.days, this.atRisk = false, this.size = 22, this.animate = true});

  @override
  State<StreakFlame> createState() => _StreakFlameState();
}

class _StreakFlameState extends State<StreakFlame> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(StreakFlame old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final still = !widget.animate || (MediaQuery.maybeOf(context)?.disableAnimations ?? false) || widget.days == 0;
    if (still) {
      _c.stop();
      _c.value = 0.3;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lit = widget.days > 0;
    final color = !lit ? const Color(0xFF94A3B8) : (widget.atRisk ? const Color(0xFFF59E0B) : const Color(0xFFF97316));
    return Tooltip(
      message: lit
          ? (widget.atRisk ? 'Log something today to keep your ${widget.days}-day streak' : '${widget.days}-day logging streak')
          : 'Log something today to start a streak',
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 3, 10, 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Opacity(
              opacity: widget.atRisk ? 0.55 : 1,
              child: CustomPaint(size: Size.square(widget.size), painter: FlamePainter(_c, lit: lit)),
            ),
            const SizedBox(width: 2),
            // Count rolls up when it changes.
            TweenAnimationBuilder<double>(
              tween: Tween(end: widget.days.toDouble()),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutBack,
              builder: (_, v, _) => Text(
                '${v.round()}',
                style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: widget.size * 0.72),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FlamePainter extends CustomPainter {
  final Animation<double> t;
  final bool lit;
  FlamePainter(this.t, {required this.lit}) : super(repaint: t);

  Path _drop(Size s, double sway, double h) {
    final w = s.width;
    final top = Offset(w / 2 + sway, s.height * (1 - h));
    return Path()
      ..moveTo(top.dx, top.dy)
      ..cubicTo(w * 0.95, s.height * 0.45, w * 0.92, s.height * 0.98, w / 2, s.height * 0.98)
      ..cubicTo(w * 0.08, s.height * 0.98, w * 0.05, s.height * 0.45, top.dx, top.dy)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final v = t.value * 2 * math.pi;
    final sway = math.sin(v) * size.width * 0.08;
    final stretch = 0.95 + math.sin(v * 2) * 0.04;
    if (!lit) {
      canvas.drawPath(_drop(size, 0, 0.92), Paint()..color = const Color(0xFFCBD5E1));
      return;
    }
    canvas.drawPath(_drop(size, sway, stretch), Paint()..color = const Color(0xFFF97316));
    canvas.save();
    canvas.translate(size.width * 0.2, size.height * 0.36);
    canvas.scale(0.6, 0.62);
    canvas.drawPath(_drop(size, -sway * 0.6, stretch), Paint()..color = const Color(0xFFFFC233));
    canvas.restore();
  }

  @override
  bool shouldRepaint(FlamePainter old) => old.lit != lit;
}
