import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/theme.dart';
import 'data/providers.dart';
import 'data/repository.dart';
import 'features/auth/auth_screen.dart';

const _url = String.fromEnvironment('SUPABASE_URL');
const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  Widget scoped(LedgerRepository repo) => ProviderScope(
        key: ValueKey(repo.userId), // a different user starts from a clean slate
        overrides: [prefsProvider.overrideWithValue(prefs), repositoryProvider.overrideWithValue(repo)],
        child: const KhaataApp(),
      );

  // Without a backend the app is a private, on-device ledger.
  if (_url.isEmpty) return runApp(scoped(LocalRepository(prefs)));

  await Supabase.initialize(url: _url, publishableKey: _anonKey);
  runApp(AuthGate(prefs: prefs, signedIn: scoped));
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.prefs, required this.signedIn});
  final SharedPreferences prefs;
  final Widget Function(LedgerRepository) signedIn;
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final db = Supabase.instance.client;
  late final StreamSubscription<AuthState> sub;
  late String? user = db.auth.currentUser?.id;
  bool recovering = false;

  @override
  void initState() {
    super.initState();
    sub = db.auth.onAuthStateChange.listen((s) {
      if (s.event == AuthChangeEvent.signedOut && user != null) {
        // Do not leave one person's cached ledger for the next.
        widget.prefs.remove('cache_$user');
        widget.prefs.remove('outbox_$user');
      }
      setState(() {
        user = s.session?.user.id;
        if (s.event == AuthChangeEvent.passwordRecovery) recovering = true;
      });
    }, onError: (_) {});
  }

  @override
  void dispose() {
    sub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (user != null && !recovering) return widget.signedIn(SupabaseRepository(db));
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: AuthScreen(key: ValueKey(recovering), recovering: recovering, onRecovered: () => setState(() => recovering = false)),
    );
  }
}
