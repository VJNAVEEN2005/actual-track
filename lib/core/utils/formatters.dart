import 'package:intl/intl.dart';

class Formatters {
  static String symbol = '₹';

  static NumberFormat _currencyFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );

  static NumberFormat _compactCurrency = NumberFormat.compactCurrency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 1,
  );

  static void setSymbol(String s) {
    symbol = s;
    _currencyFormat = NumberFormat.currency(locale: 'en_IN', symbol: s, decimalDigits: 2);
    _compactCurrency = NumberFormat.compactCurrency(locale: 'en_IN', symbol: s, decimalDigits: 1);
  }

  static final DateFormat _dateFormat = DateFormat('MMM d, yyyy');
  static final DateFormat _shortDateFormat = DateFormat('MMM d');
  static final DateFormat _monthYearFormat = DateFormat('MMMM yyyy');
  static final DateFormat _shortTimeFormat = DateFormat('h:mm a');

  static String currency(double amount) {
    return _currencyFormat.format(amount);
  }

  /// Like [currency] but drops ".00" on whole amounts: ₹20,000 not ₹20,000.00.
  static String money(double amount) {
    final s = _currencyFormat.format(amount);
    return s.endsWith('.00') ? s.substring(0, s.length - 3) : s;
  }

  static String compactCurrency(double amount) {
    return _compactCurrency.format(amount);
  }

  static String date(DateTime dateTime) {
    return _dateFormat.format(dateTime);
  }

  static String shortDate(DateTime dateTime) {
    return _shortDateFormat.format(dateTime);
  }

  static String monthYear(DateTime dateTime) {
    return _monthYearFormat.format(dateTime);
  }

  static String shortTime(DateTime dateTime) {
    return _shortTimeFormat.format(dateTime);
  }
}
