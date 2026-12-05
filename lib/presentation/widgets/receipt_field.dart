import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/services/receipt_store.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

/// "Receipt" row in the edit sheet: take or pick a bill photo, view it, remove it.
class ReceiptField extends StatelessWidget {
  final String txId;
  const ReceiptField({super.key, required this.txId});

  Future<void> _pick(BuildContext context, ImageSource source) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final x = await ImagePicker().pickImage(source: source, imageQuality: 80, maxWidth: 2000);
      if (x == null) return;
      await ReceiptStore.instance.attach(txId, File(x.path));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not add the photo: $e')));
    }
  }

  void _choose(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (Platform.isAndroid || Platform.isIOS)
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Take a photo'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pick(context, ImageSource.camera);
                },
              ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () {
                Navigator.pop(ctx);
                _pick(context, ImageSource.gallery);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ReceiptStore.instance,
      builder: (context, _) {
        final file = ReceiptStore.instance.fileFor(txId);
        return Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.surfaceSecondary, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              GestureDetector(
                onTap: file == null ? () => _choose(context) : () => ReceiptViewer.show(context, file),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: file == null
                      ? Container(
                          width: 48,
                          height: 48,
                          color: AppColors.surface,
                          child: Icon(Icons.receipt_long_outlined, color: AppColors.textMuted),
                        )
                      : Image.file(file, width: 48, height: 48, fit: BoxFit.cover, cacheWidth: 144),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Receipt', style: AppTypography.bodyBold.copyWith(fontSize: 13)),
                    Text(
                      file == null ? 'Keep the bill for returns and warranty' : 'Tap the photo to view it',
                      style: AppTypography.caption.copyWith(color: AppColors.textMuted, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              if (file == null)
                TextButton(onPressed: () => _choose(context), child: const Text('Add'))
              else ...[
                IconButton(
                  tooltip: 'Replace photo',
                  onPressed: () => _choose(context),
                  icon: Icon(Icons.swap_horiz_rounded, color: AppColors.textSecondary),
                ),
                IconButton(
                  tooltip: 'Remove photo',
                  onPressed: () => ReceiptStore.instance.remove(txId),
                  icon: const Icon(Icons.delete_outline, color: AppColors.coral),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Full-screen, zoomable receipt photo.
class ReceiptViewer extends StatelessWidget {
  final File file;
  const ReceiptViewer({super.key, required this.file});

  static Future<void> show(BuildContext context, File file) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptViewer(file: file)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Receipt', style: TextStyle(color: Colors.white)),
      ),
      body: InteractiveViewer(
        maxScale: 6,
        child: Center(child: Image.file(file)),
      ),
    );
  }
}
