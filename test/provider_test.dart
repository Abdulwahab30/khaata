import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show ClientException;
import 'package:khaata/data/models.dart';
import 'package:khaata/data/ops.dart';
import 'package:khaata/data/providers.dart';
import 'package:khaata/data/repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Flaky extends LocalRepository {
  Flaky() : super(null);
  bool down = false;
  int sent = 0;
  @override
  Future<Ledger> load() => down ? throw ClientException('offline') : super.load();
  @override
  Future<void> run(Op op) async {
    if (down) throw ClientException('offline');
    sent++;
    await super.run(op);
  }
}

void main() {
  test('a change made offline is queued, shown, then sent once', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = Flaky();
    final c = ProviderContainer(overrides: [
      repositoryProvider.overrideWithValue(repo),
      prefsProvider.overrideWithValue(await SharedPreferences.getInstance()),
    ]);
    addTearDown(c.dispose);
    await c.read(ledgerProvider.future);
    final ledger = c.read(ledgerProvider.notifier);

    repo.down = true;
    await ledger.run(Op.addContact(const Contact(id: 'a', name: 'Ahmed')));
    var s = c.read(ledgerProvider).requireValue;
    expect(s.pendingSync, 1);
    expect(s.offline, true);
    expect(s.ledger.contacts.single.name, 'Ahmed');

    repo.down = false;
    await ledger.refresh();
    await ledger.refresh();
    s = c.read(ledgerProvider).requireValue;
    expect(s.pendingSync, 0);
    expect(repo.sent, 1);
    expect(s.ledger.contacts, hasLength(1));
  });
}
