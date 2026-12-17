import '../data/models.dart';
import 'balance.dart';

enum Period { week, month, year }

DateTime periodStart(Period p, DateTime now) => switch (p) {
      Period.week => DateTime(now.year, now.month, now.day - (now.weekday - 1)),
      Period.month => DateTime(now.year, now.month),
      Period.year => DateTime(now.year),
    };

DateTime previousStart(Period p, DateTime start) => switch (p) {
      Period.week => DateTime(start.year, start.month, start.day - 7),
      Period.month => DateTime(start.year, start.month - 1),
      Period.year => DateTime(start.year - 1),
    };

int myShare(Ledger l, Expense e) => e.participants
    .where((p) => p.userId == l.me.id)
    .fold(0, (a, p) => a + p.shareMinor);

bool iPaid(Ledger l, Expense e) =>
    e.participants.any((p) => p.isPayer && p.userId == l.me.id);

/// Live expenses in the user's currency, within [from, to).
Iterable<Expense> expensesIn(Ledger l, [DateTime? from, DateTime? to]) =>
    l.expenses.where((e) {
      final at = e.occurredAt.toLocal();
      return e.deletedAt == null &&
          e.currency == l.settings.currency &&
          (from == null || !at.isBefore(from)) &&
          (to == null || at.isBefore(to));
    });

class Summary {
  int total = 0, share = 0, paid = 0, lent = 0, count = 0, settled = 0;
  final people = <String>{};
  final byCategory = <String, int>{}; // my share
}

Summary summarize(Ledger l, DateTime from, [DateTime? to]) {
  final s = Summary();
  for (final e in expensesIn(l, from, to)) {
    final mine = myShare(l, e);
    s.count++;
    s.total += e.amountMinor;
    s.share += mine;
    if (iPaid(l, e)) {
      s.paid += e.amountMinor;
      s.lent += e.amountMinor - mine;
    }
    if (mine > 0) {
      s.byCategory[e.category] = (s.byCategory[e.category] ?? 0) + mine;
    }
    for (final p in e.participants) {
      if (p.userId != l.me.id) {
        s.people.add(personKey(l, p.userId, p.contactId));
      }
    }
  }
  for (final x in l.settlements) {
    final at = x.paidAt.toLocal();
    if (x.status == SettlementStatus.confirmed &&
        x.currency == l.settings.currency &&
        !at.isBefore(from) &&
        (to == null || at.isBefore(to))) {
      s.settled += x.amountMinor;
    }
  }
  return s;
}

/// My share per bucket: 8 weeks, 6 months or 5 years ending now.
List<({DateTime start, int amount})> trend(Ledger l, Period p, DateTime now) {
  final n = switch (p) { Period.week => 8, Period.month => 6, Period.year => 5 };
  final starts = [periodStart(p, now)];
  while (starts.length < n) {
    starts.insert(0, previousStart(p, starts.first));
  }
  return [
    for (var i = 0; i < n; i++)
      (
        start: starts[i],
        amount: expensesIn(l, starts[i], i + 1 < n ? starts[i + 1] : null)
            .fold(0, (a, e) => a + myShare(l, e)),
      )
  ];
}

/// Person key -> (name, number of expenses shared with me).
Map<String, ({String name, int count})> partners(Ledger l) {
  final out = <String, ({String name, int count})>{};
  for (final e in expensesIn(l)) {
    for (final p in e.participants) {
      if (p.userId == l.me.id) continue;
      final k = personKey(l, p.userId, p.contactId);
      final name =
          l.contacts.where((c) => c.id == k).firstOrNull?.name ?? p.name;
      out[k] = (name: name, count: (out[k]?.count ?? 0) + 1);
    }
  }
  return out;
}
