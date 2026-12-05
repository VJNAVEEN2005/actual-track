import 'package:flutter/material.dart';
import 'coin_mascot.dart';

/// Sikka springing into an empty screen, then idling in [mood].
class MascotPopIn extends StatelessWidget {
  final MascotMood mood;
  final double size;
  const MascotPopIn({super.key, this.mood = MascotMood.waving, this.size = 96});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 900),
      curve: Curves.elasticOut,
      builder: (_, v, child) => Transform.scale(scale: v, alignment: Alignment.bottomCenter, child: child),
      child: CoinMascot(mood: mood, size: size),
    );
  }
}
