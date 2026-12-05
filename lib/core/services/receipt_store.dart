import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../data/local/db_helper.dart';

/// Bill photos attached to transactions. Files live in the app's private
/// folder (appSupport/receipts); the transaction-id -> file name map is kept
/// in app_settings as 'receipts'. Photos are not part of JSON backups.
class ReceiptStore extends ChangeNotifier {
  static final ReceiptStore instance = ReceiptStore._();
  ReceiptStore._();

  Map<String, String> _files = {};
  Directory? _dir;

  Future<Directory> _folder() async {
    final d = _dir ??= Directory(p.join((await getApplicationSupportDirectory()).path, 'receipts'));
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<void> load() async {
    final m = await DbHelper.instance.getJson('receipts');
    _files = m is Map ? {for (final e in m.entries) '${e.key}': '${e.value}'} : {};
    await _folder();
    notifyListeners();
  }

  bool has(String txId) => _files.containsKey(txId);

  /// The photo for a transaction, or null if none (or the file went missing).
  File? fileFor(String txId) {
    final name = _files[txId];
    final dir = _dir;
    if (name == null || dir == null) return null;
    final f = File(p.join(dir.path, name));
    return f.existsSync() ? f : null;
  }

  /// Copies [source] into the receipts folder, replacing any earlier photo.
  Future<void> attach(String txId, File source) async {
    final dir = await _folder();
    final ext = p.extension(source.path).isEmpty ? '.jpg' : p.extension(source.path);
    final name = '${txId}_${DateTime.now().millisecondsSinceEpoch}$ext';
    await source.copy(p.join(dir.path, name));
    final old = _files[txId];
    _files[txId] = name;
    await DbHelper.instance.setJson('receipts', _files);
    if (old != null) await _deleteFile(dir, old);
    notifyListeners();
  }

  Future<void> remove(String txId) async {
    final name = _files.remove(txId);
    if (name == null) return;
    await DbHelper.instance.setJson('receipts', _files);
    await _deleteFile(await _folder(), name);
    notifyListeners();
  }

  Future<void> _deleteFile(Directory dir, String name) async {
    try {
      await File(p.join(dir.path, name)).delete();
    } catch (_) {}
  }
}
