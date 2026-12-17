import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../data/ops.dart';
import '../data/repository.dart';

// Passed with --dart-define, so no google-services.json or Gradle plugin is needed.
const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
const _appId = String.fromEnvironment('FIREBASE_APP_ID');
const _senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');

/// Registers this device for push and routes taps. Does nothing when Firebase
/// is not configured; the in-app notification centre still works.
Future<void> startPush(LedgerRepository repo, void Function(String route) open) async {
  if (kIsWeb || _appId.isEmpty || !repo.isRemote) return;
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: const FirebaseOptions(apiKey: _apiKey, appId: _appId, messagingSenderId: _senderId, projectId: _projectId),
      );
    }
    final local = FlutterLocalNotificationsPlugin();
    await local.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('ic_notification')),
      onDidReceiveNotificationResponse: (r) {
        if (r.payload != null) open(r.payload!);
      },
    );
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission();
    Future<void> register(String token) => repo.run(Op('register_device', {'p_token': token, 'p_platform': defaultTargetPlatform.name}));
    // ponytail: token API is deprecated in favour of installation ids; the push function targets tokens, move both together.
    // ignore: deprecated_member_use
    final token = await messaging.getToken();
    if (token != null) await register(token);
    // ignore: deprecated_member_use
    messaging.onTokenRefresh.listen(register);

    // Background messages are shown by the system; only foreground ones need us.
    FirebaseMessaging.onMessage.listen((m) {
      final n = m.notification;
      if (n == null) return;
      local.show(
        id: m.messageId.hashCode,
        title: n.title,
        body: n.body,
        notificationDetails: const NotificationDetails(android: AndroidNotificationDetails('khaata', 'Khaata activity')),
        payload: m.data['route'] as String?,
      );
    });
    void route(RemoteMessage m) {
      final r = m.data['route'] as String?;
      if (r != null) open(r);
    }

    FirebaseMessaging.onMessageOpenedApp.listen(route);
    final launched = await messaging.getInitialMessage();
    if (launched != null) route(launched);
  } catch (e) {
    debugPrint('Push unavailable: $e');
  }
}
