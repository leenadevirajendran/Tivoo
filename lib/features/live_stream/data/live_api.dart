import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/config/api_config.dart';
import '../../../core/network/tivoo_http_client.dart';
import '../../../core/services/session_storage.dart';
import '../../broadcast/domain/models/live_filter.dart';
import '../domain/models/live_room_models.dart';

/// Thrown when a live call fails; [message] is safe to show to the user.
class LiveApiException implements Exception {
  LiveApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// What LiveKit needs to connect: `POST /rooms/{id}/host-token` or `/join`.
class LiveConnectInfo {
  const LiveConnectInfo({
    required this.serverUrl,
    required this.token,
    required this.role,
    required this.provider,
  });

  final String serverUrl;
  final String token;
  final String role;
  final String provider;

  factory LiveConnectInfo.fromJson(Map<String, dynamic> json) => LiveConnectInfo(
        serverUrl: json['serverUrl']?.toString() ?? '',
        token: json['token']?.toString() ?? '',
        role: json['role']?.toString() ?? 'viewer',
        provider: json['provider']?.toString() ?? 'livekit',
      );

  bool get canConnect => provider == 'livekit' && serverUrl.isNotEmpty && token.isNotEmpty;
}

/// REST calls for the Live Stream screens (`/api/live/...`). The server takes the user from the
/// login token, never from what the app sends.
class LiveApi {
  LiveApi._();

  static const _timeout = Duration(seconds: 15);

  static Future<Map<String, String>> _headers() async {
    final token = await SessionStorage.getAccessToken();
    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  static Uri _uri(String path) => Uri.parse('${ApiConfig.baseUrl}/api/live$path');

  static Map<String, dynamic> _decode(http.Response res) {
    Object? body;
    try {
      body = jsonDecode(res.body);
    } catch (_) {
      body = null;
    }
    if (res.statusCode >= 200 && res.statusCode < 300 && body is Map<String, dynamic>) {
      return body;
    }
    var message = 'Something went wrong. Please try again.';
    if (body is Map<String, dynamic>) {
      final detail = body['detail'] ?? body['message'];
      if (detail is String && detail.trim().isNotEmpty) message = detail;
    }
    if (res.statusCode == 503) message = 'Live video is not available right now. Please try again later.';
    throw LiveApiException(message, statusCode: res.statusCode);
  }

  static Future<Map<String, dynamic>> _post(String path, [Map<String, dynamic>? body]) async {
    try {
      final res = await TivooHttpClient.instance
          .post(_uri(path), headers: await _headers(), body: body == null ? null : jsonEncode(body))
          .timeout(_timeout);
      return _decode(res);
    } on TimeoutException {
      throw LiveApiException('The connection is slow. Please try again.');
    } on LiveApiException {
      rethrow;
    } catch (_) {
      throw LiveApiException('Could not reach Tivoo. Check your internet connection.');
    }
  }

  static Future<Map<String, dynamic>> _get(String path) async {
    try {
      final res = await TivooHttpClient.instance.get(_uri(path), headers: await _headers()).timeout(_timeout);
      return _decode(res);
    } on TimeoutException {
      throw LiveApiException('The connection is slow. Please try again.');
    } on LiveApiException {
      rethrow;
    } catch (_) {
      throw LiveApiException('Could not reach Tivoo. Check your internet connection.');
    }
  }

  /// Host: permission to send camera and microphone.
  static Future<LiveConnectInfo> hostToken(String roomId) async =>
      LiveConnectInfo.fromJson(await _post('/rooms/$roomId/host-token'));

  /// Viewer: counts you as watching and returns a watch-only token.
  static Future<LiveConnectInfo> join(String roomId) async =>
      LiveConnectInfo.fromJson(await _post('/rooms/$roomId/join'));

  static Future<LiveRoomSettings> updateSettings(
    String roomId, {
    bool? allowChat,
    LiveFilter? filter,
  }) async {
    try {
      final res = await TivooHttpClient.instance
          .patch(
            _uri('/rooms/$roomId/settings'),
            headers: await _headers(),
            body: jsonEncode({
              'allowChat': ?allowChat,
              'activeFilter': ?filter?.id,
            }),
          )
          .timeout(_timeout);
      return LiveRoomSettings.fromJson(_decode(res));
    } on TimeoutException {
      throw LiveApiException('The connection is slow. Please try again.');
    } on LiveApiException {
      rethrow;
    } catch (_) {
      throw LiveApiException('Could not reach Tivoo. Check your internet connection.');
    }
  }

  /// Host: pin a comment for everyone, or pass null to unpin.
  static Future<LivePinnedMessage> pin(String roomId, String? messageId) async =>
      LivePinnedMessage.fromJson(await _post('/rooms/$roomId/pin', {'messageId': messageId}));

  static Future<LiveViewerList> viewers(String roomId) async =>
      LiveViewerList.fromJson(await _get('/rooms/$roomId/viewers'));

  /// Host: remove a viewer from this live. They can't rejoin or comment in it.
  static Future<void> removeViewer(String roomId, String userId) async {
    await _post('/rooms/$roomId/viewers/$userId/remove');
  }

  /// Host: stop a viewer commenting for [minutes] (5 or 60), or the rest of the live (null).
  static Future<LiveMute> muteViewer(String roomId, String userId, {int? minutes}) async =>
      LiveMute.fromJson(await _post('/rooms/$roomId/viewers/$userId/mute', {'minutes': minutes}));

  /// Host: let a muted viewer comment again.
  static Future<LiveMute> unmuteViewer(String roomId, String userId) async {
    try {
      final res = await TivooHttpClient.instance
          .delete(_uri('/rooms/$roomId/viewers/$userId/mute'), headers: await _headers())
          .timeout(_timeout);
      return LiveMute.fromJson(_decode(res));
    } on TimeoutException {
      throw LiveApiException('The connection is slow. Please try again.');
    } on LiveApiException {
      rethrow;
    } catch (_) {
      throw LiveApiException('Could not reach Tivoo. Check your internet connection.');
    }
  }

  static Future<LiveSummary> summary(String roomId) async =>
      LiveSummary.fromJson(await _get('/rooms/$roomId/summary'));
}
