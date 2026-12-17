import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/ops.dart';
import '../../data/providers.dart';
import '../../domain/balance.dart';
import '../../domain/split.dart';
import '../khaata/person_sheets.dart';

/// People are keyed the way an entry names them (see [BookPerson.ref]). Outside a
/// khaata `null` is me; inside one it is the khaata's owner, whoever is writing.
class ExpenseForm extends ConsumerStatefulWidget {
  const ExpenseForm({super.key, this.expenseId, this.personId, this.bookId});
  final String? expenseId, personId, bookId;
  @override
  ConsumerState<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<ExpenseForm> {
  final amount = TextEditingController();
  final title = TextEditingController();
  final notes = TextEditingController();
  final values = <String?, TextEditingController>{};

  /// Everyone listed, in order. [sharing] is the subset that gets a share.
  final people = <String?>[null];
  final sharing = <String?>{null};
  String? payer;
  String? book;

  late String id;
  Expense? editing;
  String category = 'food';
  String currency = 'PKR';
  SplitMethod method = SplitMethod.equal;
  DateTime date = DateTime.now();
  XFile? receipt;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    final l = ref.read(dataProvider);
    editing = l.expenses.where((e) => e.id == widget.expenseId).firstOrNull;
    id = editing?.id ?? const Uuid().v4(); // fixed per form: a double tap or retry cannot duplicate
    currency = editing?.currency ?? l.settings.currency;
    method = editing?.splitMethod ?? l.settings.defaultSplit;
    final e = editing;
    if (e == null) {
      if (widget.bookId != null) _useBook(widget.bookId);
      if (widget.personId != null && widget.bookId == null) _add(widget.personId);
      return;
    }
    book = e.bookId;
    amount.text = formatMoney(e.amountMinor, currency, plain: true);
    title.text = e.title;
    notes.text = e.description ?? '';
    category = e.category;
    date = e.occurredAt.toLocal();
    people.clear();
    sharing.clear();
    for (final p in e.participants) {
      final key = p.contactId;
      people.add(key);
      if (p.shareMinor > 0) sharing.add(key);
      if (p.isPayer) payer = key;
      final v = method == SplitMethod.exact ? p.shareMinor : p.inputValue;
      if (v != null && method != SplitMethod.equal && v > 0) {
        _field(key).text = method == SplitMethod.shares ? '$v' : formatMoney(v, currency, plain: true);
      }
    }
    if (book == null && !people.contains(null)) people.insert(0, null);
  }

  @override
  void dispose() {
    for (final c in [amount, title, notes, ...values.values]) {
      c.dispose();
    }
    super.dispose();
  }

  List<BookPerson> _bookPeople(Ledger l) {
    final b = l.books.where((b) => b.id == book).firstOrNull;
    return b == null ? const [] : bookPeople(l, b);
  }

  /// The key that stands for me.
  String? get myRef {
    final l = ref.read(dataProvider);
    return _bookPeople(l).where((p) => p.userId == l.me.id).firstOrNull?.ref;
  }

  /// Choosing a khaata puts all its people in the split, me first.
  void _useBook(String? id) {
    book = id;
    final mine = myRef;
    people
      ..clear()
      ..add(mine);
    sharing
      ..clear()
      ..add(mine);
    payer = mine;
    for (final p in _bookPeople(ref.read(dataProvider))) {
      if (p.ref != mine) _add(p.ref);
    }
  }

  TextEditingController _field(String? key) => values.putIfAbsent(key, TextEditingController.new);

  void _add(String? key) {
    if (!people.contains(key)) people.add(key);
    sharing.add(key);
  }

  String nameOf(Ledger l, String? key) {
    if (key == myRef) return 'You';
    return _bookPeople(l).where((p) => p.ref == key).firstOrNull?.name ??
        l.contacts.where((c) => c.id == key).firstOrNull?.name ??
        editing?.participants.where((p) => p.contactId == key).firstOrNull?.name ??
        'Unknown';
  }

  /// Raw input per listed person, in the units [computeShares] expects.
  List<int> inputs() => [
        for (final k in people)
          if (!sharing.contains(k))
            0
          else
            switch (method) {
              SplitMethod.equal => 1,
              SplitMethod.shares => _field(k).text.isEmpty ? 1 : int.tryParse(_field(k).text) ?? 0,
              // Percent is typed like money, which yields basis points.
              SplitMethod.exact || SplitMethod.percent => parseMoney(_field(k).text) ?? 0,
            }
      ];

  ({List<int>? shares, String? problem}) preview() {
    try {
      return (shares: computeShares(parseMoney(amount.text) ?? 0, method, inputs()), problem: null);
    } on SplitException catch (e) {
      var message = e.message;
      final total = parseMoney(amount.text) ?? 0;
      final sum = inputs().fold(0, (a, b) => a + b);
      if (method == SplitMethod.exact && total > 0) {
        message = '${formatMoney((total - sum).abs(), currency)} ${sum < total ? 'left to assign' : 'over the total'}';
      } else if (method == SplitMethod.percent && total > 0) {
        message = '${formatMoney((10000 - sum).abs(), currency, plain: true)}% ${sum < 10000 ? 'left to assign' : 'too much'}';
      }
      return (shares: null, problem: message);
    }
  }

  Future<void> pickPeople() async {
    await sheet(context, StatefulBuilder(builder: (c, setSheet) {
      var query = '';
      return StatefulBuilder(builder: (c, setQuery) {
        final l = ref.read(dataProvider);
        final inBookNow = book != null;
        final all = <({String? ref, String name, int? color})>[
          if (inBookNow) ...[
            for (final p in _bookPeople(l))
              if (p.userId != l.me.id) (ref: p.ref, name: p.name, color: l.contacts.where((c) => c.id == p.ref).firstOrNull?.color),
          ] else ...[
            for (final c in l.contacts)
              if (c.archivedAt == null) (ref: c.id, name: c.name, color: c.color),
          ],
        ];
        final list = all.where((x) => x.name.toLowerCase().contains(query.toLowerCase())).toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        void toggle(String? key, bool on) {
          setState(() {
            if (on) {
              _add(key);
            } else {
              people.remove(key);
              sharing.remove(key);
              if (payer == key) payer = myRef;
            }
          });
          setSheet(() {});
          setQuery(() {});
        }

        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Who was there?', style: c.text.titleLarge),
          const SizedBox(height: Gap.s),
          TextField(
            decoration: const InputDecoration(hintText: 'Search your Khaata', prefixIcon: Icon(Icons.search)),
            onChanged: (v) => setQuery(() => query = v),
          ),
          for (final x in list)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Avatar(x.name, color: x.color, size: 36),
              title: Text(x.name),
              value: people.contains(x.ref),
              onChanged: (v) => toggle(x.ref, v!),
            ),
          if (inBookNow)
            Text('Only the khaata owner can add new people to it.', style: c.text.bodySmall)
          else
          TextButton.icon(
            icon: const Icon(Icons.person_add_alt),
            label: const Text('New person'),
            onPressed: () async {
              final added = await addPersonSheet(c);
              if (added != null && mounted && c.mounted) toggle(added, true);
            },
          ),
          FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Done')),
        ]);
      });
    }));
  }

  Future<void> save() async {
    final l = ref.read(dataProvider);
    final total = parseMoney(amount.text);
    if (total == null || total == 0) return toast(context, 'Enter a valid amount');
    final name = title.text.trim().isEmpty ? categoryOf(category).$1 : title.text.trim();
    final split = preview();
    if (split.shares == null) return toast(context, split.problem!);
    if (people.length < 2) return toast(context, 'Add at least one other person');
    final raw = inputs();
    setState(() => busy = true);

    var receiptPath = editing?.receiptPath;
    if (receipt != null) {
      try {
        final ext = receipt!.name.split('.').last;
        receiptPath = await ref.read(repositoryProvider).uploadImage('receipts', '$id.$ext', await receipt!.readAsBytes());
      } catch (_) {
        if (!mounted) return;
        setState(() => busy = false);
        return toast(context, 'The receipt could not be uploaded. Remove it to save without it.');
      }
    }

    final now = DateTime.now();
    final expense = Expense(
      id: id, createdBy: l.me.id, bookId: book, title: name, amountMinor: total, currency: currency, category: category,
      splitMethod: method, occurredAt: date, createdAt: editing?.createdAt ?? now, updatedAt: now,
      description: notes.text.trim().isEmpty ? null : notes.text.trim(), receiptPath: receiptPath,
      participants: [
        for (var i = 0; i < people.length; i++)
          Participant(
            userId: people[i] == myRef ? l.me.id : _bookPeople(l).where((p) => p.ref == people[i]).firstOrNull?.userId,
            contactId: people[i],
            name: people[i] == myRef ? l.me.displayName : nameOf(l, people[i]),
            shareMinor: split.shares![i],
            inputValue: method == SplitMethod.percent || method == SplitMethod.shares ? raw[i] : null,
            isPayer: people[i] == payer,
          )
      ],
    );
    if (!mounted) return;
    final ok = await send(context, ref, Op.saveExpense(expense, baseVersion: editing?.version));
    if (!mounted) return;
    if (!ok) return setState(() => busy = false);
    toast(context, '$name saved · ${formatMoney(total, currency)}');
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = ref.watch(dataProvider);
    final remote = ref.watch(repositoryProvider).isRemote;
    final split = preview();

    return Scaffold(
      appBar: AppBar(title: Text(editing == null ? 'Add expense' : 'Edit expense')),
      body: PageBody(bottom: Gap.xl, children: [
        if (l.books.isNotEmpty && editing == null) ...[
          SelectField<String?>(
            label: 'Khaata',
            value: book,
            options: {
              null: 'None (just these people)',
              for (final b in l.books)
                if (b.archivedAt == null || b.id == book) b.id: b.name,
            },
            onChanged: (v) => setState(() {
              if (v != book) _useBook(v);
            }),
          ),
          const SizedBox(height: Gap.m),
        ],
        TextField(
          controller: amount,
          autofocus: editing == null,
          textAlign: TextAlign.center,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
          style: context.text.displaySmall,
          decoration: InputDecoration(hintText: '0', labelText: 'Amount ($currency)', floatingLabelAlignment: FloatingLabelAlignment.center),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Gap.s),
        TextField(controller: title, textCapitalization: TextCapitalization.sentences, maxLength: 120,
            decoration: const InputDecoration(labelText: 'What was it for?', counterText: '')),
        const SizedBox(height: Gap.s),
        SizedBox(
          height: 48,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final c in categories.entries)
              Padding(
                padding: const EdgeInsets.only(right: Gap.s),
                child: ChoiceChip(
                  avatar: Icon(c.value.$2, size: 18),
                  showCheckmark: false,
                  label: Text(c.value.$1),
                  selected: category == c.key,
                  onSelected: (_) => setState(() => category = c.key),
                ),
              ),
          ]),
        ),
        const SectionTitle('Paid by'),
        Wrap(spacing: Gap.s, children: [
          for (final k in people)
            ChoiceChip(label: Text(nameOf(l, k)), selected: payer == k, onSelected: (_) => setState(() => payer = k)),
        ]),
        SectionTitle('Split between', action: 'Choose people', onAction: pickPeople),
        SegmentedButton<SplitMethod>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: SplitMethod.equal, label: Text('Equal')),
            ButtonSegment(value: SplitMethod.exact, label: Text('Unequal')),
            ButtonSegment(value: SplitMethod.percent, label: Text('%')),
            ButtonSegment(value: SplitMethod.shares, label: Text('Shares')),
          ],
          selected: {method},
          onSelectionChanged: (s) => setState(() {
            method = s.first;
            for (final c in values.values) {
              c.clear();
            }
          }),
        ),
        const SizedBox(height: Gap.s),
        for (var i = 0; i < people.length; i++)
          Row(key: ValueKey(people[i]), children: [
            Checkbox(
              value: sharing.contains(people[i]),
              semanticLabel: '${nameOf(l, people[i])} shares this',
              onChanged: (v) => setState(() => v! ? sharing.add(people[i]) : sharing.remove(people[i])),
            ),
            Expanded(child: Text(nameOf(l, people[i]), style: context.text.bodyLarge, overflow: TextOverflow.ellipsis)),
            if (method != SplitMethod.equal)
              SizedBox(
                width: 96,
                child: TextField(
                  controller: _field(people[i]),
                  enabled: sharing.contains(people[i]),
                  textAlign: TextAlign.end,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: method == SplitMethod.shares ? '1' : '0',
                    suffixText: method == SplitMethod.percent ? '%' : null,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            SizedBox(
              width: 110,
              height: 52,
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(split.shares == null ? '–' : formatMoney(split.shares![i], currency), style: context.text.titleMedium),
              ),
            ),
          ]),
        if (split.problem != null && amount.text.isNotEmpty)
          Text(split.problem!, style: context.text.bodySmall!.copyWith(color: context.t.negative)),
        const SectionTitle('Details'),
        OutlinedButton.icon(
          icon: const Icon(Icons.calendar_today_outlined, size: 18),
          label: Text(longDate(date)),
          onPressed: () async {
            final d = await showDatePicker(context: context, initialDate: date, firstDate: DateTime(2015), lastDate: DateTime.now());
            if (d == null || !context.mounted) return;
            final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(date));
            setState(() => date = DateTime(d.year, d.month, d.day, t?.hour ?? date.hour, t?.minute ?? date.minute));
          },
        ),
        const SizedBox(height: Gap.s),
        TextField(controller: notes, maxLines: 3, minLines: 1, maxLength: 1000,
            decoration: const InputDecoration(labelText: 'Note (optional)', counterText: '')),
        if (remote) ...[
          const SizedBox(height: Gap.s),
          OutlinedButton.icon(
            icon: Icon(receipt == null ? Icons.attach_file : Icons.close, size: 18),
            label: Text(receipt?.name ?? (editing?.receiptPath == null ? 'Attach receipt' : 'Replace receipt'), overflow: TextOverflow.ellipsis),
            onPressed: () async {
              if (receipt != null) return setState(() => receipt = null);
              final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 80);
              if (mounted) setState(() => receipt = f);
            },
          ),
        ],
        const SizedBox(height: Gap.l),
        FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Saving…' : 'Confirm')),
      ]),
    );
  }
}
