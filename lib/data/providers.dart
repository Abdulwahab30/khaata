import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' show ClientException;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../domain/balance.dart';
import 'models.dart';
import 'ops.dart';
import 'repository.dart';

final prefsProvider = Provider<SharedPreferences>((_) => throw UnimplementedError());
final repositoryProvider = Provider<LedgerRepository>((_) => throw UnimplementedError());
final connectivityProvider = StreamProvider<bool>((_) =>
    Connectivity().onConnectivityChanged.map((r) => !r.contains(ConnectivityResult.none)));

bool isNetworkError(Object e) =>
    e is ClientException || e is TimeoutException || '$e'.contains('SocketException');

/// Turns a server error into something a person can act on.
String friendlyError(Object e) {
  if (isNetworkError(e)) return 'No connection. Check your internet and try again.';
  final m = e is PostgrestException ? e.message : '$e';
  const known = {
    'version_conflict': 'This expense changed on another device. Reopen it and try again.',
    'expense_deleted': 'This expense has already been deleted.',
    'shares_do_not_match_total': 'The shares do not add up to the total.',
    'bad_code': 'This khaata code is no longer valid. Ask for a new one.',
    'not_in_book': 'Someone in this expense is not a member of that Khaata.',
    'unknown_contact': 'One of these people is no longer in your Khaata.',
    'rate_limited': 'Too many requests. Wait a minute and try again.',
    'already_connected': 'You are already connected with this person.',
    'already_resolved': 'This payment has already been answered.',
    'not_allowed': 'You do not have permission to change this.',
  };
  for (final k in known.entries) {
    if (m.contains(k.key)) return k.value;
  }
  return m;
}

class LedgerState {
  const LedgerState(this.ledger, {this.pendingSync = 0, this.offline = false, this.syncError});
  final Ledger ledger;
  final int pendingSync;
  final bool offline;
  final String? syncError;
}

/// Server snapshot (cached) plus the offline outbox laid on top of it.
class LedgerNotifier extends AsyncNotifier<LedgerState> {
  late LedgerRepository _repo;
  late SharedPreferences _prefs;
  Ledger? _server;
  String? _syncError;
  Future<void>? _refreshing;

  String get _cacheKey => 'cache_${_repo.userId}';
  String get _outboxKey => 'outbox_${_repo.userId}';

  List<Op> get _outbox => [
        for (final s in _prefs.getStringList(_outboxKey) ?? const <String>[])
          Op.fromJson(jsonDecode(s) as Map<String, dynamic>)
      ];
  Future<void> _saveOutbox(List<Op> ops) =>
      _prefs.setStringList(_outboxKey, [for (final o in ops) jsonEncode(o.toJson())]);

  @override
  Future<LedgerState> build() async {
    _repo = ref.watch(repositoryProvider);
    _prefs = ref.watch(prefsProvider);
    _server = null;
    _syncError = null;
    if (_repo.isRemote) {
      Timer? debounce;
      final sub = _repo.changes.listen((_) {
        debounce?.cancel();
        debounce = Timer(const Duration(milliseconds: 400), refresh);
      });
      ref.onDispose(() {
        debounce?.cancel();
        sub.cancel();
      });
      ref.listen(connectivityProvider, (_, next) {
        if (next.value == true) refresh();
      });
    }
    return _load();
  }

  Future<LedgerState> _load() async {
    try {
      await _flush();
      _server = await _repo.load();
      if (_repo.isRemote) await _prefs.setString(_cacheKey, jsonEncode(_server!.toJson()));
      return _view(offline: false);
    } catch (e) {
      final cached = _prefs.getString(_cacheKey);
      if (cached == null || !isNetworkError(e)) rethrow;
      _server ??= Ledger.fromJson(jsonDecode(cached) as Map<String, dynamic>);
      return _view(offline: true);
    }
  }

  LedgerState _view({required bool offline}) {
    final queued = _outbox;
    var l = _server!;
    for (final op in queued) {
      l = applyOp(l, op, DateTime.now());
    }
    return LedgerState(l, pendingSync: queued.length, offline: offline, syncError: _syncError);
  }

  Future<void>? _flushing;

  /// Only one flush at a time: two would each drop the head of the queue.
  Future<void> _flush() => _flushing ??= _send().whenComplete(() => _flushing = null);

  /// Sends queued changes in order. Stops when offline; drops what the server rejects.
  Future<void> _send() async {
    while (_outbox.isNotEmpty) {
      final op = _outbox.first;
      try {
        await _repo.run(op);
      } catch (e) {
        if (e is! PostgrestException) rethrow;
        _syncError = 'A change made offline was rejected: ${friendlyError(e)}';
      }
      await _saveOutbox(_outbox.sublist(1));
    }
  }

  Future<void> refresh() => _refreshing ??= () async {
        try {
          final next = await _load();
          state = AsyncData(next);
        } catch (e, s) {
          if (!state.hasValue) state = AsyncError(e, s);
        }
      }()
          .whenComplete(() => _refreshing = null);

  Future<void> run(Op op) async {
    // Keep order: never jump ahead of changes still waiting to be sent.
    final waiting = _outbox;
    if (waiting.isNotEmpty && op.queueable) {
      await _saveOutbox([...waiting, op]);
    } else {
      try {
        await _repo.run(op);
      } catch (e) {
        if (!isNetworkError(e) || !op.queueable || _server == null) rethrow;
        await _saveOutbox([..._outbox, op]);
        state = AsyncData(_view(offline: true));
        return;
      }
    }
    await _refreshing;
    await refresh();
  }
}

final ledgerProvider = AsyncNotifierProvider<LedgerNotifier, LedgerState>(LedgerNotifier.new, retry: (_, _) => null);

/// Screens below the shell are only built once the ledger has loaded.
final dataProvider = Provider<Ledger>((ref) => ref.watch(ledgerProvider).requireValue.ledger);
final balancesProvider = Provider<Balances>((ref) => computeBalances(ref.watch(dataProvider)));
