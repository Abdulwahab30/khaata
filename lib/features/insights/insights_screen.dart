import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import '../../domain/analytics.dart';

class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key});
  @override
  ConsumerState<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends ConsumerState<InsightsScreen> {
  Period period = Period.month;

  String _label(DateTime d) => DateFormat(switch (period) { Period.week => 'd/M', Period.month => 'MMM', Period.year => 'yyyy' }).format(d);

  @override
  Widget build(BuildContext context) {
    final l = ref.watch(dataProvider);
    final b = ref.watch(balancesProvider);
    final cur = l.settings.currency;
    String money(int v) => formatMoney(v, cur);
    final now = DateTime.now();
    final start = periodStart(period, now);
    final current = summarize(l, start);
    final previous = summarize(l, previousStart(period, start), start);
    final points = trend(l, period, now);
    final diff = current.share - previous.share;
    final cats = current.byCategory.entries.toList()..sort((a, c) => c.value.compareTo(a.value));
    final shared = partners(l).values.toList()..sort((a, c) => c.count.compareTo(a.count));
    final owing = b.people.values.where((p) => (p.balance[cur] ?? 0) > 0).toList()
      ..sort((a, c) => c.balance[cur]!.compareTo(a.balance[cur]!));
    final owed = b.people.values.where((p) => (p.balance[cur] ?? 0) < 0).toList()
      ..sort((a, c) => a.balance[cur]!.compareTo(c.balance[cur]!));

    final months = <String, int>{};
    for (final e in expensesIn(l)) {
      final k = DateFormat('MMMM yyyy').format(e.occurredAt.toLocal());
      months[k] = (months[k] ?? 0) + myShare(l, e);
    }
    final topMonth = (months.entries.toList()..sort((a, c) => c.value.compareTo(a.value))).firstOrNull;
    final meals = expensesIn(l).where((e) => e.category == 'food').map((e) => myShare(l, e)).where((v) => v > 0).toList();
    final year = summarize(l, periodStart(Period.year, now));

    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(child: Text(label, style: context.text.bodyMedium!.copyWith(color: context.t.inkSoft))),
            Text(value, style: context.text.titleMedium),
          ]),
        );
    final palette = [context.t.accent, context.t.negative, context.t.warning, context.t.positive, context.t.inkSoft];
    FlTitlesData titles() => FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: const AxisTitles(),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: 1,
              reservedSize: 28,
              getTitlesWidget: (v, meta) => v.toInt() < 0 || v.toInt() >= points.length
                  ? const SizedBox()
                  : SideTitleWidget(meta: meta, child: Text(_label(points[v.toInt()].start), style: context.text.bodySmall)),
            ),
          ),
        );
    final noTrend = points.every((p) => p.amount == 0);

    return Scaffold(
      appBar: AppBar(title: const Text('Insights')),
      body: PageBody(bottom: Gap.xl, children: [
        SegmentedButton<Period>(
          segments: const [
            ButtonSegment(value: Period.week, label: Text('Weekly')),
            ButtonSegment(value: Period.month, label: Text('Monthly')),
            ButtonSegment(value: Period.year, label: Text('Yearly')),
          ],
          selected: {period},
          onSelectionChanged: (s) => setState(() => period = s.first),
        ),
        const SizedBox(height: Gap.l),
        Text('Your share this ${period.name}', style: context.text.bodySmall),
        Text(money(current.share), style: context.text.displaySmall),
        Text(
            previous.share == 0 && current.share == 0
                ? 'Nothing recorded yet'
                : diff == 0
                    ? 'Same as last ${period.name}'
                    : '${money(diff.abs())} ${diff > 0 ? 'more' : 'less'} than last ${period.name} (${money(previous.share)})',
            style: context.text.bodySmall),
        const SectionTitle('Spending over time'),
        if (noTrend)
          const EmptyState(icon: Icons.show_chart, title: 'No spending to chart', message: 'Add expenses and your trend appears here.')
        else
          SizedBox(
            height: 200,
            child: LineChart(LineChartData(
              minY: 0,
              maxY: points.fold<int>(0, (a, p) => p.amount > a ? p.amount : a) * 1.15 / 100, // headroom for the top dot
              gridData: const FlGridData(show: false),
              borderData: FlBorderData(show: false),
              titlesData: titles(),
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (_) => context.t.ink,
                  fitInsideHorizontally: true,
                  getTooltipItems: (spots) => [
                    for (final s in spots)
                      LineTooltipItem('${_label(points[s.x.toInt()].start)}\n${money(points[s.x.toInt()].amount)}',
                          context.text.bodySmall!.copyWith(color: context.t.paper))
                  ],
                ),
              ),
              lineBarsData: [
                LineChartBarData(
                  // Doubles are for pixel positions only; labels use the integer amounts.
                  spots: [for (var i = 0; i < points.length; i++) FlSpot(i.toDouble(), points[i].amount / 100)],
                  color: context.t.accent,
                  barWidth: 2.5,
                  dotData: const FlDotData(show: true),
                  belowBarData: BarAreaData(show: true, color: context.t.accent.withValues(alpha: .08)),
                ),
              ],
            )),
          ),
        const SectionTitle('By category'),
        if (cats.isEmpty)
          const EmptyState(icon: Icons.donut_large, title: 'No categories yet', message: 'Your share by category shows here.')
        else ...[
          SizedBox(
            height: 180,
            child: PieChart(PieChartData(
              centerSpaceRadius: 56,
              sectionsSpace: 2,
              sections: [
                for (var i = 0; i < cats.length; i++)
                  PieChartSectionData(value: cats[i].value / 100, color: palette[i % palette.length], radius: 26, showTitle: false),
              ],
            )),
          ),
          for (var i = 0; i < cats.length; i++)
            Row(children: [
              Container(width: 10, height: 10, color: palette[i % palette.length]),
              const SizedBox(width: Gap.s),
              Expanded(child: row(categoryOf(cats[i].key).$1, money(cats[i].value))),
            ]),
        ],
        const SectionTitle('Your summary'),
        row('Total shared expenses', money(current.total)),
        row('Your share', money(current.share)),
        row('Amount you paid', money(current.paid)),
        row('Lent to others', money(current.lent)),
        row('Payments settled', money(current.settled)),
        for (final (heading, list) in [
          ('You share the most with', [for (final p in shared.take(5)) (p.name, '${p.count} expenses')]),
          ('Owe you the most', [for (final p in owing.take(5)) (p.name, money(p.balance[cur]!))]),
          ('You owe the most', [for (final p in owed.take(5)) (p.name, money(-p.balance[cur]!))]),
        ])
          if (list.isNotEmpty) ...[SectionTitle(heading), for (final x in list) row(x.$1, x.$2)],
        if (topMonth != null) ...[
          const SectionTitle('Worth knowing'),
          row('Biggest month', '${topMonth.key} · ${money(topMonth.value)}'),
          if (meals.isNotEmpty) row('Average dining share', money(meals.reduce((a, c) => a + c) ~/ meals.length)),
          if (cats.isNotEmpty) row('Top category', categoryOf(cats.first.key).$1),
          row('Settled this year', money(year.settled)),
        ],
      ]),
    );
  }
}
