import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:video_compress/video_compress.dart';

/// Prepares picked videos for posting with ultra-high clarity and universal device compatibility.
class VideoProcessor {
  VideoProcessor._();

  /// Extracts a video frame at [positionMs] as JPEG bytes for the cover scrubber.
  static Future<Uint8List?> frameBytes(
    String path, {
    int quality = 55,
    int positionMs = 0,
  }) async {
    if (kIsWeb) return null;
    try {
      return await VideoCompress.getByteThumbnail(
        path,
        quality: quality.clamp(10, 95),
        position: positionMs,
      ).timeout(const Duration(seconds: 6));
    } catch (e) {
      debugPrint('VideoProcessor.frameBytes($positionMs): $e');
      return null;
    }
  }

  /// Extracts a video frame at [positionMs] as a JPEG [File].
  static Future<File?> frameFile(
    String path, {
    int quality = 85,
    int positionMs = 0,
  }) async {
    if (kIsWeb) return null;
    try {
      final file = await VideoCompress.getFileThumbnail(
        path,
        quality: quality.clamp(10, 95),
        position: positionMs,
      ).timeout(const Duration(seconds: 6));
      if (file.existsSync() && (await file.length()) > 0) {
        return file;
      }
    } catch (e) {
      debugPrint('VideoProcessor.frameFile($positionMs): $e');
    }
    return null;
  }

  /// Poster image for [path] (a JPEG in the cache), or null if it can't be read.
  /// Includes timeouts and multi-stage fallbacks to handle 4K and heavy HDR files without locking up.
  static Future<File?> thumbnail(String path) async {
    if (kIsWeb) return null;
    try {
      final file = await VideoCompress.getFileThumbnail(
        path,
        quality: 75,
      ).timeout(const Duration(seconds: 8));
      if (file.existsSync() && (await file.length()) > 0) {
        return file;
      }
    } catch (e) {
      debugPrint('VideoProcessor.thumbnail primary attempt: $e');
    }

    // Fallback: Lower thumbnail quality to avoid Android OOM on 4K/8K frame buffers
    try {
      final file = await VideoCompress.getFileThumbnail(
        path,
        quality: 40,
      ).timeout(const Duration(seconds: 5));
      if (file.existsSync() && (await file.length()) > 0) {
        return file;
      }
    } catch (e) {
      debugPrint('VideoProcessor.thumbnail fallback attempt: $e');
    }

    return null;
  }

  /// Retrieves media metadata including width, height, duration, and filesize.
  static Future<MediaInfo?> getMediaInfo(String path) async {
    try {
      return await VideoCompress.getMediaInfo(path).timeout(const Duration(seconds: 6));
    } catch (e) {
      debugPrint('VideoProcessor.getMediaInfo: $e');
      return null;
    }
  }

  /// Duration of [path], or null if unknown.
  static Future<Duration?> duration(String path) async {
    try {
      final info = await getMediaInfo(path);
      final ms = info?.duration;
      return ms == null ? null : Duration(milliseconds: ms.round());
    } catch (_) {
      return null;
    }
  }

  /// Human-friendly resolution badge (e.g., '4K Ultra HD', '1080p Full HD').
  static String resolutionLabel(int? width, int? height) {
    if (width == null || height == null || width <= 0 || height <= 0) return 'HD';
    final maxDim = width > height ? width : height;
    if (maxDim >= 2160) return '4K Ultra HD';
    if (maxDim >= 1440) return '2K QHD';
    if (maxDim >= 1080) return '1080p Full HD';
    if (maxDim >= 720) return '720p HD';
    return 'SD';
  }

  /// Prepares [path] for ultra-clear, fluid playback across all mobile devices.
  ///
  /// For 4K and high-res videos, compresses to high-bitrate 1080p (Full HD, 30/60fps)
  /// using hardware H.264/AAC. 1080p provides stunning clarity on every smartphone screen
  /// while guaranteeing 100% hardware-accelerated playback on all Android & iOS devices
  /// without exhausting MediaCodec instances or memory.
  ///
  /// Falls back gracefully to original file if native compression is unsupported.
  static Future<File> makePlayable(
    String path, {
    void Function(double progress)? onProgress,
  }) async {
    if (kIsWeb) return File(path);
    final original = File(path);
    var originalBytes = 0;
    try {
      final lower = path.toLowerCase();
      originalBytes = await original.length();
      final isMp4 = lower.endsWith('.mp4') || lower.endsWith('.m4v');
      // Already light enough: upload as-is (no re-encode, no quality loss).
      // Phone cameras record ~15-20 Mbps; sending that raw makes posting take minutes
      // on mobile data, so heavier files are compressed to 1080p (~5-6 Mbps) first.
      if (isMp4 && originalBytes > 0 && await _isLight(path, originalBytes)) {
        onProgress?.call(1.0);
        return original;
      }
    } catch (_) {}

    final sub = VideoCompress.compressProgress$.subscribe(
      (p) => onProgress?.call((p / 100).clamp(0.0, 1.0)),
    );

    try {
      final info = await VideoCompress.compressVideo(
        path,
        quality: VideoQuality.Res1920x1080Quality,
        includeAudio: true,
        frameRate: 30,
      ).timeout(const Duration(minutes: 5));

      final out = info?.path;
      if (info != null &&
          info.isCancel != true &&
          out != null &&
          File(out).existsSync()) {
        final outMeta = await getMediaInfo(out);
        if ((outMeta?.width ?? 0) > 0 && (outMeta?.height ?? 0) > 0 && _smaller(out, originalBytes)) {
          return File(out);
        }
      }
    } catch (e) {
      debugPrint('VideoProcessor.makePlayable 1080p failed ($e), trying standard fallback');
      try {
        final fallbackInfo = await VideoCompress.compressVideo(
          path,
          quality: VideoQuality.DefaultQuality,
          includeAudio: true,
          frameRate: 30,
        ).timeout(const Duration(minutes: 3));

        final out = fallbackInfo?.path;
        if (fallbackInfo != null &&
            fallbackInfo.isCancel != true &&
            out != null &&
            File(out).existsSync()) {
          final outMeta = await getMediaInfo(out);
          if ((outMeta?.width ?? 0) > 0 && (outMeta?.height ?? 0) > 0 && _smaller(out, originalBytes)) {
            return File(out);
          }
        }
      } catch (e2) {
        debugPrint('VideoProcessor.makePlayable standard fallback failed: $e2');
      }
    } finally {
      sub.unsubscribe();
    }

    // Keep original file so video frames are never corrupted or discarded
    return original;
  }

  /// Small files, or files already at a modest bitrate and at most 1080p.
  static Future<bool> _isLight(String path, int bytes) async {
    if (bytes <= 12 * 1024 * 1024) return true;
    final info = await getMediaInfo(path);
    final ms = info?.duration ?? 0;
    final w = info?.width ?? 0, h = info?.height ?? 0;
    if (ms <= 0 || w <= 0 || h <= 0) return false;
    final longSide = w > h ? w : h;
    final mbps = bytes * 8 / (ms / 1000) / 1000000;
    return longSide <= 1920 && mbps <= 8;
  }

  static bool _smaller(String out, int originalBytes) {
    if (originalBytes <= 0) return true;
    try {
      return File(out).lengthSync() < originalBytes;
    } catch (_) {
      return false;
    }
  }
}
