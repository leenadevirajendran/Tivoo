import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import '../utils/video_source.dart';
import 'screen_awake.dart';

/// Centralized manager for Reels video controllers with Android single-decoder
/// hardware safety, concurrent init protection, and automatic MP4 <-> HLS fallback.
class ReelVideoManager {
  ReelVideoManager._internal();
  static final ReelVideoManager instance = ReelVideoManager._internal();

  static int get _maxPoolSize => (!kIsWeb && Platform.isAndroid) ? 1 : 2;

  final Map<String, VideoPlayerController> _pool = {};
  final Set<String> _inFlight = {};
  final Map<String, String> _fallbackRoutes = {};
  final Set<String> _exhaustedPaths = {};
  final Map<String, VoidCallback> _errorListeners = {};
  String? _activePrimaryPath;
  String? _activeFallbackPath;

  bool _isLoading = false;
  bool _hasError = false;

  /// Global audio state: muted by default per Reels standard.
  final ValueNotifier<bool> isMutedNotifier = ValueNotifier<bool>(true);

  /// State change notifier for reactive UI updates.
  final ValueNotifier<int> stateUpdates = ValueNotifier<int>(0);

  bool get isMuted => isMutedNotifier.value;

  String resolvePath(String primaryPath) => _fallbackRoutes[primaryPath] ?? primaryPath;

  bool isReady(String primaryPath) {
    final resolved = resolvePath(primaryPath);
    final c = _pool[resolved];
    return c != null && c.value.isInitialized && !c.value.hasError;
  }

  bool isLoading(String primaryPath) => _activePrimaryPath == primaryPath && _isLoading;

  bool hasError(String primaryPath) {
    if (_activePrimaryPath != primaryPath) return false;
    final c = _pool[resolvePath(primaryPath)];
    if (c != null && c.value.hasError) return true;
    return _hasError;
  }

  VideoPlayerController? getController(String primaryPath) {
    return _pool[resolvePath(primaryPath)];
  }

  void _notify() {
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks || phase == SchedulerPhase.midFrameMicrotasks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        stateUpdates.value++;
      });
    } else {
      stateUpdates.value++;
    }
  }

  void _removeListenerFor(String key, VideoPlayerController controller) {
    final listener = _errorListeners.remove(key);
    if (listener != null) {
      controller.removeListener(listener);
    }
  }

  void _attachErrorListener(String resolvedPath, String primaryPath, VideoPlayerController controller) {
    _removeListenerFor(resolvedPath, controller);
    void listener() {
      if (!controller.value.hasError) return;
      _removeListenerFor(resolvedPath, controller);
      _pool.remove(resolvedPath)?.dispose();
      if (_activePrimaryPath == primaryPath &&
          _activeFallbackPath != null &&
          _activeFallbackPath!.isNotEmpty &&
          resolvedPath != _activeFallbackPath &&
          !_exhaustedPaths.contains(_activeFallbackPath)) {
        _fallbackRoutes[primaryPath] = _activeFallbackPath!;
        play(primaryPath, fallbackPath: _activeFallbackPath);
        return;
      }
      _exhaustedPaths.add(resolvedPath);
      if (_activePrimaryPath == primaryPath) {
        _hasError = true;
        _isLoading = false;
      }
      _notify();
    }

    _errorListeners[resolvedPath] = listener;
    controller.addListener(listener);
  }

  void _evictOldestIfNeeded({String? keepKey}) {
    if (_pool.length < _maxPoolSize) return;
    final activeResolved = _activePrimaryPath != null ? resolvePath(_activePrimaryPath!) : null;
    final candidates = _pool.keys
        .where((k) => k != activeResolved && k != _activePrimaryPath && k != keepKey)
        .toList();
    if (candidates.isNotEmpty) {
      final evictKey = candidates.first;
      final evicted = _pool.remove(evictKey);
      if (evicted != null) {
        _removeListenerFor(evictKey, evicted);
        evicted.pause();
        evicted.dispose();
      }
    }
  }

  /// Pauses all playing controllers in the pool.
  void pauseAll() {
    for (final controller in _pool.values) {
      if (controller.value.isInitialized && controller.value.isPlaying) {
        controller.pause();
      }
    }
    _notify();
  }

  /// Pre-warms target video in background to Frame 0 (skipped on Android to keep single MediaCodec slot free).
  Future<void> prewarm(String videoPath) async {
    if (videoPath.isEmpty) return;
    if (!kIsWeb && Platform.isAndroid) return;
    final resolved = resolvePath(videoPath);
    if (_pool.containsKey(resolved) ||
        _inFlight.contains(resolved) ||
        _exhaustedPaths.contains(resolved)) {
      return;
    }
    if (_activePrimaryPath == videoPath) return;

    _evictOldestIfNeeded(keepKey: resolved);
    _inFlight.add(resolved);

    try {
      final controller = videoControllerFor(resolved, preferPlatformView: true);
      await controller.initialize();

      // If this reel became active while prewarming, promote & play instead of pausing over it!
      if (_activePrimaryPath == videoPath) {
        await controller.setLooping(true);
        await controller.setVolume(isMuted ? 0.0 : 1.0);
        await _playUnlessLive(controller);
        _pool[resolved] = controller;
        _attachErrorListener(resolved, videoPath, controller);
        _isLoading = false;
        _hasError = false;
        _notify();
        return;
      }

      await controller.setLooping(true);
      await controller.setVolume(isMuted ? 0.0 : 1.0);
      await controller.seekTo(Duration.zero);
      await controller.pause();

      _pool[resolved] = controller;
      _notify();
    } catch (e) {
      debugPrint('ReelVideoManager: Prewarm error for $resolved: $e');
    } finally {
      _inFlight.remove(resolved);
    }
  }

  /// Preload helper.
  Future<VideoPlayerController?> preload(String videoPath) async {
    await prewarm(videoPath);
    return getController(videoPath);
  }

  /// Plays [videoPath], automatically falling back to [fallbackPath] if HLS/primary fails.
  /// Reels stay silent while a live, PK battle or chat room is open, so their sound never
  /// plays over the live (a reel can finish loading after the live opened).
  Future<void> _playUnlessLive(VideoPlayerController controller) async {
    if (ScreenAwake.liveOpen.value) return;
    await controller.play();
  }

  Future<void> play(String videoPath, {String? fallbackPath}) async {
    if (videoPath.isEmpty) return;
    _activePrimaryPath = videoPath;
    _activeFallbackPath = fallbackPath;

    final resolved = resolvePath(videoPath);
    if (_exhaustedPaths.contains(resolved)) {
      _hasError = true;
      _isLoading = false;
      _notify();
      return;
    }

    // 1. Promote from pool if initialized cleanly
    final existing = _pool[resolved];
    if (existing != null && existing.value.isInitialized && !existing.value.hasError) {
      for (final entry in _pool.entries) {
        if (entry.key != resolved && entry.value.value.isPlaying) {
          entry.value.pause();
        }
      }
      try {
        await existing.setVolume(isMuted ? 0.0 : 1.0);
        await _playUnlessLive(existing);
        _attachErrorListener(resolved, videoPath, existing);
        _isLoading = false;
        _hasError = false;
        _notify();
        return;
      } catch (e) {
        debugPrint('ReelVideoManager: Error promoting pooled controller: $e');
        _pool.remove(resolved);
        _removeListenerFor(resolved, existing);
        existing.dispose();
      }
    } else if (existing != null && existing.value.hasError) {
      _pool.remove(resolved);
      _removeListenerFor(resolved, existing);
      existing.dispose();
    }

    // 2. Cold load (on Android, release any previous decoder BEFORE creating the new one)
    _isLoading = true;
    _hasError = false;
    _notify();
    if (!kIsWeb && Platform.isAndroid) {
      for (final entry in _pool.entries.toList()) {
        if (entry.key != resolved) {
          _removeListenerFor(entry.key, entry.value);
          entry.value.pause();
          entry.value.dispose();
          _pool.remove(entry.key);
        }
      }
    } else {
      _evictOldestIfNeeded(keepKey: resolved);
    }

    try {
      final controller = videoControllerFor(resolved, preferPlatformView: true);
      await controller.initialize();
      if (_activePrimaryPath != videoPath) {
        controller.dispose();
        return;
      }

      await controller.setLooping(true);
      await controller.setVolume(isMuted ? 0.0 : 1.0);

      for (final entry in _pool.entries) {
        if (entry.key != resolved && entry.value.value.isPlaying) {
          entry.value.pause();
        }
      }

      await _playUnlessLive(controller);
      _pool[resolved] = controller;
      _attachErrorListener(resolved, videoPath, controller);
      _isLoading = false;
      _hasError = false;
      _notify();
    } catch (e) {
      debugPrint('ReelVideoManager: Init error for $resolved: $e');

      // Automatic fallback from HLS (.m3u8) to direct MP4 if provided
      if (fallbackPath != null && fallbackPath.isNotEmpty && resolved != fallbackPath) {
        debugPrint('ReelVideoManager: Falling back to direct stream $fallbackPath');
        _fallbackRoutes[videoPath] = fallbackPath;
        if (_activePrimaryPath == videoPath) {
          await play(videoPath, fallbackPath: fallbackPath);
          return;
        }
      }

      // Retry after freeing hardware decoder slots if pool holds other controllers
      if (_pool.isNotEmpty) {
        for (final entry in _pool.entries.toList()) {
          _removeListenerFor(entry.key, entry.value);
          entry.value.pause();
          entry.value.dispose();
        }
        _pool.clear();
        try {
          final target = resolvePath(videoPath);
          final retryController = videoControllerFor(target, preferPlatformView: true);
          await retryController.initialize();
          if (_activePrimaryPath != videoPath) {
            retryController.dispose();
            return;
          }
          await retryController.setLooping(true);
          await retryController.setVolume(isMuted ? 0.0 : 1.0);
          await _playUnlessLive(retryController);
          _pool[target] = retryController;
          _attachErrorListener(target, videoPath, retryController);
          _isLoading = false;
          _hasError = false;
          _notify();
          return;
        } catch (retryError) {
          debugPrint('ReelVideoManager: Single-decoder retry failed: $retryError');
        }
      }

      if (_activePrimaryPath == videoPath) {
        _hasError = true;
        _isLoading = false;
        _notify();
      }
    }
  }

  /// Pauses a specific reel.
  Future<void> pause(String videoPath) async {
    final resolved = resolvePath(videoPath);
    final controller = _pool[resolved] ?? _pool[videoPath];
    if (controller != null && controller.value.isInitialized && controller.value.isPlaying) {
      try {
        await controller.pause();
        _notify();
      } catch (e) {
        debugPrint('ReelVideoManager: Error pausing $resolved: $e');
      }
    }
  }

  /// Pauses all controllers except [activePath].
  void pauseAllExcept(String? activePath) {
    final resolved = activePath != null ? resolvePath(activePath) : null;
    for (final entry in _pool.entries) {
      if (entry.key != resolved && entry.key != activePath && entry.value.value.isPlaying) {
        entry.value.pause();
      }
    }
    _notify();
  }

  void updateActiveWindow(List<String> keepKeys) {
    final resolvedKeep = keepKeys.map(resolvePath).toSet()..addAll(keepKeys);
    final toRemove = _pool.keys.where((k) => !resolvedKeep.contains(k)).toList();
    for (final k in toRemove) {
      final c = _pool.remove(k);
      if (c != null) {
        _removeListenerFor(k, c);
        c.pause();
        c.dispose();
      }
    }
  }

  /// Toggles mute globally for reels.
  void toggleMute() {
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks || phase == SchedulerPhase.midFrameMicrotasks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _applyToggleMute());
    } else {
      _applyToggleMute();
    }
  }

  void _applyToggleMute() {
    isMutedNotifier.value = !isMutedNotifier.value;
    final volume = isMutedNotifier.value ? 0.0 : 1.0;
    for (final c in _pool.values) {
      if (c.value.isInitialized) {
        c.setVolume(volume);
      }
    }
  }

  /// Retries loading a failed video (resets fallback route so primary + fallback both get tried cleanly).
  Future<void> retry(String videoPath, {String? fallbackPath}) async {
    _hasError = false;
    final resolved = resolvePath(videoPath);
    _fallbackRoutes.remove(videoPath);
    _exhaustedPaths.remove(videoPath);
    _exhaustedPaths.remove(resolved);
    if (fallbackPath != null) _exhaustedPaths.remove(fallbackPath);
    for (final k in <String>{videoPath, resolved}) {
      final old = _pool.remove(k);
      if (old != null) {
        _removeListenerFor(k, old);
        old.dispose();
      }
    }
    await play(videoPath, fallbackPath: fallbackPath ?? _activeFallbackPath);
  }

  /// Dispose all controllers when exiting the feed.
  void disposeAll() {
    _activePrimaryPath = null;
    _activeFallbackPath = null;
    for (final entry in _pool.entries) {
      _removeListenerFor(entry.key, entry.value);
      entry.value.pause();
      entry.value.dispose();
    }
    _pool.clear();
    _fallbackRoutes.clear();
    _exhaustedPaths.clear();
    _inFlight.clear();
    _isLoading = false;
    _hasError = false;
    _notify();
  }
}
