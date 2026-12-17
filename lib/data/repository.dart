import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';
import 'ops.dart';

class FoundProfile {
  const FoundProfile(this.id, this.name);
  final String id;
  final String name;
}

abstract class LedgerRepository {
  String get userId;

  /// False for on-device mode: no accounts, invitations or notifications.
  bool get isRemote;
  Future<Ledger> load();
  Future<void> run(Op op);
  Stream<void> get changes => const Stream.empty();
  Future<List<FoundProfile>> findProfile(String query) async => const [];
  Future<String?> uploadImage(String bucket, String name, Uint8List bytes) async => null;
  Future<String?> signedUrl(String path) async => null;
}

/// Keeps the ledger on this device only. Also the test double.
class LocalRepository extends LedgerRepository {
  LocalRepository(this._prefs);
  final SharedPreferences? _prefs;
  static const _key = 'local_ledger';
  Ledger? _ledger;

  @override
  String get userId => 'local';
  @override
  bool get isRemote => false;

  @override
  Future<Ledger> load() async {
    final saved = _prefs?.getString(_key);
    return _ledger ??= saved != null
        ? Ledger.fromJson(jsonDecode(saved) as Map<String, dynamic>)
        : const Ledger(me: Profile(id: 'local', displayName: 'You'));
  }

  @override
  Future<void> run(Op op) async {
    _ledger = applyOp(await load(), op, DateTime.now());
    await _prefs?.setString(_key, jsonEncode(_ledger!.toJson()));
  }
}

class SupabaseRepository extends LedgerRepository {
  SupabaseRepository(this._db);
  final SupabaseClient _db;

  @override
  String get userId => _db.auth.currentUser!.id;
  @override
  bool get isRemote => true;

  /// PostgREST caps a response at 1000 rows, so page until short.
  Future<List<Map<String, dynamic>>> _all(String table, {String select = '*', String order = 'created_at'}) async {
    const page = 1000;
    final out = <Map<String, dynamic>>[];
    while (true) {
      final rows = await _db.from(table).select(select).order(order).order('id').range(out.length, out.length + page - 1);
      out.addAll(rows);
      if (rows.length < page) return out;
    }
  }

  @override
  Future<Ledger> load() async {
    final me = userId;
    final r = await Future.wait<Object?>([
      _db.from('profiles').select().eq('id', me).single(),
      _db.from('user_settings').select().eq('user_id', me).maybeSingle(),
      _all('contacts'),
      _all('expenses', select: '*, expense_participants(*)'),
      _all('settlements'),
      _db.from('notifications').select().order('created_at', ascending: false).limit(100),
      _all('contact_invitations'),
      _all('books', select: '*, book_members(*)'),
    ]).timeout(const Duration(seconds: 20));
    return Ledger.fromJson({
      'me': r[0],
      'settings': r[1] ?? <String, dynamic>{},
      'contacts': r[2],
      'expenses': r[3],
      'settlements': r[4],
      'notifications': r[5],
      'invites': r[6],
      'books': r[7],
    });
  }

  @override
  Future<void> run(Op op) async {
    final p = op.params;
    if (op.name == 'delete_account') {
      // Avatar URLs are public, so remove the files while we are still signed in.
      final avatars = _db.storage.from('avatars');
      final files = await avatars.list(path: userId);
      if (files.isNotEmpty) await avatars.remove([for (final f in files) '$userId/${f.name}']);
    }
    final Future<Object?> call = switch (op.name) {
      'add_contact' => _db.from('contacts').upsert(p, ignoreDuplicates: true),
      'update_contact' => _db.from('contacts').update({...p}..remove('id')).eq('id', p['id'] as String),
      'mark_read' => _db.from('notifications').update({'read_at': DateTime.now().toUtc().toIso8601String()}).isFilter('read_at', null),
      'update_profile' => _db.from('profiles').update(p).eq('id', userId),
      'update_settings' => _db.from('user_settings').upsert({...p, 'user_id': userId}),
      _ => _db.rpc(op.name, params: p),
    };
    await call.timeout(const Duration(seconds: 20));
  }

  @override
  Stream<void> get changes {
    late final StreamController<void> out;
    RealtimeChannel? channel;
    out = StreamController<void>(
      onListen: () => channel = _db
          .channel('ledger')
          .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', callback: (_) => out.add(null))
          .subscribe(),
      onCancel: () async {
        if (channel != null) await _db.removeChannel(channel!);
      },
    );
    return out.stream;
  }

  @override
  Future<List<FoundProfile>> findProfile(String query) async {
    final rows = await _db.rpc('find_profile', params: {'p_query': query}) as List;
    return [for (final r in rows) FoundProfile(r['id'] as String, r['display_name'] as String)];
  }

  /// Returns the public URL for avatars and the storage path for receipts.
  @override
  Future<String?> uploadImage(String bucket, String name, Uint8List bytes) async {
    final ext = name.split('.').last.toLowerCase();
    final type = ext == 'png' ? 'image/png' : ext == 'webp' ? 'image/webp' : 'image/jpeg';
    final path = '$userId/$name';
    await _db.storage.from(bucket).uploadBinary(path, bytes, fileOptions: FileOptions(contentType: type));
    return bucket == 'avatars' ? _db.storage.from(bucket).getPublicUrl(path) : path;
  }

  @override
  Future<String?> signedUrl(String path) => _db.storage.from('receipts').createSignedUrl(path, 300);
}
