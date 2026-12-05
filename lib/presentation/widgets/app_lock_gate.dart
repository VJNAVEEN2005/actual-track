import 'package:flutter/material.dart';
import '../../core/services/app_lock.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

/// Covers the app with a lock screen while [AppLock] is locked.
class AppLockGate extends StatefulWidget {
  final Widget child;
  const AppLockGate({super.key, required this.child});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> {
  final _lock = AppLock.instance;

  @override
  void initState() {
    super.initState();
    _lock.addListener(_changed);
    if (_lock.locked) WidgetsBinding.instance.addPostFrameCallback((_) => _lock.unlock());
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (_lock.locked) WidgetsBinding.instance.addPostFrameCallback((_) => _lock.unlock());
  }

  @override
  void dispose() {
    _lock.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Offstage so nothing behind the lock is readable or tappable.
        Offstage(offstage: _lock.locked, child: widget.child),
        if (_lock.locked)
          Positioned.fill(
            child: Material(
              color: AppColors.background,
              child: SafeArea(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Image.asset('assets/app_icon.jpg', width: 76, height: 76, fit: BoxFit.cover),
                      ),
                      const SizedBox(height: 20),
                      Text('Actual Track is locked', style: AppTypography.heading3),
                      const SizedBox(height: 6),
                      Text('Use your fingerprint, face or screen lock.',
                          style: AppTypography.caption.copyWith(color: AppColors.textMuted)),
                      const SizedBox(height: 24),
                      ElevatedButton.icon(
                        onPressed: _lock.unlock,
                        icon: const Icon(Icons.fingerprint_rounded),
                        label: const Text('Unlock'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
