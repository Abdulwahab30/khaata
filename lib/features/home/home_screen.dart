import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import '../../domain/analytics.dart';
import '../khaata/person_sheets.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(dataProvider);
    final b = ref.watch(balancesProvider);
    final cur = l.settings.currency;
    final net = b.net[cur] ?? 0;
    final month = summarize(l, periodStart(Period.month, DateTime.now()));
    final recent = timeline(l, expenses: l.expenses.where((e) => e.deletedAt == null)).take(6).toList();
    final unread = l.notifications.where((n) => n.readAt == null).length;

    Widget side(String label, String value, Color color) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: context.text.bodySmall),
            Text(value, style: context.text.titleLarge!.copyWith(color: color)),
          ]),
        );
    Widget stat(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(child: Text(label, style: context.text.bodyMedium!.copyWith(color: context.t.inkSoft))),
            Text(value, style: context.text.titleMedium),
          ]),
        );
    Widget quick(IconData icon, String label, VoidCallback onTap) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(radius),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Gap.m),
              child: Column(children: [
                Icon(icon, color: context.t.accent),
                const SizedBox(height: Gap.xs),
                Text(label, style: context.text.bodySmall, textAlign: TextAlign.center),
              ]),
            ),
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Khaata'),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => context.push('/notifications'),
            icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_none)),
          ),
        ],
      ),
      body: PageBody(children: [
        Glass(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(net == 0 ? 'You are all square' : net > 0 ? 'Overall, you are owed' : 'Overall, you owe',
                style: context.text.bodySmall),
            Text(formatMoney(net.abs(), cur),
                style: context.text.displaySmall!.copyWith(
                    color: net == 0 ? context.t.ink : net > 0 ? context.t.positive : context.t.negative)),
            const SizedBox(height: Gap.m),
            const Divider(),
            const SizedBox(height: Gap.m),
            Row(children: [
              side('Owed to you', moneyMap(b.owedToMe, cur), context.t.positive),
              side('You owe', moneyMap(b.iOwe, cur), context.t.negative),
            ]),
          ]),
        ),
        const SizedBox(height: Gap.m),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          quick(Icons.add_circle_outline, 'Add expense', () => context.push('/expense/new')),
          quick(Icons.person_add_alt, 'Add person', () => addPersonSheet(context)),
          quick(Icons.handshake_outlined, 'Settle up', () => settlePicker(context, ref)),
          quick(Icons.menu_book_outlined, 'View Khaata', () => context.go('/khaata')),
        ]),
        SectionTitle('Recent', action: recent.isEmpty ? null : 'See all', onAction: () => context.go('/activity')),
        if (recent.isEmpty)
          EmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'Your ledger is empty',
            message: 'Add the people you share costs with, then record your first expense.',
            action: l.contacts.isEmpty ? 'Add a person' : 'Add an expense',
            onAction: () => l.contacts.isEmpty ? addPersonSheet(context) : context.push('/expense/new'),
          )
        else
          for (final r in recent) r.$2,
        SectionTitle('This month', action: 'Insights', onAction: () => context.push('/insights')),
        stat('Total shared', formatMoney(month.total, cur)),
        stat('Shared expenses', '${month.count}'),
        stat('People involved', '${month.people.length}'),
        stat('Your share', formatMoney(month.share, cur)),
        stat('Paid by you', formatMoney(month.paid, cur)),
        stat('Owed to you from this', formatMoney(month.lent, cur)),
      ]),
    );
  }
}
