import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import '../../data/local/db_helper.dart';
import '../../providers/app_provider.dart';
import 'spending_insights.dart';
import 'subscription_tracker.dart';

/// Phone notifications: envelope alerts (80% / over budget) and daily + weekly
/// spending summaries with a tip. Everything is computed on the phone.
///
/// Scheduled summaries are rebuilt whenever the ledger changes, so their text
/// always matches what's recorded (data only changes while the app is used).
class NotificationService extends ChangeNotifier {
  static final NotificationService instance = NotificationService._();
  NotificationService._();

  static const _dailyId = 100;
  static const _weeklyId = 101;
  static const _alertBase = 1000;
  static const _renewBase = 3000; // up to 50 subscription reminders

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  bool enabled = true;
  bool dailyEnabled = true;
  bool weeklyEnabled = true;
  bool alertsEnabled = true;
  int dailyHour = 21;
  int dailyMinute = 0;

  bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Called with the notification's payload when the user taps one.
  void Function(String payload)? onTap;

  Future<void> init() async {
    final db = DbHelper.instance;
    enabled = (await db.getSetting('notif_enabled')) != 'false';
    dailyEnabled = (await db.getSetting('notif_daily')) != 'false';
    weeklyEnabled = (await db.getSetting('notif_weekly')) != 'false';
    alertsEnabled = (await db.getSetting('notif_alerts')) != 'false';
    final time = (await db.getSetting('notif_daily_time'))?.split(':');
    if (time != null && time.length == 2) {
      dailyHour = int.tryParse(time[0]) ?? 21;
      dailyMinute = int.tryParse(time[1]) ?? 0;
    }
    if (!supported) return;

    tzdata.initializeTimeZones();
    try {
      final local = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(local.identifier));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
    }

    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      ),
      onDidReceiveNotificationResponse: (r) => onTap?.call(r.payload ?? ''),
    );
    _ready = true;

    // App opened by tapping a notification.
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      final payload = launch!.notificationResponse?.payload ?? '';
      Future.delayed(const Duration(milliseconds: 800), () => onTap?.call(payload));
    }

    // Ask once (Android 13+ / iOS). The user can turn it off in Settings.
    if (enabled && (await db.getSetting('notif_permission_asked')) == null) {
      await db.setSetting('notif_permission_asked', 'true');
      await requestPermission();
    }
    notifyListeners();
  }

  Future<bool> requestPermission() async {
    if (!_ready) return false;
    if (Platform.isAndroid) {
      return await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission() ?? false;
    }
    return await _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.requestPermissions(alert: true, badge: true, sound: true) ?? false;
  }

  NotificationDetails _details(String channel, String name, String desc, {bool important = false, String? body}) => NotificationDetails(
        android: AndroidNotificationDetails(
          channel,
          name,
          channelDescription: desc,
          importance: important ? Importance.high : Importance.defaultImportance,
          priority: important ? Priority.high : Priority.defaultPriority,
          styleInformation: body != null ? BigTextStyleInformation(body) : null,
        ),
        iOS: const DarwinNotificationDetails(),
      );

  // ---------------------------------------------------------------- settings

  Future<void> setEnabled(bool v) async {
    enabled = v;
    await DbHelper.instance.setSetting('notif_enabled', '$v');
    if (v) await requestPermission();
    notifyListeners();
  }

  Future<void> setDaily(bool v) async {
    dailyEnabled = v;
    await DbHelper.instance.setSetting('notif_daily', '$v');
    notifyListeners();
  }

  Future<void> setWeekly(bool v) async {
    weeklyEnabled = v;
    await DbHelper.instance.setSetting('notif_weekly', '$v');
    notifyListeners();
  }

  Future<void> setAlerts(bool v) async {
    alertsEnabled = v;
    await DbHelper.instance.setSetting('notif_alerts', '$v');
    notifyListeners();
  }

  Future<void> setDailyTime(int hour, int minute) async {
    dailyHour = hour;
    dailyMinute = minute;
    await DbHelper.instance.setSetting('notif_daily_time', '$hour:$minute');
    notifyListeners();
  }

  // ---------------------------------------------------------------- updates

  Timer? _debounce;

  /// Call when the ledger or settings change; work is batched.
  void scheduleUpdate(AppProvider p) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), () => update(p));
  }

  Future<void> update(AppProvider p) async {
    if (!_ready || p.isLoading) return;
    try {
      await _checkBudgetAlerts(p);
      await _scheduleSummaries(p);
      await _scheduleRenewals(p);
    } catch (e) {
      debugPrint('Notification update failed: $e');
    }
  }

  Future<void> _scheduleSummaries(AppProvider p) async {
    await _plugin.cancel(id: _dailyId);
    await _plugin.cancel(id: _weeklyId);
    if (!enabled) return;
    final now = tz.TZDateTime.now(tz.local);

    if (dailyEnabled) {
      var at = tz.TZDateTime(tz.local, now.year, now.month, now.day, dailyHour, dailyMinute);
      if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
      final s = SpendingInsights.daily(p, DateTime(at.year, at.month, at.day, 12));
      await _plugin.zonedSchedule(
        id: _dailyId,
        title: s.title,
        body: s.body,
        scheduledDate: at,
        notificationDetails: _details('daily_summary', 'Daily summary', 'What you spent today, by category', body: s.body),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'advice_day',
      );
    }

    if (weeklyEnabled) {
      final daysToSunday = (DateTime.sunday - now.weekday) % 7;
      var at = tz.TZDateTime(tz.local, now.year, now.month, now.day + daysToSunday, 20, 0);
      if (!at.isAfter(now)) at = at.add(const Duration(days: 7));
      final s = SpendingInsights.weekly(p, DateTime(at.year, at.month, at.day, 12));
      await _plugin.zonedSchedule(
        id: _weeklyId,
        title: s.title,
        body: s.body,
        scheduledDate: at,
        notificationDetails: _details('weekly_summary', 'Weekly summary', 'Your week by category, with advice', body: s.body),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'advice_week',
      );
    }
  }

  /// Reminders a couple of days before subscriptions the user asked about renew.
  Future<void> _scheduleRenewals(AppProvider p) async {
    for (var i = 0; i < 50; i++) {
      await _plugin.cancel(id: _renewBase + i);
    }
    if (!enabled) return;
    final tracker = SubscriptionTracker.instance;
    final now = tz.TZDateTime.now(tz.local);
    final subs = SubscriptionTracker.detect(p.transactions).where((s) => tracker.remindsFor(s.key) && !tracker.isIgnored(s.key));
    var i = 0;
    for (final s in subs.take(50)) {
      final due = s.nextDate;
      var at = tz.TZDateTime(tz.local, due.year, due.month, due.day - SubscriptionTracker.remindDaysBefore, 9);
      if (!at.isAfter(now)) continue;
      final body = '${_money(p, s.amount)} is due on ${due.day}/${due.month}. Still using it? Cancel before then if not.';
      await _plugin.zonedSchedule(
        id: _renewBase + i++,
        title: '${s.name} renews in ${SubscriptionTracker.remindDaysBefore} days',
        body: body,
        scheduledDate: at,
        notificationDetails: _details('renewals', 'Subscription reminders', 'Before a subscription renews', body: body),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'subscriptions',
      );
    }
  }

  /// Fires once per envelope per month when it crosses 80% and again at 100%.
  Future<void> _checkBudgetAlerts(AppProvider p) async {
    final db = DbHelper.instance;
    final now = DateTime.now();
    final month = '${now.year}-${now.month}';
    final raw = await db.getSetting('notif_alert_levels');
    final firstRun = raw == null;
    Map<String, dynamic> levels = {};
    try {
      levels = raw == null ? {} : Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {}
    if (levels['month'] != month) levels = {'month': month};

    final ratios = SpendingInsights.envelopeRatios(p, now);
    var changed = firstRun;
    for (final c in p.categories) {
      final r = ratios[c.id];
      if (r == null) continue;
      final level = r >= 1 ? 100 : (r >= 0.8 ? 80 : 0);
      final prev = (levels[c.id] as num?)?.toInt() ?? 0;
      if (level != prev) {
        levels[c.id] = level;
        changed = true;
      }
      // Don't flood a new install with alerts for envelopes that were already over.
      if (firstRun || level <= prev || !enabled || !alertsEnabled) continue;
      final spent = c.budgeted * r;
      final title = level == 100 ? 'Uh oh! ${c.name} is over budget' : 'Careful! ${c.name} is at ${(r * 100).round()}%';
      final body = level == 100
          ? 'Spent ${_money(p, spent)} of ${_money(p, c.budgeted)}.\n🪙 Sikka: ${SpendingInsights.advice(p, now)}'
          : '${_money(p, c.budgeted - spent)} left for the month.\n🪙 Sikka: ${SpendingInsights.advice(p, now)}';
      await _plugin.show(
        id: _alertBase + c.id.hashCode.abs() % 100000,
        title: title,
        body: body,
        notificationDetails: _details('budget_alerts', 'Budget alerts', 'When an envelope is nearly used up or over budget', important: true, body: body),
        payload: 'advice_budget',
      );
    }
    if (changed) await db.setSetting('notif_alert_levels', jsonEncode(levels));
  }

  String _money(AppProvider p, double v) => '${p.currencySymbol}${v.toStringAsFixed(0)}';

  /// Shows today's summary right now (the "Send a test" button).
  Future<void> showNow(AppProvider p) async {
    if (!_ready) return;
    await requestPermission();
    final s = SpendingInsights.daily(p, DateTime.now());
    await _plugin.show(
      id: 99,
      title: s.title,
      body: s.body,
      notificationDetails: _details('daily_summary', 'Daily summary', 'What you spent today, by category', body: s.body),
      payload: 'advice_day',
    );
  }
}
