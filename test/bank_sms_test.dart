import 'package:expense_tracker/core/services/bank_sms.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  SmsTxn? p(String s) => BankSms.parse(s);

  test('debits from common Indian bank formats', () {
    var t = p('Sent Rs.450.00 From HDFC Bank A/C *1234 To SWIGGY On 05/12/26 Ref 123456789012 Not You? Call 18002586161/SMS BLOCK UPI to 7308080808')!;
    expect([t.amount, t.isIncome, t.payee, t.last4], [450.0, false, 'Swiggy', '1234']);

    t = p('Dear UPI user A/C X1234 debited by 250.0 on date 05Dec26 trf to ZOMATO LTD Refno 433212345678. If not u? call 1800111109. -SBI')!;
    expect([t.amount, t.isIncome, t.payee, t.last4], [250.0, false, 'Zomato', '1234']);

    t = p('ICICI Bank Acct XX123 debited for Rs 1,299.00 on 05-Dec-26; NETFLIX credited. UPI:433212345678. Call 18002662 for dispute.')!;
    expect([t.amount, t.isIncome, t.payee], [1299.0, false, 'Netflix']);

    t = p('Spent INR 2,340.50 Axis Bank Card no. XX1234 05-12-26 14:22:10 IST AMAZON Avl Lmt: INR 45,000. Not you? SMS BLOCK 1234 to 919951860002')!;
    expect([t.amount, t.isIncome, t.payee, t.last4], [2340.5, false, 'Amazon', '1234']);

    t = p('Sent Rs.120.00 from Kotak Bank AC X1234 to swiggy.in@axl on 05-12-26.UPI Ref 433212345678.')!;
    expect([t.amount, t.payee], [120.0, 'Swiggy']);

    t = p('Sent Rs.80.00 from Kotak Bank AC X1234 to paytmqr2810050501011abc@paytm on 05-12-26.UPI Ref 433212345678.')!;
    expect([t.amount, t.payee], [80.0, 'UPI payment']);
  });

  test('credits', () {
    var t = p('Rs. 45,000.00 credited to A/c XX1234 on 01-12-26 by NEFT from ACME PVT LTD. Avl Bal Rs 60,000.00 -Kotak')!;
    expect([t.amount, t.isIncome, t.payee], [45000.0, true, 'Acme']);

    t = p('You have received Rs 500 from RAHUL KUMAR via UPI in your bank a/c XX1234. Ref 1234')!;
    expect([t.amount, t.isIncome, t.payee], [500.0, true, 'Rahul Kumar']);
  });

  test('ignores OTPs, offers, reminders and failures', () {
    expect(p('123456 is your OTP for txn of Rs 500 at AMAZON on HDFC Bank card XX1234. Do not share.'), isNull);
    expect(p('Get a pre-approved loan of Rs 5,00,000 from your bank. Apply now!'), isNull);
    expect(p('Your HDFC Bank credit card bill of Rs 3,000 is due on 10-Dec.'), isNull);
    expect(p('Txn of Rs 200 on your card XX1234 failed due to insufficient balance.'), isNull);
    expect(p('Hi! Lunch at 1?'), isNull);
  });
}
