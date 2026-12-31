import 'dart:io';

import 'package:video_player/video_player.dart';

import '../network/media_auth.dart';
import '../services/device_profile.dart';

/// Builds the right [VideoPlayerController] for a video path:
/// - `http(s)://…`  → streamed from the server (uploaded posts from other users)
/// - `assets/…`     → bundled demo video
/// - anything else  → a file on this device (videos the user uploaded)
///
/// When [preferPlatformView] is true on Android 9 and older, uses Android's native `SurfaceView`
/// (`VideoViewType.platformView`) instead of `SurfaceTexture` (`textureView`), which
/// prevents Qualcomm Gralloc `0x2000` black screens and `MediaCodec` reset loops there.
/// Android 10+ always uses the texture: it scrolls smoothly and can't paint over other screens.
VideoPlayerController videoControllerFor(
  String path, {
  bool preferPlatformView = false,
}) {
  final options = VideoPlayerOptions(mixWithOthers: true);
  final viewType = (preferPlatformView && DeviceProfile.needsNativeVideoSurface)
      ? VideoViewType.platformView
      : VideoViewType.textureView;

  if (isNetworkVideo(path)) {
    return VideoPlayerController.networkUrl(
      Uri.parse(path),
      // Private reels' files need the viewer's login (see MediaAuth).
      httpHeaders: MediaAuth.headersFor(path),
      videoPlayerOptions: options,
      viewType: viewType,
    );
  }
  if (path.startsWith('assets/')) {
    return VideoPlayerController.asset(
      path,
      videoPlayerOptions: options,
      viewType: viewType,
    );
  }
  return VideoPlayerController.file(
    File(path),
    videoPlayerOptions: options,
    viewType: viewType,
  );
}

bool isNetworkVideo(String path) =>
    path.startsWith('http://') || path.startsWith('https://');
