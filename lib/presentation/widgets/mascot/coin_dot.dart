import 'package:flutter/material.dart';

/// Small gold coin used next to coin counts (instead of an emoji, which
/// renders differently on every phone).
class CoinDot extends StatelessWidget {
  final double size;
  const CoinDot({super.key, this.size = 16});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFFFFD84D),
        border: Border.all(color: const Color(0xFFE0A21B), width: size * 0.14),
      ),
    );
  }
}
