import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/services/backup_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/services/app_lock.dart';
import '../../core/utils/share_file.dart';
import '../../providers/app_provider.dart';
import '../widgets/notification_settings_card.dart';
import '../widgets/report_sheet.dart';
import 'ai_settings_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: error ? AppColors.coral : AppColors.emerald),
    );
  }

  /// Phones: share the file (save to Drive, Files, WhatsApp...). Desktop: save to Documents.
  Future<void> _exportBackup() async {
    try {
      final app = context.read<AppProvider>();
      final saved = await shareOrSaveFile(await BackupService.exportNow(app), subject: 'Actual Track backup');
      if (saved != null) _snack('Backup saved to $saved');
    } catch (e) {
      _snack('Backup failed: $e', error: true);
    }
  }

  Future<void> _restoreFromFile() async {
    try {
      final res = await FilePicker.pickFiles(type: FileType.any, withData: true);
      final bytes = res?.files.single.bytes;
      if (bytes == null) return;
      await _confirmRestore(utf8.decode(bytes), res!.files.single.name);
    } catch (e) {
      _snack('$e'.replaceFirst('FormatException: ', ''), error: true);
    }
  }

  Future<void> _showAutoBackups() async {
    final backups = await BackupService.list();
    if (!mounted) return;
    final picked = await showModalBottomSheet<BackupFile>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            Text('Saved backups', style: AppTypography.heading3),
            const SizedBox(height: 4),
            Text('Made automatically once a day (last ${BackupService.keepDaily} days), and before every restore.',
                style: AppTypography.caption.copyWith(color: AppColors.textMuted)),
            const SizedBox(height: 8),
            if (backups.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text('No backups yet. One is made each day you open the app.')),
            for (final b in backups)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(b.isSafetyCopy ? Icons.restore_rounded : Icons.event_available_rounded, color: AppColors.purple),
                title: Text(DateFormat(b.isSafetyCopy ? 'd MMM yyyy, h:mm a' : 'd MMM yyyy').format(b.date)),
                subtitle: Text(b.isSafetyCopy ? 'Taken before a restore' : 'Daily backup'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(ctx, b),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    try {
      await _confirmRestore(await picked.file.readAsString(), DateFormat(picked.isSafetyCopy ? 'd MMM yyyy, h:mm a' : 'd MMM yyyy').format(picked.date));
    } catch (e) {
      _snack('$e'.replaceFirst('FormatException: ', ''), error: true);
    }
  }

  /// Shows what will change before replacing anything.
  Future<void> _confirmRestore(String raw, String source) async {
    final app = context.read<AppProvider>();
    final s = BackupService.inspect(raw);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Restore this backup?'),
        content: Text(
          'From: $source\n\n'
          'Backup: ${s.transactions} transactions, ${s.accounts} accounts, ${s.categories} envelopes.\n'
          'Now: ${app.transactions.length} transactions, ${app.accounts.length} accounts, ${app.categories.length} envelopes.\n\n'
          'Your current data will be replaced. A copy of it is saved first, so you can undo this from "Saved backups".',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Restore')),
        ],
      ),
    );
    if (ok != true) return;
    await BackupService.restore(app, raw);
    _snack('Backup restored. ${s.transactions} transactions loaded.');
  }

  void _confirmClearData() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Clear All Data?'),
        content: const Text(
          'This will remove all accounts, categories, and transactions so you can start completely fresh with zero data. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              await context.read<AppProvider>().clearAllData();
              if (context.mounted) {
                Navigator.of(context).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('All data cleared. Starting fresh!')),
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.coral, foregroundColor: Colors.white),
            child: const Text('Clear Everything'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final isDesktop = MediaQuery.of(context).size.width >= 800;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: isDesktop ? 24 : 16,
          vertical: isDesktop ? 24 : 16,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            if (!isDesktop) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Settings', style: AppTypography.heading2.copyWith(fontSize: 20)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSecondary,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.shield_outlined, size: 14, color: AppColors.emerald),
                        const SizedBox(width: 4),
                        Text(
                          'Local-First',
                          style: AppTypography.caption.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                'Preferences, envelopes & local data',
                style: AppTypography.caption.copyWith(color: AppColors.textMuted),
              ),
            ] else ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Settings & Preferences', style: AppTypography.heading1),
                      const SizedBox(height: 4),
                      Text(
                        'Configure budgeting rules, backup options, and local database settings',
                        style: AppTypography.subtitle,
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSecondary,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.shield_outlined, size: 16, color: AppColors.emerald),
                        const SizedBox(width: 6),
                        Text(
                          '100% Local-First',
                          style: AppTypography.caption.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 20),

            // AI assistant entry
            Material(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: AppColors.border),
                ),
                leading: const Icon(Icons.auto_awesome, color: AppColors.emerald),
                title: Text('AI Assistant', style: AppTypography.bodyBold.copyWith(fontSize: 14)),
                subtitle: const Text('Sign in with ChatGPT, or add a Gemini / OpenRouter key. Pick the model.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => AiSettingsScreen.open(context),
              ),
            ),
            const SizedBox(height: 20),
            const NotificationSettingsCard(),

            // Section 0: Customisation
            _buildSectionCard(
              title: 'Preferences',
              subtitle: 'Customise how Actual Track works for you. Changing these never deletes any data.',
              icon: Icons.tune_rounded,
              iconColor: AppColors.cobalt,
              children: [
                Row(
                  children: [
                    Icon(Icons.dark_mode_outlined, size: 20, color: AppColors.textSecondary),
                    const SizedBox(width: 12),
                    Expanded(child: Text('Appearance', style: AppTypography.bodyBold.copyWith(fontSize: 13))),
                  ],
                ),
                const SizedBox(height: 10),
                ListenableBuilder(
                  listenable: ThemeController.instance,
                  builder: (context, _) => SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ThemeMode>(
                      showSelectedIcon: false,
                      style: const ButtonStyle(visualDensity: VisualDensity.compact),
                      segments: const [
                        ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
                        ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                        ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                      ],
                      selected: {ThemeController.instance.mode},
                      onSelectionChanged: (s) => ThemeController.instance.setMode(s.first),
                    ),
                  ),
                ),
                Divider(height: 24, color: AppColors.border),
                ListenableBuilder(
                  listenable: AppLock.instance,
                  builder: (context, _) => Row(
                    children: [
                      Icon(Icons.fingerprint_rounded, size: 20, color: AppColors.textSecondary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('App Lock', style: AppTypography.bodyBold.copyWith(fontSize: 13)),
                            const SizedBox(height: 2),
                            Text(
                              'Ask for fingerprint, face or screen lock when the app opens.',
                              style: AppTypography.caption.copyWith(color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: AppLock.instance.enabled,
                        activeThumbColor: AppColors.emerald,
                        onChanged: (v) async {
                          final messenger = ScaffoldMessenger.of(context);
                          final error = await AppLock.instance.setEnabled(v);
                          if (error != null) messenger.showSnackBar(SnackBar(content: Text(error)));
                        },
                      ),
                    ],
                  ),
                ),
                Divider(height: 24, color: AppColors.border),
                Row(
                  children: [
                    Icon(Icons.payments_outlined, size: 20, color: AppColors.textSecondary),
                    const SizedBox(width: 12),
                    Expanded(child: Text('Currency symbol', style: AppTypography.bodyBold.copyWith(fontSize: 13))),
                    DropdownButton<String>(
                      value: provider.currencySymbol,
                      underline: const SizedBox.shrink(),
                      items: const ['₹', '\$', '€', '£', '¥', 'AED ', 'Rs ']
                          .map((c) => DropdownMenuItem(value: c, child: Text(c.trim())))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) provider.setCurrencySymbol(v);
                      },
                    ),
                  ],
                ),
                Divider(height: 24, color: AppColors.border),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: provider.autoMonthlyReset,
                  onChanged: provider.setAutoMonthlyReset,
                  activeThumbColor: AppColors.emerald,
                  title: Text('Auto-reset envelopes every month', style: AppTypography.bodyBold.copyWith(fontSize: 13)),
                  subtitle: Text(
                    'On: each envelope starts fresh on the 1st. Off: spending carries over until you reset manually.',
                    style: AppTypography.caption.copyWith(color: AppColors.textSecondary),
                  ),
                ),
                Divider(height: 24, color: AppColors.border),
                Row(
                  children: [
                    Icon(Icons.restart_alt_rounded, size: 20, color: AppColors.textSecondary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text('Reset all envelopes now', style: AppTypography.bodyBold.copyWith(fontSize: 13)),
                    ),
                    OutlinedButton(
                      onPressed: provider.categories.isEmpty
                          ? null
                          : () async {
                              await provider.resetAllEnvelopes();
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('All envelopes reset. Transactions kept.')),
                                );
                              }
                            },
                      child: const Text('Reset'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Section 1: Budgeting & Investment Logic
            _buildSectionCard(
              title: 'Budgeting & Ledger Logic',
              subtitle: 'Zero-based budgeting separates liquid spending cash from fluctuating off-budget investments.',
              icon: Icons.account_balance_wallet_outlined,
              iconColor: AppColors.emerald,
              children: [
                _buildInfoRow(
                  icon: Icons.pie_chart_outline_rounded,
                  title: 'Investment Separation (Off-Budget)',
                  value: 'Excluded from Net Liquidity',
                  description: 'Accounts marked as "Investment / Vault" (e.g. Zerodha, Groww, Stocks, Mutual Funds, Crypto) fluctuate with market prices and are tracked separately so they never artificially inflate your spendable budget.',
                ),
                const SizedBox(height: 14),
                Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 14),
                _buildInfoRow(
                  icon: Icons.all_inbox_rounded,
                  title: 'Zero-Based Envelope Methodology',
                  value: 'Every Rupee Has a Job',
                  description: 'Your monthly income is distributed into custom envelopes (Living, Rent, Food, Travel). Available to Budget drops to ₹0 when all income is allocated.',
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Section 3: Data & Offline Backup Management
            _buildSectionCard(
              title: 'Data Safety & Local Storage',
              subtitle: 'Actual Track operates 100% offline with zero cloud dependency. Your data stays strictly on your machine.',
              icon: Icons.storage_rounded,
              iconColor: AppColors.purple,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSecondary,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.folder_special_outlined, size: 24, color: AppColors.purple),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Windows SQLite Database Location', style: AppTypography.caption.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text(
                              Platform.isWindows
                                  ? '%APPDATA%\\com.example\\expense_tracker\\actual_expense_tracker.db'
                                  : 'Application Support / Local App Storage',
                              style: TextStyle(fontSize: 11, fontFamily: 'monospace', color: AppColors.textSecondary),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Safe upon updates, and backed up automatically every day. Use "Back up now" to keep a copy off the phone (Drive, email, WhatsApp).',
                              style: AppTypography.caption.copyWith(color: AppColors.emerald, fontWeight: FontWeight.w600, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _exportBackup,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.cobalt,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.cloud_download_outlined, size: 18),
                      label: const Text('Back up now'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _restoreFromFile,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        side: BorderSide(color: AppColors.border),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.upload_file_outlined, size: 18),
                      label: const Text('Restore from file'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _showAutoBackups,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        side: BorderSide(color: AppColors.border),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.history_rounded, size: 18),
                      label: const Text('Saved backups'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => ReportSheet.show(context),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        side: BorderSide(color: AppColors.border),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.summarize_outlined, size: 18),
                      label: const Text('Monthly report (CSV / PDF)'),
                    ),
                    TextButton.icon(
                      onPressed: _confirmClearData,
                      style: TextButton.styleFrom(foregroundColor: AppColors.coral),
                      icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                      label: const Text('Clear All Data'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Section 4: App Info
            Center(
              child: Column(
                children: [
                  Text(
                    'Actual Track v1.5.0 • Local-First Zero-Based Ledger',
                    style: AppTypography.caption.copyWith(color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '100% Private & Offline • Zero Cloud Dependency',
                    style: AppTypography.caption.copyWith(color: AppColors.textMuted, fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required List<Widget> children,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: iconColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTypography.heading3.copyWith(fontSize: 16)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: AppTypography.caption.copyWith(color: AppColors.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          ...children,
        ],
      ),
    );
  }

  Widget _buildInfoRow({
    required IconData icon,
    required String title,
    required String value,
    required String description,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: AppColors.textSecondary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                children: [
                  Text(title, style: AppTypography.bodyBold.copyWith(fontSize: 13)),
                  Text(value, style: AppTypography.caption.copyWith(color: AppColors.emerald, fontWeight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 4),
              Text(description, style: AppTypography.caption.copyWith(color: AppColors.textSecondary)),
            ],
          ),
        ),
      ],
    );
  }
}
