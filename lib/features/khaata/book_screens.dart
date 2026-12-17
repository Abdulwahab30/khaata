import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/ops.dart';
import '../../data/providers.dart';
import '../../domain/balance.dart';
import 'person_sheets.dart';
import 'qr.dart';

/// Returns the book's id.
Future<String?> bookSheet(BuildContext context, {Book? edit}) => sheet<String>(context, _BookForm(edit));

class _BookForm extends ConsumerStatefulWidget {
  const _BookForm(this.edit);
  final Book? edit;
  @override
  ConsumerState<_BookForm> createState() => _BookFormState();
}

class _BookFormState extends ConsumerState<_BookForm> {
  late final id = widget.edit?.id ?? const Uuid().v4();
  late final name = TextEditingController(text: widget.edit?.name);
  late int color = widget.edit?.color ?? ref.read(dataProvider).books.length % avatarColors.length;
  late final members = {...?widget.edit?.members.map((m) => m.contactId)};
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final n = name.text.trim();
    if (n.isEmpty) return toast(context, 'Give this khaata a name');
    if (members.isEmpty) return toast(context, 'Add at least one person');
    setState(() => busy = true);
    final l = ref.read(dataProvider);
    final book = Book(id: id, ownerId: l.me.id, name: n, color: color, archivedAt: widget.edit?.archivedAt, members: [
      for (final c in l.contacts)
        if (members.contains(c.id)) BookMember(contactId: c.id, userId: c.linkedUserId, name: c.name)
    ]);
    final ok = await send(context, ref, Op.saveBook(book));
    if (!mounted) return;
    ok ? Navigator.pop(context, id) : setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(dataProvider).contacts.where((c) => c.archivedAt == null || members.contains(c.id)).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(widget.edit == null ? 'New khaata' : 'Edit khaata', style: context.text.titleLarge),
      const SizedBox(height: Gap.m),
      TextField(controller: name, autofocus: widget.edit == null, maxLength: 60, textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Name', hintText: 'Murree Trip, Flatmates…', counterText: '')),
      const SizedBox(height: Gap.s),
      Wrap(spacing: Gap.xs, children: [
        for (var i = 0; i < avatarColors.length; i++)
          IconButton(
            tooltip: 'Colour ${i + 1}',
            isSelected: i == color,
            onPressed: () => setState(() => color = i),
            icon: CircleAvatar(radius: 13, backgroundColor: avatarColors[i],
                child: i == color ? const Icon(Icons.check, size: 16, color: Colors.white) : null),
          ),
      ]),
      const SizedBox(height: Gap.s),
      Text('Who is in it?', style: context.text.titleMedium),
      for (final c in contacts)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          secondary: Avatar(c.name, color: c.color, size: 36),
          title: Text(c.name),
          value: members.contains(c.id),
          onChanged: (v) => setState(() => v! ? members.add(c.id) : members.remove(c.id)),
        ),
      TextButton.icon(
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('Scan their QR'),
        onPressed: () async {
          final added = await addByQr(context, ref);
          if (added != null && mounted) setState(() => members.add(added));
        },
      ),
      TextButton.icon(
        icon: const Icon(Icons.person_add_alt),
        label: const Text('New person'),
        onPressed: () async {
          final added = await addPersonSheet(context);
          if (added != null && mounted) setState(() => members.add(added));
        },
      ),
      FilledButton(onPressed: busy ? null : save, child: const Text('Save')),
    ]);
  }
}

/// The list of books shown on the Khaata tab.
class BookList extends ConsumerWidget {
  const BookList({super.key, required this.query});
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(dataProvider);
    final q = query.toLowerCase();
    final books = l.books.where((b) => b.name.toLowerCase().contains(q)).toList()
      ..sort((a, b) => a.archivedAt == null && b.archivedAt != null
          ? -1
          : a.archivedAt != null && b.archivedAt == null
              ? 1
              : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (books.isEmpty) {
      return EmptyState(
        icon: Icons.menu_book_outlined,
        title: l.books.isEmpty ? 'No khaatas yet' : 'No matches',
        message: l.books.isEmpty ? 'Start one for a trip, your flat or a friend circle. Each keeps its own balances.' : 'Try another search.',
        action: l.books.isEmpty ? 'New khaata' : null,
        onAction: () => bookSheet(context),
      );
    }
    return Column(children: [
      for (final b in books)
        Padding(
          padding: const EdgeInsets.only(top: Gap.m),
          child: _BookCard(l, b),
        ),
    ]);
  }
}

class _BookCard extends StatelessWidget {
  const _BookCard(this.ledger, this.book);
  final Ledger ledger;
  final Book book;

  @override
  Widget build(BuildContext context) {
    final balances = computeBalances(inBook(ledger, book.id));
    // Both sides, never the net: owing one person and being owed by another is not "settled".
    final sides = [
      for (final e in balances.owedToMe.entries) ('you are owed', formatMoney(e.value, e.key), context.t.positive),
      for (final e in balances.iOwe.entries) ('you owe', formatMoney(e.value, e.key), context.t.negative),
    ];
    final people = book.members.length + 1;
    return Material(
      color: context.t.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: BorderSide(color: context.t.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/book/${book.id}'),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // The spine of the ledger.
            Container(width: 7, color: avatarColors[book.color % avatarColors.length]),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(Gap.l),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(book.name, style: context.text.titleMedium),
                      Text('$people people${book.archivedAt != null ? ' · Archived' : ''}', style: context.text.bodySmall),
                    ]),
                  ),
                  if (sides.isEmpty)
                    Text('Settled up', style: context.text.bodySmall)
                  else
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      for (final (label, value, color) in sides) ...[
                        Text(label, style: context.text.bodySmall),
                        Text(value, style: context.text.titleMedium!.copyWith(color: color)),
                      ]
                    ]),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class BookScreen extends ConsumerWidget {
  const BookScreen(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(dataProvider);
    final book = l.books.where((b) => b.id == id).firstOrNull;
    if (book == null) {
      return Scaffold(
          appBar: AppBar(),
          body: const EmptyState(icon: Icons.search_off, title: 'Khaata not found', message: 'It may not be available to you.'));
    }
    final scoped = inBook(l, id);
    final balances = computeBalances(scoped);
    final owner = book.ownerId == l.me.id;
    final live = scoped.expenses.where((e) => e.deletedAt == null).toList();
    final history = timeline(scoped);

    final spent = <String, int>{};
    final paidBy = <String, int>{}; // person key, or '' for me
    for (final e in live) {
      spent[e.currency] = (spent[e.currency] ?? 0) + e.amountMinor;
      if (e.currency != l.settings.currency) continue;
      for (final p in e.participants.where((p) => p.isPayer)) {
        final key = p.userId == l.me.id ? '' : personKey(l, p.userId, p.contactId);
        paidBy[key] = (paidBy[key] ?? 0) + e.amountMinor;
      }
    }
    // Everyone in the book but me, plus anyone who has left with a balance still open.
    final others = <(String, String)>[
      for (final p in bookPeople(l, book))
        if (p.userId != l.me.id) (personKey(l, p.userId, p.ref), p.name),
    ];
    for (final p in balances.people.values) {
      if (p.balance.isNotEmpty && !others.any((o) => o.$1 == p.key)) others.add((p.key, p.name));
    }
    String paid(String key) => 'Paid ${formatMoney(paidBy[key] ?? 0, l.settings.currency)}';
    final owed = balances.owedToMe, owing = balances.iOwe;

    Widget member(String key, String name, int? color) {
      final p = balances.people[key];
      return InkWell(
        onTap: () => settleSheet(context, key, bookId: id),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: Gap.m),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.t.line))),
          child: Row(children: [
            Avatar(name, color: color, size: 38),
            const SizedBox(width: Gap.m),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: context.text.bodyLarge),
                Text(paid(key), style: context.text.bodySmall),
              ]),
            ),
            BalanceLabel(p?.balance ?? const {}),
          ]),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(book.name), actions: [
        if (owner)
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'edit') await bookSheet(context, edit: book);
              if (v == 'archive' && context.mounted) {
                await send(context, ref, Op.saveBook(book.copyWith(archivedAt: book.archivedAt == null ? DateTime.now() : null)));
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: Text('Edit khaata')),
              PopupMenuItem(value: 'archive', child: Text(book.archivedAt == null ? 'Archive' : 'Unarchive')),
            ],
          ),
      ]),
      body: PageBody(bottom: Gap.xl, children: [
        Glass(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Total spent', style: context.text.bodySmall),
            Text(moneyMap(spent, l.settings.currency), style: context.text.displaySmall),
            const SizedBox(height: Gap.s),
            if (owed.isEmpty && owing.isEmpty)
              Text('You are square here', style: context.text.titleMedium!.copyWith(color: context.t.inkSoft)),
            if (owed.isNotEmpty)
              Text('You are owed ${moneyMap(owed, l.settings.currency)}',
                  style: context.text.titleMedium!.copyWith(color: context.t.positive)),
            if (owing.isNotEmpty)
              Text('You owe ${moneyMap(owing, l.settings.currency)}', style: context.text.titleMedium!.copyWith(color: context.t.negative)),
          ]),
        ),
        if (book.archivedAt == null) ...[
          const SizedBox(height: Gap.m),
          FilledButton.icon(
            onPressed: () => context.push('/expense/new?book=$id'),
            icon: const Icon(Icons.add),
            label: const Text('Add expense here'),
          ),
        ],
        SectionTitle('People', action: owner ? 'Add by QR' : null, onAction: () => addToBookSheet(context, ref, book)),
        for (final (key, name) in others) member(key, name, l.contacts.where((c) => c.id == key).firstOrNull?.color),
        Padding(
          padding: const EdgeInsets.only(top: Gap.s),
          child: Text('You paid ${formatMoney(paidBy[''] ?? 0, l.settings.currency)} · Tap a person to settle up', style: context.text.bodySmall),
        ),
        const SectionTitle('Entries'),
        if (history.isEmpty)
          const EmptyState(icon: Icons.receipt_long_outlined, title: 'Nothing written yet', message: 'Expenses in this khaata appear here.'),
        for (final h in history) h.$2,
      ]),
    );
  }
}
