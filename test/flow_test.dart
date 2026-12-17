import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khaata/app.dart';
import 'package:khaata/core/nav_bar.dart';
import 'package:khaata/data/models.dart';
import 'package:khaata/data/ops.dart';
import 'package:khaata/data/providers.dart';
import 'package:khaata/data/repository.dart';
import 'package:khaata/domain/qr_code.dart';
import 'package:khaata/features/khaata/qr.dart';
import 'package:khaata/features/expenses/expense_form.dart';
import 'package:khaata/services/updates.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('release versions compare by number', () {
    expect(isNewer('v1.10.0', '1.9.3'), true);
    expect(isNewer('1.0.0', '1.0.0+4'), false);
    expect(isNewer('v0.9.0', '1.0.0'), false);
  });

  testWidgets('a khaata keeps its own people and balance', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final repo = LocalRepository(null);
    await repo.run(Op.addContact(const Contact(id: 'a', name: 'Ahmed')));
    await tester.pumpWidget(ProviderScope(
      overrides: [prefsProvider.overrideWithValue(await SharedPreferences.getInstance()), repositoryProvider.overrideWithValue(repo)],
      child: const KhaataApp(fetchFont: false),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(LiquidNavBar), matching: find.text('Khaata')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New khaata'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Murree Trip');
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Ahmed'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Murree Trip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add expense here'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Amount (PKR)'), '1000');
    final scrollable = find.descendant(of: find.byType(ExpenseForm), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.widgetWithText(FilledButton, 'Confirm'), 300, scrollable: scrollable);
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    final ledger = await repo.load();
    expect(ledger.expenses.single.bookId, ledger.books.single.id);
    expect(find.text('You are owed Rs. 500'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a joined member records a bill someone else paid', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    // I am Ahmed, in Ali's khaata together with Bilal, who is not in my contacts.
    const ledger = Ledger(
      me: Profile(id: 'me', displayName: 'Ahmed'),
      contacts: [Contact(id: 'mine-ali', name: 'Ali', linkedUserId: 'ali')],
      books: [
        Book(id: 'b', ownerId: 'ali', ownerName: 'Ali', name: 'Trip', members: [
          BookMember(contactId: 'ali-ahmed', userId: 'me', name: 'Ahmed'),
          BookMember(contactId: 'ali-bilal', name: 'Bilal'),
        ]),
      ],
    );
    SharedPreferences.setMockInitialValues({'local_ledger': jsonEncode(ledger.toJson())});
    final prefs = await SharedPreferences.getInstance();
    final repo = LocalRepository(prefs);
    await tester.pumpWidget(ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs), repositoryProvider.overrideWithValue(repo)],
      child: const KhaataApp(fetchFont: false),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(LiquidNavBar), matching: find.text('Khaata')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add expense here'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Amount (PKR)'), '900');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Bilal'));
    final scrollable = find.descendant(of: find.byType(ExpenseForm), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.widgetWithText(FilledButton, 'Confirm'), 300, scrollable: scrollable);
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();

    var saved = await repo.load();
    final e = saved.expenses.single;
    expect(e.participants.map((p) => p.contactId), ['ali-ahmed', null, 'ali-bilal']);
    expect(e.participants.singleWhere((p) => p.isPayer).name, 'Bilal');
    expect(find.text('You owe Rs. 300'), findsOneWidget);

    // Settle with Bilal, known to me only through this khaata.
    await tester.tap(find.text('Bilal').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record payment'));
    await tester.pumpAndSettle();
    saved = await repo.load();
    expect(saved.settlements.single.toName, 'Bilal');
    expect(find.text('You are square here'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('only well-formed Khaata codes are accepted', () {
    final p = parseQr(personQr('Sana & Ali', 'AB12')) as PersonCode;
    expect((p.name, p.code), ('Sana & Ali', 'AB12'));
    final j = parseQr(joinQr('00000000-0000-0000-0000-000000000001', 'secret', 'Trip')) as JoinCode;
    expect((j.token, j.name), ('secret', 'Trip'));
    for (final bad in ['https://x.test', 'khaata:person', 'khaata:join?book=1&token=a&name=T', 'khaata:person?name=%FF', 'khaata:person?name=${'a' * 61}']) {
      expect(parseQr(bad), isNull, reason: bad);
    }
  });

  testWidgets('scanning a friend adds them to the khaata', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final repo = LocalRepository(null);
    await repo.run(Op.saveBook(const Book(id: 'b', ownerId: 'local', name: 'Flat')));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        prefsProvider.overrideWithValue(await SharedPreferences.getInstance()),
        repositoryProvider.overrideWithValue(repo),
        qrScanProvider.overrideWithValue((_) async => personQr('Sana', '')),
      ],
      child: const KhaataApp(fetchFont: false),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(LiquidNavBar), matching: find.text('Khaata')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add by QR'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan their QR'));
    await tester.pumpAndSettle();
    final l = await repo.load();
    expect(l.contacts.single.name, 'Sana');
    expect(l.books.single.members.single.contactId, l.contacts.single.id);
    expect(tester.takeException(), isNull);
  });

  testWidgets('record a dinner for five and see who owes what', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = LocalRepository(null);
    const names = ['Ahmed', 'Usman', 'Hamza', 'Bilal'];
    for (final n in names) {
      await repo.run(Op.addContact(Contact(id: n, name: n)));
    }

    await tester.pumpWidget(ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs), repositoryProvider.overrideWithValue(repo)],
      child: const KhaataApp(fetchFont: false),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Your ledger is empty'), findsOneWidget);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Amount (PKR)'), '5000');
    await tester.enterText(find.widgetWithText(TextField, 'What was it for?'), 'Dinner');
    await tester.ensureVisible(find.text('Choose people'));
    await tester.tap(find.text('Choose people'));
    await tester.pumpAndSettle();
    for (final n in names) {
      await tester.tap(find.widgetWithText(CheckboxListTile, n));
      await tester.pump();
    }
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    final scrollable = find.descendant(of: find.byType(ExpenseForm), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Confirm'), 300, scrollable: scrollable);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    final saved = (await repo.load()).expenses.single;
    expect(saved.participants.map((p) => p.shareMinor), List.filled(5, 100000));
    expect(find.text('Overall, you are owed'), findsOneWidget);
    expect(find.text('Rs. 4,000'), findsWidgets);

    for (final tab in ['Khaata', 'Activity', 'Profile', 'Home']) {
      await tester.tap(find.descendant(of: find.byType(LiquidNavBar), matching: find.text(tab)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
    await tester.scrollUntilVisible(find.text('Insights'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Insights'));
    await tester.pumpAndSettle();
    expect(find.text('Your share this month'), findsOneWidget);
  });
}
