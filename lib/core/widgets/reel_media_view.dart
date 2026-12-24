import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../services/page_route_tracker.dart';
import '../services/reel_video_manager.dart';
import '../services/screen_awake.dart';
import '../theme/app_colors.dart';

/// Full-screen reel media: renders cover thumbnail until video playback is ready,
/// falls back from HLS to direct MP4 cleanly, and avoids blank/black frames on errors.
class ReelMediaView extends StatefulWidget {
  final String? videoAssetPath;
  final String? fallbackVideoUrl;
  final String? coverAssetPath;
  final String? coverImageUrl;
  final bool isActive;

  const ReelMediaView({
    super.key,
    required this.videoAssetPath,
    this.fallbackVideoUrl,
    this.coverAssetPath,
    this.coverImageUrl,
    this.isActive = true,
  });

  @override
  State<ReelMediaView> createState() => _ReelMediaViewState();
}

class _ReelMediaViewState extends State<ReelMediaView> {
  final _manager = ReelVideoManager.instance;
  bool _covered = false;

  String? get _path => (widget.videoAssetPath?.isNotEmpty ?? false) ? widget.videoAssetPath : null;

  @override
  void initState() {
    super.initState();
    ScreenAwake.liveOpen.addListener(_onLiveOpenChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync();
    });
  }

  @override
  void dispose() {
    ScreenAwake.liveOpen.removeListener(_onLiveOpenChanged);
    super.dispose();
  }

  /// Reels stay paused while a live is open; once it closes, the reel on screen plays again.
  void _onLiveOpenChanged() {
    if (mounted && !ScreenAwake.liveOpen.value && !_covered && widget.isActive) _sync();
  }

  @override
  void didUpdateWidget(covariant ReelMediaView old) {
    super.didUpdateWidget(old);
    if (old.isActive != widget.isActive ||
        old.videoAssetPath != widget.videoAssetPath ||
        old.fallbackVideoUrl != widget.fallbackVideoUrl) {
      _sync();
    }
  }

  void _sync() {
    final path = _path;
    if (path == null) return;
    if (widget.isActive) {
      _manager.play(path, fallbackPath: widget.fallbackVideoUrl);
    } else {
      _manager.pause(path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final path = _path;
    if (path == null) return _cover();

    // When another page opens on top, drop the video surface right away (it could otherwise keep
    // drawing over that page on older Android) and pause; show the cover until we're back.
    final route = ModalRoute.of(context);
    return ValueListenableBuilder<Route<dynamic>?>(
      valueListenable: PageRouteTracker.instance.topPage,
      builder: (context, _, _) {
        final covered = PageRouteTracker.instance.isCovered(route);
        if (covered != _covered) {
          _covered = covered;
          // Pause when hidden, resume when uncovered; after this frame, not during build.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !widget.isActive) return;
            if (_covered) {
              _manager.pause(path);
            } else {
              _sync();
            }
          });
        }
        return covered ? _cover() : _media(path);
      },
    );
  }

  Widget _media(String path) {
    return ValueListenableBuilder<int>(
      valueListenable: _manager.stateUpdates,
      builder: (context, _, _) {
        final controller = _manager.getController(path);
        final hasError = _manager.hasError(path) || (controller?.value.hasError ?? false);
        final ready = widget.isActive && controller != null && _manager.isReady(path) && !hasError;

        return Stack(
          fit: StackFit.expand,
          children: [
            // Keep cover underneath so a hardware texture frame delay or playback error never flashes pure black.
            _cover(),
            if (ready)
              FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: controller.value.size.width > 0 ? controller.value.size.width : 360.0,
                  height: controller.value.size.height > 0 ? controller.value.size.height : 640.0,
                  child: VideoPlayer(controller),
                ),
              ),
            if (widget.isActive && !ready && !hasError)
              Center(
                child: SizedBox(
                  width: 34,
                  height: 34,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: AppColors.primaryYellow.withValues(alpha: 0.85),
                  ),
                ),
              ),
            if (widget.isActive && hasError)
              Center(
                child: TextButton.icon(
                  onPressed: () => _manager.retry(path, fallbackPath: widget.fallbackVideoUrl),
                  style: TextButton.styleFrom(
                    backgroundColor: Colors.black.withValues(alpha: 0.65),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                  icon: const Icon(Icons.refresh_rounded, color: AppColors.primaryYellow),
                  label: const Text('Tap to retry'),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _cover() {
    const placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF15122B), Color(0xFF07060F)],
        ),
      ),
    );
    final asset = widget.coverAssetPath;
    if (asset != null && asset.isNotEmpty) {
      return Image.asset(asset, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder);
    }
    final url = widget.coverImageUrl;
    if (url != null && url.isNotEmpty) {
      if (url.startsWith('http')) {
        return CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          // Decode at screen size, not the thumbnail's full size, to save memory and time.
          memCacheWidth: (MediaQuery.of(context).size.width * MediaQuery.of(context).devicePixelRatio).round(),
          placeholder: (_, _) => placeholder,
          errorWidget: (_, _, _) => placeholder,
        );
      }
      if (kIsWeb || url.startsWith('blob:')) {
        return Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder);
      }
      return Image.file(File(url), fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder);
    }
    return placeholder;
  }
}
