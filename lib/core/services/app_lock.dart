import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import '../../data/local/db_helper.dart';

/// Optional lock: fingerprint, face, or the phone's PIN/pattern as fallback.
/// Locks on start and when the app comes back after [grace] in the background.
class AppLock extends ChangeNotifier with WidgetsBindingObserver {
  static final AppLock instance = AppLock._();
  AppLock._();

  /// File pickers and share sheets put the app in the background briefly, so
  /// only lock again after this long away.
  static const grace = Duration(seconds: 60);

  final _auth = LocalAuthentication();
  bool _enabled = false;
  bool _locked = false;
  bool _busy = false;
  DateTime? _pausedAt;

  bool get enabled => _enabled;
  bool get locked => _locked;

  Future<void> load() async {
    try {
      _enabled = await DbHelper.instance.getSetting('app_lock') == 'true';
    } catch (_) {}
    _locked = _enabled;
    WidgetsBinding.instance.addObserver(this);
  }

  Future<bool> isSupported() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// Turning it on asks for a successful unlock first, so nobody locks
  /// themselves out with a sensor that doesn't work.
  Future<String?> setEnabled(bool v) async {
    if (v) {
      if (!await isSupported()) return 'This device has no fingerprint, face or screen lock set up.';
      if (!await _prompt('Confirm it\'s you to turn on App Lock')) return 'App Lock was not turned on.';
    }
    _enabled = v;
    await DbHelper.instance.setSetting('app_lock', '$v');
    notifyListeners();
    return null;
  }

  Future<void> unlock() async {
    if (await _prompt('Unlock Actual Track')) {
      _locked = false;
      notifyListeners();
    }
  }

  Future<bool> _prompt(String reason) async {
    if (_busy) return false;
    _busy = true;
    try {
      return await _auth.authenticate(localizedReason: reason, persistAcrossBackgrounding: true);
    } catch (e) {
      debugPrint('App lock: $e');
      return false;
    } finally {
      _busy = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_enabled || _busy) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _pausedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final away = _pausedAt == null ? Duration.zero : DateTime.now().difference(_pausedAt!);
      _pausedAt = null;
      if (away >= grace && !_locked) {
        _locked = true;
        notifyListeners();
      }
    }
  }
}
