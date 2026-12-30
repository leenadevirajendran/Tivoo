import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../core/utils/server_time.dart';
import '../../auth/presentation/controllers/auth_controller.dart';

/// One saved live (server `LiveRecordingResponse`). Private to its host.
class LiveRecording {
  final String id;
  final String roomId;
  final String title;

  /// recording | ready | failed
  final String status;
  final double durationSeconds;
  final int sizeBytes;

  /// Signed link from the server (relative path); empty until ready.
  final String thumbnailUrl;
  final bool canPostAsReel;
  final int maxReelSeconds;
  final String error;
  final DateTime? endedAt;
  final DateTime? expiresAt;
  final DateTime? createdAt;

  const LiveRecording({
    required this.id,
    required this.roomId,
    this.title = '',
    required this.status,
    this.durationSeconds = 0,
    this.sizeBytes = 0,
    this.thumbnailUrl = '',
    this.canPostAsReel = false,
    this.maxReelSeconds = 900,
    this.error = '',
    this.endedAt,
    this.expiresAt,
    this.createdAt,
  });

  bool get isReady => status == 'ready';
  bool get isSaving => status == 'recording';

  factory LiveRecording.fromJson(Map<String, dynamic> json) => LiveRecording(
        id: json['id']?.toString() ?? '',
        roomId: json['roomId']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        status: json['status']?.toString() ?? 'failed',
        durationSeconds: (json['durationSeconds'] as num?)?.toDouble() ?? 0,
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
        thumbnailUrl: json['thumbnailUrl']?.toString() ?? '',
        canPostAsReel: json['canPostAsReel'] == true,
        maxReelSeconds: (json['maxReelSeconds'] as num?)?.toInt() ?? 900,
        error: json['error']?.toString() ?? '',
        endedAt: parseServerTime(json['endedAt']),
        expiresAt: parseServerTime(json['expiresAt']),
        createdAt: parseServerTime(json['createdAt']),
      );
}

class LiveRecordingList {
  final List<LiveRecording> recordings;
  final int keepDays;

  /// False until the server can record lives (then "Save this live" is hidden).
  final bool enabled;

  const LiveRecordingList({this.recordings = const [], this.keepDays = 30, this.enabled = false});

  factory LiveRecordingList.fromJson(Map<String, dynamic> json) => LiveRecordingList(
        recordings: (json['recordings'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(LiveRecording.fromJson)
            .toList(),
        keepDays: (json['keepDays'] as num?)?.toInt() ?? 30,
        enabled: json['enabled'] == true,
      );
}

class LiveRecordingsException implements Exception {
  final String message;
  const LiveRecordingsException(this.message);
  @override
  String toString() => message;
}

typedef AuthorizedSend = Future<http.Response> Function(String method, String path, {Map<String, dynamic>? body});

/// Calls under `/api/live/recordings`. [send] is the signed-in request (auth controller).
class LiveRecordingsApi {
  final AuthorizedSend send;
  const LiveRecordingsApi(this.send);

  static const _base = '/api/live/recordings';

  Map<String, dynamic> _json(http.Response res) {
    Map<String, dynamic>? data;
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) data = decoded;
    } catch (_) {}
    if (res.statusCode >= 200 && res.statusCode < 300) return data ?? const {};
    final message = data?['detail']?.toString() ?? data?['error']?.toString() ?? '';
    throw LiveRecordingsException(message.isNotEmpty ? message : 'Something went wrong (${res.statusCode}).');
  }

  Future<LiveRecordingList> list() async => LiveRecordingList.fromJson(_json(await send('GET', _base)));

  Future<String> downloadLink(String id) async {
    final url = _json(await send('GET', '$_base/$id/download-link'))['url']?.toString() ?? '';
    if (url.isEmpty) throw const LiveRecordingsException('Could not get the download link.');
    return url;
  }

  /// Posts the recording as a reel; returns the new reel id.
  Future<String> postAsReel(String id, {required String caption, required String audience}) async {
    final data = _json(await send('POST', '$_base/$id/post', body: {'caption': caption, 'audience': audience}));
    return data['id']?.toString() ?? '';
  }

  Future<void> delete(String id) async => _json(await send('DELETE', '$_base/$id'));
}

final liveRecordingsApiProvider = Provider<LiveRecordingsApi>((ref) {
  final auth = ref.read(authControllerProvider.notifier);
  return LiveRecordingsApi((method, path, {body}) => auth.sendAuthorized(method, path, body: body));
});

/// The host's saved lives, and whether saving is available on the server.
final liveRecordingsProvider = FutureProvider.autoDispose<LiveRecordingList>(
  (ref) => ref.read(liveRecordingsApiProvider).list(),
);
