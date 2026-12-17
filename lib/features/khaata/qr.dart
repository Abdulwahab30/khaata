import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/ops.dart';
import '../../data/providers.dart';
import '../../domain/qr_code.dart';

/// Opens the camera and returns the first Khaata code seen. A provider so tests can stand in for the camera.
final qrScanProvider = Provider<Future<String?> Function(BuildContext)>((_) => (context) {
      var done = false;
      return Navigator.of(context, rootNavigator: true).push<String>(MaterialPageRoute(
        builder: (c) => Scaffold(
          appBar: AppBar(title: const Text('Scan a Khaata code')),
          body: MobileScanner(onDetect: (capture) {
            final v = capture.barcodes.firstOrNull?.rawValue;
            if (!done && v != null && v.startsWith('khaata:')) {
              done = true;
              Navigator.pop(c, v);
            }
          }),
        ),
      ));
    });

/// Scans a friend's code and returns their contact id, adding them if needed.
/// Online, an account code also sends them an invitation so they can join in.
Future<String?> addByQr(BuildContext context, WidgetRef ref) async {
  final scanned = await ref.read(qrScanProvider)(context);
  if (scanned == null || !context.mounted) return null;
  final code = parseQr(scanned);
  if (code is! PersonCode) {
    toast(context, 'Ask them to show "My QR code" from their Profile');
    return null;
  }
  final repo = ref.read(repositoryProvider);
  var name = code.name;
  String? userId;
  if (repo.isRemote && code.code != null) {
    try {
      final found = (await repo.findProfile(code.code!)).firstOrNull;
      // The server's name is the real one; the QR's is only what it claims.
      userId = found?.id;
      name = found?.name ?? name;
    } catch (e) {
      if (context.mounted) toast(context, friendlyError(e));
      return null;
    }
    if (!context.mounted) return null;
  }

  final contacts = ref.read(dataProvider).contacts;
  final connected = userId == null ? null : contacts.where((c) => c.linkedUserId == userId).firstOrNull;
  if (connected != null) return connected.id;

  var contact = contacts
      .where((c) => c.linkedUserId == null && c.archivedAt == null && c.name.toLowerCase() == name.toLowerCase())
      .firstOrNull;
  if (contact != null) {
    final same = await confirmDialog(context, 'Is this the same $name?',
        'You already have "${contact.name}" in your Khaata.', 'Yes, same person');
    if (!context.mounted) return null;
    if (!same) contact = null;
  }
  if (contact == null) {
    contact = Contact(id: const Uuid().v4(), name: name, color: contacts.length % 8);
    if (!await send(context, ref, Op.addContact(contact)) || !context.mounted) return null;
  }
  if (userId != null) {
    final invited = await send(context, ref, Op('send_invite', {'p_to': userId, 'p_contact': contact.id}));
    if (invited && context.mounted) toast(context, '$name has been invited');
  }
  return contact.id;
}

/// The owner's two ways to get someone into a khaata.
Future<void> addToBookSheet(BuildContext context, WidgetRef ref, Book book) async {
  final remote = ref.read(repositoryProvider).isRemote;
  final choice = await sheet<String>(
    context,
    Builder(
      builder: (c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Add people to ${book.name}', style: c.text.titleLarge),
        const SizedBox(height: Gap.s),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.qr_code_scanner),
          title: const Text('Scan their QR'),
          subtitle: const Text('They show "My QR code" from their Profile.'),
          onTap: () => Navigator.pop(c, 'scan'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          enabled: remote,
          leading: const Icon(Icons.qr_code_2),
          title: const Text('Show this khaata\'s QR'),
          subtitle: Text(remote ? 'They scan it and join straight away.' : 'Needs an account and sync, which are not set up yet.'),
          onTap: () => Navigator.pop(c, 'show'),
        ),
      ]),
    ),
  );
  if (!context.mounted || choice == null) return;
  if (choice == 'show') {
    await context.push('/book/${book.id}/qr');
    return;
  }
  final added = await addByQr(context, ref);
  if (added == null || !context.mounted) return;
  if (book.members.any((m) => m.contactId == added)) return toast(context, 'They are already in ${book.name}');
  final c = ref.read(dataProvider).contacts.firstWhere((c) => c.id == added);
  final next = book.copyWith(members: [...book.members, BookMember(contactId: c.id, userId: c.linkedUserId, name: c.name)]);
  if (await send(context, ref, Op.saveBook(next)) && context.mounted) toast(context, '${c.name} added to ${book.name}');
}

/// Scans a khaata's code and joins it.
Future<void> joinByQr(BuildContext context, WidgetRef ref) async {
  final scanned = await ref.read(qrScanProvider)(context);
  if (scanned == null || !context.mounted) return;
  final code = parseQr(scanned);
  if (code is! JoinCode) return toast(context, 'That is not a khaata invitation code');
  final ok = await confirmDialog(context, 'Join "${code.name}"?',
      'Everyone in it will see your name, and you will see its entries.', 'Join');
  if (!ok || !context.mounted) return;
  if (await send(context, ref, Op('join_book', {'p_book': code.bookId, 'p_token': code.token})) && context.mounted) {
    await context.push('/book/${code.bookId}');
  }
}

/// A full page with one code on it.
class _QrPage extends StatelessWidget {
  const _QrPage({required this.title, required this.data, required this.heading, required this.hint, this.copy});
  final String title, data, heading, hint;
  final String? copy;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: PageBody(bottom: Gap.xl, children: [
          Center(
            child: Container(
              color: Colors.white, // QR needs a light quiet zone in dark mode too
              padding: const EdgeInsets.all(Gap.l),
              child: QrImageView(data: data, size: 220),
            ),
          ),
          const SizedBox(height: Gap.l),
          Text(heading, style: context.text.headlineSmall, textAlign: TextAlign.center),
          if (copy != null)
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: copy!));
                toast(context, 'Code copied');
              },
              icon: const Icon(Icons.copy),
              label: Text('Copy code $copy'),
            ),
          const SizedBox(height: Gap.s),
          Text(hint, style: context.text.bodySmall, textAlign: TextAlign.center),
        ]),
      );
}

class QrScreen extends ConsumerWidget {
  const QrScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(dataProvider).me;
    // On-device mode starts as "You", which would be useless on a friend's phone.
    if (!ref.watch(repositoryProvider).isRemote && me.displayName == 'You') {
      return Scaffold(
        appBar: AppBar(title: const Text('My QR code')),
        body: const EmptyState(icon: Icons.badge_outlined, title: 'Add your name first',
            message: 'Edit your profile so friends see who they are adding.'),
      );
    }
    return _QrPage(
      title: 'My QR code',
      data: personQr(me.displayName, me.khaataCode),
      heading: me.displayName,
      hint: 'A friend scans this to add you to their Khaata.',
      copy: me.khaataCode.isEmpty ? null : me.khaataCode,
    );
  }
}

class BookQrScreen extends ConsumerWidget {
  const BookQrScreen(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(dataProvider);
    final book = l.books.where((b) => b.id == id && b.ownerId == l.me.id).firstOrNull;
    if (book == null || book.joinToken.isEmpty) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(icon: Icons.qr_code_2, title: 'No code yet', message: 'It appears once this khaata has synced.'),
      );
    }
    return _QrPage(
      title: 'Join this khaata',
      data: joinQr(book.id, book.joinToken, book.name),
      heading: book.name,
      hint: 'Anyone who scans this can join and see its entries. Removing a member makes a new code.',
    );
  }
}
