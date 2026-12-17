import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/ops.dart';
import '../data/providers.dart';
import '../domain/analytics.dart';
import '../domain/balance.dart';
import 'money.dart';
import 'theme.dart';

/// The one translucent surface. For the single hero block on a screen and the
/// navigation bar, not for every row.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.padding = const EdgeInsets.all(Gap.l), this.corner = 20});
  final Widget child;
  final EdgeInsets padding;
  final double corner;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(corner),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: context.t.surface.withValues(alpha: .76),
              borderRadius: BorderRadius.circular(corner),
              border: Border.all(color: context.t.line),
            ),
            child: child,
          ),
        ),
      );
}

/// A centred, width-limited scrolling page.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.bottom = 96});
  final List<Widget> children;
  final double bottom;

  @override
  Widget build(BuildContext context) => SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, bottom + MediaQuery.paddingOf(context).bottom),
              children: children,
            ),
          ),
        ),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: Gap.xl, bottom: Gap.s),
        child: Row(children: [
          Expanded(child: Text(title, style: context.text.titleMedium)),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ]),
      );
}

String moneyMap(Money m, String fallbackCurrency) => m.isEmpty
    ? formatMoney(0, fallbackCurrency)
    : m.entries.map((e) => formatMoney(e.value.abs(), e.key)).join(' · ');

/// A person's balance in words and colour, so colour is never the only signal.
class BalanceLabel extends StatelessWidget {
  const BalanceLabel(this.balance, {super.key});
  final Money balance;

  @override
  Widget build(BuildContext context) {
    if (balance.isEmpty) return Text('Settled up', style: context.text.bodySmall);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final e in balance.entries) ...[
          Text(e.value > 0 ? 'owes you' : 'you owe', style: context.text.bodySmall),
          Text(formatMoney(e.value.abs(), e.key),
              style: context.text.titleMedium!.copyWith(color: e.value > 0 ? context.t.positive : context.t.negative)),
        ]
      ],
    );
  }
}

const avatarColors = [
  Color(0xFF5F7F62), Color(0xFFA8613F), Color(0xFF4F6B78), Color(0xFF8A6D3B),
  Color(0xFF7A5C61), Color(0xFF3F6B62), Color(0xFF6B6A45), Color(0xFF66605A),
];

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.color, this.url, this.size = 42});
  final String name;
  final int? color;
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w.characters.first).join();
    final c = avatarColors[(color ?? name.codeUnits.fold<int>(0, (a, b) => a + b)) % avatarColors.length];
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: c,
      foregroundImage: url == null ? null : NetworkImage(url!),
      child: Text(initials.toUpperCase(),
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: size * .34)),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action, this.onAction});
  final IconData icon;
  final String title, message;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: Gap.l),
        child: Column(children: [
          Icon(icon, size: 32, color: context.t.inkSoft),
          const SizedBox(height: Gap.m),
          Text(title, style: context.text.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: Gap.xs),
          Text(message, style: context.text.bodySmall, textAlign: TextAlign.center),
          if (action != null) ...[
            const SizedBox(height: Gap.l),
            OutlinedButton(onPressed: onAction, child: Text(action!)),
          ]
        ]),
      );
}

const categories = <String, (String, IconData)>{
  'food': ('Food & Dining', Icons.restaurant_outlined),
  'groceries': ('Groceries', Icons.local_grocery_store_outlined),
  'transport': ('Transport', Icons.directions_car_outlined),
  'shopping': ('Shopping', Icons.shopping_bag_outlined),
  'travel': ('Travel', Icons.luggage_outlined),
  'entertainment': ('Entertainment', Icons.movie_outlined),
  'utilities': ('Utilities', Icons.bolt_outlined),
  'accommodation': ('Accommodation', Icons.hotel_outlined),
  'other': ('Other', Icons.receipt_long_outlined),
};
(String, IconData) categoryOf(String key) => categories[key] ?? categories['other']!;

String shortDate(DateTime d) => DateFormat('EEE, d MMM').format(d.toLocal());
String longDate(DateTime d) => DateFormat('d MMM yyyy, h:mm a').format(d.toLocal());
String capitalized(String s) => '${s[0].toUpperCase()}${s.substring(1)}';

/// A ledger line: icon, title, context, amount.
class LedgerRow extends StatelessWidget {
  const LedgerRow({super.key, required this.icon, required this.title, required this.subtitle,
      this.amount, this.caption, this.amountColor, this.onTap});
  final IconData icon;
  final String title, subtitle;
  final String? amount, caption;
  final Color? amountColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.t.line))),
          child: Row(children: [
            Icon(icon, size: 22, color: context.t.inkSoft),
            const SizedBox(width: Gap.m),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: context.text.bodyLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(subtitle, style: context.text.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              ]),
            ),
            const SizedBox(width: Gap.s),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (amount != null) Text(amount!, style: context.text.titleMedium!.copyWith(color: amountColor)),
              if (caption != null) Text(caption!, style: context.text.bodySmall),
            ]),
          ]),
        ),
      );
}

class ExpenseRow extends StatelessWidget {
  const ExpenseRow(this.ledger, this.expense, {super.key});
  final Ledger ledger;
  final Expense expense;

  @override
  Widget build(BuildContext context) {
    final e = expense;
    final payer = e.participants.where((p) => p.isPayer).firstOrNull;
    final paid = iPaid(ledger, e);
    // Members of a khaata also see entries they have no part in.
    final involved = e.participants.any((p) => p.userId == ledger.me.id);
    final mine = myShare(ledger, e);
    final disputed = e.participants.any((p) => p.status == ShareStatus.disputed);
    return LedgerRow(
      icon: categoryOf(e.category).$2,
      title: e.title,
      subtitle: '${paid ? 'You' : payer?.name ?? 'Someone'} paid ${formatMoney(e.amountMinor, e.currency)} · ${shortDate(e.occurredAt)}'
          '${e.deletedAt != null ? ' · Deleted' : disputed ? ' · Disputed' : ''}',
      amount: formatMoney(paid ? e.amountMinor - mine : involved ? mine : e.amountMinor, e.currency),
      caption: paid ? 'you lent' : involved ? 'your share' : 'not yours',
      amountColor: e.deletedAt != null || !involved ? context.t.inkSoft : paid ? context.t.positive : context.t.negative,
      onTap: () => context.push('/expense/${e.id}'),
    );
  }
}

class SettlementRow extends StatelessWidget {
  const SettlementRow(this.ledger, this.s, {super.key});
  final Ledger ledger;
  final Settlement s;

  @override
  Widget build(BuildContext context) {
    final mine = s.fromUser == ledger.me.id;
    return LedgerRow(
      icon: Icons.payments_outlined,
      title: mine ? 'You paid ${s.toName}' : '${s.fromName} paid ${s.toUser == ledger.me.id ? 'you' : s.toName}',
      subtitle: '${paymentMethods[s.method] ?? s.method} · ${shortDate(s.paidAt)}'
          '${s.status == SettlementStatus.confirmed ? '' : ' · ${capitalized(s.status.name)}'}',
      amount: formatMoney(s.amountMinor, s.currency),
      caption: 'payment',
      amountColor: s.status == SettlementStatus.confirmed ? null : context.t.inkSoft,
      onTap: () => context.push('/settlement/${s.id}'),
    );
  }
}

/// Expenses and payments, newest first.
List<(DateTime, Widget)> timeline(Ledger l, {Iterable<Expense>? expenses, Iterable<Settlement>? settlements}) => [
      for (final e in expenses ?? l.expenses) (e.occurredAt, ExpenseRow(l, e) as Widget),
      for (final s in settlements ?? l.settlements) (s.paidAt, SettlementRow(l, s) as Widget),
    ]..sort((a, b) => b.$1.compareTo(a.$1));

void toast(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

/// Runs a write and reports failure. Returns whether it worked.
Future<bool> send(BuildContext context, WidgetRef ref, Op op) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(ledgerProvider.notifier).run(op);
    HapticFeedback.lightImpact();
    return true;
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    return false;
  }
}

Future<bool> confirmDialog(BuildContext context, String title, String message, String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(action)),
        ],
      ),
    ) ==
    true;

Future<T?> sheet<T>(BuildContext context, Widget child) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, MediaQuery.viewInsetsOf(c).bottom + Gap.l),
        child: SingleChildScrollView(child: child),
      ),
    );

/// Replaces the stock dropdown: a field that opens its choices in a sheet.
class SelectField<T> extends StatelessWidget {
  const SelectField({super.key, required this.label, required this.value, required this.options, required this.onChanged});
  final String label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: () async {
            // Wrapped in a record so that choosing a null option differs from dismissing.
            final picked = await sheet<(T,)>(
              context,
              Builder(
                builder: (c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(label, style: c.text.titleLarge),
                  const SizedBox(height: Gap.s),
                  for (final o in options.entries)
                    Material(
                      color: o.key == value ? c.t.muted : Colors.transparent,
                      borderRadius: BorderRadius.circular(radius),
                      child: ListTile(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
                        selected: o.key == value,
                        title: Text(o.value, style: c.text.bodyLarge),
                        trailing: o.key == value ? Icon(Icons.check, color: c.t.accent) : null,
                        onTap: () => Navigator.pop(c, (o.key,)),
                      ),
                    ),
                ]),
              ),
            );
            if (picked != null) onChanged(picked.$1);
          },
          child: InputDecorator(
            decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.expand_more)),
            child: Text(options[value] ?? '', style: context.text.bodyLarge, overflow: TextOverflow.ellipsis),
          ),
        ),
      );
}
