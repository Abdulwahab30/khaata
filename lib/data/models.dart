import 'package:freezed_annotation/freezed_annotation.dart';

import '../domain/split.dart';

part 'models.freezed.dart';
part 'models.g.dart';

@freezed
abstract class Profile with _$Profile {
  const factory Profile({
    required String id,
    required String displayName,
    @Default('') String khaataCode,
    String? phone,
    String? avatarUrl,
  }) = _Profile;
  factory Profile.fromJson(Map<String, dynamic> j) => _$ProfileFromJson(j);
}

@freezed
abstract class UserSettings with _$UserSettings {
  const factory UserSettings({
    @Default('PKR') String currency,
    @Default(SplitMethod.equal) SplitMethod defaultSplit,
    @Default({}) Map<String, bool> notify,
  }) = _UserSettings;
  factory UserSettings.fromJson(Map<String, dynamic> j) =>
      _$UserSettingsFromJson(j);
}

/// A private entry in MY book. [linkedUserId] is set only once that registered
/// person has accepted an invitation.
@freezed
abstract class Contact with _$Contact {
  const factory Contact({
    required String id,
    required String name,
    String? linkedUserId,
    String? phone,
    String? email,
    @Default(0) int color,
    DateTime? archivedAt,
  }) = _Contact;
  factory Contact.fromJson(Map<String, dynamic> j) => _$ContactFromJson(j);
}

enum ShareStatus { pending, confirmed, disputed }

@freezed
abstract class Participant with _$Participant {
  const factory Participant({
    String? userId,
    String? contactId,
    required String name,
    required int shareMinor,
    int? inputValue,
    @Default(false) bool isPayer,
    @Default(ShareStatus.pending) ShareStatus status,
    String? disputeReason,
  }) = _Participant;
  factory Participant.fromJson(Map<String, dynamic> j) =>
      _$ParticipantFromJson(j);
}

@freezed
abstract class BookMember with _$BookMember {
  const factory BookMember({
    required String contactId,
    String? userId,
    required String name,
  }) = _BookMember;
  factory BookMember.fromJson(Map<String, dynamic> j) => _$BookMemberFromJson(j);
}

/// One shared khaata (a trip, a flat) with its own people and balances.
@freezed
abstract class Book with _$Book {
  const factory Book({
    required String id,
    required String ownerId,
    @Default('') String ownerName,
    required String name,
    @Default(0) int color,
    @Default('') String joinToken,
    DateTime? archivedAt,
    @JsonKey(name: 'book_members') @Default([]) List<BookMember> members,
  }) = _Book;
  factory Book.fromJson(Map<String, dynamic> j) => _$BookFromJson(j);
}

@freezed
abstract class Expense with _$Expense {
  const factory Expense({
    required String id,
    required String createdBy,
    String? bookId,
    required String title,
    required int amountMinor,
    required String currency,
    @Default('other') String category,
    required SplitMethod splitMethod,
    required DateTime occurredAt,
    String? description,
    String? receiptPath,
    @Default(1) int version,
    required DateTime createdAt,
    required DateTime updatedAt,
    DateTime? deletedAt,
    @JsonKey(name: 'expense_participants')
    @Default([])
    List<Participant> participants,
  }) = _Expense;
  factory Expense.fromJson(Map<String, dynamic> j) => _$ExpenseFromJson(j);
}

enum SettlementStatus { pending, confirmed, disputed, reversed }

const paymentMethods = {
  'cash': 'Cash',
  'bank': 'Bank transfer',
  'easypaisa': 'Easypaisa',
  'jazzcash': 'JazzCash',
  'other': 'Other',
};

@freezed
abstract class Settlement with _$Settlement {
  const factory Settlement({
    required String id,
    required String createdBy,
    String? bookId,
    String? fromUser,
    String? fromContact,
    required String fromName,
    String? toUser,
    String? toContact,
    required String toName,
    required int amountMinor,
    required String currency,
    @Default('cash') String method,
    String? note,
    required DateTime paidAt,
    required SettlementStatus status,
    required DateTime createdAt,
  }) = _Settlement;
  factory Settlement.fromJson(Map<String, dynamic> j) =>
      _$SettlementFromJson(j);
}

@freezed
abstract class AppNotification with _$AppNotification {
  const factory AppNotification({
    required String id,
    required String type,
    required String title,
    required String body,
    String? route,
    DateTime? readAt,
    required DateTime createdAt,
  }) = _AppNotification;
  factory AppNotification.fromJson(Map<String, dynamic> j) =>
      _$AppNotificationFromJson(j);
}

@freezed
abstract class Invite with _$Invite {
  const factory Invite({
    required String id,
    required String fromUser,
    required String toUser,
    required String fromName,
    required String toName,
    required String status,
    required DateTime createdAt,
  }) = _Invite;
  factory Invite.fromJson(Map<String, dynamic> j) => _$InviteFromJson(j);
}

/// Everything the signed-in user can see. Balances are derived from this.
@freezed
abstract class Ledger with _$Ledger {
  const factory Ledger({
    required Profile me,
    @Default(UserSettings()) UserSettings settings,
    @Default([]) List<Contact> contacts,
    @Default([]) List<Book> books,
    @Default([]) List<Expense> expenses,
    @Default([]) List<Settlement> settlements,
    @Default([]) List<AppNotification> notifications,
    @Default([]) List<Invite> invites,
  }) = _Ledger;
  factory Ledger.fromJson(Map<String, dynamic> j) => _$LedgerFromJson(j);
}
