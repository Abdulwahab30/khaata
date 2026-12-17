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
import '../../data/repository.dart';
import '../../domain/balance.dart';
import '../../domain/qr_code.dart';
import 'qr.dart';

/// Returns the new contact's id.
Future<String?> addPersonSheet(BuildContext context, {Contact? edit}) =>
    sheet<String>(context, _PersonForm(edit));

class _PersonForm extends ConsumerStatefulWidget {
  const _PersonForm(this.edit);
  final Contact? edit;
  @override
  ConsumerState<_PersonForm> createState() => _PersonFormState();
}

class _PersonFormState extends ConsumerState<_PersonForm> {
  late final name = TextEditingController(text: widget.edit?.name);
  late final phone = TextEditingController(text: widget.edit?.phone);
  late final email = TextEditingController(text: widget.edit?.email);
  late int color = widget.edit?.color ?? ref.read(dataProvider).contacts.length % avatarColors.length;
  late final id = widget.edit?.id ?? const Uuid().v4();
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    email.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final n = name.text.trim();
    if (n.isEmpty || n.length > 60) return toast(context, 'Enter a name up to 60 characters');
    setState(() => busy = true);
    String? clean(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final c = Contact(id: id, name: n, phone: clean(phone), email: clean(email), color: color,
        linkedUserId: widget.edit?.linkedUserId, archivedAt: widget.edit?.archivedAt);
    final ok = await send(context, ref, widget.edit == null ? Op.addContact(c) : Op.updateContact(c));
    if (!mounted) return;
    ok ? Navigator.pop(context, id) : setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final remote = ref.watch(repositoryProvider).isRemote;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(widget.edit == null ? 'Add a person' : 'Edit person', style: context.text.titleLarge),
      if (widget.edit == null && remote) ...[
        const SizedBox(height: Gap.m),
        OutlinedButton.icon(
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Find someone already on Khaata'),
          onPressed: () {
            final router = GoRouter.of(context);
            Navigator.pop(context);
            router.push('/connect');
          },
        ),
      ],
      const SizedBox(height: Gap.m),
      TextField(controller: name, autofocus: true, textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Name'), onSubmitted: (_) => save()),
      const SizedBox(height: Gap.s),
      TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone (optional)')),
      const SizedBox(height: Gap.s),
      TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email (optional)')),
      const SizedBox(height: Gap.m),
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
      const SizedBox(height: Gap.m),
      FilledButton(onPressed: busy ? null : save, child: const Text('Save')),
    ]);
  }
}

/// Invite a registered user, optionally linking them to an existing contact.
class ConnectScreen extends ConsumerStatefulWidget {
  const ConnectScreen({super.key, this.contactId});
  final String? contactId;
  @override
  ConsumerState<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends ConsumerState<ConnectScreen> {
  final query = TextEditingController();
  List<FoundProfile>? results;
  bool busy = false;

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> search() async {
    if (query.text.trim().isEmpty) return;
    setState(() => busy = true);
    try {
      final r = await ref.read(repositoryProvider).findProfile(query.text.replaceFirst('khaata:', ''));
      if (mounted) setState(() => results = r);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> scan() async {
    final scanned = await ref.read(qrScanProvider)(context);
    if (scanned == null || !mounted) return;
    final code = parseQr(scanned);
    if (code is! PersonCode || code.code == null) return toast(context, 'That is not a Khaata account code');
    query.text = code.code!;
    await search();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Connect on Khaata')),
        body: PageBody(children: [
          Text('Ask for their Khaata code, or scan their QR. They must accept before anything is shared.',
              style: context.text.bodySmall),
          const SizedBox(height: Gap.m),
          TextField(
            controller: query,
            decoration: InputDecoration(
              labelText: 'Khaata code or phone number',
              suffixIcon: IconButton(tooltip: 'Search', onPressed: busy ? null : search, icon: const Icon(Icons.search)),
            ),
            onSubmitted: (_) => search(),
          ),
          const SizedBox(height: Gap.s),
          OutlinedButton.icon(onPressed: scan, icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan QR')),
          const SizedBox(height: Gap.m),
          if (results?.isEmpty ?? false)
            const EmptyState(icon: Icons.search_off, title: 'No one found', message: 'Check the code and try again.'),
          for (final r in results ?? const <FoundProfile>[])
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Avatar(r.name),
              title: Text(r.name),
              trailing: FilledButton(
                child: const Text('Invite'),
                onPressed: () async {
                  final ok = await send(context, ref, Op('send_invite', {'p_to': r.id, 'p_contact': widget.contactId}));
                  if (ok && context.mounted) {
                    toast(context, 'Invitation sent to ${r.name}');
                    context.pop();
                  }
                },
              ),
            ),
        ]),
      );
}

/// Pick who to settle with: only people with an open balance.
Future<void> settlePicker(BuildContext context, WidgetRef ref) async {
  final people = ref.read(balancesProvider).people.values.where((p) => p.contact != null && p.balance.isNotEmpty).toList();
  if (people.isEmpty) return toast(context, 'Nothing to settle right now');
  final id = await sheet<String>(
    context,
    Builder(
      builder: (c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Settle up with', style: c.text.titleLarge),
        for (final p in people)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Avatar(p.name, color: p.contact?.color),
            title: Text(p.name),
            trailing: BalanceLabel(p.balance),
            onTap: () => Navigator.pop(c, p.key),
          ),
      ]),
    ),
  );
  if (id != null && context.mounted) await settleSheet(context, id);
}

Future<void> settleSheet(BuildContext context, String contactId, {String? bookId}) =>
    sheet(context, _SettleForm(contactId, bookId));

class _SettleForm extends ConsumerStatefulWidget {
  const _SettleForm(this.contactId, this.bookId);
  final String contactId;
  final String? bookId;
  @override
  ConsumerState<_SettleForm> createState() => _SettleFormState();
}

class _SettleFormState extends ConsumerState<_SettleForm> {
  final id = const Uuid().v4(); // one id per form, so a retry cannot record twice
  final amount = TextEditingController();
  final note = TextEditingController();
  late String currency;
  late bool iPaid;
  String method = 'cash';
  DateTime date = DateTime.now();
  bool busy = false;

  /// The khaata this payment is written in; null is outside any khaata.
  String? book;

  Money _balanceIn(Ledger l) => computeBalances(l).people[widget.contactId]?.balance ?? {};

  /// Khaatas I share with this person.
  List<Book> get _books {
    final l = ref.read(dataProvider);
    return l.books
        .where((b) =>
            bookPeople(l, b).any((p) => p.userId != l.me.id && (p.userId != null || p.ref != null) && personKey(l, p.userId, p.ref) == widget.contactId) ||
            _balanceIn(inBook(l, b.id)).isNotEmpty)
        .toList();
  }

  /// Someone who is not my contact can only be settled with inside a khaata.
  bool get _isContact => ref.read(dataProvider).contacts.any((c) => c.id == widget.contactId);

  void _prefill() {
    final l = ref.read(dataProvider);
    final balance = _balanceIn(book == null ? l : inBook(l, book!));
    currency = balance.keys.firstOrNull ?? l.settings.currency;
    final v = balance[currency] ?? 0;
    iPaid = v < 0;
    amount.text = v == 0 ? '' : formatMoney(v.abs(), currency, plain: true);
  }

  @override
  void initState() {
    super.initState();
    book = widget.bookId;
    if (book == null) {
      // If only one khaata holds the whole balance, settle it there.
      final l = ref.read(dataProvider);
      final open = _books.where((b) => _balanceIn(inBook(l, b.id)).isNotEmpty).toList();
      if (open.length == 1 && _balanceIn(inBook(l, open.single.id)).toString() == _balanceIn(l).toString()) {
        book = open.single.id;
      }
    }
    if (book == null && !_isContact) book = _books.firstOrNull?.id;
    _prefill();
  }

  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final minor = parseMoney(amount.text);
    if (minor == null || minor == 0) return toast(context, 'Enter a valid amount');
    setState(() => busy = true);
    final ok = await send(context, ref, Op.createSettlement(
        id: id, bookId: book, contactId: widget.contactId, paid: iPaid, amountMinor: minor, currency: currency,
        method: method, note: note.text.trim().isEmpty ? null : note.text.trim(), paidAt: date));
    if (!mounted) return;
    ok ? Navigator.pop(context) : setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = ref.watch(dataProvider);
    final contact = l.contacts.where((c) => c.id == widget.contactId).firstOrNull;
    BookPerson? member;
    for (final b in l.books) {
      member ??= bookPeople(l, b).where((p) => p.userId != l.me.id && (p.userId != null || p.ref != null) && personKey(l, p.userId, p.ref) == widget.contactId).firstOrNull;
    }
    final name = contact?.name ?? member?.name ?? 'them';
    final registered = (contact?.linkedUserId ?? member?.userId) != null;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Settle up with $name', style: context.text.titleLarge),
      Text(
          'This records a payment made outside Khaata. No money is moved.'
          '${iPaid && registered ? ' $name will be asked to confirm it.' : ''}',
          style: context.text.bodySmall),
      const SizedBox(height: Gap.m),
      if (_books.isNotEmpty) ...[
        SelectField<String?>(
          label: 'Khaata',
          value: book,
          options: {if (_isContact) null: 'Overall', for (final b in _books) b.id: b.name},
          onChanged: (v) => setState(() {
            book = v;
            _prefill();
          }),
        ),
        const SizedBox(height: Gap.m),
      ],
      SegmentedButton<bool>(
        segments: const [ButtonSegment(value: true, label: Text('I paid them')), ButtonSegment(value: false, label: Text('They paid me'))],
        selected: {iPaid},
        onSelectionChanged: (s) => setState(() => iPaid = s.first),
      ),
      const SizedBox(height: Gap.m),
      TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: context.text.headlineSmall, decoration: InputDecoration(labelText: 'Amount ($currency)')),
      const SizedBox(height: Gap.s),
      Wrap(spacing: Gap.s, children: [
        for (final m in paymentMethods.entries)
          ChoiceChip(label: Text(m.value), selected: method == m.key, onSelected: (_) => setState(() => method = m.key)),
      ]),
      const SizedBox(height: Gap.s),
      OutlinedButton.icon(
        icon: const Icon(Icons.calendar_today_outlined, size: 18),
        label: Text(shortDate(date)),
        onPressed: () async {
          final d = await showDatePicker(context: context, initialDate: date, firstDate: DateTime(2015), lastDate: DateTime.now());
          if (d != null) setState(() => date = d);
        },
      ),
      const SizedBox(height: Gap.s),
      TextField(controller: note, maxLength: 500, decoration: const InputDecoration(labelText: 'Note (optional)', counterText: '')),
      const SizedBox(height: Gap.m),
      FilledButton(onPressed: busy ? null : save, child: const Text('Record payment')),
    ]);
  }
}
