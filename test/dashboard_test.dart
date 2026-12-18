import 'package:bertabungan/ledger.dart';
import 'package:bertabungan/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('adds a source from an empty dashboard', (tester) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await databaseFactory.setDatabasesPath(inMemoryDatabasePath);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.runAsync(() async {
      await tester.pumpWidget(const Bertabungan());
      await Ledger.load();
    });
    await tester.pumpAndSettle();
    expect(find.text('Estimasi total saldo'), findsOneWidget);
    expect(find.text('Rp0'), findsOneWidget);

    await tester.runAsync(() => tester.tap(find.text('Tambah sumber')));
    await tester.pumpAndSettle();
    final fields = find.byType(EditableText);
    await tester.enterText(fields.at(0), 'Rekening utama');
    await tester.enterText(fields.at(1), '250000');
    await tester.runAsync(() async {
      await tester.tap(find.text('Simpan'));
      final saved = await Ledger.load();
      expect(saved.sources.single.balance, 250000);
    });
    await tester.pumpAndSettle();
    await tester.runAsync(Ledger.load);
    await tester.pumpAndSettle();

    expect(find.text('Rekening utama'), findsOneWidget);
    expect(find.text('Rp250.000'), findsNWidgets(2));
    expect(find.text('Catat transaksi'), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(540, 680));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Catat transaksi'));
    await tester.pumpAndSettle();
    expect(find.text('Pengeluaran'), findsOneWidget);
    expect(find.text('Top up'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
