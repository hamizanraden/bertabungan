import 'dart:ui';

import 'package:flutter_notification_listener_plus/flutter_notification_listener_plus.dart';

import 'ledger.dart';

const ledgerUpdates = 'bertabungan-ledger-updates';
const goPayPackage = 'com.gopay.app';

final _currency = RegExp(
  r'\bRp\s*([0-9]+(?:\.[0-9]{3})*)(?:,00)?(?![\d]|[.,]\d)',
  caseSensitive: false,
);
final _success = RegExp(r'\b(?:berhasil|sukses)\b');
final _uncertain = RegExp(
  r'\b(?:belum|gagal|dibatalkan|batal|refund|pengembalian|menunggu|'
  r'percobaan|promo|cashback|otp|kode verifikasi|transfer|permintaan)\b',
);
final _topUp = RegExp(r'\b(?:top[ -]?up|isi saldo)\b');
final _payment = RegExp(r'\b(?:pembayaran|bayar)\b');

({EntryType type, int amount})? parseGoPay(String title, String body) {
  final text = '$title $body'.toLowerCase();
  if (!_success.hasMatch(text) || _uncertain.hasMatch(text)) return null;
  final hasTopUp = _topUp.hasMatch(text);
  final hasPayment = _payment.hasMatch(text);
  if (hasTopUp == hasPayment) return null;
  final matches = _currency.allMatches(text).toList();
  if (matches.length != RegExp(r'\brp(?=\s*[0-9])').allMatches(text).length) {
    return null;
  }
  final amounts = matches
      .map((m) => int.tryParse(m[1]!.replaceAll('.', '')))
      .toSet();
  if (amounts.length != 1) return null;
  final amount = amounts.single;
  if (amount == null || amount <= 0 || amount > 999999999999) return null;
  return (type: hasTopUp ? EntryType.topUp : EntryType.expense, amount: amount);
}

@pragma('vm:entry-point')
Future<void> handleGoPayNotification(NotificationEvent event) async {
  if (event.packageName != goPayPackage || event.isGroup == true) return;
  final timestamp = event.timestamp;
  final key = event.key ?? event.uniqueId;
  if (timestamp == null || timestamp <= 0 || key == null) return;
  final parsed = parseGoPay(event.title ?? '', event.text ?? '');
  if (parsed == null) return;
  try {
    await Ledger.importNotification(
      key: '$goPayPackage:$key:$timestamp',
      timestamp: timestamp,
      type: parsed.type,
      amount: parsed.amount,
    );
    IsolateNameServer.lookupPortByName(ledgerUpdates)?.send(null);
  } catch (_) {
    // The OS does not retry failed background notification callbacks.
  }
}
