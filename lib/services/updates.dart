import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

/// "owner/name", set with --dart-define=GITHUB_REPO=...
const githubRepo = String.fromEnvironment('GITHUB_REPO');

/// "github" (APK releases) or "play" (Google Play handles updates).
const distribution = String.fromEnvironment('DISTRIBUTION', defaultValue: 'github');

class Release {
  Release(this.version, this.notes, this.page, this.apk);
  final String version, notes;
  final Uri page;
  final Uri? apk;
}

/// Compares "1.2.3" style versions; a leading v and build/pre-release suffixes are ignored.
bool isNewer(String candidate, String current) {
  List<int> parts(String v) =>
      v.replaceFirst('v', '').split(RegExp(r'[-+]')).first.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final a = parts(candidate), b = parts(current);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// Returns the latest release if it is newer than this install, else null.
Future<Release?> checkForUpdate() async {
  if (githubRepo.isEmpty) throw const FormatException('Update checks are not set up in this build.');
  final res = await http.get(
    Uri.https('api.github.com', '/repos/$githubRepo/releases/latest'),
    headers: {'Accept': 'application/vnd.github+json'},
  ).timeout(const Duration(seconds: 15));
  if (res.statusCode != 200) throw const FormatException('Could not reach the release server.');
  final j = jsonDecode(res.body) as Map<String, dynamic>;
  final version = j['tag_name'] as String;
  if (!isNewer(version, (await PackageInfo.fromPlatform()).version)) return null;
  final apk = (j['assets'] as List).cast<Map<String, dynamic>>().where((a) => (a['name'] as String).endsWith('.apk')).firstOrNull;
  return Release(
    version,
    j['body'] as String? ?? '',
    Uri.parse(j['html_url'] as String),
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android && apk != null
        ? Uri.parse(apk['browser_download_url'] as String)
        : null,
  );
}
