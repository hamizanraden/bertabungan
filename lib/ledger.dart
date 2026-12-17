import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

enum SourceType {
  bank('Bank'),
  wallet('E-wallet'),
  card('E-money'),
  cash('Tunai'),
  other('Lainnya');

  const SourceType(this.label);
  final String label;
}

enum EntryType {
  expense('Pengeluaran'),
  income('Pemasukan'),
  transfer('Transfer'),
  topUp('Top up'),
  adjustment('Koreksi saldo');

  const EntryType(this.label);
  final String label;
}

typedef Source = ({int id, String name, SourceType type, int balance});
typedef Entry = ({
  int id,
  EntryType type,
  int amount,
  int fee,
  int? debit,
  int? credit,
  String note,
  DateTime date,
  bool pending,
  bool automatic,
});

String rupiah(int amount) {
  final digits = amount.abs().toString();
  final formatted = digits.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  return '${amount < 0 ? '−' : ''}Rp$formatted';
}

class Ledger {
  static Future<Database>? _database;

  static Future<Database> get database => _database ??= _open();

  static Future<Database> _open() async {
    final directory = await getDatabasesPath();
    return openDatabase(
      directory == inMemoryDatabasePath
          ? inMemoryDatabasePath
          : path.join(directory, 'bertabungan.db'),
      version: 1,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE sources (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            type TEXT NOT NULL,
            opening INTEGER NOT NULL CHECK (opening >= 0)
          )
        ''');
        await db.execute('''
          CREATE TABLE entries (
            id INTEGER PRIMARY KEY,
            kind TEXT NOT NULL,
            amount INTEGER NOT NULL CHECK (amount > 0),
            fee INTEGER NOT NULL DEFAULT 0 CHECK (fee >= 0),
            debit INTEGER REFERENCES sources(id),
            credit INTEGER REFERENCES sources(id),
            note TEXT NOT NULL DEFAULT '',
            time INTEGER NOT NULL,
            pending INTEGER NOT NULL DEFAULT 0,
            ignored INTEGER NOT NULL DEFAULT 0,
            notification TEXT UNIQUE,
            CHECK (debit IS NULL OR credit IS NULL OR debit != credit)
          )
        ''');
        await db.execute('''
          CREATE TABLE automation (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            source INTEGER REFERENCES sources(id),
            enabled_since INTEGER
          )
        ''');
      },
    );
  }

  static int change(Entry entry, int source) {
    if (entry.pending) return 0;
    if (entry.debit == source) return -entry.amount - entry.fee;
    if (entry.credit == source) {
      return entry.amount - (entry.debit == null ? entry.fee : 0);
    }
    return 0;
  }

  static Future<({List<Source> sources, List<Entry> entries, int? autoSource})>
  load() async {
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'entries',
        where: 'ignored = 0',
        orderBy: 'time DESC, id DESC',
      );
      final entries = rows
          .map<Entry>(
            (row) => (
              id: row['id'] as int,
              type: EntryType.values.byName(row['kind'] as String),
              amount: row['amount'] as int,
              fee: row['fee'] as int,
              debit: row['debit'] as int?,
              credit: row['credit'] as int?,
              note: row['note'] as String,
              date: DateTime.fromMillisecondsSinceEpoch(row['time'] as int),
              pending: row['pending'] == 1,
              automatic: row['notification'] != null,
            ),
          )
          .toList();
      final totals = <int, int>{};
      for (final entry in entries) {
        for (final id in [entry.debit, entry.credit].nonNulls) {
          totals.update(
            id,
            (value) => value + change(entry, id),
            ifAbsent: () => change(entry, id),
          );
        }
      }
      final sources = (await txn.query('sources', orderBy: 'id'))
          .map<Source>(
            (row) => (
              id: row['id'] as int,
              name: row['name'] as String,
              type: SourceType.values.byName(row['type'] as String),
              balance: (row['opening'] as int) + (totals[row['id']] ?? 0),
            ),
          )
          .toList();
      final automation = await txn.query('automation');
      return (
        sources: sources,
        entries: entries,
        autoSource: automation.firstOrNull?['source'] as int?,
      );
    });
  }

  static Future<void> addSource(
    String name,
    SourceType type,
    int opening,
  ) async {
    await (await database).insert('sources', {
      'name': name,
      'type': type.name,
      'opening': opening,
    });
  }

  static Future<void> addEntry(
    EntryType type,
    int amount, {
    int fee = 0,
    int? debit,
    int? credit,
    String note = '',
  }) async {
    await (await database).insert('entries', {
      'kind': type.name,
      'amount': amount,
      'fee': fee,
      'debit': debit,
      'credit': credit,
      'note': note,
      'time': DateTime.now().millisecondsSinceEpoch,
    });
  }

  static Future<void> resolveTopUp(int id, int? debit, int fee) async {
    await (await database).update(
      'entries',
      {'debit': debit, 'fee': fee, 'pending': 0},
      where: 'id = ? AND pending = 1 AND ignored = 0',
      whereArgs: [id],
    );
  }

  static Future<void> removeEntry(Entry entry) async {
    final db = await database;
    if (entry.automatic) {
      await db.update(
        'entries',
        {'ignored': 1},
        where: 'id = ?',
        whereArgs: [entry.id],
      );
    } else {
      await db.delete('entries', where: 'id = ?', whereArgs: [entry.id]);
    }
  }

  static Future<void> enableNotifications(int? source) async {
    await (await database).insert('automation', {
      'id': 1,
      'source': source,
      'enabled_since': source == null
          ? null
          : DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<void> importNotification({
    required String key,
    required int timestamp,
    required EntryType type,
    required int amount,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      final config = (await txn.query('automation')).firstOrNull;
      final source = config?['source'] as int?;
      final enabledSince = config?['enabled_since'] as int?;
      if (source == null || enabledSince == null || timestamp < enabledSince) {
        return;
      }
      await txn.insert('entries', {
        'kind': type.name,
        'amount': amount,
        'debit': type == EntryType.expense ? source : null,
        'credit': type == EntryType.topUp ? source : null,
        'pending': type == EntryType.topUp ? 1 : 0,
        'note': 'GoPay',
        'time': timestamp,
        'notification': key,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    });
  }
}
