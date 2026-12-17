// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'models.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_Profile _$ProfileFromJson(Map<String, dynamic> json) => _Profile(
  id: json['id'] as String,
  displayName: json['display_name'] as String,
  khaataCode: json['khaata_code'] as String? ?? '',
  phone: json['phone'] as String?,
  avatarUrl: json['avatar_url'] as String?,
);

Map<String, dynamic> _$ProfileToJson(_Profile instance) => <String, dynamic>{
  'id': instance.id,
  'display_name': instance.displayName,
  'khaata_code': instance.khaataCode,
  'phone': instance.phone,
  'avatar_url': instance.avatarUrl,
};

_UserSettings _$UserSettingsFromJson(Map<String, dynamic> json) =>
    _UserSettings(
      currency: json['currency'] as String? ?? 'PKR',
      defaultSplit:
          $enumDecodeNullable(_$SplitMethodEnumMap, json['default_split']) ??
          SplitMethod.equal,
      notify:
          (json['notify'] as Map<String, dynamic>?)?.map(
            (k, e) => MapEntry(k, e as bool),
          ) ??
          const {},
    );

Map<String, dynamic> _$UserSettingsToJson(_UserSettings instance) =>
    <String, dynamic>{
      'currency': instance.currency,
      'default_split': _$SplitMethodEnumMap[instance.defaultSplit]!,
      'notify': instance.notify,
    };

const _$SplitMethodEnumMap = {
  SplitMethod.equal: 'equal',
  SplitMethod.exact: 'exact',
  SplitMethod.percent: 'percent',
  SplitMethod.shares: 'shares',
};

_Contact _$ContactFromJson(Map<String, dynamic> json) => _Contact(
  id: json['id'] as String,
  name: json['name'] as String,
  linkedUserId: json['linked_user_id'] as String?,
  phone: json['phone'] as String?,
  email: json['email'] as String?,
  color: (json['color'] as num?)?.toInt() ?? 0,
  archivedAt: json['archived_at'] == null
      ? null
      : DateTime.parse(json['archived_at'] as String),
);

Map<String, dynamic> _$ContactToJson(_Contact instance) => <String, dynamic>{
  'id': instance.id,
  'name': instance.name,
  'linked_user_id': instance.linkedUserId,
  'phone': instance.phone,
  'email': instance.email,
  'color': instance.color,
  'archived_at': instance.archivedAt?.toIso8601String(),
};

_Participant _$ParticipantFromJson(Map<String, dynamic> json) => _Participant(
  userId: json['user_id'] as String?,
  contactId: json['contact_id'] as String?,
  name: json['name'] as String,
  shareMinor: (json['share_minor'] as num).toInt(),
  inputValue: (json['input_value'] as num?)?.toInt(),
  isPayer: json['is_payer'] as bool? ?? false,
  status:
      $enumDecodeNullable(_$ShareStatusEnumMap, json['status']) ??
      ShareStatus.pending,
  disputeReason: json['dispute_reason'] as String?,
);

Map<String, dynamic> _$ParticipantToJson(_Participant instance) =>
    <String, dynamic>{
      'user_id': instance.userId,
      'contact_id': instance.contactId,
      'name': instance.name,
      'share_minor': instance.shareMinor,
      'input_value': instance.inputValue,
      'is_payer': instance.isPayer,
      'status': _$ShareStatusEnumMap[instance.status]!,
      'dispute_reason': instance.disputeReason,
    };

const _$ShareStatusEnumMap = {
  ShareStatus.pending: 'pending',
  ShareStatus.confirmed: 'confirmed',
  ShareStatus.disputed: 'disputed',
};

_BookMember _$BookMemberFromJson(Map<String, dynamic> json) => _BookMember(
  contactId: json['contact_id'] as String,
  userId: json['user_id'] as String?,
  name: json['name'] as String,
);

Map<String, dynamic> _$BookMemberToJson(_BookMember instance) =>
    <String, dynamic>{
      'contact_id': instance.contactId,
      'user_id': instance.userId,
      'name': instance.name,
    };

_Book _$BookFromJson(Map<String, dynamic> json) => _Book(
  id: json['id'] as String,
  ownerId: json['owner_id'] as String,
  ownerName: json['owner_name'] as String? ?? '',
  name: json['name'] as String,
  color: (json['color'] as num?)?.toInt() ?? 0,
  joinToken: json['join_token'] as String? ?? '',
  archivedAt: json['archived_at'] == null
      ? null
      : DateTime.parse(json['archived_at'] as String),
  members:
      (json['book_members'] as List<dynamic>?)
          ?.map((e) => BookMember.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
);

Map<String, dynamic> _$BookToJson(_Book instance) => <String, dynamic>{
  'id': instance.id,
  'owner_id': instance.ownerId,
  'owner_name': instance.ownerName,
  'name': instance.name,
  'color': instance.color,
  'join_token': instance.joinToken,
  'archived_at': instance.archivedAt?.toIso8601String(),
  'book_members': instance.members.map((e) => e.toJson()).toList(),
};

_Expense _$ExpenseFromJson(Map<String, dynamic> json) => _Expense(
  id: json['id'] as String,
  createdBy: json['created_by'] as String,
  bookId: json['book_id'] as String?,
  title: json['title'] as String,
  amountMinor: (json['amount_minor'] as num).toInt(),
  currency: json['currency'] as String,
  category: json['category'] as String? ?? 'other',
  splitMethod: $enumDecode(_$SplitMethodEnumMap, json['split_method']),
  occurredAt: DateTime.parse(json['occurred_at'] as String),
  description: json['description'] as String?,
  receiptPath: json['receipt_path'] as String?,
  version: (json['version'] as num?)?.toInt() ?? 1,
  createdAt: DateTime.parse(json['created_at'] as String),
  updatedAt: DateTime.parse(json['updated_at'] as String),
  deletedAt: json['deleted_at'] == null
      ? null
      : DateTime.parse(json['deleted_at'] as String),
  participants:
      (json['expense_participants'] as List<dynamic>?)
          ?.map((e) => Participant.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
);

Map<String, dynamic> _$ExpenseToJson(_Expense instance) => <String, dynamic>{
  'id': instance.id,
  'created_by': instance.createdBy,
  'book_id': instance.bookId,
  'title': instance.title,
  'amount_minor': instance.amountMinor,
  'currency': instance.currency,
  'category': instance.category,
  'split_method': _$SplitMethodEnumMap[instance.splitMethod]!,
  'occurred_at': instance.occurredAt.toIso8601String(),
  'description': instance.description,
  'receipt_path': instance.receiptPath,
  'version': instance.version,
  'created_at': instance.createdAt.toIso8601String(),
  'updated_at': instance.updatedAt.toIso8601String(),
  'deleted_at': instance.deletedAt?.toIso8601String(),
  'expense_participants': instance.participants.map((e) => e.toJson()).toList(),
};

_Settlement _$SettlementFromJson(Map<String, dynamic> json) => _Settlement(
  id: json['id'] as String,
  createdBy: json['created_by'] as String,
  bookId: json['book_id'] as String?,
  fromUser: json['from_user'] as String?,
  fromContact: json['from_contact'] as String?,
  fromName: json['from_name'] as String,
  toUser: json['to_user'] as String?,
  toContact: json['to_contact'] as String?,
  toName: json['to_name'] as String,
  amountMinor: (json['amount_minor'] as num).toInt(),
  currency: json['currency'] as String,
  method: json['method'] as String? ?? 'cash',
  note: json['note'] as String?,
  paidAt: DateTime.parse(json['paid_at'] as String),
  status: $enumDecode(_$SettlementStatusEnumMap, json['status']),
  createdAt: DateTime.parse(json['created_at'] as String),
);

Map<String, dynamic> _$SettlementToJson(_Settlement instance) =>
    <String, dynamic>{
      'id': instance.id,
      'created_by': instance.createdBy,
      'book_id': instance.bookId,
      'from_user': instance.fromUser,
      'from_contact': instance.fromContact,
      'from_name': instance.fromName,
      'to_user': instance.toUser,
      'to_contact': instance.toContact,
      'to_name': instance.toName,
      'amount_minor': instance.amountMinor,
      'currency': instance.currency,
      'method': instance.method,
      'note': instance.note,
      'paid_at': instance.paidAt.toIso8601String(),
      'status': _$SettlementStatusEnumMap[instance.status]!,
      'created_at': instance.createdAt.toIso8601String(),
    };

const _$SettlementStatusEnumMap = {
  SettlementStatus.pending: 'pending',
  SettlementStatus.confirmed: 'confirmed',
  SettlementStatus.disputed: 'disputed',
  SettlementStatus.reversed: 'reversed',
};

_AppNotification _$AppNotificationFromJson(Map<String, dynamic> json) =>
    _AppNotification(
      id: json['id'] as String,
      type: json['type'] as String,
      title: json['title'] as String,
      body: json['body'] as String,
      route: json['route'] as String?,
      readAt: json['read_at'] == null
          ? null
          : DateTime.parse(json['read_at'] as String),
      createdAt: DateTime.parse(json['created_at'] as String),
    );

Map<String, dynamic> _$AppNotificationToJson(_AppNotification instance) =>
    <String, dynamic>{
      'id': instance.id,
      'type': instance.type,
      'title': instance.title,
      'body': instance.body,
      'route': instance.route,
      'read_at': instance.readAt?.toIso8601String(),
      'created_at': instance.createdAt.toIso8601String(),
    };

_Invite _$InviteFromJson(Map<String, dynamic> json) => _Invite(
  id: json['id'] as String,
  fromUser: json['from_user'] as String,
  toUser: json['to_user'] as String,
  fromName: json['from_name'] as String,
  toName: json['to_name'] as String,
  status: json['status'] as String,
  createdAt: DateTime.parse(json['created_at'] as String),
);

Map<String, dynamic> _$InviteToJson(_Invite instance) => <String, dynamic>{
  'id': instance.id,
  'from_user': instance.fromUser,
  'to_user': instance.toUser,
  'from_name': instance.fromName,
  'to_name': instance.toName,
  'status': instance.status,
  'created_at': instance.createdAt.toIso8601String(),
};

_Ledger _$LedgerFromJson(Map<String, dynamic> json) => _Ledger(
  me: Profile.fromJson(json['me'] as Map<String, dynamic>),
  settings: json['settings'] == null
      ? const UserSettings()
      : UserSettings.fromJson(json['settings'] as Map<String, dynamic>),
  contacts:
      (json['contacts'] as List<dynamic>?)
          ?.map((e) => Contact.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
  books:
      (json['books'] as List<dynamic>?)
          ?.map((e) => Book.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
  expenses:
      (json['expenses'] as List<dynamic>?)
          ?.map((e) => Expense.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
  settlements:
      (json['settlements'] as List<dynamic>?)
          ?.map((e) => Settlement.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
  notifications:
      (json['notifications'] as List<dynamic>?)
          ?.map((e) => AppNotification.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
  invites:
      (json['invites'] as List<dynamic>?)
          ?.map((e) => Invite.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
);

Map<String, dynamic> _$LedgerToJson(_Ledger instance) => <String, dynamic>{
  'me': instance.me.toJson(),
  'settings': instance.settings.toJson(),
  'contacts': instance.contacts.map((e) => e.toJson()).toList(),
  'books': instance.books.map((e) => e.toJson()).toList(),
  'expenses': instance.expenses.map((e) => e.toJson()).toList(),
  'settlements': instance.settlements.map((e) => e.toJson()).toList(),
  'notifications': instance.notifications.map((e) => e.toJson()).toList(),
  'invites': instance.invites.map((e) => e.toJson()).toList(),
};
