import '../data/models.dart';

/// Currency code -> minor units. Positive: they owe me. Negative: I owe them.
typedef Money = Map<String, int>;

class Person {
  Person(this.key, this.name, this.contact);

  /// My contact id when they are in my book, otherwise their user/contact id.
  final String key;
  final String name;
  final Contact? contact;
  final Money balance = {};

  /// Payments recorded but not yet confirmed. Not part of [balance].
  final Money pending = {};
}

class Balances {
  Balances(this.people);
  final Map<String, Person> people;

  Money get owedToMe => _sum((v) => v > 0 ? v : 0);
  Money get iOwe => _sum((v) => v < 0 ? -v : 0);
  Money get net => _sum((v) => v);

  Money _sum(int Function(int) f) {
    final out = <String, int>{};
    for (final p in people.values) {
      p.balance.forEach((c, v) {
        if (f(v) != 0) out[c] = (out[c] ?? 0) + f(v);
      });
    }
    out.removeWhere((_, v) => v == 0); // opposite balances can cancel out
    return out;
  }
}

/// Maps a participant or settlement side to the person in my book.
String personKey(Ledger l, String? userId, String? contactId) {
  for (final c in l.contacts) {
    if (c.id == contactId || (userId != null && c.linkedUserId == userId)) {
      return c.id;
    }
  }
  return userId ?? contactId!;
}

/// Someone in a book. [ref] is how an entry names them: the owner's contact id,
/// or null for the owner, so every member describes the same people the same way.
typedef BookPerson = ({String? ref, String? userId, String name});

/// Owner first. Names come from my own contacts where I know the person.
List<BookPerson> bookPeople(Ledger l, Book b) {
  String named(String? userId, String? ref, String fallback) =>
      userId == l.me.id
          ? l.me.displayName
          : l.contacts.where((c) => c.id == ref || (userId != null && c.linkedUserId == userId)).firstOrNull?.name ?? fallback;
  return [
    (ref: null, userId: b.ownerId, name: named(b.ownerId, null, b.ownerName)),
    for (final m in b.members) (ref: m.contactId, userId: m.userId, name: named(m.userId, m.contactId, m.name)),
  ];
}

/// The ledger as seen inside one book.
Ledger inBook(Ledger l, String bookId) => l.copyWith(
      expenses: [for (final e in l.expenses) if (e.bookId == bookId) e],
      settlements: [for (final s in l.settlements) if (s.bookId == bookId) s],
    );

Balances computeBalances(Ledger l) {
  final me = l.me.id;
  final people = <String, Person>{
    for (final c in l.contacts) c.id: Person(c.id, c.name, c),
  };
  Person at(String? userId, String? contactId, String name) {
    final key = personKey(l, userId, contactId);
    return people.putIfAbsent(key, () => Person(key, name, null));
  }

  void add(Money m, String currency, int v) =>
      m[currency] = (m[currency] ?? 0) + v;

  for (final e in l.expenses) {
    if (e.deletedAt != null) continue;
    final payer = e.participants.where((p) => p.isPayer).firstOrNull;
    if (payer == null) continue;
    if (payer.userId == me) {
      for (final p in e.participants) {
        if (p.userId == me) continue;
        add(at(p.userId, p.contactId, p.name).balance, e.currency,
            p.shareMinor);
      }
    } else {
      final mine = e.participants.where((p) => p.userId == me).firstOrNull;
      if (mine == null) continue;
      add(at(payer.userId, payer.contactId, payer.name).balance, e.currency,
          -mine.shareMinor);
    }
  }

  for (final s in l.settlements) {
    if (s.status != SettlementStatus.confirmed &&
        s.status != SettlementStatus.pending) {
      continue;
    }
    final Person other;
    final int delta;
    if (s.fromUser == me) {
      other = at(s.toUser, s.toContact, s.toName);
      delta = s.amountMinor; // I paid them: I owe less.
    } else if (s.toUser == me) {
      other = at(s.fromUser, s.fromContact, s.fromName);
      delta = -s.amountMinor;
    } else {
      continue;
    }
    add(s.status == SettlementStatus.confirmed ? other.balance : other.pending,
        s.currency, delta);
  }
  for (final p in people.values) {
    p.balance.removeWhere((_, v) => v == 0);
  }
  return Balances(people);
}
