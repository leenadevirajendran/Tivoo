import 'dart:convert';
import 'dart:io';

import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../../core/config/api_config.dart';

/// Saves a reel's MP4 into the phone's gallery (album "Tivoo").
class ReelDownloader {
  ReelDownloader._();

  /// Asks the server for a short-lived download link (`GET /api/videos/{id}/download-link`).
  /// The server checks the rules: the creator allows downloads, or it is your own reel.
  /// [send] makes a signed-in GET request for a path. Throws [ReelDownloadException].
  static Future<String> fetchSignedUrl(
    String videoId,
    Future<http.Response> Function(String path) send,
  ) async {
    final http.Response res;
    try {
      res = await send('/api/videos/${Uri.encodeComponent(videoId)}/download-link');
    } on SocketException {
      throw const ReelDownloadException('No internet connection.');
    }
    Map<String, dynamic>? data;
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) data = decoded;
    } catch (_) {}
    final url = data?['url']?.toString() ?? '';
    if (res.statusCode == 200 && url.isNotEmpty) return url;
    final message = data?['detail']?.toString() ?? data?['error']?.toString() ?? '';
    if (res.statusCode == 403 || res.statusCode == 404) {
      throw ReelDownloadException(
          message.isNotEmpty ? message : "The creator hasn't allowed downloads of this reel.");
    }
    if (res.statusCode == 401) {
      throw const ReelDownloadException('Please log in again to download.');
    }
    throw ReelDownloadException('Download failed (${res.statusCode}).');
  }

  /// Downloads [videoUrl] and saves it. Throws [ReelDownloadException] with a
  /// message for the user when it can't.
  static Future<void> saveToGallery(
    String videoUrl, {
    required String videoId,
    void Function(double progress)? onProgress,
  }) async {
    final url = ApiConfig.resolveMediaUrl(videoUrl);
    if (url.isEmpty || url.endsWith('.m3u8')) {
      throw const ReelDownloadException('This reel is still processing. Try again in a minute.');
    }

    if (!await Gal.hasPermission(toAlbum: true) && !await Gal.requestPermission(toAlbum: true)) {
      throw const ReelDownloadException('Allow Tivoo to save to your gallery in Settings.');
    }

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/tivoo_reel_$videoId.mp4');
    final client = http.Client();
    try {
      final response = await client.send(http.Request('GET', Uri.parse(url)));
      if (response.statusCode != 200) {
        throw ReelDownloadException('Download failed (${response.statusCode}).');
      }
      final total = response.contentLength ?? 0;
      var received = 0;
      final sink = file.openWrite();
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) onProgress?.call(received / total);
        }
      } finally {
        await sink.close();
      }
      await Gal.putVideo(file.path, album: 'Tivoo');
    } on GalException catch (e) {
      throw ReelDownloadException(e.type == GalExceptionType.permissionDenied
          ? 'Allow Tivoo to save to your gallery in Settings.'
          : (e.type == GalExceptionType.notEnoughSpace
              ? 'Not enough storage space on this phone.'
              : 'Could not save the video to your gallery.'));
    } on SocketException {
      throw const ReelDownloadException('No internet connection.');
    } finally {
      client.close();
      if (await file.exists()) await file.delete();
    }
  }
}

class ReelDownloadException implements Exception {
  final String message;
  const ReelDownloadException(this.message);
  @override
  String toString() => message;
}
