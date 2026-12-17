import 'package:bertabungan/gopay.dart';
import 'package:bertabungan/ledger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('GoPay imports clear payment and top up formats selectively', () {
    expect(parseGoPay('Pembayaran berhasil', 'Rp75.000'), (
      type: EntryType.expense,
      amount: 75000,
    ));
    expect(parseGoPay('Top up berhasil', 'Rp100.000,00'), (
      type: EntryType.topUp,
      amount: 100000,
    ));
    expect(parseGoPay('Pembayaran belum berhasil', 'Rp75.000'), isNull);
    expect(parseGoPay('Pembayaran berhasil', 'Rp5.000,50'), isNull);
    expect(
      parseGoPay('Pembayaran berhasil', 'Rp75.000, saldo Rp500.000'),
      isNull,
    );
    expect(parseGoPay('Transfer berhasil', 'Rp100.000'), isNull);
    expect(parseGoPay('Pembayaran berhasil', 'Rp0'), isNull);
  });

  test(
    'ledger applies notification once and keeps top up pending until confirmed',
    () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      await databaseFactory.setDatabasesPath(inMemoryDatabasePath);
      await Ledger.addSource('BCA', SourceType.bank, 500000);
      await Ledger.addSource('GoPay', SourceType.wallet, 200000);
      var data = await Ledger.load();
      final bank = data.sources.first.id;
      final wallet = data.sources.last.id;
      await Ledger.enableNotifications(wallet);
      final now = DateTime.now().millisecondsSinceEpoch;
      for (var i = 0; i < 2; i++) {
        await Ledger.importNotification(
          key: 'payment',
          timestamp: now,
          type: EntryType.expense,
          amount: 75000,
        );
      }
      await Ledger.importNotification(
        key: 'topup',
        timestamp: now,
        type: EntryType.topUp,
        amount: 100000,
      );
      data = await Ledger.load();
      expect(data.entries.length, 2);
      expect(data.sources.last.balance, 125000);
      final topUp = data.entries.firstWhere((entry) => entry.pending);
      await Ledger.resolveTopUp(topUp.id, bank, 1000);
      data = await Ledger.load();
      expect(data.sources.first.balance, 399000);
      expect(data.sources.last.balance, 225000);
      expect(data.entries.every((entry) => !entry.pending), isTrue);
      final payment = data.entries.firstWhere(
        (entry) => entry.type == EntryType.expense,
      );
      await Ledger.removeEntry(payment);
      await Ledger.importNotification(
        key: 'payment',
        timestamp: now,
        type: EntryType.expense,
        amount: 75000,
      );
      data = await Ledger.load();
      expect(data.entries.length, 1);
      expect(data.sources.last.balance, 300000);
    },
  );
}
