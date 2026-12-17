import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/ops.dart';
import '../../data/providers.dart';

Widget _line(BuildContext context, String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: context.text.bodyMedium!.copyWith(color: context.t.inkSoft)),
        const SizedBox(width: Gap.l),
        Expanded(child: Text(value, style: context.text.titleMedium, textAlign: TextAlign.end)),
      ]),
    );

Widget _badge(BuildContext context, String label, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
      child: Text(label, style: context.text.bodySmall!.copyWith(color: color, fontWeight: FontWeight.w700)),
    );

Widget _missing(String what) => Scaffold(
    appBar: AppBar(),
    body: EmptyState(icon: Icons.search_off, title: '$what not found', message: 'It may not be available to you.'));

class ExpenseDetail extends ConsumerWidget {
  const ExpenseDetail(this.id, {super.key});
  final String id;

  Future<void> _dispute(BuildContext context, WidgetRef ref) async {
    var reason = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Dispute your share'),
        content: TextField(maxLength: 300, autofocus: true, onChanged: (v) => reason = v,
            decoration: const InputDecoration(labelText: 'What is wrong? (optional)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Dispute')),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await send(context, ref, Op('respond_share', {'p_expense': id, 'p_accept': false, 'p_reason': reason.trim().isEmpty ? null : reason.trim()}));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(dataProvider);
    final e = l.expenses.where((e) => e.id == id).firstOrNull;
    if (e == null) return _missing('Expense');
    final me = l.me.id;
    final mine = e.participants.where((p) => p.userId == me).firstOrNull;
    final payer = e.participants.where((p) => p.isPayer).firstOrNull;
    final creator = e.createdBy == me;
    final deleted = e.deletedAt != null;
    // The writer edits; the khaata's owner may also remove.
    final canDelete = creator || l.books.any((b) => b.id == e.bookId && b.ownerId == me);
    String who(Participant p) => p.userId == me
        ? 'You'
        : l.contacts.where((c) => c.id == p.contactId || (p.userId != null && c.linkedUserId == p.userId)).firstOrNull?.name ?? p.name;
    final status = deleted
        ? ('Deleted', context.t.negative)
        : switch (mine?.status) {
            _ when creator => null,
            ShareStatus.pending => ('Awaiting confirmation', context.t.warning),
            ShareStatus.confirmed => ('Confirmed', context.t.positive),
            ShareStatus.disputed => ('Disputed', context.t.negative),
            null => null,
          };

    return Scaffold(
      appBar: AppBar(actions: [
        if (creator && !deleted)
          IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => context.push('/expense/new?id=$id')),
        if (canDelete && !deleted)
          IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await confirmDialog(context, 'Delete this expense?',
                  'Balances are recalculated and everyone involved is told. It stays in history as deleted.', 'Delete');
              if (ok && context.mounted) await send(context, ref, Op('delete_expense', {'p_id': id}));
            },
          ),
      ]),
      body: PageBody(bottom: Gap.xl, children: [
        Glass(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Text(e.title, style: context.text.titleLarge)),
              if (status != null) _badge(context, status.$1, status.$2),
            ]),
            const SizedBox(height: Gap.s),
            Text(formatMoney(mine?.shareMinor ?? e.amountMinor, e.currency), style: context.text.displaySmall),
            Text('${mine == null ? 'Total' : 'Your share'} · Paid by ${payer == null ? 'someone' : payer.userId == me ? 'you' : who(payer)}', style: context.text.bodySmall),
            const SizedBox(height: Gap.m),
            const Divider(),
            const SizedBox(height: Gap.s),
            _line(context, 'Total bill', formatMoney(e.amountMinor, e.currency)),
            _line(context, 'Participants', '${e.participants.length} people'),
            if (mine != null) _line(context, 'Your contribution', formatMoney(mine.shareMinor, e.currency)),
            if (!creator && !deleted && mine != null && mine.status == ShareStatus.pending) ...[
              const SizedBox(height: Gap.m),
              Row(children: [
                Expanded(
                  child: FilledButton(
                    onPressed: () => send(context, ref, Op('respond_share', {'p_expense': id, 'p_accept': true, 'p_reason': null})),
                    child: const Text('Confirm'),
                  ),
                ),
                const SizedBox(width: Gap.s),
                Expanded(child: OutlinedButton(onPressed: () => _dispute(context, ref), child: const Text('Dispute'))),
              ]),
            ],
          ]),
        ),
        const SectionTitle('Shares'),
        for (final p in e.participants)
          LedgerRow(
            icon: p.isPayer ? Icons.account_balance_wallet_outlined : Icons.person_outline,
            title: who(p),
            subtitle: [
              if (p.isPayer) 'Paid the bill',
              if (p.userId == null) 'Not registered' else if (p.userId != e.createdBy) capitalized(p.status.name),
              ?p.disputeReason,
            ].join(' · '),
            amount: formatMoney(p.shareMinor, e.currency),
            amountColor: p.status == ShareStatus.disputed ? context.t.negative : null,
          ),
        const SectionTitle('Details'),
        if (l.books.where((b) => b.id == e.bookId).firstOrNull case final b?) _line(context, 'Khaata', b.name),
        _line(context, 'Category', categoryOf(e.category).$1),
        _line(context, 'Split', capitalized(e.splitMethod.name)),
        _line(context, 'Date', longDate(e.occurredAt)),
        _line(context, 'Added', longDate(e.createdAt)),
        if (e.version > 1) _line(context, 'Updated', longDate(e.updatedAt)),
        if (e.description != null) _line(context, 'Note', e.description!),
        if (e.receiptPath != null)
          TextButton.icon(
            icon: const Icon(Icons.receipt_outlined),
            label: const Text('View receipt'),
            onPressed: () async {
              try {
                final url = await ref.read(repositoryProvider).signedUrl(e.receiptPath!);
                if (url != null) await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
              } catch (err) {
                if (context.mounted) toast(context, friendlyError(err));
              }
            },
          ),
      ]),
    );
  }
}

class SettlementDetail extends ConsumerWidget {
  const SettlementDetail(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(dataProvider);
    final s = l.settlements.where((s) => s.id == id).firstOrNull;
    if (s == null) return _missing('Payment');
    final me = l.me.id;
    final canAnswer = s.status == SettlementStatus.pending && s.toUser == me && s.createdBy != me;
    final canReverse = s.status != SettlementStatus.reversed && (s.createdBy == me || s.toUser == me) && !canAnswer;
    final color = switch (s.status) {
      SettlementStatus.confirmed => context.t.positive,
      SettlementStatus.pending => context.t.warning,
      _ => context.t.negative,
    };

    return Scaffold(
      appBar: AppBar(),
      body: PageBody(bottom: Gap.xl, children: [
        Glass(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('Payment record', style: context.text.titleLarge)),
              _badge(context, s.status == SettlementStatus.pending ? 'Awaiting confirmation' : capitalized(s.status.name), color),
            ]),
            const SizedBox(height: Gap.s),
            Text(formatMoney(s.amountMinor, s.currency), style: context.text.displaySmall),
            const SizedBox(height: Gap.m),
            _line(context, 'From', s.fromUser == me ? 'You' : s.fromName),
            _line(context, 'To', s.toUser == me ? 'You' : s.toName),
            _line(context, 'Method', paymentMethods[s.method] ?? s.method),
            _line(context, 'Date', shortDate(s.paidAt)),
            if (s.note != null) _line(context, 'Note', s.note!),
            if (canAnswer) ...[
              const SizedBox(height: Gap.m),
              Row(children: [
                Expanded(
                  child: FilledButton(
                    onPressed: () => send(context, ref, Op('respond_settlement', {'p_id': id, 'p_accept': true})),
                    child: const Text('Confirm'),
                  ),
                ),
                const SizedBox(width: Gap.s),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => send(context, ref, Op('respond_settlement', {'p_id': id, 'p_accept': false})),
                    child: const Text('Dispute'),
                  ),
                ),
              ]),
            ],
          ]),
        ),
        const SizedBox(height: Gap.s),
        Text('Khaata records payments; it does not move money.', style: context.text.bodySmall, textAlign: TextAlign.center),
        if (canReverse) ...[
          const SizedBox(height: Gap.l),
          OutlinedButton(
            onPressed: () async {
              final ok = await confirmDialog(context, 'Reverse this payment?',
                  'The balance goes back to what it was. The record is kept as reversed.', 'Reverse');
              if (ok && context.mounted) await send(context, ref, Op('reverse_settlement', {'p_id': id}));
            },
            child: const Text('Reverse payment'),
          ),
        ],
      ]),
    );
  }
}
