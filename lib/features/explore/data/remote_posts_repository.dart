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

/// Talks to the Tivoo FastAPI backend (`backend/app/routers/videos.py`).
class RemotePostsRepository implements PostsRepository {
  final String _fallbackBaseUrl;
  final http.Client _client = TivooHttpClient.instance;

  RemotePostsRepository(String baseUrl)
    : _fallbackBaseUrl =
          baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;

  String get baseUrl =>
      ApiConfig.baseUrl.isNotEmpty ? ApiConfig.baseUrl : _fallbackBaseUrl;

  Uri _uri(String path, [Map<String, String>? queryParameters]) {
    final parsed = Uri.parse('$baseUrl$path');
    if (queryParameters == null || queryParameters.isEmpty) return parsed;
    return parsed.replace(queryParameters: queryParameters);
  }

  /// Resolves relative `/media/...` paths against the active backend base URL.
  String _absolute(String? url) {
    final trimmed = url?.trim() ?? '';
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('assets/') ||
        trimmed.startsWith('blob:') ||
        trimmed.startsWith('file://')) {
      return trimmed;
    }
    return trimmed.startsWith('/') ? '$baseUrl$trimmed' : '$baseUrl/$trimmed';
  }

  VideoPost _parse(Map<String, dynamic> json) {
    final post = VideoPost.fromJson(json);
    final thumb = _absolute(post.thumbnailUrl);
    final hls = _absolute(post.hlsUrl);
    return post.copyWith(
      authorAvatar: _absolute(post.authorAvatar),
      videoUrl: _absolute(post.videoUrl),
      hlsUrl: hls.isEmpty ? null : hls,
      thumbnailUrl: thumb.isEmpty ? null : thumb,
    );
  }

  Future<String?> _resolveToken(String? token) async {
    if (token != null && token.isNotEmpty) return token;
    return SessionStorage.getAccessToken();
  }

  Never _fail(http.Response res) {
    String message = 'Server error (${res.statusCode}). Please try again.';
    try {
      final body = jsonDecode(res.body);
      if (body is Map) {
        for (final key in const ['error', 'message']) {
          final raw = body[key]?.toString().trim() ?? '';
          if (raw.isNotEmpty && raw.toLowerCase() != 'null') {
            message = raw;
            throw HttpException(message);
          }
        }
        final detail = body['detail'];
        if (detail is String && detail.trim().isNotEmpty && detail.toLowerCase() != 'null') {
          message = detail.trim();
        } else if (detail is List && detail.isNotEmpty) {
          final first = detail.first;
          if (first is Map && first['msg'] != null) {
            message = first['msg'].toString();
          } else if (first != null) {
            message = first.toString();
          }
        }
      }
    } on HttpException {
      rethrow;
    } catch (_) {}
    throw HttpException(message);
  }

  @override
  Future<List<VideoPost>> fetchFeed({
    String feedType = 'for_you',
    int page = 1,
    int pageSize = 20,
    String? category,
    String? query,
    String? token,
  }) async {
    final effectiveToken = await _resolveToken(token);
    if (feedType == 'following' && (effectiveToken == null || effectiveToken.isEmpty)) {
      return const [];
    }

    final path = feedType == 'following' ? '/api/feed/following' : '/api/feed/for-you';
    final params = <String, String>{
      'page': '$page',
      'page_size': '$pageSize',
      if (category != null && category.trim().isNotEmpty && category.trim().toLowerCase() != 'all')
        'category': category.trim(),
      if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
    };
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (effectiveToken != null && effectiveToken.isNotEmpty)
        'Authorization': 'Bearer $effectiveToken',
    };

    try {
      final res = await _client
          .get(_uri(path, params), headers: headers)
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final list = (body['videos'] as List<dynamic>?) ?? const [];
        return list.whereType<Map<String, dynamic>>().map(_parse).toList();
      }
      if (feedType == 'following') {
        if (res.statusCode == 401) return const [];
        _fail(res);
      }
    } catch (e) {
      if (feedType == 'following') rethrow;
    }

    // Fallback to general /api/videos endpoint only if /api/feed/for-you failed
    final fallback = await _client
        .get(_uri('/api/videos', {'feed_type': 'for_you', ...params}), headers: headers)
        .timeout(const Duration(seconds: 20));
    if (fallback.statusCode != 200) _fail(fallback);
    final body = jsonDecode(fallback.body) as Map<String, dynamic>;
    final list = (body['videos'] as List<dynamic>?) ?? const [];
    return list.whereType<Map<String, dynamic>>().map(_parse).toList();
  }

  @override
  Future<Map<String, dynamic>> toggleLike(String videoId, {String? token}) async {
    final effectiveToken = await _resolveToken(token);
    if (effectiveToken == null || effectiveToken.isEmpty) {
      throw const HttpException('Please log in to like reels.');
    }
    final res = await _client
        .post(
          _uri('/api/videos/${Uri.encodeComponent(videoId)}/like'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $effectiveToken',
          },
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) _fail(res);
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  @override
  Future<int?> recordView(String videoId) async {
    try {
      final res = await _client
          .post(_uri('/api/videos/${Uri.encodeComponent(videoId)}/view'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body);
        if (body is Map<String, dynamic>) {
          return (body['viewsCount'] as num?)?.toInt();
        }
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<List<PostComment>> fetchComments(
    String videoId, {
    String? token,
    String? currentUserId,
  }) async {
    final effectiveToken = await _resolveToken(token);
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (effectiveToken != null && effectiveToken.isNotEmpty)
        'Authorization': 'Bearer $effectiveToken',
    };
    final res = await _client
        .get(
          _uri('/api/videos/${Uri.encodeComponent(videoId)}/comments'),
          headers: headers,
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) _fail(res);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final items = body['comments'] as List<dynamic>? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(
          (c) => PostComment.fromJson(
            c,
            currentUserId: currentUserId,
            baseUrl: baseUrl,
          ),
        )
        .toList();
  }

  @override
  Future<PostComment> addComment(
    String videoId,
    String text, {
    String? parentCommentId,
    String? token,
    String? currentUserId,
  }) async {
    final effectiveToken = await _resolveToken(token);
    if (effectiveToken == null || effectiveToken.isEmpty) {
      throw const HttpException('Please log in to post a comment.');
    }
    final res = await _client
        .post(
          _uri('/api/videos/${Uri.encodeComponent(videoId)}/comments'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $effectiveToken',
          },
          body: jsonEncode({
            'text': text,
            if (parentCommentId != null && parentCommentId.isNotEmpty)
              'parentCommentId': parentCommentId,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200 && res.statusCode != 201) _fail(res);
    return PostComment.fromJson(
      jsonDecode(res.body) as Map<String, dynamic>,
      currentUserId: currentUserId,
      baseUrl: baseUrl,
    );
  }

  @override
  Future<Map<String, dynamic>> toggleCommentLike(
    String commentId, {
    String? token,
  }) async {
    final effectiveToken = await _resolveToken(token);
    if (effectiveToken == null || effectiveToken.isEmpty) {
      throw const HttpException('Please log in to like comments.');
    }
    final res = await _client
        .post(
          _uri('/api/comments/${Uri.encodeComponent(commentId)}/like'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $effectiveToken',
          },
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) _fail(res);
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  @override
  Future<void> deleteComment(String commentId, {String? token}) async {
    final effectiveToken = await _resolveToken(token);
    if (effectiveToken == null || effectiveToken.isEmpty) {
      throw const HttpException('Please log in to delete comments.');
    }
    final res = await _client
        .delete(
          _uri('/api/comments/${Uri.encodeComponent(commentId)}'),
          headers: {'Authorization': 'Bearer $effectiveToken'},
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200 && res.statusCode != 204) _fail(res);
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
    String category = 'Entertainment',
    String audience = 'Public',
    bool allowComments = true,
    bool allowDownloads = true,
    bool allowShare = true,
    String? location,
    String? musicTitle,
    String? snapLensName,
    List<String> taggedUsernames = const [],
    void Function(double progress)? onProgress,
  }) async {
    final effectiveToken = await _resolveToken(token);
    if (effectiveToken == null || effectiveToken.isEmpty) {
      throw const HttpException('Please log in to upload videos.');
    }

    await ApiConfig.selectHealthyBaseUrl();
    final cleanedTags = taggedUsernames
        .map((t) => t.trim().replaceFirst(RegExp(r'^@+'), ''))
        .where((t) => t.isNotEmpty)
        .toList();
    final multipart = http.MultipartRequest('POST', _uri('/api/videos'))
      ..fields.addAll({
        'caption': caption,
        'category': category,
        'audience': audience,
        'allow_comments': '$allowComments',
        'allow_downloads': '$allowDownloads',
        'allow_share': '$allowShare',
        if (location != null && location.trim().isNotEmpty)
          'location': location.trim(),
        if (musicTitle != null && musicTitle.trim().isNotEmpty)
          'music_title': musicTitle.trim(),
        if (snapLensName != null && snapLensName.trim().isNotEmpty)
          'snap_lens_name': snapLensName.trim(),
        if (cleanedTags.isNotEmpty)
          'tagged_usernames': cleanedTags.join(','),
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
        http.MultipartFile.fromBytes(
          'video',
          vBytes,
          filename: 'reel_${DateTime.now().millisecondsSinceEpoch}.mp4',
        ),
      );
      if (thumbnailBytes != null && thumbnailBytes.isNotEmpty) {
        multipart.files.add(
          http.MultipartFile.fromBytes(
            'thumbnail',
            thumbnailBytes,
            filename: 'thumb_${DateTime.now().millisecondsSinceEpoch}.jpg',
          ),
        );
      } else if (thumbnail != null) {
        try {
          final thumbBytes = await thumbnail.readAsBytes();
          multipart.files.add(
            http.MultipartFile.fromBytes(
              'thumbnail',
              thumbBytes,
              filename: 'thumb_${DateTime.now().millisecondsSinceEpoch}.jpg',
            ),
          );
        } catch (_) {}
      }
    } else {
      multipart.files.add(await http.MultipartFile.fromPath('video', video.path));
      if (thumbnail != null && await thumbnail.exists()) {
        multipart.files.add(
          await http.MultipartFile.fromPath('thumbnail', thumbnail.path),
        );
      }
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
    final effectiveToken = await _resolveToken(token);
    if (effectiveToken == null || effectiveToken.isEmpty) {
      throw const HttpException('Please log in to delete videos.');
    }
    final res = await _client
        .delete(
          _uri('/api/videos/${Uri.encodeComponent(post.id)}'),
          headers: {'Authorization': 'Bearer $effectiveToken'},
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200 && res.statusCode != 204) _fail(res);
  }

  @override
  Future<String> deviceId() => readOrCreateDeviceId();
}
