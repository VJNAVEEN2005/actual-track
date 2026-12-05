import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../providers/app_provider.dart';
import '../../providers/goals_provider.dart';
import 'sikka_rewards.dart';
import 'subscription_tracker.dart';

/// One backup file on the phone.
class BackupFile {
  final File file;
  final DateTime date;
  final bool isSafetyCopy; // taken just before a restore
  BackupFile(this.file, this.date, this.isSafetyCopy);
}

/// What a backup holds, read before restoring so the user sees what they get.
class BackupSummary {
  final int accounts;
  final int categories;
  final int transactions;
  final DateTime? exportedAt;
  BackupSummary(this.accounts, this.categories, this.transactions, this.exportedAt);
}

/// Daily automatic backups (last [keepDaily] days) plus a safety copy before
/// every restore, so a restore can always be undone.
class BackupService {
  static const keepDaily = 7;
  static const _keepSafety = 3;

  static Future<Directory> _dir() async {
    final d = Directory(p.join((await getApplicationSupportDirectory()).path, 'backups'));
    if (!d.existsSync()) await d.create(recursive: true);
    return d;
  }

  static String _day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Saved backups, newest first.
  static Future<List<BackupFile>> list() async {
    final out = <BackupFile>[];
    for (final f in (await _dir()).listSync().whereType<File>()) {
      final name = p.basename(f.path);
      if (!name.endsWith('.json')) continue;
      // The day in the name decides order (file times can be equal or reset by copies).
      final day = name.startsWith('auto_') ? DateTime.tryParse(name.substring(5, 15)) : null;
      final date = day == null ? f.lastModifiedSync() : DateTime(day.year, day.month, day.day, 12);
      out.add(BackupFile(f, date, name.startsWith('before_restore_')));
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }

  /// Writes today's backup if there isn't one yet. Never writes an empty ledger,
  /// so a wiped phone can't push the good backups out.
  static Future<void> autoBackupIfDue(AppProvider app, [DateTime? now]) async {
    try {
      if (app.transactions.isEmpty && app.accounts.isEmpty) return;
      final dir = await _dir();
      final today = File(p.join(dir.path, 'auto_${_day(now ?? DateTime.now())}.json'));
      if (today.existsSync()) return;
      await _writeAtomic(today, await app.exportBackup());
      await _prune('auto_', keepDaily);
    } catch (e) {
      debugPrint('Auto backup failed: $e');
    }
  }

  /// A backup file to share (Drive, WhatsApp, Files...).
  static Future<File> exportNow(AppProvider app) async {
    final now = DateTime.now();
    final f = File(p.join((await getTemporaryDirectory()).path,
        'ActualTrack_Backup_${_day(now)}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}.json'));
    await f.writeAsString(await app.exportBackup());
    return f;
  }

  /// Checks a backup's contents without changing anything. Throws a readable message.
  static BackupSummary inspect(String raw) {
    final Object? data;
    try {
      data = jsonDecode(raw);
    } catch (_) {
      throw const FormatException('This file is not an Actual Track backup (not JSON).');
    }
    if (data is! Map || data['accounts'] is! List || data['categories'] is! List || data['transactions'] is! List) {
      throw const FormatException('This file is not an Actual Track backup.');
    }
    return BackupSummary(
      (data['accounts'] as List).length,
      (data['categories'] as List).length,
      (data['transactions'] as List).length,
      DateTime.tryParse('${data['exportedAt']}'),
    );
  }

  /// Replaces the ledger with [raw], keeping a safety copy of the current data first.
  static Future<void> restore(AppProvider app, String raw) async {
    inspect(raw);
    final dir = await _dir();
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
    await _writeAtomic(File(p.join(dir.path, 'before_restore_$stamp.json')), await app.exportBackup());
    await _prune('before_restore_', _keepSafety);
    await app.importBackup(raw);
    // Goals and Sikka's coins ride along in the backup's settings.
    await GoalsProvider.instance.load();
    await SikkaRewards.instance.load();
    await SubscriptionTracker.instance.load();
  }

  static Future<void> _writeAtomic(File f, String data) async {
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(data, flush: true);
    await tmp.rename(f.path);
  }

  static Future<void> _prune(String prefix, int keep) async {
    final files = (await list()).where((b) => p.basename(b.file.path).startsWith(prefix)).toList();
    for (final b in files.skip(keep)) {
      await b.file.delete();
    }
  }
}
