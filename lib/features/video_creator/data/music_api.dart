import 'dart:async';
import 'dart:convert';

import '../../../core/config/api_config.dart';
import '../../../core/network/tivoo_http_client.dart';
import '../../../core/services/session_storage.dart';
import '../domain/models/music_track.dart';

class MusicApiException implements Exception {
  MusicApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Free songs for the video editor: `GET /api/music?q=&mood=`.
class MusicApi {
  MusicApi._();

  static Future<MusicList> list({String? query, String? mood}) async {
    final token = await SessionStorage.getAccessToken();
    final params = <String, String>{
      if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
      if (mood != null && mood.isNotEmpty) 'mood': mood,
    };
    final uri = Uri.parse('${ApiConfig.baseUrl}/api/music').replace(queryParameters: params.isEmpty ? null : params);
    try {
      final res = await TivooHttpClient.instance.get(uri, headers: {
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 15));
      if (res.statusCode == 401) throw MusicApiException('Please log in to add music.');
      if (res.statusCode != 200) throw MusicApiException('Could not load songs. Please try again.');
      final body = jsonDecode(res.body);
      if (body is! Map<String, dynamic>) throw MusicApiException('Could not load songs. Please try again.');
      return MusicList.fromJson(body);
    } on MusicApiException {
      rethrow;
    } on TimeoutException {
      throw MusicApiException('The connection is slow. Please try again.');
    } catch (_) {
      throw MusicApiException('Could not reach Tivoo. Check your internet connection.');
    }
  }
}
