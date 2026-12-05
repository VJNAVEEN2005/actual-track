import 'dart:io';
import 'package:flutter/services.dart';
import '../../providers/app_provider.dart';
import '../../data/local/db_helper.dart';
import '../ai/finance_tools.dart';
import '../ai/statement_import.dart';

/// One payment read from a bank / UPI / card SMS.
class SmsTxn {
  final double amount;
  final bool isIncome;
  final String payee;
  final String? last4; // account or card digits, to pick the account
  const SmsTxn(this.amount, this.isIncome, this.payee, this.last4);

  @override
  String toString() => '${isIncome ? '+' : '-'}$amount $payee${last4 == null ? '' : ' ($last4)'}';
}

/// Reads Indian bank SMS ("Rs 450 debited... to SWIGGY") on the phone. Nothing
/// leaves the device; the user reviews every row before it's saved.
class BankSms {
  static const _channel = MethodChannel('actualtrack/sms');

  /// Off: Google Play restricts READ_SMS, so the Play build ships without it
  /// (and without the permission in AndroidManifest.xml). To turn it back on,
  /// set this to true and add <uses-permission android:name="android.permission.READ_SMS"/>.
  static const enabled = false;

  static bool get supported => enabled && Platform.isAndroid;

  // Not payments: OTPs, offers, reminders, failures.
  static final _skip = RegExp(
    r'\b(otp|one[- ]time password|verification code|pre-?approved|loan|apply now|offer|is due|due on|due date|'
    r'bill (of|for|generated|is)|minimum (amount|due)|will be (debited|deducted)|scheduled|request(ed)? (money|rs|inr)|'
    r'collect request|declined|failed|unsuccessful|e-?mandate|recharge now|win|congratulations)\b',
    caseSensitive: false,
  );
  static final _mustHave = RegExp(r'a/?c|acct|account|card|upi|bank|wallet', caseSensitive: false);
  static final _debit = RegExp(r'\b(debited|spent|sent|paid|withdrawn|purchase[d]?|deducted|dr\.?)\b', caseSensitive: false);
  static final _credit = RegExp(r'\b(credited|received|deposited|refund(ed)?|cr\.?)\b', caseSensitive: false);
  static final _money = RegExp(r'(?:rs\.?|inr|₹)\s*([\d,]+(?:\.\d{1,2})?)', caseSensitive: false);
  static final _bareAmount = RegExp(r'(?:debited|credited)\s+(?:by|with|for)\s+(?:rs\.?|inr|₹)?\s*([\d,]+(?:\.\d{1,2})?)', caseSensitive: false);
  static final _last4 = RegExp(r'(?:a/?c|acct|account|card)(?:\s*no\.?)?(?:\s*ending)?(?:\s*with)?\s*[x*.]*\s*(\d{3,4})\b', caseSensitive: false);

  static const _stop = r'(?=\s+(?:on|ref|refno|upi|via|for|avl|bal|info|txn|dated|at)\b|[.,;:(]|\s+\d{2}[-/]|\s*$)';
  static final _payeeDebit = [
    RegExp(r'\btrf to\s+([a-z][a-z0-9 &._\x27-]{1,40}?)' + _stop, caseSensitive: false),
    RegExp(r'\bto\s+(?:vpa\s+)?([\w.\-]+@[\w]+)', caseSensitive: false),
    RegExp(r';\s*([a-z][a-z0-9 &._\x27-]{1,40}?)\s+credited', caseSensitive: false),
    RegExp(r'\bist\s+([a-z0-9][a-z0-9 &*._\x27-]{1,40}?)\s+avl', caseSensitive: false),
    RegExp(r'\bto\s+([a-z][a-z0-9 &._\x27-]{1,40}?)' + _stop, caseSensitive: false),
    RegExp(r'\bat\s+([a-z0-9][a-z0-9 &*._\x27-]{1,40}?)' + _stop, caseSensitive: false),
    RegExp(r'\binfo[:\s]+(?:upi/)?(?:p2[am]/)?(?:\d+/)?([a-z][a-z &.]{2,40})', caseSensitive: false),
  ];
  static final _payeeCredit = [
    RegExp(r'\bfrom\s+(?:vpa\s+)?([\w.\-]+@[\w]+)', caseSensitive: false),
    RegExp(r'\bfrom\s+([a-z][a-z0-9 &._\x27-]{1,40}?)' + _stop, caseSensitive: false),
    RegExp(r'\bby\s+([a-z][a-z &._\x27-]{2,40}?)' + _stop, caseSensitive: false),
  ];
  static final _notAName = RegExp(r'^(a/?c|ac|acct|account|your|you|card|the|xx|bank|neft|imps|rtgs|upi|mobile|beneficiary)\b', caseSensitive: false);

  /// Parses one SMS; null when it isn't a completed payment.
  static SmsTxn? parse(String body) {
    final text = body.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (_skip.hasMatch(text) || !_mustHave.hasMatch(text)) return null;
    final d = _debit.firstMatch(text);
    final c = _credit.firstMatch(text);
    if (d == null && c == null) return null;
    final isIncome = d == null || (c != null && c.start < d.start);

    double? amount;
    final bare = _bareAmount.firstMatch(text);
    if (bare != null) amount = _num(bare.group(1));
    if (amount == null) {
      for (final m in _money.allMatches(text)) {
        final before = text.substring((m.start - 14).clamp(0, m.start), m.start).toLowerCase();
        if (before.contains('bal') || before.contains('lmt') || before.contains('limit')) continue;
        amount = _num(m.group(1));
        if (amount != null) break;
      }
    }
    if (amount == null || amount <= 0) return null;

    String? payee;
    for (final re in isIncome ? _payeeCredit : _payeeDebit) {
      final m = re.firstMatch(text);
      final raw = m?.group(1)?.trim();
      if (raw == null || raw.isEmpty || _notAName.hasMatch(raw)) continue;
      payee = _clean(raw);
      if (payee != null) break;
    }
    payee ??= isIncome ? 'Bank credit' : (RegExp('card', caseSensitive: false).hasMatch(text) ? 'Card payment' : 'UPI payment');
    return SmsTxn(amount, isIncome, payee, _last4.firstMatch(text)?.group(1));
  }

  static double? _num(String? s) => s == null ? null : double.tryParse(s.replaceAll(',', ''));

  /// "swiggy.in@axl" -> "Swiggy", "ZOMATO LTD" -> "Zomato", "paytmqr28...@paytm" -> null.
  static String? _clean(String raw) {
    var s = raw;
    if (s.contains('@')) {
      s = s.split('@').first.replaceAll(RegExp(r'\.(in|com|co|net)$'), '').replaceAll(RegExp(r'[._\-]'), ' ').replaceAll(RegExp(r'\d+'), ' ').trim();
      if (s.length < 3 || RegExp(r'^(paytmqr|bharatpe|q|upi|pay|gpay|phonepe)', caseSensitive: false).hasMatch(s)) return null;
    }
    s = s
        .replaceAll(RegExp(r'\b(pvt|private|ltd|limited|llp|inc|india)\b\.?', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.length < 2) return null;
    if (s == s.toUpperCase() || s == s.toLowerCase()) {
      s = s.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase()).join(' ');
    }
    return s;
  }

  // Envelope guesses, only used when an envelope with that name exists.
  static const _guess = {
    'food': ['swiggy', 'zomato', 'restaurant', 'cafe', 'hotel', 'dominos', 'mcdonald', 'kfc', 'pizza', 'bakery', 'eatsure'],
    'groceries': ['bigbasket', 'blinkit', 'zepto', 'instamart', 'dmart', 'grocery', 'supermarket', 'jiomart', 'more retail'],
    'transport': ['uber', 'ola', 'rapido', 'metro', 'irctc', 'redbus', 'petrol', 'fuel', 'hpcl', 'bpcl', 'indian oil', 'fastag'],
    'shopping': ['amazon', 'flipkart', 'myntra', 'ajio', 'meesho', 'nykaa'],
    'bills': ['jio', 'airtel', 'vodafone', 'bsnl', 'electricity', 'bescom', 'tneb', 'tangedco', 'act fibernet', 'broadband'],
    'entertainment': ['netflix', 'spotify', 'hotstar', 'prime video', 'bookmyshow', 'youtube', 'pvr', 'inox'],
    'health': ['pharmacy', 'apollo', 'medplus', 'hospital', 'clinic', 'pharmeasy', '1mg', 'netmeds'],
  };

  static String? guessEnvelope(AppProvider p, String payee) {
    final low = payee.toLowerCase();
    for (final e in _guess.entries) {
      if (e.value.any(low.contains)) {
        final c = findCategory(p, e.key);
        if (c != null) return c.name;
      }
    }
    return null;
  }

  static Future<bool> requestPermission() async =>
      await _channel.invokeMethod<bool>('requestPermission') ?? false;

  /// Reads the inbox since [since] (default 30 days) and turns new payments
  /// into review rows. Returns (result, sms ids per row).
  static Future<(StatementResult, List<String>)> scan(AppProvider p, {DateTime? since}) async {
    final from = since ?? DateTime.now().subtract(const Duration(days: 30));
    final list = await _channel.invokeListMethod<Map>('inbox', {'since': from.millisecondsSinceEpoch}) ?? const [];
    final seen = await importedIds();
    final rows = <ImportRow>[];
    final ids = <String>[];
    final fallback = p.accounts.where((a) => !a.isOffBudget).firstOrNull ?? p.accounts.firstOrNull;
    for (final m in list) {
      final id = '${m['id']}';
      if (seen.contains(id)) continue;
      final t = parse('${m['body']}');
      if (t == null) continue;
      final account = t.last4 == null ? null : p.accounts.where((a) => a.name.contains(t.last4!)).firstOrNull;
      rows.add(ImportRow(
        date: DateTime.fromMillisecondsSinceEpoch((m['date'] as num).toInt()),
        payee: t.payee,
        amount: t.amount,
        isIncome: t.isIncome,
        category: t.isIncome ? null : guessEnvelope(p, t.payee),
        account: (account ?? fallback)?.name,
      ));
      ids.add(id);
    }
    checkDuplicates(p, rows);
    return (StatementResult('Bank SMS', null, rows), ids);
  }

  static Future<Set<String>> importedIds() async {
    final v = await DbHelper.instance.getJson('sms_imported');
    return v is List ? {...v.map((e) => '$e')} : <String>{};
  }

  /// Remembers which SMS were imported so they're not offered again.
  static Future<void> markImported(Iterable<String> ids) async {
    final all = [...await importedIds(), ...ids];
    await DbHelper.instance.setJson('sms_imported', all.length > 3000 ? all.sublist(all.length - 3000) : all);
  }
}
