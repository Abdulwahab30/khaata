import 'package:flutter_test/flutter_test.dart';
import 'package:khaata/core/money.dart';
import 'package:khaata/data/models.dart';
import 'package:khaata/data/ops.dart';
import 'package:khaata/domain/backup.dart';
import 'package:khaata/domain/balance.dart';
import 'package:khaata/domain/split.dart';

final now = DateTime.utc(2026, 12, 1);
const names = ['Ahmed', 'Usman', 'Hamza', 'Bilal'];

Ledger base() {
  var l = const Ledger(me: Profile(id: 'ali', displayName: 'Ali'));
  for (final n in names) {
    l = applyOp(l, Op.addContact(Contact(id: n, name: n)), now);
  }
  return l;
}

/// Shares are for [Ali, Ahmed, Usman, Hamza, Bilal].
Expense dinner(List<int> shares, {String id = 'e1', String payer = 'me'}) => Expense(
      id: id, createdBy: 'ali', title: 'Dinner', amountMinor: shares.fold(0, (a, b) => a + b),
      currency: 'PKR', splitMethod: SplitMethod.equal, occurredAt: now, createdAt: now, updatedAt: now,
      participants: [
        Participant(userId: 'ali', name: 'Ali', shareMinor: shares[0], isPayer: payer == 'me'),
        for (var i = 0; i < 4; i++)
          Participant(contactId: names[i], name: names[i], shareMinor: shares[i + 1], isPayer: payer == names[i]),
      ],
    );

Ledger add(Ledger l, Expense e, {int? baseVersion}) =>
    applyOp(l, Op.saveExpense(e, baseVersion: baseVersion), now);

Op pay(String id, int amount, {bool paid = false}) => Op.createSettlement(
    id: id, contactId: 'Ahmed', paid: paid, amountMinor: amount, currency: 'PKR', method: 'cash', paidAt: now);

int owes(Ledger l, String who) => computeBalances(l).people[who]!.balance['PKR'] ?? 0;

void main() {
  group('money', () {
    test('parses without floating point', () {
      expect(parseMoney('5,000'), 500000);
      expect(parseMoney('0.29'), 29);
      expect(parseMoney('1.5'), 150);
      for (final bad in ['', '-1', '1.234', 'abc', '1e5']) {
        expect(parseMoney(bad), isNull, reason: bad);
      }
    });
    test('formats', () {
      expect(formatMoney(500000, 'PKR'), 'Rs. 5,000');
      expect(formatMoney(-105, 'USD'), '-\$1.05');
    });
  });

  group('splits', () {
    test('one person pays for five', () {
      expect(computeShares(500000, SplitMethod.equal, [1, 1, 1, 1, 1]), List.filled(5, 100000));
    });
    test('payer excluded', () {
      expect(computeShares(400000, SplitMethod.equal, [0, 1, 1, 1, 1]), [0, 100000, 100000, 100000, 100000]);
    });
    test('leftover paisa go to the earliest people, deterministically', () {
      expect(computeShares(100, SplitMethod.equal, [1, 1, 1]), [34, 33, 33]);
    });
    test('unequal', () {
      expect(computeShares(100, SplitMethod.exact, [70, 30]), [70, 30]);
      expect(() => computeShares(100, SplitMethod.exact, [70, 29]), throwsA(isA<SplitException>()));
    });
    test('percentage', () {
      expect(computeShares(999, SplitMethod.percent, [5000, 2500, 2500]), [499, 250, 250]);
      expect(() => computeShares(999, SplitMethod.percent, [5000]), throwsA(isA<SplitException>()));
    });
    test('shares', () {
      expect(computeShares(300, SplitMethod.shares, [2, 1]), [200, 100]);
    });
    test('always sums exactly, even for huge amounts', () {
      for (final total in [1, 7, 99999, maxAmountMinor - 1]) {
        for (final w in [[1, 1, 1], [3333, 3333, 3334], [0, 5, 7]]) {
          expect(allocate(total, w).reduce((a, b) => a + b), total);
        }
      }
    });
  });

  group('balances', () {
    final even = List.filled(5, 100000);
    test('payer is owed the other shares', () {
      final b = computeBalances(add(base(), dinner(even)));
      expect(b.owedToMe, {'PKR': 400000});
      expect(b.iOwe, isEmpty);
    });
    test('when someone else pays I owe only my share', () {
      final l = add(base(), dinner(even, payer: 'Usman'));
      expect(owes(l, 'Usman'), -100000);
      expect(owes(l, 'Ahmed'), 0);
    });
    test('partial then complete settlement', () {
      var l = add(base(), dinner(even));
      l = applyOp(l, pay('s1', 40000), now);
      expect(owes(l, 'Ahmed'), 60000);
      l = applyOp(l, pay('s2', 60000), now);
      expect(owes(l, 'Ahmed'), 0);
      l = applyOp(l, const Op('reverse_settlement', {'p_id': 's2'}), now);
      expect(owes(l, 'Ahmed'), 60000);
    });
    test('unconfirmed payments do not move the balance', () {
      var l = base();
      l = l.copyWith(contacts: [for (final c in l.contacts) c.id == 'Ahmed' ? c.copyWith(linkedUserId: 'u2') : c]);
      l = applyOp(add(l, dinner(even, payer: 'Ahmed')), pay('s1', 100000, paid: true), now);
      final ahmed = computeBalances(l).people['Ahmed']!;
      expect(ahmed.balance['PKR'], -100000);
      expect(ahmed.pending['PKR'], 100000);
    });
    test('editing and deleting recompute', () {
      var l = add(base(), dinner(even));
      l = add(l, dinner([0, 500000, 0, 0, 0]), baseVersion: 1);
      expect(owes(l, 'Ahmed'), 500000);
      l = applyOp(l, const Op('delete_expense', {'p_id': 'e1'}), now);
      expect(owes(l, 'Ahmed'), 0);
    });
    test('duplicate requests are ignored', () {
      var l = add(add(base(), dinner(even)), dinner(even));
      l = applyOp(applyOp(l, pay('s1', 1), now), pay('s1', 1), now);
      expect(l.expenses, hasLength(1));
      expect(l.settlements, hasLength(1));
    });
    test('history follows a contact who registers later', () {
      var l = add(base(), dinner(even));
      l = l.copyWith(contacts: [for (final c in l.contacts) c.id == 'Ahmed' ? c.copyWith(linkedUserId: 'u2') : c]);
      expect(owes(l, 'Ahmed'), 100000);
    });
  });

  group('khaatas', () {
    final trip = Book(id: 'b1', ownerId: 'ali', name: 'Trip', members: [for (final n in names) BookMember(contactId: n, name: n)]);
    final even = List.filled(5, 100000);
    var l = applyOp(base(), Op.saveBook(trip), now);
    l = add(add(l, dinner(even).copyWith(bookId: 'b1')), dinner(even, id: 'e2'));

    test('each keeps its own balances, and the overall one includes all', () {
      expect(computeBalances(inBook(l, 'b1')).owedToMe, {'PKR': 400000});
      expect(computeBalances(l).owedToMe, {'PKR': 800000});
    });
    test('opposite balances leave no zero entry in the net', () {
      final both = add(add(base(), dinner([0, 100, 0, 0, 0])), dinner([100, 0, 0, 0, 0], id: 'e2', payer: 'Usman'));
      final b = computeBalances(both);
      expect(b.net, isEmpty);
      expect(b.owedToMe, {'PKR': 100});
      expect(b.iOwe, {'PKR': 100});
    });
    test('settling inside one only moves that one and the total', () {
      final paid = applyOp(l, Op.createSettlement(id: 's', bookId: 'b1', contactId: 'Ahmed', paid: false,
          amountMinor: 100000, currency: 'PKR', method: 'cash', paidAt: now), now);
      expect(owes(inBook(paid, 'b1'), 'Ahmed'), 0);
      expect(owes(paid, 'Ahmed'), 100000);
    });
    test('survives backup and restore', () {
      var restored = const Ledger(me: Profile(id: 'ali', displayName: 'Ali'));
      for (final op in planRestore(restored, parseBackup(exportJson(l, now))).ops) {
        restored = applyOp(restored, op, now);
      }
      expect(restored.books.single.members, hasLength(4));
      expect(computeBalances(inBook(restored, 'b1')).owedToMe, {'PKR': 400000});
    });
  });

  group('backup', () {
    final full = applyOp(add(base(), dinner(List.filled(5, 100000))), pay('s1', 40000), now);
    test('round trip restores balances, twice without duplicates', () {
      final parsed = parseBackup(exportJson(full, now));
      var l = const Ledger(me: Profile(id: 'ali', displayName: 'Ali'));
      for (final op in planRestore(l, parsed).ops) {
        l = applyOp(l, op, now);
      }
      expect(computeBalances(l).owedToMe, computeBalances(full).owedToMe);
      expect(planRestore(l, parsed).ops, isEmpty);
    });
    test('an on-device backup moves into a new account', () {
      var device = const Ledger(me: Profile(id: 'local', displayName: 'Ali'));
      device = applyOp(device, Op.addContact(const Contact(id: 'Ahmed', name: 'Ahmed')), now);
      device = applyOp(device, Op.saveBook(const Book(id: 'b', ownerId: 'local', name: 'Trip', members: [BookMember(contactId: 'Ahmed', name: 'Ahmed')])), now);
      device = applyOp(device, Op.saveExpense(dinner([500, 500, 0, 0, 0]).copyWith(createdBy: 'local', bookId: 'b', participants: const [
        Participant(userId: 'local', name: 'Ali', shareMinor: 500, isPayer: true),
        Participant(contactId: 'Ahmed', name: 'Ahmed', shareMinor: 500),
      ], amountMinor: 1000)), now);
      device = applyOp(device, pay('s', 200), now);

      var account = const Ledger(me: Profile(id: 'uuid-1', displayName: 'Ali'));
      final plan = planRestore(account, parseBackup(exportJson(device, now)));
      expect(plan.skipped, 0);
      for (final op in plan.ops) {
        account = applyOp(account, op, now);
      }
      expect(computeBalances(inBook(account, 'b')).owedToMe, {'PKR': 500});
      expect(owes(account, 'Ahmed'), 300);
    });
    test('tampering is rejected', () {
      final edited = exportJson(full, now).replaceFirst('"amount_minor":500000', '"amount_minor":1');
      expect(() => parseBackup(edited), throwsFormatException);
      expect(() => parseBackup('nonsense'), throwsFormatException);
    });
    test('csv defuses formulas', () {
      final l = add(base(), dinner(List.filled(5, 100000)).copyWith(title: '=HYPERLINK("x")'));
      expect(exportCsv(l), contains('"\'=HYPERLINK(""x"")"'));
    });
  });
}
