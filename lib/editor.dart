import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ledger.dart';

class Editor extends StatefulWidget {
  const Editor.source({super.key})
    : sources = const [],
      type = null,
      topUp = null,
      adjustment = null;

  const Editor.entry({
    super.key,
    required this.sources,
    required EntryType entryType,
    this.topUp,
    this.adjustment,
  }) : type = entryType;

  final List<Source> sources;
  final EntryType? type;
  final Entry? topUp;
  final Source? adjustment;

  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  final form = GlobalKey<FormState>();
  final amount = TextEditingController();
  final fee = TextEditingController();
  final note = TextEditingController();
  SourceType category = SourceType.bank;
  int? debit;
  int? credit;
  bool saving = false;
  String? error;

  bool get resolving => widget.topUp != null;
  bool get adjusting => widget.adjustment != null;

  @override
  void initState() {
    super.initState();
    amount.text =
        (widget.topUp?.amount ?? widget.adjustment?.balance)?.toString() ?? '';
    if (resolving) credit = widget.topUp!.credit;
    if (widget.type == EntryType.expense || widget.type == EntryType.transfer) {
      debit = widget.sources.firstOrNull?.id;
    }
    if (widget.type == EntryType.income ||
        (widget.type == EntryType.topUp && !resolving)) {
      credit = widget.sources.firstOrNull?.id;
    }
    if (widget.type == EntryType.transfer) {
      credit = widget.sources
          .where((source) => source.id != debit)
          .firstOrNull
          ?.id;
    }
  }

  @override
  void dispose() {
    amount.dispose();
    fee.dispose();
    note.dispose();
    super.dispose();
  }

  Widget sourcePicker({
    required String label,
    required int? value,
    required int? exclude,
    required bool external,
    required ValueChanged<int?> change,
  }) {
    return DropdownButtonFormField<int>(
      initialValue: value ?? (external ? 0 : null),
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        if (external)
          const DropdownMenuItem(value: 0, child: Text('Di luar Bertabungan')),
        for (final source in widget.sources)
          if (source.id != exclude)
            DropdownMenuItem(value: source.id, child: Text(source.name)),
      ],
      validator: (selected) => selected == null ? 'Pilih sumber dana' : null,
      onChanged: saving
          ? null
          : (selected) => setState(() {
              change(selected == 0 ? null : selected);
            }),
    );
  }

  Widget numberField(
    TextEditingController controller,
    String label, {
    bool optional = false,
    bool allowZero = false,
  }) {
    return TextFormField(
      controller: controller,
      enabled: !saving,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(12),
      ],
      decoration: InputDecoration(labelText: label, prefixText: 'Rp '),
      validator: (value) {
        if (optional && (value ?? '').isEmpty) return null;
        final parsed = int.tryParse(value ?? '');
        if (parsed == null || (!allowZero && parsed == 0)) {
          return 'Isi nominal yang valid';
        }
        return null;
      },
    );
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final value = int.parse(amount.text);
      final admin = int.tryParse(fee.text) ?? 0;
      if (widget.type == null) {
        await Ledger.addSource(note.text.trim(), category, value);
      } else if (resolving) {
        await Ledger.resolveTopUp(widget.topUp!.id, debit, admin);
      } else if (adjusting) {
        final source = widget.adjustment!;
        final difference = value - source.balance;
        if (difference != 0) {
          await Ledger.addEntry(
            EntryType.adjustment,
            difference.abs(),
            debit: difference < 0 ? source.id : null,
            credit: difference > 0 ? source.id : null,
            note: 'Saldo dicocokkan',
          );
        }
      } else {
        await Ledger.addEntry(
          widget.type!,
          value,
          fee: admin,
          debit: debit,
          credit: credit,
          note: note.text.trim(),
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          error = 'Gagal menyimpan. Coba lagi.';
          saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.type;
    final title = type == null
        ? 'Tambah sumber dana'
        : resolving
        ? 'Konfirmasi top up'
        : adjusting
        ? 'Cocokkan saldo'
        : type.label;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: 14,
              children: [
                Text(title, style: Theme.of(context).textTheme.headlineSmall),
                if (type == null) ...[
                  TextFormField(
                    controller: note,
                    enabled: !saving,
                    maxLength: 48,
                    decoration: const InputDecoration(
                      labelText: 'Nama sumber',
                      hintText: 'Contoh GoPay',
                      counterText: '',
                    ),
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? 'Isi nama sumber dana'
                        : null,
                  ),
                  DropdownButtonFormField<SourceType>(
                    initialValue: category,
                    decoration: const InputDecoration(
                      labelText: 'Jenis sumber',
                    ),
                    items: [
                      for (final item in SourceType.values)
                        DropdownMenuItem(value: item, child: Text(item.label)),
                    ],
                    onChanged: saving
                        ? null
                        : (item) => setState(() => category = item!),
                  ),
                ],
                if (adjusting) Text(widget.adjustment!.name),
                if (resolving)
                  Text(
                    '${rupiah(widget.topUp!.amount)} masuk ke ${widget.sources.firstWhere((source) => source.id == credit).name}. Pilih sumber dananya.',
                  ),
                if (!resolving)
                  numberField(
                    amount,
                    type == null
                        ? 'Saldo awal'
                        : adjusting
                        ? 'Saldo saat ini'
                        : 'Nominal',
                    allowZero: type == null || adjusting,
                  ),
                if (type == EntryType.expense)
                  sourcePicker(
                    label: 'Bayar dari',
                    value: debit,
                    exclude: null,
                    external: false,
                    change: (value) => debit = value,
                  ),
                if (type == EntryType.income)
                  sourcePicker(
                    label: 'Masuk ke',
                    value: credit,
                    exclude: null,
                    external: false,
                    change: (value) => credit = value,
                  ),
                if (type == EntryType.transfer || type == EntryType.topUp) ...[
                  if (!resolving)
                    sourcePicker(
                      label: 'Masuk ke',
                      value: credit,
                      exclude: debit,
                      external: false,
                      change: (value) => credit = value,
                    ),
                  sourcePicker(
                    label: 'Sumber dana',
                    value: debit,
                    exclude: credit,
                    external: type == EntryType.topUp,
                    change: (value) {
                      debit = value;
                      if (debit == null) fee.clear();
                    },
                  ),
                  if (debit != null)
                    numberField(
                      fee,
                      'Biaya admin (opsional)',
                      optional: true,
                      allowZero: true,
                    ),
                ],
                if (type != null && !resolving && !adjusting)
                  TextFormField(
                    controller: note,
                    enabled: !saving,
                    maxLength: 100,
                    decoration: const InputDecoration(
                      labelText: 'Catatan (opsional)',
                      counterText: '',
                    ),
                  ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                FilledButton(
                  onPressed: saving ? null : save,
                  child: Text(saving ? 'Menyimpan…' : 'Simpan'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
