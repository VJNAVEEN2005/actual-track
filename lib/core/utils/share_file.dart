import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Phones: opens the share sheet (Drive, Files, WhatsApp, email...) and returns null.
/// Desktop: copies the file to Documents and returns where it went.
Future<String?> shareOrSaveFile(File file, {String? subject}) async {
  if (Platform.isAndroid || Platform.isIOS) {
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], subject: subject));
    return null;
  }
  final docs = await getApplicationDocumentsDirectory();
  return (await file.copy(p.join(docs.path, p.basename(file.path)))).path;
}
