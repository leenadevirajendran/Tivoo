import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/config/api_config.dart';
import '../../../core/network/tivoo_http_client.dart';
import '../../../core/services/session_storage.dart';
import '../../live_stream/data/live_api.dart';
import 'party_models.dart';

/// REST calls for chat rooms (`/api/party/...`). The server takes the user from the login
/// token. Errors are thrown as [LiveApiException] with a message safe to show.
class PartyApi {
  PartyApi._();

  static const _timeout = Duration(seconds: 15);

  static Uri _uri(String path) => Uri.parse('${ApiConfig.baseUrl}/api/party$path');
  static Uri _liveUri(String path) => Uri.parse('${ApiConfig.baseUrl}/api/live$path');

  static Future<Map<String, String>> _headers() async {
    final token = await SessionStorage.getAccessToken();
    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  static Future<Map<String, dynamic>> _send(
    Future<http.Response> Function(Map<String, String> headers) call,
  ) async {
    try {
      final res = await call(await _headers()).timeout(_timeout);
      Object? body;
      try {
        body = jsonDecode(res.body);
      } catch (_) {}
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return body is Map<String, dynamic> ? body : const {};
      }
      var message = 'Something went wrong. Please try again.';
      if (body is Map<String, dynamic>) {
        final detail = body['detail'] ?? body['message'];
        if (detail is String && detail.trim().isNotEmpty) message = detail;
      }
      if (res.statusCode == 503) message = 'Chat rooms are not available right now. Please try again later.';
      throw LiveApiException(message, statusCode: res.statusCode);
    } on TimeoutException {
      throw LiveApiException('The connection is slow. Please try again.');
    } on LiveApiException {
      rethrow;
    } catch (_) {
      throw LiveApiException('Could not reach Tivoo. Check your internet connection.');
    }
  }

  static Future<Map<String, dynamic>> _post(String path, [Map<String, dynamic>? body]) =>
      _send((h) => TivooHttpClient.instance.post(_uri(path), headers: h, body: jsonEncode(body ?? const {})));

  static Future<List<PartyRoom>> rooms() async {
    final data = await _send((h) => TivooHttpClient.instance.get(_uri('/rooms'), headers: h));
    return (data['rooms'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(PartyRoom.fromJson)
        .toList();
  }

  static Future<PartyJoin> create({required String topic, String tag = 'Audio Party'}) async =>
      PartyJoin.fromJson(await _post('/rooms', {'topic': topic, 'tag': tag}));

  static Future<PartyRoom> room(String roomId) async =>
      PartyRoom.fromJson(await _send((h) => TivooHttpClient.instance.get(_uri('/rooms/$roomId'), headers: h)));

  static Future<PartyJoin> join(String roomId) async => PartyJoin.fromJson(await _post('/rooms/$roomId/join'));

  /// A fresh LiveKit pass (it can speak only while you're on a seat).
  static Future<LiveConnectInfo> token(String roomId) async =>
      LiveConnectInfo.fromJson(await _post('/rooms/$roomId/token'));

  static Future<PartyRoom> requestSeat(String roomId, {int? seatIndex}) async =>
      PartyRoom.fromJson(await _post('/rooms/$roomId/seat-requests', {'seatIndex': seatIndex}));

  static Future<PartyRoom> cancelRequest(String roomId) async => PartyRoom.fromJson(
      await _send((h) => TivooHttpClient.instance.delete(_uri('/rooms/$roomId/seat-requests'), headers: h)));

  static Future<PartyRoom> approve(String roomId, String userId) async =>
      PartyRoom.fromJson(await _post('/rooms/$roomId/seat-requests/$userId/approve'));

  static Future<PartyRoom> reject(String roomId, String userId) async =>
      PartyRoom.fromJson(await _post('/rooms/$roomId/seat-requests/$userId/reject'));

  static Future<PartyRoom> leaveSeat(String roomId) async =>
      PartyRoom.fromJson(await _post('/rooms/$roomId/seats/leave'));

  static Future<PartyRoom> removeFromSeat(String roomId, int seatIndex) async =>
      PartyRoom.fromJson(await _post('/rooms/$roomId/seats/$seatIndex/remove'));

  static Future<PartyRoom> setMic(String roomId, int seatIndex, bool micOn) async =>
      PartyRoom.fromJson(await _post('/rooms/$roomId/seats/$seatIndex/mic', {'micOn': micOn}));

  static Future<PartyRoom> end(String roomId) async => PartyRoom.fromJson(await _post('/rooms/$roomId/end'));

  /// Leave the room as a listener or speaker (frees your seat on the server).
  static Future<void> leave(String roomId) async {
    await _send((h) => TivooHttpClient.instance.post(_liveUri('/rooms/$roomId/leave'), headers: h));
  }

  /// Host: "still here", so the server doesn't close the room as abandoned.
  static Future<void> heartbeat(String roomId) async {
    await _send((h) => TivooHttpClient.instance.post(_liveUri('/rooms/$roomId/heartbeat'), headers: h));
  }
}
