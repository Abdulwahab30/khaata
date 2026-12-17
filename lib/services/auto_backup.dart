import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models.dart';
import '../domain/backup.dart';

const autoBackupKey = 'auto_backup';

Future<File> _file(String userId) async =>
    File('${(await getApplicationDocumentsDirectory()).path}/khaata-auto-$userId.json');

/// Writes at most one backup a day when switched on. Never blocks the app.
Future<void> autoBackup(SharedPreferences prefs, String userId, Ledger ledger) async {
  if (kIsWeb || !(prefs.getBool(autoBackupKey) ?? false)) return;
  final last = DateTime.tryParse(prefs.getString('last_auto_backup_$userId') ?? '');
  final now = DateTime.now();
  if (last != null && now.difference(last) < const Duration(days: 1)) return;
  // An empty ledger (fresh install) must not replace a useful backup.
  if (ledger.expenses.isEmpty && ledger.contacts.isEmpty) return;
  try {
    await (await _file(userId)).writeAsString(exportJson(ledger, now), flush: true);
    await prefs.setString('last_auto_backup_$userId', now.toIso8601String());
  } catch (e) {
    debugPrint('Automatic backup failed: $e');
  }
}

Future<String?> readAutoBackup(String userId) async {
  final f = await _file(userId);
  return await f.exists() ? f.readAsString() : null;
}
