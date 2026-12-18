import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_notification_listener_plus/flutter_notification_listener_plus.dart';
import 'package:path/path.dart' as path;
import 'package:permission_handler/permission_handler.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'editor.dart';
import 'gopay.dart';
import 'ledger.dart';

const ink = Color(0xFF201B32);
const purple = Color(0xFF593D9B);
const muted = Color(0xFF655E77);
const surface = Color(0xFFF8F6FC);
const line = Color(0xFFE9E3F1);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final directory = Directory(
      path.join(Platform.environment['LOCALAPPDATA']!, 'Bertabungan'),
    );
    await directory.create(recursive: true);
    await databaseFactory.setDatabasesPath(directory.path);
  }
  runApp(const Bertabungan());
}

class Bertabungan extends StatelessWidget {
  const Bertabungan({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: purple,
      primary: purple,
      surface: surface,
    );
    return MaterialApp(
      title: 'Bertabungan',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: surface,
        textTheme: ThemeData.light().textTheme.apply(
          bodyColor: ink,
          displayColor: ink,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: line),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: Colors.white,
          indicatorColor: Color(0xFFECE3FF),
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: surface,
          showDragHandle: true,
        ),
      ),
      home: const Dashboard(),
    );
  }
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> with WidgetsBindingObserver {
  List<Source> sources = [];
  List<Entry> entries = [];
  int? autoSource;
  int? selectedWallet;
  int tab = 0;
  int loadVersion = 0;
  bool loading = true;
  bool automating = false;
  bool ready = false;
  String? loadError;
  late final ReceivePort port;
  String filter = 'Semua';

  bool get android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  List<Entry> get pending => entries.where((entry) => entry.pending).toList();
  List<Entry> get posted => entries.where((entry) => !entry.pending).toList();
  String sourceName(int? id) =>
      sources.where((source) => source.id == id).firstOrNull?.name ??
      'Di luar Bertabungan';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    port = ReceivePort()..listen((_) => refresh());
    IsolateNameServer.registerPortWithName(port.sendPort, ledgerUpdates);
    refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    IsolateNameServer.removePortNameMapping(ledgerUpdates);
    port.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  Future<void> refresh() async {
    final version = ++loadVersion;
    try {
      final data = await Ledger.load();
      bool running = false;
      if (android && data.autoSource != null) {
        try {
          running =
              (await NotificationsListener.hasPermission ?? false) &&
              (await NotificationsListener.isRunning ?? false);
        } catch (_) {
          running = false;
        }
      }
      if (!mounted || version != loadVersion) return;
      setState(() {
        sources = data.sources;
        entries = data.entries;
        autoSource = data.autoSource;
        selectedWallet ??= autoSource;
        ready = running;
        loading = false;
        loadError = null;
      });
    } catch (_) {
      if (!mounted || version != loadVersion) return;
      setState(() {
        loading = false;
        loadError = 'Data gagal dimuat.';
      });
    }
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> edit(Widget editor) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => editor,
    );
    if (saved == true) await refresh();
  }

  Future<void> chooseEntry() async {
    if (sources.isEmpty) {
      await edit(const Editor.source());
      return;
    }
    final type = await showModalBottomSheet<EntryType>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Catat transaksi',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              for (final item in [
                EntryType.expense,
                EntryType.income,
                EntryType.transfer,
                EntryType.topUp,
              ])
                ListTile(
                  leading: Icon(entryIcon(item), color: purple),
                  title: Text(item.label),
                  enabled: item != EntryType.transfer || sources.length > 1,
                  subtitle: item == EntryType.transfer && sources.length < 2
                      ? const Text('Perlu dua sumber dana')
                      : null,
                  onTap: () => Navigator.pop(sheetContext, item),
                ),
            ],
          ),
        ),
      ),
    );
    if (type != null && mounted) {
      await edit(Editor.entry(sources: sources, entryType: type));
    }
  }

  Future<void> toggleAutomation() async {
    if (!android || automating) return;
    setState(() => automating = true);
    try {
      if (autoSource != null && ready) {
        await Ledger.enableNotifications(null);
        await NotificationsListener.stopService();
      } else {
        final source = selectedWallet;
        if (source == null) return;
        if (await NotificationsListener.hasPermission != true) {
          await NotificationsListener.openPermissionSettings();
          message('Setelah memberi akses, ketuk Aktifkan GoPay lagi.');
          return;
        }
        await Permission.notification.request();
        await NotificationsListener.initialize(
          callbackHandle: handleGoPayNotification,
        );
        final started = await NotificationsListener.startService(
          title: 'Bertabungan',
          description: 'Mencatat transaksi GoPay yang dikenali',
        );
        if (started != true) {
          message('Layanan GoPay belum dapat dijalankan.');
          return;
        }
        await Ledger.enableNotifications(source);
        message('Automasi GoPay diaktifkan.');
      }
    } catch (_) {
      message('Pengaturan automasi tidak berhasil. Coba lagi.');
    } finally {
      await refresh();
      if (mounted) setState(() => automating = false);
    }
  }

  IconData sourceIcon(SourceType type) => switch (type) {
    SourceType.bank => Icons.account_balance_outlined,
    SourceType.wallet => Icons.account_balance_wallet_outlined,
    SourceType.card => Icons.credit_card_rounded,
    SourceType.cash => Icons.payments_outlined,
    SourceType.other => Icons.savings_outlined,
  };

  IconData entryIcon(EntryType type) => switch (type) {
    EntryType.expense => Icons.north_east_rounded,
    EntryType.income => Icons.south_west_rounded,
    EntryType.transfer => Icons.swap_horiz_rounded,
    EntryType.topUp => Icons.add_card_rounded,
    EntryType.adjustment => Icons.tune_rounded,
  };

  Widget iconBox(
    IconData icon, {
    Color background = const Color(0xFFF0EAFB),
    Color foreground = purple,
  }) => Container(
    width: 44,
    height: 44,
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Icon(icon, color: foreground, size: 22),
  );

  Widget panel({
    required Widget child,
    EdgeInsets padding = const EdgeInsets.all(16),
  }) => Material(
    color: Colors.white,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: line),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Padding(padding: padding, child: child),
  );

  Widget heading(String title, {Widget? action}) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
      ),
      ?action,
    ],
  );

  Widget balanceCard() {
    final total = sources.fold(0, (sum, item) => sum + item.balance);
    return Container(
      padding: const EdgeInsets.all(23),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF39255E), Color(0xFF6744A7)],
        ),
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Estimasi total saldo',
                  style: TextStyle(
                    color: Color(0xFFEDE0FF),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              iconBox(
                Icons.account_balance_wallet_outlined,
                background: const Color(0x33FFFFFF),
                foreground: Colors.white,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            rupiah(total),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 35,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.3,
            ),
          ),
          const SizedBox(height: 19),
          const Divider(height: 1, color: Color(0x55FFFFFF)),
          const SizedBox(height: 13),
          Text(
            '${sources.length} sumber dana',
            style: const TextStyle(color: Color(0xFFF0E7FF)),
          ),
        ],
      ),
    );
  }

  Widget sourcesPanel() {
    if (sources.isEmpty) {
      return panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            iconBox(Icons.savings_outlined),
            const Text(
              'Mulai dari saldo awal',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const Text(
              'Tambahkan rekening, e-wallet, e-money, atau uang tunai yang ingin kamu pantau.',
              style: TextStyle(color: muted),
            ),
            FilledButton.icon(
              onPressed: () => edit(const Editor.source()),
              icon: const Icon(Icons.add),
              label: const Text('Tambah sumber'),
            ),
          ],
        ),
      );
    }
    return panel(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Column(
        children: [
          for (final (index, source) in sources.indexed) ...[
            if (index > 0) const Divider(color: line, height: 1),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 3,
                vertical: 4,
              ),
              leading: iconBox(sourceIcon(source.type)),
              title: Text(
                source.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(source.type.label),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    rupiah(source.balance),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 17,
                    color: muted,
                  ),
                ],
              ),
              onTap: () => edit(
                Editor.entry(
                  sources: sources,
                  entryType: EntryType.adjustment,
                  adjustment: source,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget pendingPanel() => panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        heading('Top up perlu konfirmasi'),
        for (final entry in pending)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: iconBox(Icons.add_card_rounded),
            title: Text(rupiah(entry.amount)),
            subtitle: Text('Ke ${sourceName(entry.credit)}'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => edit(
              Editor.entry(
                sources: sources,
                entryType: EntryType.topUp,
                topUp: entry,
              ),
            ),
            onLongPress: () => confirmRemove(entry),
          ),
      ],
    ),
  );

  String entryDetails(Entry entry) {
    final owner = switch (entry.type) {
      EntryType.transfer || EntryType.topUp =>
        '${sourceName(entry.debit)} → ${sourceName(entry.credit)}',
      _ => sourceName(entry.debit ?? entry.credit),
    };
    return '$owner · ${entry.date.day}/${entry.date.month}/${entry.date.year}'
        '${entry.automatic ? ' · GoPay' : ''}';
  }

  Widget entriesPanel(Iterable<Entry> items) {
    if (items.isEmpty) {
      return panel(
        child: const Text(
          'Belum ada transaksi.',
          style: TextStyle(color: muted),
        ),
      );
    }
    return panel(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Column(
        children: [
          for (final (index, entry) in items.indexed) ...[
            if (index > 0) const Divider(color: line, height: 1),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 3,
                vertical: 4,
              ),
              leading: iconBox(entryIcon(entry.type)),
              title: Text(
                entry.note.isEmpty || entry.automatic
                    ? entry.type.label
                    : entry.note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                entryDetails(entry),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(
                entry.type == EntryType.expense
                    ? rupiah(-entry.amount)
                    : rupiah(entry.amount),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: entry.type == EntryType.income
                      ? const Color(0xFF186D55)
                      : ink,
                ),
              ),
              onTap: () => showEntry(entry),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> showEntry(Entry entry) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(entry.type.label),
        content: Text(
          '${rupiah(entry.amount)}\n${entryDetails(entry)}'
          '${entry.fee > 0 ? '\nBiaya admin ${rupiah(entry.fee)}' : ''}'
          '${entry.note.isNotEmpty && !entry.automatic ? '\n${entry.note}' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Hapus transaksi'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
    if (remove == true && mounted) await confirmRemove(entry);
  }

  Future<void> confirmRemove(Entry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Hapus transaksi?'),
        content: const Text(
          'Saldo akan dihitung ulang dari transaksi yang tersisa.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        await Ledger.removeEntry(entry);
        await refresh();
      } catch (_) {
        message('Transaksi gagal dihapus.');
      }
    }
  }

  List<Widget> home() => [
    balanceCard(),
    heading(
      'Sumber dana',
      action: sources.isEmpty
          ? null
          : TextButton.icon(
              onPressed: () => edit(const Editor.source()),
              icon: const Icon(Icons.add, size: 19),
              label: const Text('Tambah'),
            ),
    ),
    sourcesPanel(),
    if (pending.isNotEmpty) pendingPanel(),
    if (sources.isNotEmpty) ...[
      heading(
        'Transaksi terakhir',
        action: TextButton(
          onPressed: () => setState(() {
            tab = 1;
            filter = 'Semua';
          }),
          child: const Text('Lihat semua'),
        ),
      ),
      entriesPanel(posted.take(4)),
    ],
    if (android && sources.isNotEmpty && autoSource == null)
      panel(
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: iconBox(Icons.notifications_none_rounded),
          title: const Text(
            'Hubungkan GoPay',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: const Text('Catat pembayaran dari notifikasi.'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => setState(() => tab = 2),
        ),
      ),
  ];

  List<Widget> history() {
    final items = posted.where(
      (entry) => filter == 'Semua' || entry.type.label == filter,
    );
    return [
      if (pending.isNotEmpty) pendingPanel(),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final value in [
            'Semua',
            ...EntryType.values.map((item) => item.label),
          ])
            ChoiceChip(
              label: Text(value),
              selected: filter == value,
              onSelected: (_) => setState(() => filter = value),
            ),
        ],
      ),
      entriesPanel(items),
    ];
  }

  List<Widget> settings() {
    final wallets = sources
        .where((source) => source.type == SourceType.wallet)
        .toList();
    return [
      panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            Row(
              children: [
                iconBox(Icons.notifications_none_rounded),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Automasi GoPay',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            Text(
              !android
                  ? 'Pembacaan notifikasi tersedia di Android.'
                  : ready
                  ? 'Aktif untuk ${sourceName(autoSource)}.'
                  : 'Pilih sumber GoPay, lalu beri Akses notifikasi di pengaturan Android. Pembayaran yang dikenali dicatat otomatis. Top up menunggu konfirmasi.',
              style: const TextStyle(color: muted),
            ),
            if (android && wallets.isEmpty)
              OutlinedButton(
                onPressed: () => edit(const Editor.source()),
                child: const Text('Tambah sumber e-wallet'),
              ),
            if (android && wallets.isNotEmpty) ...[
              if (!ready)
                DropdownButtonFormField<int>(
                  initialValue:
                      wallets.any((wallet) => wallet.id == selectedWallet)
                      ? selectedWallet
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Sumber saldo GoPay',
                  ),
                  items: [
                    for (final wallet in wallets)
                      DropdownMenuItem(
                        value: wallet.id,
                        child: Text(wallet.name),
                      ),
                  ],
                  onChanged: automating
                      ? null
                      : (value) => setState(() => selectedWallet = value),
                ),
              FilledButton(
                onPressed: automating || (!ready && selectedWallet == null)
                    ? null
                    : toggleAutomation,
                child: Text(
                  automating
                      ? 'Memproses…'
                      : ready
                      ? 'Nonaktifkan GoPay'
                      : 'Aktifkan GoPay',
                ),
              ),
            ],
          ],
        ),
      ),
      panel(
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(
              'Privasi',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            Text(
              'Data saldo dan transaksi disimpan di perangkat. Akses notifikasi Android berlaku luas. Bertabungan hanya memproses isi notifikasi dari GoPay.',
              style: TextStyle(color: muted),
            ),
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final title = ['Bertabungan', 'Riwayat', 'Pengaturan'][tab];
    return Scaffold(
      appBar: AppBar(
        backgroundColor: surface,
        scrolledUnderElevation: 0,
        title: Row(
          children: [
            if (tab == 0) ...[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: purple,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(
                  Icons.savings_outlined,
                  size: 21,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Text(
              title,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.55,
              ),
            ),
          ],
        ),
        actions: [
          if (tab == 0)
            IconButton(
              tooltip: 'Pengaturan',
              onPressed: () => setState(() => tab = 2),
              icon: const Icon(Icons.settings_outlined),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : loadError != null
          ? Center(
              child: TextButton(
                onPressed: refresh,
                child: Text('$loadError Muat ulang'),
              ),
            )
          : RefreshIndicator(
              onRefresh: refresh,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: ListView(
                    key: PageStorageKey(tab),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 16,
                        children: tab == 0
                            ? home()
                            : tab == 1
                            ? history()
                            : settings(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      floatingActionButton: tab != 2 && sources.isNotEmpty
          ? FloatingActionButton.extended(
              backgroundColor: purple,
              foregroundColor: Colors.white,
              onPressed: chooseEntry,
              icon: const Icon(Icons.add),
              label: const Text('Catat transaksi'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (value) => setState(() => tab = value),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Ringkasan',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            label: 'Riwayat',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings_rounded),
            label: 'Pengaturan',
          ),
        ],
      ),
    );
  }
}
