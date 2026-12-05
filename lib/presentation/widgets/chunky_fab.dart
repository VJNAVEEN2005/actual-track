import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

/// Round "add" button with a solid darker edge underneath that it presses into.
class ChunkyFab extends StatefulWidget {
  final VoidCallback onPressed;
  final IconData icon;
  final String tooltip;
  const ChunkyFab({super.key, required this.onPressed, this.icon = Icons.add, this.tooltip = 'Add transaction'});

  @override
  State<ChunkyFab> createState() => _ChunkyFabState();
}

class _ChunkyFabState extends State<ChunkyFab> {
  static const _size = 58.0;
  static const _lip = 5.0;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        label: widget.tooltip,
        child: GestureDetector(
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: widget.onPressed,
          child: SizedBox(
            width: _size,
            height: _size + _lip,
            child: Stack(
              children: [
                Positioned(
                  top: _lip,
                  child: Container(
                    width: _size,
                    height: _size,
                    decoration: const BoxDecoration(color: Color(0xFF168A47), shape: BoxShape.circle),
                  ),
                ),
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 70),
                  top: _down ? _lip : 0,
                  child: Container(
                    width: _size,
                    height: _size,
                    decoration: BoxDecoration(
                      color: AppColors.emerald,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                    ),
                    child: Icon(widget.icon, color: Colors.white, size: 30, weight: 800),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
