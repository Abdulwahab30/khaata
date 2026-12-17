import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../core/money.dart';
import '../data/models.dart';
import '../data/ops.dart';

const backupVersion = 1;

String _checksum(Object data) =>
    sha256.convert(utf8.encode(jsonEncode(data))).toString();

String exportJson(Ledger l, DateTime now) {
  final data = {
    'contacts': [for (final c in l.contacts) c.toJson()],
    // The join token is a key to the khaata, so it stays out of files people share.
    'books': [for (final b in l.books) b.copyWith(joinToken: '').toJson()],
    'expenses': [for (final e in l.expenses) e.toJson()],
    'settlements': [for (final s in l.settlements) s.toJson()],
  };
  return jsonEncode({
    'app': 'khaata',
    'version': backupVersion,
    'created_at': now.toUtc().toIso8601String(),
    'owner': l.me.id,
    'checksum': _checksum(data),
    'data': data,
  });
}

String exportCsv(Ledger l) {
  // Quote everything, and defuse spreadsheet formulas in user text.
  String cell(Object? v) {
    var s = '${v ?? ''}';
    if (s.startsWith(RegExp(r'[=+\-@\t\r]'))) s = "'$s";
    return '"${s.replaceAll('"', '""')}"';
  }

  String book(String? id) => l.books.where((b) => b.id == id).firstOrNull?.name ?? '';

  final rows = <List<Object?>>[
    ['type', 'khaata', 'date', 'title', 'category', 'currency', 'amount', 'your_share', 'paid_by', 'status'],
    for (final e in l.expenses.where((e) => e.deletedAt == null))
      [
        'expense', book(e.bookId), e.occurredAt.toIso8601String(), e.title, e.category, e.currency,
        formatMoney(e.amountMinor, e.currency, plain: true),
        formatMoney(e.participants.where((p) => p.userId == l.me.id).fold(0, (a, p) => a + p.shareMinor), e.currency, plain: true),
        e.participants.where((p) => p.isPayer).map((p) => p.name).join(), '',
      ],
    for (final s in l.settlements)
      [
        'payment', book(s.bookId), s.paidAt.toIso8601String(), '${s.fromName} to ${s.toName}', s.method, s.currency,
        formatMoney(s.amountMinor, s.currency, plain: true), '', s.fromName, s.status.name,
      ],
  ];
  return rows.map((r) => r.map(cell).join(',')).join('\r\n');
}

class BackupContents {
  BackupContents(this.createdAt, this.owner, this.contacts, this.books, this.expenses, this.settlements);
  final DateTime createdAt;
  final String owner;
  final List<Contact> contacts;
  final List<Book> books;
  final List<Expense> expenses;
  final List<Settlement> settlements;
}

/// Throws [FormatException] with a message fit to show the user.
BackupContents parseBackup(String source) {
  try {
    final j = jsonDecode(source) as Map<String, dynamic>;
    if (j['app'] != 'khaata') {
      throw const FormatException('This is not a Khaata backup.');
    }
    if (j['version'] != backupVersion) {
      throw const FormatException('This backup was made by a newer version of Khaata.');
    }
    final data = j['data'] as Map<String, dynamic>;
    if (_checksum(data) != j['checksum']) {
      throw const FormatException('The backup file is damaged or was edited.');
    }
    List<T> list<T>(String key, T Function(Map<String, dynamic>) f) =>
        [for (final x in data[key] as List) f(x as Map<String, dynamic>)];
    return BackupContents(
      DateTime.parse(j['created_at'] as String),
      j['owner'] as String,
      list('contacts', Contact.fromJson),
      list('books', Book.fromJson),
      list('expenses', Expense.fromJson),
      list('settlements', Settlement.fromJson),
    );
  } on FormatException {
    rethrow;
  } catch (_) {
    throw const FormatException('The backup file could not be read.');
  }
}

/// A backup made without an account belongs to whoever restores it into one.
BackupContents _claim(BackupContents b, String me) {
  String? mine(String? id) => id == 'local' ? me : id;
  return BackupContents(
    b.createdAt,
    me,
    b.contacts,
    [for (final x in b.books) x.copyWith(ownerId: mine(x.ownerId)!)],
    [
      for (final e in b.expenses)
        e.copyWith(createdBy: mine(e.createdBy)!, participants: [for (final p in e.participants) p.copyWith(userId: mine(p.userId))])
    ],
    [for (final s in b.settlements) s.copyWith(createdBy: mine(s.createdBy)!, fromUser: mine(s.fromUser), toUser: mine(s.toUser))],
  );
}

/// Only adds what is missing; existing records are never overwritten.
/// Records created by other people are theirs to restore.
({List<Op> ops, int skipped}) planRestore(Ledger l, BackupContents backup) {
  final b = backup.owner == 'local' ? _claim(backup, l.me.id) : backup;
  final ops = <Op>[];
  var skipped = 0;
  final contacts = {for (final c in l.contacts) c.id};
  final expenses = {for (final e in l.expenses) e.id};
  final settlements = {for (final s in l.settlements) s.id};

  for (final c in b.contacts) {
    if (contacts.add(c.id)) {
      ops.add(Op.addContact(c));
    } else {
      skipped++;
    }
  }
  final books = {for (final x in l.books) x.id};
  for (final x in b.books) {
    if (x.ownerId == l.me.id && x.members.every((m) => contacts.contains(m.contactId)) && books.add(x.id)) {
      ops.add(Op.saveBook(x));
    } else {
      skipped++;
    }
  }
  for (final e in b.expenses) {
    final usable = e.createdBy == l.me.id &&
        e.deletedAt == null &&
        e.participants.every((p) => p.userId == l.me.id || contacts.contains(p.contactId));
    if (usable && !expenses.contains(e.id)) {
      ops.add(Op.saveExpense(e));
    } else {
      skipped++;
    }
  }
  for (final s in b.settlements) {
    final paid = s.fromUser == l.me.id;
    final contactId = paid ? s.toContact : s.fromContact;
    final usable = s.createdBy == l.me.id &&
        (s.status == SettlementStatus.confirmed || s.status == SettlementStatus.pending) &&
        contacts.contains(contactId);
    if (usable && !settlements.contains(s.id)) {
      ops.add(Op.createSettlement(
        id: s.id, bookId: s.bookId, contactId: contactId!, paid: paid, amountMinor: s.amountMinor,
        currency: s.currency, method: s.method, note: s.note, paidAt: s.paidAt,
      ));
    } else {
      skipped++;
    }
  }
  return (ops: ops, skipped: skipped);
}
