import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/config/api_config.dart';
import '../../../core/network/tivoo_http_client.dart';
import '../../../core/services/session_storage.dart';
import '../../live_stream/data/live_api.dart' show LiveApiException;
import '../domain/pk_battle_models.dart';

/// REST calls for PK battles (`/api/pk/...`). The server takes the user from the login token;
/// it owns the clock, the score and the result.
class PkApi {
  PkApi._();

  static const _timeout = Duration(seconds: 15);

  static Future<Map<String, String>> _headers() async {
    final token = await SessionStorage.getAccessToken();
    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  static Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('${ApiConfig.baseUrl}/api/pk$path').replace(queryParameters: query);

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
    throw LiveApiException(message, statusCode: res.statusCode);
  }

  static Future<Map<String, dynamic>> _send(Future<http.Response> Function(Map<String, String> h) call) async {
    try {
      final res = await call(await _headers()).timeout(_timeout);
      return _decode(res);
    } on TimeoutException {
      throw LiveApiException('The connection is slow. Please try again.');
    } on LiveApiException {
      rethrow;
    } catch (_) {
      throw LiveApiException('Could not reach Tivoo. Check your internet connection.');
    }
  }

  static Future<Map<String, dynamic>> _post(String path, [Map<String, dynamic>? body]) => _send(
        (h) => TivooHttpClient.instance.post(_uri(path), headers: h, body: jsonEncode(body ?? const {})),
      );

  static Future<Map<String, dynamic>> _get(String path, [Map<String, String>? query]) =>
      _send((h) => TivooHttpClient.instance.get(_uri(path, query), headers: h));

  /// Invite a live host to a battle. [roomId] is your own live.
  static Future<PkBattle> invite({
    required String opponentUserId,
    required String roomId,
    String? opponentRoomId,
    int durationSeconds = kPkDefaultDuration,
  }) async =>
      PkBattle.fromJson(await _post('/challenges', {
        'opponentUserId': opponentUserId,
        'roomId': roomId,
        'opponentRoomId': ?opponentRoomId,
        'durationSeconds': durationSeconds,
      }));

  static Future<PkBattle> accept(String battleId, {required String roomId}) async =>
      PkBattle.fromJson(await _post('/battles/$battleId/accept', {'roomId': roomId}));

  /// Decline an invite you got, or cancel one you sent.
  static Future<PkBattle> decline(String battleId) async =>
      PkBattle.fromJson(await _post('/battles/$battleId/decline'));

  static Future<PkBattle> end(String battleId) async => PkBattle.fromJson(await _post('/battles/$battleId/end'));

  /// Random match. Call again every ~30 s while searching, so the server knows you're still there.
  static Future<PkQueueResult> joinQueue({required String roomId, int durationSeconds = kPkDefaultDuration}) async =>
      PkQueueResult.fromJson(await _post('/queue/join', {'roomId': roomId, 'durationSeconds': durationSeconds}));

  static Future<void> leaveQueue() async {
    await _send((h) => TivooHttpClient.instance.delete(_uri('/queue/leave'), headers: h));
  }

  static Future<PkBattle> battle(String battleId) async => PkBattle.fromJson(await _get('/battles/$battleId'));

  static Future<List<PkBattle>> activeBattles() async {
    final data = await _get('/battles', {'status_filter': 'active'});
    return (data['battles'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(PkBattle.fromJson)
        .toList();
  }

  /// Watch-only pass to the other host's live, for someone in [roomId].
  static Future<PkMedia> media(String battleId, {required String roomId}) async =>
      PkMedia.fromJson(await _get('/battles/$battleId/media', {'roomId': roomId}));
}
