import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/services/sikka_rewards.dart';

enum MascotMood { happy, proud, worried, sleepy, cheering, waving }

/// Sikka, the app's coin buddy. Drawn entirely in code (no image assets), so it
/// stays sharp at any size and every mood can animate.
class CoinMascot extends StatefulWidget {
  final MascotMood mood;
  final double size;

  /// Turn off the idle loop (tests, golden images).
  final bool animate;

  /// Fixed animation phase 0..1 when [animate] is false.
  final double phase;

  /// What Sikka wears (a [SikkaLook] id). Null: whatever the user equipped.
  final String? look;

  const CoinMascot({
    super.key,
    required this.mood,
    this.size = 88,
    this.animate = true,
    this.phase = 0.25,
    this.look,
  });

  @override
  State<CoinMascot> createState() => _CoinMascotState();
}

class _CoinMascotState extends State<CoinMascot> with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(seconds: 4));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(CoinMascot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (widget.animate && !reduceMotion) {
      if (!_loop.isAnimating) _loop.repeat();
    } else {
      _loop.stop();
      _loop.value = widget.phase;
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Sikka the coin, ${widget.mood.name}',
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 380),
        switchInCurve: Curves.elasticOut,
        transitionBuilder: (child, a) => ScaleTransition(scale: Tween(begin: 0.6, end: 1.0).animate(a), child: child),
        child: ListenableBuilder(
          key: ValueKey(widget.mood),
          listenable: SikkaRewards.instance,
          builder: (context, _) => CustomPaint(
            size: Size.square(widget.size),
            painter: CoinPainter(mood: widget.mood, t: _loop, look: widget.look ?? SikkaRewards.instance.equipped),
          ),
        ),
      ),
    );
  }
}

class CoinPainter extends CustomPainter {
  final MascotMood mood;
  final Animation<double> t;
  final String look;
  CoinPainter({required this.mood, required this.t, this.look = 'none'}) : super(repaint: t);

  // Flat two-tone gold, darker outline, warm brown features.
  static const _outline = Color(0xFFB7791F);
  static const _edge = Color(0xFFE0A21B);
  static const _rim = Color(0xFFF7BE2A);
  static const _face = Color(0xFFFFD84D);
  static const _ink = Color(0xFF3D2A12);
  static const _tongue = Color(0xFFE85D5D);
  static const _cheek = Color(0xFFFF8C7A);
  static const _sweat = Color(0xFF6EC6FF);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final v = t.value;
    final tau = 2 * math.pi;

    // Motion: gentle bob, a bigger hop when cheering, slow breathing when sleepy.
    double lift;
    double squash = 0;
    switch (mood) {
      case MascotMood.cheering:
        final hop = math.sin(v * tau * 4).abs();
        lift = hop * s * 0.09;
        squash = (1 - hop) * 0.06;
      case MascotMood.sleepy:
        lift = (math.sin(v * tau) + 1) * s * 0.008;
      case MascotMood.worried:
        lift = (math.sin(v * tau * 2) + 1) * s * 0.012;
      default:
        lift = (math.sin(v * tau * 2) + 1) * s * 0.02;
    }

    final r = s * 0.34;
    final cx = s / 2;
    final cy = s * 0.47 - lift;

    // Ground shadow shrinks as the coin rises.
    final shadowW = r * (1.5 - lift / (s * 0.2));
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, s * 0.94), width: shadowW, height: s * 0.05),
      Paint()..color = Colors.black.withValues(alpha: 0.10),
    );

    canvas.save();
    // Squash on landing, anchored at the feet.
    canvas.translate(cx, cy + r);
    canvas.scale(1 + squash, 1 - squash);
    canvas.translate(-cx, -(cy + r));

    _feet(canvas, cx, cy, r);
    _arms(canvas, cx, cy, r, v);

    // Coin body: edge (thickness), rim, inner face.
    final o = Offset(cx, cy);
    final stroke = Paint()
      ..color = _outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.07;
    canvas.drawCircle(o.translate(0, r * 0.09), r, Paint()..color = _edge);
    canvas.drawCircle(o.translate(0, r * 0.09), r, stroke);
    canvas.drawCircle(o, r, Paint()..color = _rim);
    canvas.drawCircle(o, r, stroke);
    canvas.drawCircle(o, r * 0.8, Paint()..color = _face);
    canvas.drawCircle(
      o,
      r * 0.8,
      Paint()
        ..color = _edge
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.035,
    );

    // Shine.
    canvas.drawArc(
      Rect.fromCircle(center: o, radius: r * 0.66),
      math.pi * 1.08,
      math.pi * 0.34,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.75)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = r * 0.09,
    );

    _drawFace(canvas, cx, cy, r, v);
    _drawLook(canvas, cx, cy, r);
    canvas.restore();

    if (mood == MascotMood.sleepy) _zzz(canvas, cx, cy, r, v);
    if (mood == MascotMood.proud) _sparkle(canvas, Offset(cx + r * 1.0, cy - r * 0.9), r * 0.3, v);
  }

  /// Accessories bought in Sikka's shop, drawn over the coin.
  void _drawLook(Canvas c, double cx, double cy, double r) {
    final top = cy - r; // top of the coin
    switch (look) {
      case 'shades':
        final ey = cy - r * 0.1;
        final lens = Paint()..color = const Color(0xFF1E1E2A);
        for (final side in [-1.0, 1.0]) {
          c.drawRRect(
            RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx + side * r * 0.3, ey), width: r * 0.46, height: r * 0.3), Radius.circular(r * 0.1)),
            lens,
          );
          c.drawLine(Offset(cx + side * r * 0.41, ey - r * 0.08), Offset(cx + side * r * 0.25, ey - r * 0.08),
              Paint()..color = Colors.white.withValues(alpha: 0.5)..strokeWidth = r * 0.04..strokeCap = StrokeCap.round);
        }
        c.drawLine(Offset(cx - r * 0.08, ey - r * 0.05), Offset(cx + r * 0.08, ey - r * 0.05), lens..strokeWidth = r * 0.06);
      case 'cap':
        final cap = Paint()..color = const Color(0xFF1FAA59);
        c.drawArc(Rect.fromCenter(center: Offset(cx, top + r * 0.42), width: r * 1.5, height: r * 1.0), math.pi, math.pi, true, cap);
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx - r * 0.1, top + r * 0.34, r * 1.05, r * 0.16), Radius.circular(r * 0.08)),
            Paint()..color = const Color(0xFF15803D));
        c.drawCircle(Offset(cx, top - r * 0.08), r * 0.08, Paint()..color = const Color(0xFF15803D));
      case 'bowtie':
        final by = cy + r * 0.98;
        final bow = Paint()..color = const Color(0xFFE11D48);
        for (final side in [-1.0, 1.0]) {
          c.drawPath(
            Path()
              ..moveTo(cx, by)
              ..lineTo(cx + side * r * 0.34, by - r * 0.17)
              ..lineTo(cx + side * r * 0.34, by + r * 0.17)
              ..close(),
            bow,
          );
        }
        c.drawCircle(Offset(cx, by), r * 0.08, Paint()..color = const Color(0xFF9F1239));
      case 'party':
        final hat = Path()
          ..moveTo(cx - r * 0.42, top + r * 0.16)
          ..lineTo(cx + r * 0.42, top + r * 0.16)
          ..lineTo(cx + r * 0.1, top - r * 0.75)
          ..close();
        c.drawPath(hat, Paint()..color = const Color(0xFF8A4DFF));
        c.save();
        c.clipPath(hat);
        for (var i = 0; i < 4; i++) {
          c.drawLine(Offset(cx - r, top - r * 0.6 + i * r * 0.26), Offset(cx + r, top - r * 0.9 + i * r * 0.26),
              Paint()..color = const Color(0xFFFFC233)..strokeWidth = r * 0.07);
        }
        c.restore();
        c.drawCircle(Offset(cx + r * 0.1, top - r * 0.78), r * 0.11, Paint()..color = const Color(0xFFFF4B5C));
      case 'headphones':
        final band = Paint()
          ..color = const Color(0xFF2F80FF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.13
          ..strokeCap = StrokeCap.round;
        c.drawArc(Rect.fromCircle(center: Offset(cx, cy), radius: r * 1.08), math.pi * 1.05, math.pi * 0.9, false, band);
        for (final side in [-1.0, 1.0]) {
          c.drawRRect(
            RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx + side * r * 1.0, cy - r * 0.05), width: r * 0.32, height: r * 0.55), Radius.circular(r * 0.14)),
            Paint()..color = const Color(0xFF1E3A8A),
          );
        }
      case 'tophat':
        final hatC = Paint()..color = const Color(0xFF1E1E2A);
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, top + r * 0.12), width: r * 1.2, height: r * 0.16), Radius.circular(r * 0.08)), hatC);
        c.drawRect(Rect.fromLTRB(cx - r * 0.38, top - r * 0.62, cx + r * 0.38, top + r * 0.1), hatC);
        c.drawRect(Rect.fromLTRB(cx - r * 0.38, top - r * 0.08, cx + r * 0.38, top + r * 0.04), Paint()..color = const Color(0xFF1FAA59));
      case 'crown':
        final crown = Path()
          ..moveTo(cx - r * 0.5, top + r * 0.14)
          ..lineTo(cx - r * 0.55, top - r * 0.42)
          ..lineTo(cx - r * 0.25, top - r * 0.14)
          ..lineTo(cx, top - r * 0.55)
          ..lineTo(cx + r * 0.25, top - r * 0.14)
          ..lineTo(cx + r * 0.55, top - r * 0.42)
          ..lineTo(cx + r * 0.5, top + r * 0.14)
          ..close();
        c.drawPath(crown, Paint()..color = const Color(0xFFFFB800));
        c.drawPath(crown, Paint()..color = _outline..style = PaintingStyle.stroke..strokeWidth = r * 0.05..strokeJoin = StrokeJoin.round);
        for (final g in [(-0.27, 0xFFFF4B5C), (0.0, 0xFF2F80FF), (0.27, 0xFF1FAA59)]) {
          c.drawCircle(Offset(cx + g.$1 * r, top - r * 0.02), r * 0.07, Paint()..color = Color(g.$2));
        }
    }
  }

  void _feet(Canvas c, double cx, double cy, double r) {
    final p = Paint()..color = _outline;
    for (final dx in [-0.38, 0.38]) {
      c.drawOval(Rect.fromCenter(center: Offset(cx + dx * r, cy + r * 1.07), width: r * 0.42, height: r * 0.24), p);
    }
  }

  void _arms(Canvas c, double cx, double cy, double r, double v) {
    final p = Paint()
      ..color = _outline
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = r * 0.16;
    for (final side in [-1.0, 1.0]) {
      final shoulder = Offset(cx + side * r * 0.92, cy + r * 0.15);
      Offset hand;
      if (mood == MascotMood.waving && side > 0) {
        // Right hand up, waving side to side.
        final wave = math.sin(v * 2 * math.pi * 3) * 0.22;
        hand = Offset(cx + r * (1.3 + wave), cy - r * 0.7);
      } else if (mood == MascotMood.cheering) {
        final wave = math.sin(v * 2 * math.pi * 4 + (side > 0 ? 0 : math.pi)) * 0.12;
        hand = Offset(cx + side * r * (1.38 + wave), cy - r * (0.75 + wave));
      } else if (mood == MascotMood.worried) {
        hand = Offset(cx + side * r * 1.18, cy + r * 0.5);
      } else {
        hand = Offset(cx + side * r * 1.25, cy + r * 0.42);
      }
      c.drawLine(shoulder, hand, p);
      c.drawCircle(hand, r * 0.13, Paint()..color = _rim);
      c.drawCircle(
        hand,
        r * 0.13,
        Paint()
          ..color = _outline
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.05,
      );
    }
  }

  void _drawFace(Canvas c, double cx, double cy, double r, double v) {
    final ink = Paint()..color = _ink;
    final line = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = r * 0.075;

    final ey = cy - r * 0.1;
    final ex = r * 0.3;

    // Cheeks.
    final cheek = Paint()..color = _cheek.withValues(alpha: mood == MascotMood.worried ? 0.25 : 0.55);
    for (final side in [-1.0, 1.0]) {
      c.drawOval(Rect.fromCenter(center: Offset(cx + side * r * 0.48, cy + r * 0.16), width: r * 0.24, height: r * 0.14), cheek);
    }

    // Blink for ~0.2 s every 4 s (open-eyed moods).
    final blink = v > 0.9 && v < 0.95 ? math.sin((v - 0.9) / 0.05 * math.pi) : 0.0;

    switch (mood) {
      case MascotMood.proud:
        // Closed, smiling eyes (^ ^).
        for (final side in [-1.0, 1.0]) {
          c.drawArc(Rect.fromCenter(center: Offset(cx + side * ex, ey + r * 0.04), width: r * 0.24, height: r * 0.22), math.pi, math.pi, false, line);
        }
      case MascotMood.sleepy:
        // Droopy closed eyes.
        for (final side in [-1.0, 1.0]) {
          c.drawArc(Rect.fromCenter(center: Offset(cx + side * ex, ey), width: r * 0.24, height: r * 0.16), 0.15, math.pi - 0.3, false, line);
        }
      default:
        final big = mood == MascotMood.cheering ? 1.12 : (mood == MascotMood.worried ? 0.92 : 1.0);
        for (final side in [-1.0, 1.0]) {
          final center = Offset(cx + side * ex, ey);
          final h = r * 0.3 * big * (1 - blink * 0.92);
          c.drawOval(Rect.fromCenter(center: center, width: r * 0.21 * big, height: h), ink);
          if (blink < 0.5) {
            c.drawCircle(center.translate(r * 0.035, -h * 0.22), r * 0.045 * big, Paint()..color = Colors.white);
          }
        }
    }

    // Worried brows: inner ends raised.
    if (mood == MascotMood.worried) {
      for (final side in [-1.0, 1.0]) {
        c.drawLine(Offset(cx + side * r * 0.42, ey - r * 0.22), Offset(cx + side * r * 0.17, ey - r * 0.32), line);
      }
      final drop = Path()
        ..moveTo(cx + r * 0.62, cy - r * 0.52)
        ..quadraticBezierTo(cx + r * 0.52, cy - r * 0.34, cx + r * 0.6, cy - r * 0.3)
        ..quadraticBezierTo(cx + r * 0.7, cy - r * 0.34, cx + r * 0.62, cy - r * 0.52);
      c.drawPath(drop, Paint()..color = _sweat);
    }

    // Mouth.
    final my = cy + r * 0.22;
    switch (mood) {
      case MascotMood.happy:
      case MascotMood.waving:
        final p = Path()
          ..moveTo(cx - r * 0.2, my)
          ..quadraticBezierTo(cx, my + r * 0.22, cx + r * 0.2, my);
        c.drawPath(p, line);
      case MascotMood.proud:
      case MascotMood.cheering:
        final w = mood == MascotMood.cheering ? 0.27 : 0.23;
        final d = mood == MascotMood.cheering ? 0.34 : 0.26;
        final mouth = Path()
          ..moveTo(cx - r * w, my - r * 0.03)
          ..quadraticBezierTo(cx, my - r * 0.07, cx + r * w, my - r * 0.03)
          ..quadraticBezierTo(cx + r * w * 0.9, my + r * d, cx, my + r * d)
          ..quadraticBezierTo(cx - r * w * 0.9, my + r * d, cx - r * w, my - r * 0.03)
          ..close();
        c.drawPath(mouth, ink);
        c.save();
        c.clipPath(mouth);
        c.drawOval(Rect.fromCenter(center: Offset(cx, my + r * d), width: r * w * 1.3, height: r * d * 0.9), Paint()..color = _tongue);
        c.restore();
      case MascotMood.worried:
        final p = Path()..moveTo(cx - r * 0.17, my + r * 0.08);
        for (var i = 1; i <= 4; i++) {
          p.lineTo(cx - r * 0.17 + i * r * 0.085, my + r * (i.isOdd ? 0.02 : 0.08));
        }
        c.drawPath(p, line..strokeWidth = r * 0.06);
      case MascotMood.sleepy:
        c.drawOval(Rect.fromCenter(center: Offset(cx, my + r * 0.06), width: r * 0.12, height: r * 0.14), ink);
    }
  }

  void _zzz(Canvas c, double cx, double cy, double r, double v) {
    for (var i = 0; i < 2; i++) {
      final k = (v + i * 0.5) % 1.0;
      final h = r * (0.22 + k * 0.18);
      final o = Offset(cx + r * (0.8 + k * 0.35), cy - r * (0.8 + k * 0.6));
      final z = Path()
        ..moveTo(o.dx, o.dy)
        ..lineTo(o.dx + h, o.dy)
        ..lineTo(o.dx, o.dy + h)
        ..lineTo(o.dx + h, o.dy + h);
      c.drawPath(
        z,
        Paint()
          ..color = const Color(0xFF64748B).withValues(alpha: (1 - k).clamp(0.0, 1.0))
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = r * 0.07,
      );
    }
  }

  void _sparkle(Canvas c, Offset o, double size, double v) {
    final k = 0.7 + 0.3 * math.sin(v * 2 * math.pi * 2);
    final s = size * k;
    final p = Path()
      ..moveTo(o.dx, o.dy - s)
      ..quadraticBezierTo(o.dx, o.dy, o.dx + s, o.dy)
      ..quadraticBezierTo(o.dx, o.dy, o.dx, o.dy + s)
      ..quadraticBezierTo(o.dx, o.dy, o.dx - s, o.dy)
      ..quadraticBezierTo(o.dx, o.dy, o.dx, o.dy - s)
      ..close();
    c.drawPath(p, Paint()..color = const Color(0xFFFFB800));
  }

  @override
  bool shouldRepaint(CoinPainter old) => old.mood != mood || old.look != look;
}
