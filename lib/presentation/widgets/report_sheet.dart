import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import '../../core/services/report_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/share_file.dart';
import '../../providers/app_provider.dart';

/// Pick a month, then share it as CSV (spreadsheets, tax) or PDF.
class ReportSheet extends StatefulWidget {
  const ReportSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.surface,
        builder: (_) => const ReportSheet(),
      );

  @override
  State<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<ReportSheet> {
  late DateTime _month;
  String? _working; // 'csv' | 'pdf'

  @override
  void initState() {
    super.initState();
    final m = context.read<AppProvider>().selectedMonth;
    _month = DateTime(m.year, m.month);
  }

  /// Months that have transactions, newest first (always includes the chosen one).
  List<DateTime> _months(AppProvider app) {
    final set = {for (final t in app.transactions) DateTime(t.date.year, t.date.month), _month};
    return set.toList()..sort((a, b) => b.compareTo(a));
  }

  Future<void> _export(String kind) async {
    final app = context.read<AppProvider>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _working = kind);
    try {
      final f = File(p.join((await getTemporaryDirectory()).path, ReportService.fileName(_month, kind)));
      if (kind == 'csv') {
        await f.writeAsString(ReportService.csv(app, _month), encoding: utf8);
      } else {
        await f.writeAsBytes(await ReportService.pdf(app, _month));
      }
      final saved = await shareOrSaveFile(f, subject: 'Actual Track ${DateFormat('MMMM yyyy').format(_month)}');
      if (saved != null) messenger.showSnackBar(SnackBar(content: Text('Saved to $saved'), backgroundColor: AppColors.emerald));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Report failed: $e'), backgroundColor: AppColors.coral));
    } finally {
      if (mounted) setState(() => _working = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final count = ReportService.transactions(app, _month).length;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Monthly report', style: AppTypography.heading3),
            const SizedBox(height: 4),
            Text('CSV opens in Excel or Google Sheets. PDF is ready to share or print.',
                style: AppTypography.caption.copyWith(color: AppColors.textMuted)),
            const SizedBox(height: 14),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final m in _months(app))
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(DateFormat('MMM yyyy').format(m)),
                        selected: m == _month,
                        onSelected: (_) => setState(() => _month = m),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text('$count transactions', style: AppTypography.caption.copyWith(color: AppColors.textSecondary)),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _working != null ? null : () => _export('csv'),
                  icon: _working == 'csv'
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.table_chart_outlined, size: 18),
                  label: const Text('CSV'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _working != null ? null : () => _export('pdf'),
                  icon: _working == 'pdf'
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: const Text('PDF'),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
