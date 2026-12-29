import '../../../../core/config/api_config.dart';

/// A free song from `GET /api/music` (matches `MusicTrackResponse` in the backend).
class MusicTrack {
  const MusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.mood,
    required this.durationSeconds,
    required this.url,
    required this.credit,
    required this.licenseUrl,
  });

  final String id;
  final String title;
  final String artist;
  final String mood;
  final double durationSeconds;

  /// Where the song can be played from (already a full address).
  final String url;

  /// The licence credit to show under the song (CC BY needs it).
  final String credit;
  final String licenseUrl;

  /// "Title – Artist", the same name the server saves on the reel.
  String get displayTitle => artist.isEmpty ? title : '$title – $artist';

  /// "2:35"
  String get durationLabel {
    final total = durationSeconds.round();
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  factory MusicTrack.fromJson(Map<String, dynamic> json) => MusicTrack(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        artist: json['artist']?.toString() ?? '',
        mood: json['mood']?.toString() ?? '',
        durationSeconds: (json['durationSeconds'] as num?)?.toDouble() ?? 0,
        url: ApiConfig.resolveMediaUrl(json['url']?.toString()),
        credit: json['credit']?.toString() ?? '',
        licenseUrl: json['licenseUrl']?.toString() ?? '',
      );
}

/// One page of songs plus the moods that have songs (`MusicListResponse`).
class MusicList {
  const MusicList({required this.items, required this.moods});

  final List<MusicTrack> items;
  final List<String> moods;

  factory MusicList.fromJson(Map<String, dynamic> json) => MusicList(
        items: (json['items'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => MusicTrack.fromJson(Map<String, dynamic>.from(e)))
            .where((t) => t.id.isNotEmpty && t.url.isNotEmpty)
            .toList(),
        moods: (json['moods'] as List? ?? const []).map((e) => e.toString()).toList(),
      );
}
