import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../domain/models/music_track.dart';

/// Keeps the chosen song as a file on the phone, so the editor can jump around in it
/// instantly (streaming re-buffers on every jump). Songs are 2–5 MB; the folder is the
/// app's temporary folder, which Android may clear when space is short.
class MusicCache {
  MusicCache._();

  static final Map<String, Future<File>> _pending = {};

  /// The song's file, downloading it the first time.
  static Future<File> fileFor(MusicTrack track, {http.Client? client}) {
    return _pending.putIfAbsent(track.id, () async {
      try {
        return await _download(track, client);
      } catch (_) {
        _pending.remove(track.id); // let the next try start again
        rethrow;
      }
    });
  }

  static Future<File> _download(MusicTrack track, http.Client? client) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/music');
    await dir.create(recursive: true);
    final safeId = track.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final file = File('${dir.path}/$safeId.m4a');
    if (await file.exists() && await file.length() > 0) return file;

    final c = client ?? http.Client();
    try {
      final res = await c.get(Uri.parse(track.url)).timeout(const Duration(seconds: 60));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
        throw HttpException('Song download failed (${res.statusCode})');
      }
      final part = File('${file.path}.part');
      await part.writeAsBytes(res.bodyBytes, flush: true);
      return await part.rename(file.path);
    } finally {
      if (client == null) c.close();
    }
  }

  @visibleForTesting
  static void clearMemory() => _pending.clear();
}
