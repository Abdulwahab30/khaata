import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/ops.dart';
import '../../data/providers.dart';
import '../../domain/balance.dart';
import 'book_screens.dart';
import 'person_sheets.dart';
import 'qr.dart';

enum _Filter { all, owesYou, youOwe, settled }

class KhaataScreen extends ConsumerStatefulWidget {
  const KhaataScreen({super.key});
  @override
  ConsumerState<KhaataScreen> createState() => _KhaataScreenState();
}

class _KhaataScreenState extends ConsumerState<KhaataScreen> {
  String query = '';
  _Filter filter = _Filter.all;
  bool byBalance = false;
  bool books = true;

  @override
  Widget build(BuildContext context) {
    final b = ref.watch(balancesProvider);
    final cur = ref.watch(dataProvider).settings.currency;
    int value(Person p) => (p.balance[cur] ?? 0).abs();
    final all = b.people.values.where((p) => p.contact != null && p.contact!.archivedAt == null).toList();
    final shown = all
        .where((p) => p.name.toLowerCase().contains(query.toLowerCase()))
        .where((p) => switch (filter) {
              _Filter.all => true,
              _Filter.owesYou => p.balance.values.any((v) => v > 0),
              _Filter.youOwe => p.balance.values.any((v) => v < 0),
              _Filter.settled => p.balance.isEmpty,
            })
        .toList()
      ..sort((a, c) => byBalance ? value(c).compareTo(value(a)) : a.name.toLowerCase().compareTo(c.name.toLowerCase()));

    return Scaffold(
      appBar: AppBar(title: const Text('Khaata'), actions: [
        if (books && ref.watch(repositoryProvider).isRemote)
          IconButton(tooltip: 'Scan to join', icon: const Icon(Icons.qr_code_scanner), onPressed: () => joinByQr(context, ref)),
        if (books)
          IconButton(tooltip: 'New khaata', icon: const Icon(Icons.library_add_outlined), onPressed: () => bookSheet(context))
        else ...[
        IconButton(
          tooltip: byBalance ? 'Sort by name' : 'Sort by balance',
          icon: Icon(byBalance ? Icons.sort_by_alpha : Icons.swap_vert),
          onPressed: () => setState(() => byBalance = !byBalance),
        ),
        IconButton(tooltip: 'Add person', icon: const Icon(Icons.person_add_alt), onPressed: () => addPersonSheet(context)),
        ],
      ]),
      body: PageBody(children: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [ButtonSegment(value: true, label: Text('Khaatas')), ButtonSegment(value: false, label: Text('People'))],
          selected: {books},
          onSelectionChanged: (s) => setState(() => books = s.first),
        ),
        const SizedBox(height: Gap.m),
        TextField(
          decoration: InputDecoration(hintText: books ? 'Search khaatas' : 'Search people', prefixIcon: const Icon(Icons.search)),
          onChanged: (v) => setState(() => query = v),
        ),
        const SizedBox(height: Gap.s),
        if (books) BookList(query: query) else ...[
        Wrap(spacing: Gap.s, children: [
          for (final (f, label) in const [(_Filter.all, 'All'), (_Filter.owesYou, 'Owes you'), (_Filter.youOwe, 'You owe'), (_Filter.settled, 'Settled')])
            ChoiceChip(label: Text(label), selected: filter == f, onSelected: (_) => setState(() => filter = f)),
        ]),
        if (shown.isEmpty)
          EmptyState(
            icon: Icons.menu_book_outlined,
            title: all.isEmpty ? 'No one in your Khaata yet' : 'No matches',
            message: all.isEmpty ? 'Add friends, family and colleagues you split costs with.' : 'Try another search or filter.',
            action: all.isEmpty ? 'Add a person' : null,
            onAction: () => addPersonSheet(context),
          ),
        for (final p in shown)
          InkWell(
            onTap: () => context.push('/person/${p.key}'),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: Gap.m),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.t.line))),
              child: Row(children: [
                Avatar(p.name, color: p.contact!.color),
                const SizedBox(width: Gap.m),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, style: context.text.titleMedium),
                    Text(p.contact!.linkedUserId != null ? 'On Khaata' : 'Not registered', style: context.text.bodySmall),
                  ]),
                ),
                BalanceLabel(p.balance),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}

class PersonScreen extends ConsumerWidget {
  const PersonScreen(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(dataProvider);
    final p = ref.watch(balancesProvider).people[id];
    final Contact? c = p?.contact;
    if (p == null || c == null) {
      return Scaffold(
          appBar: AppBar(),
          body: const EmptyState(icon: Icons.person_off_outlined, title: 'Person not found', message: 'They may not be in your Khaata.'));
    }
    final remote = ref.watch(repositoryProvider).isRemote;
    bool involves(String? user, String? contact) =>
        user != l.me.id && (user != null || contact != null) && personKey(l, user, contact) == id;
    final history = timeline(l,
        expenses: l.expenses.where((e) => e.participants.any((x) => involves(x.userId, x.contactId))),
        settlements: l.settlements.where((s) => involves(s.fromUser, s.fromContact) || involves(s.toUser, s.toContact)));

    return Scaffold(
      appBar: AppBar(actions: [
        PopupMenuButton<String>(
          onSelected: (v) async {
            if (v == 'edit') await addPersonSheet(context, edit: c);
            if (v == 'remove' && context.mounted) {
              final ok = await confirmDialog(context, 'Remove ${c.name}?',
                  'They leave your Khaata list. Shared history and balances are kept.', 'Remove');
              if (ok && context.mounted && await send(context, ref, Op.updateContact(c.copyWith(archivedAt: DateTime.now()))) && context.mounted) {
                context.pop();
              }
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'edit', child: Text('Edit person')),
            PopupMenuItem(value: 'remove', child: Text('Remove person')),
          ],
        ),
      ]),
      body: PageBody(children: [
        Glass(
          child: Column(children: [
            Avatar(c.name, color: c.color, size: 64),
            const SizedBox(height: Gap.s),
            Text(c.name, style: context.text.headlineSmall),
            Text([c.linkedUserId != null ? 'On Khaata' : 'Not registered', ?c.phone, ?c.email].join(' · '),
                style: context.text.bodySmall, textAlign: TextAlign.center),
            const SizedBox(height: Gap.m),
            BalanceLabel(p.balance),
            if (p.pending.isNotEmpty)
              Text('${moneyMap(p.pending, l.settings.currency)} awaiting confirmation',
                  style: context.text.bodySmall!.copyWith(color: context.t.warning)),
          ]),
        ),
        const SizedBox(height: Gap.m),
        Row(children: [
          Expanded(child: FilledButton(onPressed: () => context.push('/expense/new?person=$id'), child: const Text('Add expense'))),
          const SizedBox(width: Gap.s),
          Expanded(child: OutlinedButton(onPressed: () => settleSheet(context, id), child: const Text('Settle up'))),
        ]),
        if (remote && c.linkedUserId == null) ...[
          const SizedBox(height: Gap.s),
          OutlinedButton.icon(
            onPressed: () => context.push('/connect?contact=$id'),
            icon: const Icon(Icons.link),
            label: const Text('Link their Khaata account'),
          ),
          TextButton(
            onPressed: () => SharePlus.instance.share(ShareParams(
                text: 'Join me on Khaata so we can keep our shared expenses in one place. My Khaata code is ${l.me.khaataCode}.')),
            child: const Text('Send them an invite message'),
          ),
        ],
        const SectionTitle('History'),
        if (history.isEmpty)
          const EmptyState(icon: Icons.history, title: 'Nothing yet', message: 'Shared expenses and payments appear here.'),
        for (final h in history) h.$2,
      ]),
    );
  }
}
