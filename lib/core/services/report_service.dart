import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../data/models/transaction_model.dart';
import '../../providers/app_provider.dart';
import '../utils/formatters.dart';
import 'spending_insights.dart';

/// Monthly report as CSV (for spreadsheets / tax) or PDF (to share or print).
class ReportService {
  static DateTime _start(DateTime m) => DateTime(m.year, m.month, 1);
  static DateTime _end(DateTime m) => DateTime(m.year, m.month + 1, 1);

  static List<TransactionModel> transactions(AppProvider app, DateTime month) =>
      app.transactions.where((t) => !t.date.isBefore(_start(month)) && t.date.isBefore(_end(month))).toList()
        ..sort((a, b) => a.date.compareTo(b.date));

  static String fileName(DateTime month, String ext) => 'ActualTrack_${DateFormat('yyyy_MM_MMM').format(month)}.$ext';

  static String _cell(Object? v) {
    final s = '${v ?? ''}';
    return s.contains(RegExp(r'[",\n\r]')) ? '"${s.replaceAll('"', '""')}"' : s;
  }

  static String csv(AppProvider app, DateTime month) {
    final rows = <List<Object?>>[
      ['Date', 'Payee', 'Envelope', 'Account', 'Type', 'Amount', 'Cleared', 'Notes'],
      for (final t in transactions(app, month))
        [
          DateFormat('yyyy-MM-dd').format(t.date),
          t.payee,
          app.getCategoryById(t.categoryId)?.name ?? '',
          app.getAccountById(t.accountId)?.name ?? '',
          t.isIncome ? 'Income' : 'Expense',
          (t.isIncome ? t.amount : -t.amount).toStringAsFixed(2),
          t.isCleared ? 'Yes' : 'No',
          t.notes ?? '',
        ],
    ];
    // BOM so Excel opens ₹ and other non-ASCII text correctly.
    return '﻿${rows.map((r) => r.map(_cell).join(',')).join('\r\n')}\r\n';
  }

  static Future<Uint8List> pdf(AppProvider app, DateTime month) async {
    final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Bold.ttf'));
    final from = _start(month), to = _end(month);
    final income = SpendingInsights.income(app, from, to);
    final spent = SpendingInsights.total(app, from, to);
    final byCat = SpendingInsights.byCategory(app, from, to);
    final txs = transactions(app, month);
    const green = PdfColor.fromInt(0xFF1FAA59);
    const red = PdfColor.fromInt(0xFFE5394A);
    const grey = PdfColor.fromInt(0xFF64748B);
    String money(double v) => Formatters.currency(v);

    pw.Widget stat(String label, double v, PdfColor c) => pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey300), borderRadius: pw.BorderRadius.circular(6)),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(label, style: const pw.TextStyle(fontSize: 9, color: grey)),
              pw.SizedBox(height: 3),
              pw.Text(money(v), style: pw.TextStyle(fontSize: 14, font: bold, color: c)),
            ]),
          ),
        );

    final doc = pw.Document(title: 'Actual Track ${DateFormat('MMMM yyyy').format(month)}', author: 'Actual Track');
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('Actual Track · page ${ctx.pageNumber} of ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: grey)),
      ),
      build: (ctx) => [
        pw.Text('Monthly report', style: const pw.TextStyle(fontSize: 11, color: grey)),
        pw.Text(DateFormat('MMMM yyyy').format(month), style: pw.TextStyle(fontSize: 24, font: bold)),
        pw.SizedBox(height: 14),
        pw.Row(children: [
          stat('Income', income, green),
          pw.SizedBox(width: 8),
          stat('Spending', spent, red),
          pw.SizedBox(width: 8),
          stat('Net', income - spent, income >= spent ? green : red),
        ]),
        pw.SizedBox(height: 18),
        pw.Text('Spending by envelope', style: pw.TextStyle(fontSize: 13, font: bold)),
        pw.SizedBox(height: 6),
        if (byCat.isEmpty)
          pw.Text('No spending this month.', style: const pw.TextStyle(color: grey))
        else
          pw.TableHelper.fromTextArray(
            headers: ['Envelope', 'Budget', 'Spent', 'Share'],
            data: [
              for (final e in byCat)
                [
                  e.key,
                  () {
                    final c = app.categories.where((c) => c.name == e.key).firstOrNull;
                    return c == null || c.budgeted == 0 ? '-' : money(c.budgeted);
                  }(),
                  money(e.value),
                  spent == 0 ? '-' : '${(e.value / spent * 100).round()}%',
                ],
            ],
            headerStyle: pw.TextStyle(font: bold, fontSize: 9),
            cellStyle: const pw.TextStyle(fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF1F5F9)),
            cellAlignments: {1: pw.Alignment.centerRight, 2: pw.Alignment.centerRight, 3: pw.Alignment.centerRight},
            border: pw.TableBorder(horizontalInside: pw.BorderSide(color: PdfColors.grey200)),
          ),
        pw.SizedBox(height: 18),
        pw.Text('Transactions (${txs.length})', style: pw.TextStyle(fontSize: 13, font: bold)),
        pw.SizedBox(height: 6),
        if (txs.isEmpty)
          pw.Text('No transactions this month.', style: const pw.TextStyle(color: grey))
        else
          pw.TableHelper.fromTextArray(
            headers: ['Date', 'Payee', 'Envelope', 'Account', 'Amount'],
            data: [
              for (final t in txs)
                [
                  DateFormat('d MMM').format(t.date),
                  t.payee,
                  app.getCategoryById(t.categoryId)?.name ?? '',
                  app.getAccountById(t.accountId)?.name ?? '',
                  '${t.isIncome ? '+' : '-'}${money(t.amount)}',
                ],
            ],
            headerStyle: pw.TextStyle(font: bold, fontSize: 9),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF1F5F9)),
            cellAlignments: {4: pw.Alignment.centerRight},
            columnWidths: {
              0: const pw.FixedColumnWidth(42),
              1: const pw.FlexColumnWidth(3),
              2: const pw.FlexColumnWidth(2),
              3: const pw.FlexColumnWidth(2),
              4: const pw.FixedColumnWidth(70),
            },
            border: pw.TableBorder(horizontalInside: pw.BorderSide(color: PdfColors.grey200)),
          ),
      ],
    ));
    return doc.save();
  }
}
