import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/services/notification_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../providers/app_provider.dart';

/// Settings → Notifications.
class NotificationSettingsCard extends StatelessWidget {
  const NotificationSettingsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final n = context.watch<NotificationService>();
    if (!n.supported) return const SizedBox.shrink();
    final app = context.read<AppProvider>();
    void changed() => n.scheduleUpdate(app);
    final time = TimeOfDay(hour: n.dailyHour, minute: n.dailyMinute).format(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.notifications_active_outlined, color: AppColors.emerald, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text('Notifications', style: AppTypography.bodyBold.copyWith(fontSize: 14))),
            Switch(value: n.enabled, onChanged: (v) async {
              await n.setEnabled(v);
              changed();
            }),
          ]),
          Text('Spending by category with a tip. Worked out on your phone, no AI needed.',
              style: AppTypography.caption.copyWith(color: AppColors.textMuted)),
          if (n.enabled) ...[
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Daily summary'),
              subtitle: Text('Every day at $time'),
              value: n.dailyEnabled,
              onChanged: (v) async {
                await n.setDaily(v);
                changed();
              },
            ),
            if (n.dailyEnabled)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.schedule, size: 16),
                  label: const Text('Change time'),
                  onPressed: () async {
                    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: n.dailyHour, minute: n.dailyMinute));
                    if (t != null) {
                      await n.setDailyTime(t.hour, t.minute);
                      changed();
                    }
                  },
                ),
              ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Weekly summary'),
              subtitle: const Text('Sunday 8 PM, compared with last week'),
              value: n.weeklyEnabled,
              onChanged: (v) async {
                await n.setWeekly(v);
                changed();
              },
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Budget alerts'),
              subtitle: const Text('When an envelope reaches 80% or goes over'),
              value: n.alertsEnabled,
              onChanged: n.setAlerts,
            ),
            TextButton(onPressed: () => n.showNow(app), child: const Text("Show today's summary now")),
          ],
        ],
      ),
    );
  }
}
