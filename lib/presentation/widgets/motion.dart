import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/formatters.dart';

/// Damped spring as a Curve (same maths as the promo video's spring(z, w)).
/// [damping] < 1 overshoots a little; [stiffness] controls how fast it settles.
class SpringCurve extends Curve {
  final double damping;
  final double stiffness;
  const SpringCurve({this.damping = 0.72, this.stiffness = 14});

  @override
  double transformInternal(double t) {
    final wd = stiffness * math.sqrt(1 - damping * damping);
    return 1 -
        math.exp(-damping * stiffness * t) *
            (math.cos(wd * t) + (damping * stiffness / wd) * math.sin(wd * t));
  }
}

/// Shared motion tokens so every animation in the app feels like one system.
class Motion {
  static const fast = Duration(milliseconds: 220);
  static const medium = Duration(milliseconds: 420);
  static const slow = Duration(milliseconds: 750);
  static const Curve spring = SpringCurve();
  static const Curve softSpring = SpringCurve(damping: 0.85, stiffness: 11);
  static const Curve out = Curves.easeOutCubic;
}

/// Rises + fades a child in once when it first appears. [index] staggers lists.
class FadeSlideIn extends StatelessWidget {
  final Widget child;
  final int index;
  final double offset;

  const FadeSlideIn({super.key, required this.child, this.index = 0, this.offset = 28});

  @override
  Widget build(BuildContext context) {
    // ponytail: stagger capped at 8 items so long lists don't wait forever.
    final delay = index.clamp(0, 8) * 0.055;
    const run = 0.6;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: ((run + delay) * 1000).round()),
      curve: Interval(delay / (run + delay), 1, curve: Motion.spring),
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: (t * 1.6).clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, (1 - t) * offset),
          child: Transform.scale(scale: 0.96 + 0.04 * t, child: child),
        ),
      ),
    );
  }
}

/// Text that rises up through an invisible mask, like the promo's headlines.
class MaskReveal extends StatelessWidget {
  final Widget child;

  /// 0..1 progress, already curved by the caller.
  final double t;
  const MaskReveal({super.key, required this.child, required this.t});

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: FractionalTranslation(translation: Offset(0, 1.1 * (1 - t)), child: child),
    );
  }
}

/// Currency that counts up to its value and rolls smoothly on every change.
class AnimatedAmount extends StatelessWidget {
  final double value;
  final TextStyle? style;
  final String prefix;
  const AnimatedAmount(this.value, {super.key, this.style, this.prefix = ''});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutQuart,
      builder: (context, v, _) => Text('$prefix${Formatters.currency(v)}', style: style),
    );
  }
}

/// Springs down slightly while pressed and bounces back on release.
class PressScale extends StatefulWidget {
  final Widget child;
  const PressScale({super.key, required this.child});

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => setState(() => _down = true),
      onPointerUp: (_) => setState(() => _down = false),
      onPointerCancel: (_) => setState(() => _down = false),
      child: AnimatedScale(
        scale: _down ? 0.97 : 1,
        duration: _down ? const Duration(milliseconds: 90) : Motion.medium,
        curve: _down ? Curves.easeOut : Motion.spring,
        child: widget.child,
      ),
    );
  }
}

/// Progress bar that springs to its value and animates every change.
class AnimatedBar extends StatelessWidget {
  final double value;
  final double minHeight;
  final Color color;
  final Color? background;

  const AnimatedBar({
    super.key,
    required this.value,
    required this.color,
    this.minHeight = 8,
    this.background,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(minHeight),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 1000),
        curve: Motion.softSpring,
        builder: (context, v, _) => LinearProgressIndicator(
          value: v.clamp(0.0, 1.0),
          minHeight: minHeight,
          backgroundColor: background ?? AppColors.surfaceSecondary,
          valueColor: AlwaysStoppedAnimation(color),
        ),
      ),
    );
  }
}

/// Branded intro in the promo's style: the icon springs in, "Actual Track" rises
/// letter by letter through masks, then an emerald tile grows from the icon to fill
/// the screen and the app is revealed. Waits for [ready] before handing over.
class SplashGate extends StatefulWidget {
  final bool ready;
  final Widget child;

  const SplashGate({super.key, required this.ready, required this.child});

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> with TickerProviderStateMixin {
  static const _intro = Duration(milliseconds: 1500);
  late final AnimationController _c = AnimationController(vsync: this, duration: _intro)..forward();
  late final AnimationController _fill =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  bool _handedOver = false;

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((_) => _maybeFill());
    _fill.addStatusListener((s) {
      if (s == AnimationStatus.completed) setState(() => _handedOver = true);
    });
  }

  @override
  void didUpdateWidget(covariant SplashGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeFill();
  }

  void _maybeFill() {
    if (widget.ready && _c.isCompleted && !_fill.isAnimating && !_fill.isCompleted) _fill.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    _fill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 480),
      switchInCurve: Motion.out,
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: 1.06, end: 1.0).animate(a), child: child),
      ),
      child: _handedOver ? KeyedSubtree(key: const ValueKey('app'), child: widget.child) : _splash(),
    );
  }

  Widget _splash() {
    const word = 'Actual Track';
    return Scaffold(
      key: const ValueKey('splash'),
      backgroundColor: AppColors.surface,
      body: AnimatedBuilder(
        animation: Listenable.merge([_c, _fill]),
        builder: (context, _) {
          final t = _c.value;
          double phase(double a, double b, [Curve c = Motion.spring]) =>
              c.transform(Interval(a, b).transform(t));
          final icon = phase(0, 0.55, const SpringCurve(damping: 0.5, stiffness: 16));
          final tag = phase(0.55, 1);
          final size = MediaQuery.of(context).size;
          // Tile scale needed for an 84px square to cover the screen diagonal.
          final cover = (size.longestSide * 1.5) / 84;
          final fill = Curves.easeInOutCubic.transform(_fill.value);

          // SizedBox.expand: a Stack with loose constraints shrinks to its content
          // and the body puts it top-left; fill the screen so it centres.
          return SizedBox.expand(
            child: Stack(
            alignment: Alignment.center,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Transform.rotate(
                    angle: (1 - icon) * -0.35,
                    child: Transform.scale(
                      scale: icon,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: Image.asset(
                          'assets/app_icon.jpg',
                          width: 84,
                          height: 84,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.account_balance_wallet_rounded,
                            color: AppColors.emerald,
                            size: 56,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < word.length; i++)
                        MaskReveal(
                          t: phase(0.2 + i * 0.03, 0.62 + i * 0.03),
                          child: Text(
                            word[i] == ' ' ? ' ' : word[i],
                            style: AppTypography.heading1.copyWith(
                              fontSize: 34,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.8,
                              color: i >= 7 ? AppColors.emerald : AppColors.textPrimary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  ),
                  const SizedBox(height: 6),
                  MaskReveal(
                    t: tag,
                    child: Text(
                      'Give every rupee a job',
                      style: AppTypography.subtitle.copyWith(color: AppColors.textMuted),
                    ),
                  ),
                ],
              ),
              // Emerald tile grows out of the icon's spot and swallows the screen.
              if (_fill.value > 0)
                Transform.translate(
                  offset: const Offset(0, -46),
                  child: Transform.rotate(
                    angle: fill * math.pi / 4,
                    child: Transform.scale(
                      scale: 1 + fill * cover,
                      child: Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          color: AppColors.emerald,
                          borderRadius: BorderRadius.circular(22 * (1 - fill)),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
            ),
          );
        },
      ),
    );
  }
}
