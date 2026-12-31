import 'dart:io';

import 'core/services/tivoo_websocket_service.dart';
import 'core/services/share_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:visibility_detector/visibility_detector.dart';
import 'core/services/device_profile.dart';
import 'core/network/media_auth.dart';
import 'core/services/push_notifications.dart';
import 'core/services/session_storage.dart';
import 'core/services/page_route_tracker.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_provider.dart';
import 'features/onboarding/presentation/screens/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  WidgetsBinding.instance.addObserver(_PresenceObserver());
  await DeviceProfile.init();

  // Reel files of private reels need the viewer's login: thumbnails get it here, the video
  // player in videoControllerFor. Loading the saved token also hands it to MediaAuth.
  HttpOverrides.global = MediaAuthHttpOverrides();
  await SessionStorage.getAccessToken();

  // Live streams are one-way, so their sound plays like a video (loudspeaker, media volume)
  // instead of like a phone call, which can come out of the earpiece or stay silent.
  // Android reads this once, before the first live connection.
  try {
    await lk.LiveKitClient.initialize(
      // ignore: experimental_member_use
      initialAudioSessionOptions: const lk.AudioSessionOptions.mediaPlayback(),
    );
  } catch (_) {}

  // Keep decoded images small so older phones don't stall on memory clean-ups.
  final lowEnd = DeviceProfile.isLowEnd;
  PaintingBinding.instance.imageCache.maximumSizeBytes = (lowEnd ? 48 : 100) * 1024 * 1024;
  PaintingBinding.instance.imageCache.maximumSize = lowEnd ? 80 : 150;

  // Throttle visibility detection to 300ms during fast scrolling
  VisibilityDetectorController.instance.updateInterval = const Duration(
    milliseconds: 300,
  );

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  // Phone alerts. Stays off where Firebase isn't set up yet (iOS for now).
  await PushNotifications.init();

  // tivoo.in links (share links) that open the app, now or while it runs.
  DeepLinks.start();

  runApp(
    const ProviderScope(
      child: TivooApp(),
    ),
  );
}

class TivooApp extends ConsumerWidget {
  const TivooApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp(
      title: 'Tivoo - Live Streaming',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      navigatorObservers: [PageRouteTracker.instance],
      // Respect the phone's font size setting, within a range the layouts are built for.
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: mq.textScaler.clamp(minScaleFactor: 0.85, maxScaleFactor: 1.15)),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const SplashScreen(),
    );
  }
}

/// Tells the live connections whether Tivoo is on screen, for a real "Active now".
class _PresenceObserver with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      TivooWebSocketClient.setAppOnScreen(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      TivooWebSocketClient.setAppOnScreen(false);
    }
  }
}
