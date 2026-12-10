import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:tivoo/core/config/api_config.dart';
import 'package:tivoo/core/network/tivoo_http_client.dart';
import 'package:tivoo/core/services/session_storage.dart';
import 'package:tivoo/features/explore/domain/models/video_post.dart';
import 'package:tivoo/features/explore/domain/models/post_comment.dart';
import 'package:tivoo/features/explore/data/local_posts_repository.dart';
import 'package:tivoo/features/explore/data/posts_repository.dart';

/// Talks to the Tivoo backend (see backend/README.md for the API).
class RemotePostsRepository implements PostsRepository {
  final String _fallbackBaseUrl;
  final http.Client _client = TivooHttpClient.instance;

  RemotePostsRepository(String baseUrl)
    : _fallbackBaseUrl = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;

  String get baseUrl =>
      ApiConfig.baseUrl.isNotEmpty ? ApiConfig.baseUrl : _fallbackBaseUrl;

  Uri _uri(String path) => Uri.parse('$baseUrl$path');

  /// The server may return paths like "/uploads/x.mp4"; make them absolute.
  String _absolute(String? url) {
    if (url == null || url.isEmpty) return '';
    return url.startsWith('/') ? '$baseUrl$url' : url;
  }

  VideoPost _parse(Map<String, dynamic> json) {
    final post = VideoPost.fromJson(json);
    final thumb = _absolute(post.thumbnailUrl);
    return VideoPost.fromJson({
      ...post.toJson(),
      'videoUrl': _absolute(post.videoUrl),
      'thumbnailUrl': thumb.isEmpty ? null : thumb,
    });
  }

  Never _fail(http.Response res) {
    String message = 'Server error ${res.statusCode}';
    try {
      final body = jsonDecode(res.body);
      if (body is Map && body['error'] is String) message = body['error'] as String;
    } catch (_) {}
    throw HttpException(message);
  }

  @override
  Future<List<VideoPost>> fetchFeed({String feedType = 'for_you', String? token}) async {
    final path = feedType == 'following' ? '/api/feed/following' : '/api/feed/for-you';
    final headers = <String, String>{};
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    try {
      final res = await _client.get(_uri(path), headers: headers).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final list = (body['videos'] as List<dynamic>?) ?? [];
        if (list.isNotEmpty) {
          return list.map((e) => _parse(e as Map<String, dynamic>)).toList();
        }
      }
    } catch (_) {}

    // Fallback to /api/videos general feed
    final fallback = await _client.get(_uri('/api/videos'), headers: headers).timeout(const Duration(seconds: 20));
    if (fallback.statusCode != 200) _fail(fallback);
    final body = jsonDecode(fallback.body) as Map<String, dynamic>;
    return (body['videos'] as List<dynamic>).map((e) => _parse(e as Map<String, dynamic>)).toList();
  }

  @override
  Future<Map<String, dynamic>> toggleLike(String videoId, {String? token}) async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    final res = await _client.post(_uri('/api/videos/$videoId/like'), headers: headers).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) _fail(res);
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  @override
  Future<void> recordView(String videoId) async {
    try {
      await _client.post(_uri('/api/videos/$videoId/view')).timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  @override
  Future<List<PostComment>> fetchComments(String videoId, {String? token, String? currentUserId}) async {
    final headers = <String, String>{};
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    final res = await _client.get(_uri('/api/videos/$videoId/comments'), headers: headers).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) _fail(res);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final items = body['comments'] as List<dynamic>? ?? [];
    return items.map((c) => PostComment.fromJson(c as Map<String, dynamic>, currentUserId: currentUserId, baseUrl: baseUrl)).toList();
  }

  @override
  Future<PostComment> addComment(String videoId, String text, {String? token, String? currentUserId}) async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    final res = await _client.post(
      _uri('/api/videos/$videoId/comments'),
      headers: headers,
      body: jsonEncode({'text': text}),
    ).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200 && res.statusCode != 201) _fail(res);
    return PostComment.fromJson(jsonDecode(res.body) as Map<String, dynamic>, currentUserId: currentUserId, baseUrl: baseUrl);
  }

  @override
  Future<VideoPost> uploadVideo({
    required File video,
    File? thumbnail,
    Uint8List? videoBytes,
    Uint8List? thumbnailBytes,
    String? token,
    required PostAuthor author,
    String caption = '',
    void Function(double progress)? onProgress,
  }) async {
    final effectiveToken = (token != null && token.isNotEmpty)
        ? token
        : await SessionStorage.getAccessToken();
    if (effectiveToken == null || effectiveToken.isEmpty) {
      throw const HttpException('Please log in to upload videos.');
    }

    await ApiConfig.selectHealthyBaseUrl();
    final multipart = http.MultipartRequest('POST', _uri('/api/videos'))
      ..fields.addAll({
        'caption': caption,
      })
      ..headers['Authorization'] = 'Bearer $effectiveToken';

    if (kIsWeb) {
      Uint8List vBytes;
      if (videoBytes != null && videoBytes.isNotEmpty) {
        vBytes = videoBytes;
      } else {
        try {
          vBytes = await video.readAsBytes();
        } catch (_) {
          vBytes = Uint8List(0);
        }
      }
      multipart.files.add(
        http.MultipartFile.fromBytes('video', vBytes, filename: 'reel_${DateTime.now().millisecondsSinceEpoch}.mp4'),
      );
      if (thumbnailBytes != null && thumbnailBytes.isNotEmpty) {
        multipart.files.add(
          http.MultipartFile.fromBytes('thumbnail', thumbnailBytes, filename: 'thumb_${DateTime.now().millisecondsSinceEpoch}.jpg'),
        );
      } else if (thumbnail != null) {
        try {
          final thumbBytes = await thumbnail.readAsBytes();
          multipart.files.add(
            http.MultipartFile.fromBytes('thumbnail', thumbBytes, filename: 'thumb_${DateTime.now().millisecondsSinceEpoch}.jpg'),
          );
        } catch (_) {}
      }
    } else {
      multipart.files.add(await http.MultipartFile.fromPath('video', video.path));
      if (thumbnail != null) multipart.files.add(await http.MultipartFile.fromPath('thumbnail', thumbnail.path));
    }

    // Re-stream the multipart body so we can report upload progress.
    final total = multipart.contentLength;
    final body = multipart.finalize();
    final request = http.StreamedRequest('POST', multipart.url)
      ..headers.addAll(multipart.headers)
      ..contentLength = total;
    var sent = 0;
    body.listen(
      (chunk) {
        sent += chunk.length;
        if (total > 0) onProgress?.call((sent / total).clamp(0.0, 0.99));
        request.sink.add(chunk);
      },
      onError: request.sink.addError,
      onDone: request.sink.close,
      cancelOnError: true,
    );

    final res = await http.Response.fromStream(await _client.send(request));
    if (res.statusCode != 200 && res.statusCode != 201) _fail(res);
    onProgress?.call(1);
    return _parse(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<void> deletePost(VideoPost post, {String? token}) async {
    final effectiveToken = (token != null && token.isNotEmpty)
        ? token
        : await SessionStorage.getAccessToken();
    if (effectiveToken == null || effectiveToken.isEmpty) {
      throw const HttpException('Please log in to delete videos.');
    }
    final res = await _client.delete(
      _uri('/api/videos/${Uri.encodeComponent(post.id)}'),
      headers: {'Authorization': 'Bearer $effectiveToken'},
    );
    if (res.statusCode != 200 && res.statusCode != 204) _fail(res);
  }

  @override
  Future<String> deviceId() => readOrCreateDeviceId();
}
