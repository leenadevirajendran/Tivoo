import '../../../../core/config/api_config.dart';
import '../../../broadcast/domain/models/live_filter.dart';
import 'live_comment.dart';
import '../../../../core/utils/server_time.dart';

DateTime? _date(Object? raw) =>
    parseServerTime(raw);

int _int(Object? raw) => (raw as num?)?.toInt() ?? 0;

/// Host switches that change during a live: `PATCH /api/live/rooms/{id}/settings`
/// response and the `room_settings_updated` socket event.
class LiveRoomSettings {
  final String roomId;
  final bool allowChat;
  final LiveFilter activeFilter;

  const LiveRoomSettings({
    required this.roomId,
    this.allowChat = true,
    this.activeFilter = LiveFilter.none,
  });

  factory LiveRoomSettings.fromJson(Map<String, dynamic> json) => LiveRoomSettings(
        roomId: json['roomId']?.toString() ?? json['id']?.toString() ?? '',
        allowChat: json['allowChat'] != false,
        activeFilter: LiveFilter.fromId(json['activeFilter']?.toString()),
      );
}

/// `POST /api/live/rooms/{id}/pin` response and the `live_pinned` socket event.
/// [pinned] is null when the host unpins.
class LivePinnedMessage {
  final String roomId;
  final LiveComment? pinned;

  const LivePinnedMessage({required this.roomId, this.pinned});

  factory LivePinnedMessage.fromJson(Map<String, dynamic> json) {
    final raw = json['pinnedMessage'];
    return LivePinnedMessage(
      roomId: json['roomId']?.toString() ?? '',
      pinned: raw is Map<String, dynamic>
          ? LiveComment.fromJson(raw, baseUrl: ApiConfig.baseUrl)
          : null,
    );
  }
}

/// One person in `GET /api/live/rooms/{id}/viewers`.
class LiveViewer {
  final String userId;
  final String name;
  final String username;
  final String avatarUrl;
  final bool isVerified;
  final DateTime? joinedAt;

  /// Muted in this live's chat (only filled in for the host).
  final bool isMuted;

  /// When the mute runs out; null while [isMuted] = the rest of the live.
  final DateTime? mutedUntil;

  const LiveViewer({
    required this.userId,
    required this.name,
    required this.username,
    this.avatarUrl = '',
    this.isVerified = false,
    this.joinedAt,
    this.isMuted = false,
    this.mutedUntil,
  });

  String get displayName => username.isNotEmpty ? username : (name.isNotEmpty ? name : 'Viewer');

  factory LiveViewer.fromJson(Map<String, dynamic> json) => LiveViewer(
        userId: json['userId']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        username: json['username']?.toString() ?? '',
        avatarUrl: ApiConfig.resolveMediaUrl(json['avatarUrl']?.toString()),
        isVerified: json['isVerified'] == true,
        joinedAt: _date(json['joinedAt']),
        isMuted: json['isMuted'] == true,
        mutedUntil: _date(json['mutedUntil']),
      );
}

/// A viewer's chat mute in one live (`LiveMuteResponse`, also the `viewer_muted` event).
class LiveMute {
  final String roomId;
  final String userId;
  final bool isMuted;
  final DateTime? mutedUntil;

  const LiveMute({required this.roomId, required this.userId, required this.isMuted, this.mutedUntil});

  factory LiveMute.fromJson(Map<String, dynamic> json) => LiveMute(
        roomId: json['roomId']?.toString() ?? '',
        userId: json['userId']?.toString() ?? '',
        isMuted: json['isMuted'] == true,
        mutedUntil: _date(json['mutedUntil']),
      );
}

/// `GET /api/live/rooms/{id}/viewers`.
class LiveViewerList {
  final String roomId;
  final int viewerCount;
  final List<LiveViewer> viewers;

  const LiveViewerList({required this.roomId, required this.viewerCount, required this.viewers});

  factory LiveViewerList.fromJson(Map<String, dynamic> json) => LiveViewerList(
        roomId: json['roomId']?.toString() ?? '',
        viewerCount: _int(json['viewerCount']),
        viewers: (json['viewers'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(LiveViewer.fromJson)
            .toList(),
      );
}

/// End-of-live numbers for the host: `GET /api/live/rooms/{id}/summary`.
class LiveSummary {
  final String roomId;
  final String status;
  final Duration duration;
  final int peakViewers;
  final int totalViewers;
  final int likesCount;
  final int commentsCount;
  final int newFollowers;
  final int totalGiftsDiamonds;

  /// Stars people spent on gifts in this room.
  final int totalGiftsStars;
  final DateTime? startedAt;
  final DateTime? endedAt;

  /// The saved recording, when the host turned on "Save this live".
  final String? recordingId;

  /// recording | ready | failed, or empty when the live wasn't saved.
  final String recordingStatus;

  const LiveSummary({
    required this.roomId,
    required this.status,
    required this.duration,
    this.peakViewers = 0,
    this.totalViewers = 0,
    this.likesCount = 0,
    this.commentsCount = 0,
    this.newFollowers = 0,
    this.totalGiftsDiamonds = 0,
    this.totalGiftsStars = 0,
    this.startedAt,
    this.endedAt,
    this.recordingId,
    this.recordingStatus = '',
  });

  factory LiveSummary.fromJson(Map<String, dynamic> json) => LiveSummary(
        roomId: json['roomId']?.toString() ?? '',
        status: json['status']?.toString() ?? 'ended',
        duration: Duration(seconds: _int(json['durationSeconds'])),
        peakViewers: _int(json['peakViewers']),
        totalViewers: _int(json['totalViewers']),
        likesCount: _int(json['likesCount']),
        commentsCount: _int(json['commentsCount']),
        newFollowers: _int(json['newFollowers']),
        totalGiftsDiamonds: _int(json['totalGiftsDiamonds']),
        totalGiftsStars: _int(json['totalGiftsStars']),
        startedAt: _date(json['startedAt']),
        endedAt: _date(json['endedAt']),
        recordingId: json['recordingId']?.toString(),
        recordingStatus: json['recordingStatus']?.toString() ?? '',
      );
}
