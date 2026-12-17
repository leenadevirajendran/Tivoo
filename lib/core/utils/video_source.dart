import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

/// Builds the right [VideoPlayerController] for a video path:
/// - `http(s)://…`  → streamed from the server (uploaded posts from other users)
/// - `assets/…`     → bundled demo video
/// - anything else  → a file on this device (videos the user uploaded)
///
/// When [preferPlatformView] is true on Android, uses Android's native `SurfaceView`
/// (`VideoViewType.platformView`) instead of `SurfaceTexture` (`textureView`), which
/// prevents Qualcomm Gralloc `0x2000` black screens and `MediaCodec` reset loops on Android 9.
VideoPlayerController videoControllerFor(
  String path, {
  bool preferPlatformView = false,
}) {
  final options = VideoPlayerOptions(mixWithOthers: true);
  final viewType = (!kIsWeb && Platform.isAndroid && preferPlatformView)
      ? VideoViewType.platformView
      : VideoViewType.textureView;

  if (isNetworkVideo(path)) {
    return VideoPlayerController.networkUrl(
      Uri.parse(path),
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
