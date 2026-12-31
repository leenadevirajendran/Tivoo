import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../config/api_config.dart';
import '../network/tivoo_http_client.dart';
import 'session_storage.dart';

/// Phone alerts (Firebase Cloud Messaging).
///
/// The server decides who gets an alert and sends it; the app only tells the server where
/// this phone can be reached (its push token) while someone is signed in, and opens the
/// right screen when an alert is tapped (see PushNotificationListener).
///
/// Uses FCM registration tokens (getToken / onTokenRefresh / deleteToken), which the
/// server's HTTP v1 sender targets. firebase_messaging 17 marks them deprecated in favour
/// of Installation-ID registration, which is off by default on Android and needs a
/// different send target, so the token calls are kept on purpose.
///
/// While Tivoo is on screen Android doesn't show the alert: the in-app banners and badges
/// (live updates) cover that.
class PushNotifications {
  PushNotifications._();

  static bool _ready = false;
  static StreamSubscription<String>? _refreshSub;
  static final Set<String> _opened = {};

  /// A tapped alert's notification id, so the in-app banner doesn't announce it again.
  static void markOpened(String notificationId) {
    if (notificationId.isNotEmpty) _opened.add(notificationId);
  }

  static bool wasOpened(String notificationId) => _opened.contains(notificationId);

  /// Whether Firebase started. It doesn't on platforms without a Firebase config file
  /// yet (iOS until GoogleService-Info.plist is added); push then simply stays off.
  static bool get isReady => _ready;

  /// Once at app start, before runApp.
  static Future<void> init() async {
    try {
      await Firebase.initializeApp();
      _ready = true;
    } catch (e) {
      _ready = false;
      debugPrint('Push notifications off: $e');
    }
  }

  static String get _platform => Platform.isIOS ? 'ios' : 'android';

  /// After sign-in: asks permission (Android 13+ and iOS ask the user once), then gives
  /// the server this phone's token, now and whenever Firebase changes it.
  static Future<void> register() async {
    if (!_ready) return;
    try {
      final messaging = FirebaseMessaging.instance;
      final permission = await messaging.requestPermission();
      if (permission.authorizationStatus == AuthorizationStatus.denied) return;
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) await _sendToken(token);
      // ignore: deprecated_member_use
      _refreshSub ??= messaging.onTokenRefresh.listen(_sendToken);
    } catch (e) {
      debugPrint('Push register failed: $e');
    }
  }

  static Future<void> _sendToken(String fcmToken) async {
    final access = await SessionStorage.getAccessToken();
    if (access == null || access.isEmpty) return;
    try {
      await TivooHttpClient.instance
          .post(
            Uri.parse('${ApiConfig.baseUrl}/api/notifications/devices'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $access',
            },
            body: jsonEncode({'fcmToken': fcmToken, 'platform': _platform}),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  /// On logout, with the access token of the account signing out: the server stops
  /// sending that account's alerts here, and Firebase drops this phone's token (the next
  /// sign-in gets a fresh one).
  static Future<void> unregister(String? accessToken) async {
    if (!_ready) return;
    try {
      final messaging = FirebaseMessaging.instance;
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty && accessToken != null && accessToken.isNotEmpty) {
        await TivooHttpClient.instance
            .delete(
              Uri.parse('${ApiConfig.baseUrl}/api/notifications/devices'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $accessToken',
              },
              body: jsonEncode({'fcmToken': token}),
            )
            .timeout(const Duration(seconds: 5));
      }
      // ignore: deprecated_member_use
      await messaging.deleteToken();
    } catch (_) {}
  }
}
