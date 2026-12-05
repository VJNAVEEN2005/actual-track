import 'dart:math' as math;
import 'package:flutter/material.dart';

/// One confetti burst from the top-centre that falls and fades. Plays once
/// each time [burst] changes. Draws nothing when idle; never takes taps.
class ConfettiBurst extends StatefulWidget {
  final int burst;
  final int pieces;

  /// Fixed randomness (for tests).
  final int? seed;
  const ConfettiBurst({super.key, required this.burst, this.pieces = 70, this.seed});

  @override
  State<ConfettiBurst> createState() => _ConfettiBurstState();
}

class _ConfettiBurstState extends State<ConfettiBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900));
  List<_Piece> _pieces = const [];

  static const _colors = [
    Color(0xFFF97316), Color(0xFFFFC233), Color(0xFF10B981),
    Color(0xFF3B82F6), Color(0xFFEC4899), Color(0xFF8B5CF6),
  ];

  @override
  void didUpdateWidget(ConfettiBurst old) {
    super.didUpdateWidget(old);
    if (widget.burst != old.burst) _fire();
  }

  void _fire() {
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) return;
    final rnd = math.Random(widget.seed);
    _pieces = List.generate(widget.pieces, (i) {
      final angle = -math.pi / 2 + (rnd.nextDouble() - 0.5) * math.pi * 0.9;
      final speed = 0.55 + rnd.nextDouble() * 0.7;
      return _Piece(
        vx: math.cos(angle) * speed,
        vy: math.sin(angle) * speed,
        spin: (rnd.nextDouble() - 0.5) * 14,
        color: _colors[i % _colors.length],
        round: rnd.nextDouble() < 0.3,
        size: 5 + rnd.nextDouble() * 5,
      );
    });
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: CustomPaint(painter: _ConfettiPainter(_c, () => _pieces), size: Size.infinite),
      );
}

class _Piece {
  final double vx, vy, spin, size;
  final Color color;
  final bool round;
  const _Piece({required this.vx, required this.vy, required this.spin, required this.color, required this.round, required this.size});
}

class _ConfettiPainter extends CustomPainter {
  final AnimationController c;
  final List<_Piece> Function() pieces;
  _ConfettiPainter(this.c, this.pieces) : super(repaint: c);

  @override
  void paint(Canvas canvas, Size size) {
    if (!c.isAnimating) return;
    final t = c.value;
    final scale = size.shortestSide;
    final origin = Offset(size.width / 2, size.height * 0.35);
    final paint = Paint();
    for (final p in pieces()) {
      // Launch, then gravity pulls down; slight air drag on x.
      final x = origin.dx + p.vx * scale * 0.9 * (1 - math.exp(-3 * t));
      final y = origin.dy + p.vy * scale * 0.9 * t + 1.6 * scale * t * t;
      paint.color = p.color.withValues(alpha: t < 0.75 ? 1 : (1 - t) / 0.25);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p.spin * t);
      if (p.round) {
        canvas.drawCircle(Offset.zero, p.size * 0.45, paint);
      } else {
        // Flutter like paper: width shrinks and grows as it turns.
        final w = p.size * (0.35 + 0.65 * math.cos(p.spin * t * 1.7).abs());
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: w, height: p.size * 0.6), paint);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => false;
}
