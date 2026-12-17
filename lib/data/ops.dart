import '../domain/balance.dart';
import 'models.dart';

/// Every write is an Op: a server function name plus JSON params. All creating
/// ops carry a client-generated id, so replaying one can never duplicate.
class Op {
  const Op(this.name, this.params);
  final String name;
  final Map<String, dynamic> params;

  factory Op.fromJson(Map<String, dynamic> j) =>
      Op(j['name'] as String, Map<String, dynamic>.from(j['params'] as Map));
  Map<String, dynamic> toJson() => {'name': name, 'params': params};

  /// Safe to hold while offline and send later.
  bool get queueable =>
      name == 'add_contact' ||
      name == 'create_settlement' ||
      name == 'save_book' || // an upsert, so replaying is harmless
      (name == 'save_expense' && (params['p'] as Map)['base_version'] == null);

  factory Op.addContact(Contact c) => Op('add_contact', {
        'id': c.id, 'name': c.name, 'phone': c.phone, 'email': c.email, 'color': c.color,
      });

  factory Op.updateContact(Contact c) => Op('update_contact', {
        'id': c.id, 'name': c.name, 'phone': c.phone, 'email': c.email, 'color': c.color,
        'archived_at': c.archivedAt?.toUtc().toIso8601String(),
      });

  factory Op.saveBook(Book b) => Op('save_book', {
        'p': {
          'id': b.id,
          'name': b.name,
          'color': b.color,
          'member_ids': [for (final m in b.members) m.contactId],
          'archived': b.archivedAt != null,
        }
      });

  /// [e] carries the participants; the server derives user ids itself. A row's
  /// contactId is null for the writer, or for the owner when inside a book.
  factory Op.saveExpense(Expense e, {int? baseVersion}) => Op('save_expense', {
        'p': {
          'id': e.id,
          'book_id': e.bookId,
          'base_version': baseVersion,
          'title': e.title,
          'amount_minor': e.amountMinor,
          'currency': e.currency,
          'category': e.category,
          'split_method': e.splitMethod.name,
          'occurred_at': e.occurredAt.toUtc().toIso8601String(),
          'description': e.description,
          'receipt_path': e.receiptPath,
          'participants': [
            for (final p in e.participants)
              {
                'contact_id': p.contactId,
                'share_minor': p.shareMinor,
                'input_value': p.inputValue,
                'is_payer': p.isPayer,
              }
          ],
        }
      });

  factory Op.createSettlement({
    required String id,
    required String contactId,
    required bool paid,
    required int amountMinor,
    required String currency,
    required String method,
    String? bookId,
    String? note,
    required DateTime paidAt,
  }) =>
      Op('create_settlement', {
        'p': {
          'id': id, 'book_id': bookId, 'contact_id': contactId, 'direction': paid ? 'paid' : 'received',
          'amount_minor': amountMinor, 'currency': currency, 'method': method,
          'note': note, 'paid_at': paidAt.toUtc().toIso8601String(),
        }
      });
}

/// What an op does to a local ledger. Used to show queued offline changes
/// straight away, and as the whole backend in local mode and tests.
Ledger applyOp(Ledger l, Op op, DateTime now) {
  final p = op.params;
  final me = l.me.id;
  List<T> upsert<T>(List<T> list, T item, bool Function(T) same) =>
      [for (final x in list) if (!same(x)) x, item];
  Contact? contact(String? id) => l.contacts.where((c) => c.id == id).firstOrNull;

  switch (op.name) {
    case 'add_contact':
      if (contact(p['id'] as String) != null) return l;
      return l.copyWith(contacts: [...l.contacts, Contact.fromJson(p)]);
    case 'update_contact':
      final old = contact(p['id'] as String);
      if (old == null) return l;
      final next = Contact.fromJson({...old.toJson(), ...p});
      return l.copyWith(contacts: upsert(l.contacts, next, (c) => c.id == next.id));
    case 'save_book':
      final x = p['p'] as Map;
      final old = l.books.where((b) => b.id == x['id']).firstOrNull;
      final book = Book(
        id: x['id'] as String,
        ownerId: me,
        ownerName: l.me.displayName,
        name: x['name'] as String,
        color: x['color'] as int,
        archivedAt: x['archived'] == true ? old?.archivedAt ?? now : null,
        members: [
          for (final id in (x['member_ids'] as List).cast<String>())
            BookMember(contactId: id, userId: contact(id)?.linkedUserId, name: contact(id)?.name ?? '?')
        ],
      );
      return l.copyWith(books: upsert(l.books, book, (b) => b.id == book.id));
    case 'save_expense':
      final x = p['p'] as Map;
      final old = l.expenses.where((e) => e.id == x['id']).firstOrNull;
      if (old != null && x['base_version'] == null) return l;
      final shared = l.books.where((b) => b.id == x['book_id']).firstOrNull;
      Participant row(Map m) {
        final ref = m['contact_id'] as String?;
        final String? userId;
        final String name;
        if (shared != null) {
          final who = bookPeople(l, shared).where((b) => b.ref == ref).firstOrNull;
          userId = who?.userId;
          name = who?.name ?? '?';
        } else {
          userId = ref == null ? me : contact(ref)?.linkedUserId;
          name = ref == null ? l.me.displayName : contact(ref)?.name ?? '?';
        }
        return Participant(
          userId: userId,
          contactId: ref,
          name: name,
          shareMinor: m['share_minor'] as int,
          inputValue: m['input_value'] as int?,
          isPayer: m['is_payer'] as bool,
          status: userId == me ? ShareStatus.confirmed : ShareStatus.pending,
        );
      }

      final parts = [for (final m in (x['participants'] as List).cast<Map>()) row(m)];
      final e = Expense.fromJson({
        ...Map<String, dynamic>.from(x),
        'created_by': me,
        'version': (old?.version ?? 0) + 1,
        'created_at': (old?.createdAt ?? now).toIso8601String(),
        'updated_at': now.toIso8601String(),
        'expense_participants': <Map<String, dynamic>>[],
      }).copyWith(participants: parts);
      return l.copyWith(expenses: upsert(l.expenses, e, (o) => o.id == e.id));
    case 'delete_expense':
      return l.copyWith(expenses: [
        for (final e in l.expenses) e.id == p['p_id'] ? e.copyWith(deletedAt: now) : e
      ]);
    case 'create_settlement':
      final x = p['p'] as Map;
      if (l.settlements.any((s) => s.id == x['id'])) return l;
      // One of my contacts, or else someone else in the same book.
      final key = x['contact_id'] as String;
      final mine = contact(key);
      final shared = l.books.where((b) => b.id == x['book_id']).firstOrNull;
      final other = mine != null || shared == null
          ? null
          : bookPeople(l, shared).where((b) => b.ref == key || b.userId == key).firstOrNull;
      if (mine == null && other == null) return l;
      final otherUser = mine != null ? mine.linkedUserId : other!.userId;
      final otherRef = mine != null ? mine.id : other!.ref;
      final otherName = mine?.name ?? other!.name;
      final paid = x['direction'] == 'paid';
      final s = Settlement(
        id: x['id'] as String,
        createdBy: me,
        bookId: x['book_id'] as String?,
        fromUser: paid ? me : otherUser,
        fromContact: paid ? null : otherRef,
        fromName: paid ? l.me.displayName : otherName,
        toUser: paid ? otherUser : me,
        toContact: paid ? otherRef : null,
        toName: paid ? otherName : l.me.displayName,
        amountMinor: x['amount_minor'] as int,
        currency: x['currency'] as String,
        method: x['method'] as String,
        note: x['note'] as String?,
        paidAt: DateTime.parse(x['paid_at'] as String),
        status: paid && otherUser != null ? SettlementStatus.pending : SettlementStatus.confirmed,
        createdAt: now,
      );
      return l.copyWith(settlements: [...l.settlements, s]);
    case 'reverse_settlement' || 'respond_settlement':
      final status = op.name == 'reverse_settlement'
          ? SettlementStatus.reversed
          : p['p_accept'] == true ? SettlementStatus.confirmed : SettlementStatus.disputed;
      return l.copyWith(settlements: [
        for (final s in l.settlements) s.id == p['p_id'] ? s.copyWith(status: status) : s
      ]);
    case 'respond_share':
      return l.copyWith(expenses: [
        for (final e in l.expenses)
          e.id != p['p_expense']
              ? e
              : e.copyWith(participants: [
                  for (final x in e.participants)
                    x.userId == me
                        ? x.copyWith(
                            status: p['p_accept'] == true ? ShareStatus.confirmed : ShareStatus.disputed,
                            disputeReason: p['p_reason'] as String?)
                        : x
                ])
      ]);
    case 'mark_read':
      return l.copyWith(notifications: [
        for (final n in l.notifications) n.readAt == null ? n.copyWith(readAt: now) : n
      ]);
    case 'update_profile':
      return l.copyWith(me: Profile.fromJson({...l.me.toJson(), ...p}));
    case 'update_settings':
      return l.copyWith(settings: UserSettings.fromJson({...l.settings.toJson(), ...p}));
    default:
      return l; // invitations need a real server
  }
}
