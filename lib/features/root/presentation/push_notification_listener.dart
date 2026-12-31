import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/push_notifications.dart';
import '../../activity/presentation/controllers/activity_controller.dart';
import '../../activity/presentation/notification_opener.dart';
import '../../messages/presentation/screens/direct_chat_screen.dart';
import '../../messages/presentation/screens/messages_inbox_screen.dart';

/// Sits invisibly inside the main navigation screen (shown only while signed in):
/// gives the server this phone's push token, and opens what a tapped phone alert is about,
/// whether the alert started the app or brought it back from the background.
class PushNotificationListener extends ConsumerStatefulWidget {
  const PushNotificationListener({super.key});

  @override
  ConsumerState<PushNotificationListener> createState() => _PushNotificationListenerState();
}

class _PushNotificationListenerState extends ConsumerState<PushNotificationListener> {
  StreamSubscription<RemoteMessage>? _openedSub;

  @override
  void initState() {
    super.initState();
    if (!PushNotifications.isReady) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      unawaited(PushNotifications.register());
      _openedSub = FirebaseMessaging.onMessageOpenedApp.listen(_open);
      // An alert tapped while Tivoo was closed started the app.
      final first = await FirebaseMessaging.instance.getInitialMessage();
      if (first != null) _open(first);
    });
  }

  @override
  void dispose() {
    _openedSub?.cancel();
    super.dispose();
  }

  Future<void> _open(RemoteMessage message) async {
    if (!mounted) return;
    final data = message.data;
    PushNotifications.markOpened(data['notificationId']?.toString() ?? '');
    if (data['type'] == 'dm_received') {
      final senderId = data['senderId']?.toString() ?? '';
      final username = data['senderUsername']?.toString() ?? '';
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => senderId.isEmpty
              ? const MessagesInboxScreen()
              : DirectChatScreen(
                  peerId: senderId,
                  peerName: username,
                  peerAvatar: '',
                  peerUsername: username,
                ),
        ),
      );
      return;
    }
    final item = ref.read(activityControllerProvider.notifier).itemFromPush(
          data,
          title: message.notification?.title ?? '',
          body: message.notification?.body ?? '',
        );
    await openNotification(context, ref, item);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
