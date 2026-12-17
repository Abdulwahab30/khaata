import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:url_launcher/url_launcher.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../data/ops.dart';
import '../../data/providers.dart';
import '../../domain/backup.dart';
import '../../domain/split.dart';
import '../../services/auto_backup.dart';
import '../../services/updates.dart';

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.values.asNameMap()[ref.watch(prefsProvider).getString('theme')] ?? ThemeMode.system;
  void set(ThemeMode m) {
    state = m;
    ref.read(prefsProvider).setString('theme', m.name);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _editProfile(BuildContext context, WidgetRef ref) async {
    final me = ref.read(dataProvider).me;
    var name = me.displayName;
    var phone = me.phone ?? '';
    await sheet(
      context,
      Consumer(
        builder: (c, ref, _) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Edit profile', style: c.text.titleLarge),
          const SizedBox(height: Gap.m),
          if (ref.watch(repositoryProvider).isRemote)
            TextButton.icon(
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Change photo'),
              onPressed: () async {
                final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 512, imageQuality: 80);
                if (f == null) return;
                try {
                  // A new name each time, so cached copies of the old photo are not reused.
                  final url = await ref.read(repositoryProvider).uploadImage(
                      'avatars', '${DateTime.now().millisecondsSinceEpoch}.${f.name.split('.').last}', await f.readAsBytes());
                  if (c.mounted) await send(c, ref, Op('update_profile', {'avatar_url': url}));
                } catch (e) {
                  if (c.mounted) toast(c, friendlyError(e));
                }
              },
            ),
          TextFormField(initialValue: name, maxLength: 60, onChanged: (v) => name = v,
              decoration: const InputDecoration(labelText: 'Display name')),
          TextFormField(initialValue: phone, keyboardType: TextInputType.phone, onChanged: (v) => phone = v,
              decoration: const InputDecoration(labelText: 'Phone (optional, lets friends find you)')),
          const SizedBox(height: Gap.m),
          FilledButton(
            onPressed: () async {
              if (name.trim().isEmpty) return toast(c, 'Enter your name');
              final ok = await send(c, ref, Op('update_profile', {'display_name': name.trim(), 'phone': phone.trim().isEmpty ? null : phone.trim()}));
              if (ok && c.mounted) Navigator.pop(c);
            },
            child: const Text('Save'),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(dataProvider);
    final remote = ref.watch(repositoryProvider).isRemote;
    final mode = ref.watch(themeModeProvider);
    final s = l.settings;
    void save(UserSettings next) => send(context, ref, Op('update_settings', next.toJson()));

    Widget link(IconData icon, String title, String route) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(title),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push(route),
        );
    Widget choice<T>(String label, T value, Map<T, String> options, ValueChanged<T> onChanged) => Padding(
          padding: const EdgeInsets.symmetric(vertical: Gap.xs),
          child: SelectField<T>(label: label, value: value, options: options, onChanged: onChanged),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: PageBody(children: [
        Row(children: [
          Avatar(l.me.displayName, url: l.me.avatarUrl, size: 60),
          const SizedBox(width: Gap.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.me.displayName, style: context.text.titleLarge),
              Text(remote ? 'Khaata code ${l.me.khaataCode}' : 'On this device only', style: context.text.bodySmall),
            ]),
          ),
          IconButton(tooltip: 'Edit profile', onPressed: () => _editProfile(context, ref), icon: const Icon(Icons.edit_outlined)),
        ]),
        const SectionTitle('Connect'),
        link(Icons.qr_code, 'My QR code', '/qr'),
        if (remote) link(Icons.mail_outline, 'Invitations', '/invites'),
        const SectionTitle('Preferences'),
        choice('Currency', s.currency, currencyNames, (v) => save(s.copyWith(currency: v))),
        choice('Default split', s.defaultSplit, const {
          SplitMethod.equal: 'Equal', SplitMethod.exact: 'Unequal', SplitMethod.percent: 'Percentage', SplitMethod.shares: 'Shares',
        }, (v) => save(s.copyWith(defaultSplit: v))),
        choice('Theme', mode, const {ThemeMode.system: 'Match system', ThemeMode.light: 'Light', ThemeMode.dark: 'Dark'},
            ref.read(themeModeProvider.notifier).set),
        if (remote) ...[
          const SectionTitle('Push notifications'),
          for (final (key, label) in const [('expense', 'Expenses'), ('settlement', 'Payments'), ('invite', 'Invitations')])
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(label),
              value: s.notify[key] ?? true,
              onChanged: (v) => save(s.copyWith(notify: {...s.notify, key: v})),
            ),
        ],
        const SectionTitle('Your data'),
        link(Icons.save_outlined, 'Backup, restore and export', '/backup'),
        link(Icons.info_outline, 'About and updates', '/about'),
        if (remote) ...[
          const SectionTitle('Account'),
          OutlinedButton(onPressed: () => Supabase.instance.client.auth.signOut(), child: const Text('Log out')),
          const SizedBox(height: Gap.s),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: context.t.negative),
            onPressed: () async {
              final ok = await confirmDialog(context, 'Delete your account?',
                  'Your profile and sign-in are erased and cannot be recovered. Shared records stay for the other people, under "Deleted user". Export a backup first if you want one.',
                  'Delete account');
              if (ok && context.mounted && await send(context, ref, const Op('delete_account', {}))) {
                await Supabase.instance.client.auth.signOut();
              }
            },
            child: const Text('Delete account'),
          ),
        ],
      ]),
    );
  }
}

Future<void> shareText(String name, String mime, String content) => SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(utf8.encode(content), mimeType: mime)],
      fileNameOverrides: [name],
    ));

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});
  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  /// [read] returns the backup text, or null if the user cancelled.
  Future<void> _restore(Future<String?> Function() read) async {
    try {
      final source = await read();
      if (source == null || !mounted) return;
      final backup = parseBackup(source);
      if (!mounted) return;
      final plan = planRestore(ref.read(dataProvider), backup);
      final ok = await confirmDialog(
          context,
          'Restore this backup?',
          'Made ${longDate(backup.createdAt)}.\n\n'
              'Contains ${backup.contacts.length} people, ${backup.expenses.length} expenses and ${backup.settlements.length} payments.\n\n'
              '${plan.ops.length} records will be added. ${plan.skipped} are already here or belong to someone else and will be left as they are. Nothing is overwritten.',
          'Restore');
      if (!ok || !mounted) return;
      var done = 0;
      for (final op in plan.ops) {
        if (!mounted || !await send(context, ref, op)) break;
        done++;
      }
      if (mounted) toast(context, 'Restored $done of ${plan.ops.length} records');
    } on FormatException catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, 'That file could not be opened.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = ref.watch(dataProvider);
    final remote = ref.watch(repositoryProvider).isRemote;
    final auto = ref.watch(prefsProvider).getBool(autoBackupKey) ?? false;
    final stamp = DateTime.now().toIso8601String().substring(0, 10);
    final last = DateTime.tryParse(ref.watch(prefsProvider).getString('last_backup') ?? '');

    return Scaffold(
      appBar: AppBar(title: const Text('Backup and export')),
      body: PageBody(bottom: Gap.xl, children: [
        Text(
            remote
                ? 'Your records sync to your account automatically. A backup file is an extra copy you control.'
                : 'This data exists only on this device. Back it up regularly.',
            style: context.text.bodyMedium),
        if (last != null) Text('Last backup ${longDate(last)}', style: context.text.bodySmall),
        const SizedBox(height: Gap.l),
        FilledButton(
          onPressed: () async {
            final prefs = ref.read(prefsProvider);
            await shareText('khaata-backup-$stamp.json', 'application/json', exportJson(l, DateTime.now()));
            await prefs.setString('last_backup', DateTime.now().toIso8601String());
          },
          child: const Text('Create backup (JSON)'),
        ),
        const SizedBox(height: Gap.s),
        OutlinedButton(
          onPressed: () => shareText('khaata-transactions-$stamp.csv', 'text/csv', exportCsv(l)),
          child: const Text('Export transactions (CSV)'),
        ),
        const SizedBox(height: Gap.s),
        OutlinedButton(
          onPressed: () => _restore(() async {
            final file = await FilePicker.pickFile(type: FileType.any);
            return file == null ? null : utf8.decode(await file.readAsBytes());
          }),
          child: const Text('Restore from backup file'),
        ),
        if (!kIsWeb) ...[
          const SizedBox(height: Gap.s),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Automatic daily backup'),
            subtitle: const Text('Kept inside the app. Uninstalling removes it.'),
            value: auto,
            onChanged: (v) async {
              await ref.read(prefsProvider).setBool(autoBackupKey, v);
              if (v) await autoBackup(ref.read(prefsProvider), ref.read(repositoryProvider).userId, l);
              if (mounted) setState(() {});
            },
          ),
          TextButton(
            onPressed: () => _restore(() async {
              final text = await readAutoBackup(ref.read(repositoryProvider).userId);
              if (text == null && context.mounted) toast(context, 'No automatic backup yet');
              return text;
            }),
            child: const Text('Restore latest automatic backup'),
          ),
        ],
        const SizedBox(height: Gap.l),
        Text('Backup files are not encrypted. Keep them somewhere private.', style: context.text.bodySmall),
      ]),
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  Future<void> _check(BuildContext context) async {
    if (distribution == 'play') {
      final id = (await PackageInfo.fromPlatform()).packageName;
      await launchUrl(Uri.https('play.google.com', '/store/apps/details', {'id': id}), mode: LaunchMode.externalApplication);
      return;
    }
    try {
      final r = await checkForUpdate();
      if (!context.mounted) return;
      if (r == null) return toast(context, 'You have the latest version');
      final ok = await confirmDialog(context, 'Version ${r.version} is available',
          '${r.notes}\n\nThe download opens in your browser. Android will ask before installing it.', r.apk != null ? 'Download' : 'View release');
      if (ok) await launchUrl(r.apk ?? r.page, mode: LaunchMode.externalApplication);
    } on FormatException catch (e) {
      if (context.mounted) toast(context, e.message);
    } catch (e) {
      if (context.mounted) toast(context, friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget item(IconData icon, String title, VoidCallback onTap) =>
        ListTile(contentPadding: EdgeInsets.zero, leading: Icon(icon), title: Text(title), onTap: onTap);
    void open(String path) => launchUrl(Uri.https('github.com', '/$githubRepo$path'), mode: LaunchMode.externalApplication);
    void policy(String title, String body) => showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(title: Text(title), content: SingleChildScrollView(child: Text(body))),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: PageBody(bottom: Gap.xl, children: [
        Text('Khaata', style: context.text.headlineSmall),
        FutureBuilder(
          future: PackageInfo.fromPlatform(),
          builder: (_, s) => Text(s.hasData ? 'Version ${s.data!.version} (build ${s.data!.buildNumber})' : '', style: context.text.bodySmall),
        ),
        const SizedBox(height: Gap.m),
        item(Icons.system_update_outlined, 'Check for updates', () => _check(context)),
        if (githubRepo.isNotEmpty) ...[
          item(Icons.code, 'Source on GitHub', () => open('')),
          item(Icons.new_releases_outlined, 'Changelog', () => open('/releases')),
        ],
        item(Icons.lock_outline, 'Privacy policy (draft)', () => policy('Privacy policy (draft)',
            'Khaata stores your profile, your contact list and the expenses and payments you record. Shared records are visible to the people in them. Data is not sold or used for advertising. Deleting your account removes your profile; shared records remain for the other participants without your name.')),
        item(Icons.description_outlined, 'Terms of service (draft)', () => policy('Terms of service (draft)',
            'Khaata is a record-keeping tool. It does not hold or transfer money and does not verify that a recorded payment took place. You are responsible for the accuracy of what you record.')),
      ]),
    );
  }
}
