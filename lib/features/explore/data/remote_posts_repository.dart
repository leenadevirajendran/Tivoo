import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:tivoo/core/config/api_config.dart';
import 'package:tivoo/core/services/session_storage.dart';
import 'package:tivoo/features/explore/domain/models/video_post.dart';
import 'package:tivoo/features/video_creator/domain/models/reel_edits.dart';
import 'package:tivoo/features/explore/domain/models/post_comment.dart';
import 'package:tivoo/features/explore/data/local_posts_repository.dart';
import 'package:tivoo/features/explore/data/posts_repository.dart';

/// Talks to the Tivoo FastAPI backend (`backend/app/routers/videos.py`).
class RemotePostsRepository implements PostsRepository {
  final String baseUrl;
  final http.Client _client;
  final Future<String?> Function()? _refreshToken;

  RemotePostsRepository(
    String baseUrl, {
    http.Client? client,
    this._refreshToken,
  }) : baseUrl = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl,
       _client = client ?? http.Client();

  Uri _uri(String path, [Map<String, String>? queryParameters]) {
    final parsed = Uri.parse('$baseUrl$path');
    if (queryParameters == null || queryParameters.isEmpty) return parsed;
    return parsed.replace(queryParameters: queryParameters);
  }

  /// Resolves relative `/media/...` paths against the active backend base URL.
  String _absolute(String? url) {
    final trimmed = url?.trim() ?? '';
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://')) return ApiConfig.upgradeLegacyUrl(trimmed);
    if (trimmed.startsWith('https://') ||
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

  Map<String, String> _headers(String? token) => {
    'Content-Type': 'application/json',
    if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
  };

  /// Runs [call] and retries it once with a refreshed token when the server answers 401.
  /// Public reads ([allowAnonymous]) still load when the session can't be refreshed.
  Future<http.Response> _authorized(
    String? token,
    Future<http.Response> Function(String? token) call, {
    bool allowAnonymous = false,
  }) async {
    final res = await call(token);
    if (res.statusCode != 401 || token == null || token.isEmpty) return res;
    final fresh = await _refreshToken?.call();
    if (fresh != null && fresh.isNotEmpty) return call(fresh);
    return allowAnonymous ? call(null) : res;
  }

  Never _fail(http.Response res) {
    if (res.statusCode == 413) {
      throw const HttpException('This video is too large. Please choose a shorter one.');
    }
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
    String? seed,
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
      if (seed != null && seed.isNotEmpty && feedType != 'following') 'seed': seed,
    };
    final res = await _authorized(
      effectiveToken,
      (t) => _client
          .get(_uri(path, params), headers: _headers(t))
          .timeout(const Duration(seconds: 20)),
      allowAnonymous: feedType != 'following',
    );
    if (feedType == 'following' && res.statusCode == 401) return const [];
    if (res.statusCode != 200) _fail(res);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (body['videos'] as List<dynamic>?) ?? const [];
    return list.whereType<Map<String, dynamic>>().map(_parse).toList();
  }

  @override
  Future<VideoPost> fetchVideo(String videoId, {String? token}) async {
    final effectiveToken = await _resolveToken(token);
    final res = await _authorized(
      effectiveToken,
      (t) => _client
          .get(_uri('/api/videos/${Uri.encodeComponent(videoId)}'), headers: _headers(t))
          .timeout(const Duration(seconds: 15)),
      allowAnonymous: true,
    );
    if (res.statusCode != 200) _fail(res);
    return _parse(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<Map<String, dynamic>> toggleLike(String videoId, {String? token}) async {
    final effectiveToken = await _resolveToken(token);
    if (effectiveToken == null || effectiveToken.isEmpty) {
      throw const HttpException('Please log in to like reels.');
    }
    final res = await _authorized(
      effectiveToken,
      (t) => _client
          .post(_uri('/api/videos/${Uri.encodeComponent(videoId)}/like'), headers: _headers(t))
          .timeout(const Duration(seconds: 15)),
    );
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
    final res = await _authorized(
      effectiveToken,
      (t) => _client
          .get(
            _uri('/api/videos/${Uri.encodeComponent(videoId)}/comments'),
            headers: _headers(t),
          )
          .timeout(const Duration(seconds: 15)),
      allowAnonymous: true,
    );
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
    final res = await _authorized(
      effectiveToken,
      (t) => _client
          .post(
            _uri('/api/videos/${Uri.encodeComponent(videoId)}/comments'),
            headers: _headers(t),
            body: jsonEncode({
              'text': text,
              if (parentCommentId != null && parentCommentId.isNotEmpty)
                'parentCommentId': parentCommentId,
            }),
          )
          .timeout(const Duration(seconds: 15)),
    );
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
    final res = await _authorized(
      effectiveToken,
      (t) => _client
          .post(_uri('/api/comments/${Uri.encodeComponent(commentId)}/like'), headers: _headers(t))
          .timeout(const Duration(seconds: 15)),
    );
    if (res.statusCode != 200) _fail(res);
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  @override
  Future<void> deleteComment(String commentId, {String? token}) async {
    final effectiveToken = await _resolveToken(token);
    if (effectiveToken == null || effectiveToken.isEmpty) {
      throw const HttpException('Please log in to delete comments.');
    }
    final res = await _authorized(
      effectiveToken,
      (t) => _client
          .delete(_uri('/api/comments/${Uri.encodeComponent(commentId)}'), headers: _headers(t))
          .timeout(const Duration(seconds: 15)),
    );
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
    String? musicId,
    double? musicVolume,
    double? originalVolume,
    String? snapLensName,
    List<String> taggedUsernames = const [],
    void Function(double progress)? onProgress,
    ReelEdits? edits,
  }) async {
    final effectiveToken = await _resolveToken(token);
    if (effectiveToken == null || effectiveToken.isEmpty) {
      throw const HttpException('Please log in to upload videos.');
    }

    final cleanedTags = taggedUsernames
        .map((t) => t.trim().replaceFirst(RegExp(r'^@+'), ''))
        .where((t) => t.isNotEmpty)
        .toList();
    final fields = <String, String>{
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
        // The server checks the song, names it on the reel and mixes it in.
        if (musicId != null && musicId.isNotEmpty) ...{
          'music_id': musicId,
          'music_volume': (musicVolume ?? 0.8).clamp(0.0, 1.0).toStringAsFixed(2),
        },
        // The video's own sound (0 = off), with or without a song.
        if (originalVolume != null)
          'original_volume': originalVolume.clamp(0.0, 1.0).toStringAsFixed(2),
        if (snapLensName != null && snapLensName.trim().isNotEmpty)
          'snap_lens_name': snapLensName.trim(),
        if (cleanedTags.isNotEmpty)
          'tagged_usernames': cleanedTags.join(','),
        // Trim, speed and filter: the server bakes them into the reel.
        ...?edits?.toFields(),
    };

    final res = await _authorized(effectiveToken, (t) async {
      final multipart = _UploadRequest(_uri('/api/videos'), onProgress)
        ..fields.addAll(fields)
        ..headers['Authorization'] = 'Bearer $t';
      await _attachFiles(multipart, video, thumbnail, videoBytes, thumbnailBytes);
      final layer = edits?.overlayPng;
      if (layer != null && layer.isNotEmpty) {
        // Text and filter overlay, drawn for the editor's 9:16 frame.
        multipart.files.add(http.MultipartFile.fromBytes('overlay', layer, filename: 'overlay.png'));
      }
      return multipart.sendWith(_client);
    });
    if (res.statusCode != 200 && res.statusCode != 201) _fail(res);
    onProgress?.call(1);
    return _parse(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<void> _attachFiles(
    http.MultipartRequest multipart,
    File video,
    File? thumbnail,
    Uint8List? videoBytes,
    Uint8List? thumbnailBytes,
  ) async {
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
  }

  @override
  Future<void> deletePost(VideoPost post, {String? token}) async {
    final effectiveToken = await _resolveToken(token);
    if (effectiveToken == null || effectiveToken.isEmpty) {
      throw const HttpException('Please log in to delete videos.');
    }
    final res = await _authorized(
      effectiveToken,
      (t) => _client
          .delete(_uri('/api/videos/${Uri.encodeComponent(post.id)}'), headers: _headers(t))
          .timeout(const Duration(seconds: 15)),
    );
    if (res.statusCode != 200 && res.statusCode != 204) _fail(res);
  }

  @override
  Future<String> deviceId() => readOrCreateDeviceId();
}

/// Multipart upload that streams from disk at network speed and reports real progress.
///
/// Aborts when the connection stops moving, so a dropped network shows an error
/// instead of leaving the upload screen stuck forever.
class _UploadRequest extends http.MultipartRequest with http.Abortable {
  static const Duration _sendStallLimit = Duration(minutes: 2);
  static const Duration _serverWaitLimit = Duration(minutes: 5);

  final void Function(double progress)? _onProgress;
  final Completer<void> _abort = Completer<void>();
  Timer? _watchdog;

  _UploadRequest(Uri url, this._onProgress) : super('POST', url);

  @override
  Future<void>? get abortTrigger => _abort.future;

  void _arm(Duration limit) {
    _watchdog?.cancel();
    _watchdog = Timer(limit, () {
      if (!_abort.isCompleted) _abort.complete();
    });
  }

  @override
  http.ByteStream finalize() {
    final total = contentLength;
    var sent = 0;
    return http.ByteStream(
      super.finalize().map((chunk) {
        sent += chunk.length;
        _arm(sent >= total ? _serverWaitLimit : _sendStallLimit);
        if (total > 0) _onProgress?.call((sent / total).clamp(0.0, 0.99));
        return chunk;
      }),
    );
  }

  Future<http.Response> sendWith(http.Client client) async {
    _arm(_sendStallLimit);
    try {
      return await http.Response.fromStream(await client.send(this));
    } on http.RequestAbortedException {
      throw const HttpException('The upload stopped responding. Please try again.');
    } finally {
      _watchdog?.cancel();
    }
  }
}
