import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/nav_bar.dart';
import 'core/theme.dart';
import 'core/widgets.dart';
import 'data/providers.dart';
import 'features/activity/activity_screens.dart';
import 'features/expenses/detail_screens.dart';
import 'features/expenses/expense_form.dart';
import 'features/home/home_screen.dart';
import 'features/insights/insights_screen.dart';
import 'features/khaata/book_screens.dart';
import 'features/khaata/khaata_screens.dart';
import 'features/khaata/person_sheets.dart';
import 'features/khaata/qr.dart';
import 'features/profile/profile_screens.dart';
import 'services/auto_backup.dart';
import 'services/push.dart';

GoRouter buildRouter() {
  GoRoute page(String path, Widget Function(GoRouterState) build) =>
      GoRoute(path: path, builder: (_, s) => Loaded(child: build(s)));
  return GoRouter(
    errorBuilder: (_, _) => const Loaded(child: HomeScreen()), // e.g. the auth deep link
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => Loaded(child: Shell(shell)),
        branches: [
          for (final (path, screen) in const [
            ('/', HomeScreen()),
            ('/khaata', KhaataScreen()),
            ('/activity', ActivityScreen()),
            ('/profile', ProfileScreen()),
          ])
            StatefulShellBranch(routes: [GoRoute(path: path, builder: (_, _) => screen)]),
        ],
      ),
      page('/expense/new', (s) => ExpenseForm(
          expenseId: s.uri.queryParameters['id'], personId: s.uri.queryParameters['person'], bookId: s.uri.queryParameters['book'])),
      page('/book/:id', (s) => BookScreen(s.pathParameters['id']!)),
      page('/book/:id/qr', (s) => BookQrScreen(s.pathParameters['id']!)),
      page('/expense/:id', (s) => ExpenseDetail(s.pathParameters['id']!)),
      page('/settlement/:id', (s) => SettlementDetail(s.pathParameters['id']!)),
      page('/person/:id', (s) => PersonScreen(s.pathParameters['id']!)),
      page('/connect', (s) => ConnectScreen(contactId: s.uri.queryParameters['contact'])),
      page('/notifications', (_) => const NotificationsScreen()),
      page('/invites', (_) => const InvitesScreen()),
      page('/insights', (_) => const InsightsScreen()),
      page('/backup', (_) => const BackupScreen()),
      page('/about', (_) => const AboutScreen()),
      page('/qr', (_) => const QrScreen()),
    ],
  );
}

/// Screens read the ledger synchronously, so wait for it here. This also makes
/// deep links safe.
class Loaded extends ConsumerWidget {
  const Loaded({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(ledgerProvider);
    if (state.hasValue) return child;
    return Scaffold(
      body: state.hasError
          ? Center(
              child: EmptyState(
                icon: Icons.cloud_off_outlined,
                title: 'Could not load your ledger',
                message: friendlyError(state.error!),
                action: 'Try again',
                onAction: () => ref.invalidate(ledgerProvider),
              ),
            )
          : const Center(child: CircularProgressIndicator()),
    );
  }
}

class Shell extends ConsumerWidget {
  const Shell(this.shell, {super.key});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(ledgerProvider).requireValue;
    final banner = s.syncError ??
        (s.pendingSync > 0
            ? '${s.pendingSync} change${s.pendingSync == 1 ? '' : 's'} waiting to sync'
            : s.offline
                ? 'Offline. Showing saved data.'
                : null);
    return Scaffold(
      extendBody: true,
      body: shell,
      floatingActionButton: shell.currentIndex == 3
          ? null
          : FloatingActionButton(tooltip: 'Add expense', onPressed: () => context.push('/expense/new'), child: const Icon(Icons.add)),
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
        if (banner != null)
          Material(
            color: context.t.muted,
            child: InkWell(
              onTap: () => ref.read(ledgerProvider.notifier).refresh(),
              child: Padding(
                padding: const EdgeInsets.all(Gap.s),
                child: Center(child: Text(banner, style: context.text.bodySmall!.copyWith(color: context.t.ink))),
              ),
            ),
          ),
        LiquidNavBar(
          index: shell.currentIndex,
          onTap: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
          items: const [
            (Icons.home_outlined, Icons.home, 'Home'),
            (Icons.menu_book_outlined, Icons.menu_book, 'Khaata'),
            (Icons.history, Icons.history, 'Activity'),
            (Icons.person_outline, Icons.person, 'Profile'),
          ],
        ),
      ]),
    );
  }
}

class KhaataApp extends ConsumerStatefulWidget {
  const KhaataApp({super.key, this.fetchFont = true});
  final bool fetchFont;
  @override
  ConsumerState<KhaataApp> createState() => _KhaataAppState();
}

class _KhaataAppState extends ConsumerState<KhaataApp> {
  late final router = buildRouter();

  @override
  void initState() {
    super.initState();
    unawaited(startPush(ref.read(repositoryProvider), router.push));
    ref.listenManual(ledgerProvider, (previous, next) {
      // Once per launch, when the ledger first arrives.
      if (previous?.hasValue != true && next.hasValue) {
        unawaited(autoBackup(ref.read(prefsProvider), ref.read(repositoryProvider).userId, next.requireValue.ledger));
      }
    });
  }

  @override
  void dispose() {
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        title: 'Khaata',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light, fetchFont: widget.fetchFont),
        darkTheme: buildTheme(Brightness.dark, fetchFont: widget.fetchFont),
        themeMode: ref.watch(themeModeProvider),
        routerConfig: router,
      );
}
