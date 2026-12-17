import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/ops.dart';
import '../../data/providers.dart';
import '../../domain/analytics.dart';
import '../../domain/balance.dart';

enum _Kind { all, expenses, payments, owed, received }

class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({super.key});
  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends ConsumerState<ActivityScreen> {
  _Kind kind = _Kind.all;
  String query = '';
  String? person, category;
  DateTimeRange? range;
  int? min, max;

  bool get filtered => person != null || category != null || range != null || min != null || max != null;

  bool _inRange(DateTime d, int amount) =>
      (range == null || (!d.toLocal().isBefore(range!.start) && d.toLocal().isBefore(range!.end.add(const Duration(days: 1))))) &&
      (min == null || amount >= min!) &&
      (max == null || amount <= max!);

  Future<void> _filters() async {
    final l = ref.read(dataProvider);
    await sheet(context, StatefulBuilder(builder: (c, setSheet) {
      void set(VoidCallback f) {
        setState(f);
        setSheet(() {});
      }

      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Filter', style: c.text.titleLarge),
        const SizedBox(height: Gap.m),
        SelectField<String?>(
          label: 'Person',
          value: person,
          options: {null: 'Anyone', for (final x in l.contacts) x.id: x.name},
          onChanged: (v) => set(() => person = v),
        ),
        const SizedBox(height: Gap.s),
        SelectField<String?>(
          label: 'Category',
          value: category,
          options: {null: 'Any category', for (final x in categories.entries) x.key: x.value.$1},
          onChanged: (v) => set(() => category = v),
        ),
        const SizedBox(height: Gap.s),
        OutlinedButton(
          onPressed: () async {
            final r = await showDateRangePicker(context: c, firstDate: DateTime(2015), lastDate: DateTime.now(), initialDateRange: range);
            if (r != null) set(() => range = r);
          },
          child: Text(range == null ? 'Any date' : '${shortDate(range!.start)} – ${shortDate(range!.end)}'),
        ),
        const SizedBox(height: Gap.s),
        Row(children: [
          for (final (label, value, apply) in [
            ('Min amount', min, (int? v) => min = v),
            ('Max amount', max, (int? v) => max = v),
          ]) ...[
            Expanded(
              child: TextFormField(
                initialValue: value == null ? '' : formatMoney(value, l.settings.currency, plain: true),
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: label),
                onChanged: (v) => set(() => apply(parseMoney(v))),
              ),
            ),
            if (label == 'Min amount') const SizedBox(width: Gap.s),
          ],
        ]),
        const SizedBox(height: Gap.m),
        Row(children: [
          Expanded(
            child: TextButton(
              onPressed: () {
                setState(() {
                  person = category = null;
                  range = null;
                  min = max = null;
                });
                Navigator.pop(c);
              },
              child: const Text('Clear'),
            ),
          ),
          Expanded(child: FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Show'))),
        ]),
      ]);
    }));
  }

  @override
  Widget build(BuildContext context) {
    final l = ref.watch(dataProvider);
    final me = l.me.id;
    final q = query.trim().toLowerCase();
    bool isPerson(String? user, String? contact) => user != me && (user != null || contact != null) && personKey(l, user, contact) == person;

    final expenses = l.expenses.where((e) {
      if (kind == _Kind.payments || kind == _Kind.received) return false;
      if (kind == _Kind.owed && !(e.deletedAt == null && !iPaid(l, e) && myShare(l, e) > 0)) return false;
      return _inRange(e.occurredAt, e.amountMinor) &&
          (category == null || e.category == category) &&
          (person == null || e.participants.any((p) => isPerson(p.userId, p.contactId))) &&
          (q.isEmpty || e.title.toLowerCase().contains(q) || e.participants.any((p) => p.name.toLowerCase().contains(q)));
    });
    final settlements = l.settlements.where((s) {
      if (kind == _Kind.expenses || kind == _Kind.owed || category != null) return false;
      if (kind == _Kind.received && s.toUser != me) return false;
      return _inRange(s.paidAt, s.amountMinor) &&
          (person == null || isPerson(s.fromUser, s.fromContact) || isPerson(s.toUser, s.toContact)) &&
          (q.isEmpty || '${s.fromName} ${s.toName} ${s.note ?? ''}'.toLowerCase().contains(q));
    });
    final invites = kind == _Kind.all && !filtered && q.isEmpty ? l.invites : const <Invite>[];
    final items = [
      ...timeline(l, expenses: expenses, settlements: settlements),
      for (final i in invites)
        (
          i.createdAt,
          LedgerRow(
            icon: Icons.mail_outline,
            title: i.fromUser == me ? 'You invited ${i.toName}' : '${i.fromName} invited you',
            subtitle: '${capitalized(i.status)} · ${shortDate(i.createdAt)}',
            onTap: () => context.push('/invites'),
          ) as Widget,
        ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));

    return Scaffold(
      appBar: AppBar(title: const Text('Activity'), actions: [
        IconButton(
          tooltip: 'Filter',
          onPressed: _filters,
          icon: Badge(isLabelVisible: filtered, child: const Icon(Icons.tune)),
        ),
      ]),
      body: PageBody(children: [
        TextField(
          decoration: const InputDecoration(hintText: 'Search expense or person', prefixIcon: Icon(Icons.search)),
          onChanged: (v) => setState(() => query = v),
        ),
        const SizedBox(height: Gap.s),
        Wrap(spacing: Gap.s, children: [
          for (final (k, label) in const [
            (_Kind.all, 'All'), (_Kind.expenses, 'Expenses'), (_Kind.payments, 'Payments'),
            (_Kind.owed, 'Money owed'), (_Kind.received, 'Money received'),
          ])
            ChoiceChip(label: Text(label), selected: kind == k, onSelected: (_) => setState(() => kind = k)),
        ]),
        if (items.isEmpty)
          const EmptyState(icon: Icons.history, title: 'No activity', message: 'Expenses and payments show up here in order.'),
        for (final i in items) i.$2,
      ]),
    );
  }
}

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(dataProvider).notifications;
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications'), actions: [
        if (list.any((n) => n.readAt == null))
          TextButton(onPressed: () => send(context, ref, const Op('mark_read', {})), child: const Text('Mark all read')),
      ]),
      body: PageBody(bottom: Gap.xl, children: [
        if (list.isEmpty)
          const EmptyState(icon: Icons.notifications_none, title: 'All quiet', message: 'You will hear about new expenses and payments here.'),
        for (final n in list)
          LedgerRow(
            icon: n.readAt == null ? Icons.circle : Icons.notifications_none,
            title: n.title,
            subtitle: '${n.body}\n${longDate(n.createdAt)}',
            onTap: n.route == null ? null : () => context.push(n.route!),
          ),
      ]),
    );
  }
}

class InvitesScreen extends ConsumerWidget {
  const InvitesScreen({super.key});

  Future<void> _accept(BuildContext context, WidgetRef ref, Invite i) async {
    // Offer to merge with an entry I already keep for this person.
    final open = ref.read(dataProvider).contacts.where((c) => c.linkedUserId == null && c.archivedAt == null).toList();
    String? mine;
    if (open.isNotEmpty) {
      final choice = await sheet<String>(
        context,
        Builder(
          builder: (c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Is ${i.fromName} already in your Khaata?', style: c.text.titleLarge),
            Text('Linking keeps your existing history with them.', style: c.text.bodySmall),
            ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.add), title: const Text('No, add as new'), onTap: () => Navigator.pop(c, '')),
            for (final x in open)
              ListTile(contentPadding: EdgeInsets.zero, leading: Avatar(x.name, color: x.color), title: Text(x.name), onTap: () => Navigator.pop(c, x.id)),
          ]),
        ),
      );
      if (choice == null) return;
      mine = choice.isEmpty ? null : choice;
    }
    if (context.mounted) {
      await send(context, ref, Op('respond_invite', {'p_id': i.id, 'p_accept': true, 'p_my_contact': mine}));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(dataProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Invitations')),
      body: PageBody(bottom: Gap.xl, children: [
        if (l.invites.isEmpty)
          const EmptyState(icon: Icons.mail_outline, title: 'No invitations', message: 'Invitations you send or receive appear here.'),
        for (final i in l.invites.reversed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Gap.s),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(i.toUser == l.me.id ? i.fromName : i.toName, style: context.text.titleMedium),
                  Text('${i.toUser == l.me.id ? 'Invited you' : 'You invited'} · ${capitalized(i.status)}', style: context.text.bodySmall),
                ]),
              ),
              if (i.toUser == l.me.id && i.status == 'pending') ...[
                TextButton(
                  onPressed: () => send(context, ref, Op('respond_invite', {'p_id': i.id, 'p_accept': false, 'p_my_contact': null})),
                  child: const Text('Decline'),
                ),
                FilledButton(onPressed: () => _accept(context, ref, i), child: const Text('Accept')),
              ],
            ]),
          ),
      ]),
    );
  }
}
