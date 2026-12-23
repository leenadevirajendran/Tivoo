import '../../../core/config/api_config.dart';
import '../../../core/utils/server_time.dart';

/// Battle lengths the server accepts (seconds): 3, 5 or 10 minutes.
const List<int> kPkDurations = [180, 300, 600];
const int kPkDefaultDuration = 300;

/// Where a battle stands (backend `PkBattleResponse.status`).
enum PkBattleStatus {
  /// Invite sent, waiting for an answer (30 s).
  pending,
  active,
  ended,
  declined,
  cancelled,
  expired;

  static PkBattleStatus fromId(String? raw) => PkBattleStatus.values.firstWhere(
        (s) => s.name == raw,
        orElse: () => PkBattleStatus.ended,
      );

  /// An invite that is no longer waiting and never became a battle.
  bool get isClosedInvite =>
      this == PkBattleStatus.declined || this == PkBattleStatus.cancelled || this == PkBattleStatus.expired;
}

int _int(Object? v) => (v as num?)?.toInt() ?? 0;
String _str(Object? v) => v?.toString() ?? '';

/// Someone who sent gifts to one side, with the points they added (backend `PkGifterSummary`).
class PkTopGifter {
  const PkTopGifter({
    required this.id,
    required this.name,
    required this.username,
    required this.avatarUrl,
    required this.points,
  });

  final String id;
  final String name;
  final String username;
  final String avatarUrl;
  final int points;

  factory PkTopGifter.fromJson(Map<String, dynamic> json) => PkTopGifter(
        id: _str(json['id']),
        name: _str(json['name']),
        username: _str(json['username']),
        avatarUrl: ApiConfig.resolveMediaUrl(json['avatarUrl']?.toString()),
        points: _int(json['points']),
      );

  String get displayName => username.isNotEmpty ? username : (name.isNotEmpty ? name : 'Tivoo user');
}

/// One host in a battle (backend `PkHostSummary`).
class PkSide {
  const PkSide({
    required this.id,
    required this.name,
    required this.username,
    required this.avatarUrl,
    required this.coverUrl,
    required this.roomId,
    required this.score,
    this.topGifters = const [],
  });

  final String id;
  final String name;
  final String username;
  final String avatarUrl;
  final String coverUrl;
  final String? roomId;
  final int score;
  final List<PkTopGifter> topGifters;

  factory PkSide.fromJson(Map<String, dynamic> json) => PkSide(
        id: _str(json['id']),
        name: _str(json['name']),
        username: _str(json['username']),
        avatarUrl: ApiConfig.resolveMediaUrl(json['avatarUrl']?.toString()),
        coverUrl: ApiConfig.resolveMediaUrl(json['coverUrl']?.toString()),
        roomId: (json['roomId']?.toString() ?? '').isEmpty ? null : json['roomId'].toString(),
        score: _int(json['score']),
        topGifters: (json['topGifters'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(PkTopGifter.fromJson)
            .toList(),
      );

  String get displayName => name.isNotEmpty ? name : (username.isNotEmpty ? username : 'Tivoo user');
}

/// A PK battle as the server sends it (REST and `pk_started` / `pk_score_updated` / `pk_ended`).
class PkBattle {
  const PkBattle({
    required this.id,
    required this.status,
    required this.durationSeconds,
    required this.secondsLeft,
    required this.hostA,
    required this.hostB,
    this.winnerId,
    this.isDraw = false,
    this.startedAt,
    this.endsAt,
    this.endedAt,
    this.inviteExpiresAt,
    this.resultEndsAt,
    this.endedEarly = false,
    this.receivedAt,
  });

  final String id;
  final PkBattleStatus status;
  final int durationSeconds;

  /// Seconds left when the server sent this; use [remaining] for a ticking clock.
  final int secondsLeft;
  final PkSide hostA;
  final PkSide hostB;
  final String? winnerId;
  final bool isDraw;
  final DateTime? startedAt;
  final DateTime? endsAt;
  final DateTime? endedAt;
  final DateTime? inviteExpiresAt;
  final DateTime? resultEndsAt;
  final bool endedEarly;

  /// When this copy arrived, so the clock follows the server even if the phone's time is off.
  final DateTime? receivedAt;

  factory PkBattle.fromJson(Map<String, dynamic> json) => PkBattle(
        id: _str(json['id']),
        status: PkBattleStatus.fromId(json['status']?.toString()),
        durationSeconds: _int(json['durationSeconds']),
        secondsLeft: _int(json['secondsLeft']),
        hostA: PkSide.fromJson((json['hostA'] as Map?)?.cast<String, dynamic>() ?? const {}),
        hostB: PkSide.fromJson((json['hostB'] as Map?)?.cast<String, dynamic>() ?? const {}),
        winnerId: (json['winnerId']?.toString() ?? '').isEmpty ? null : json['winnerId'].toString(),
        isDraw: json['isDraw'] == true,
        startedAt: parseServerTime(json['startedAt']),
        endsAt: parseServerTime(json['endsAt']),
        endedAt: parseServerTime(json['endedAt']),
        inviteExpiresAt: parseServerTime(json['inviteExpiresAt']),
        resultEndsAt: parseServerTime(json['resultEndsAt']),
        endedEarly: json['endedEarly'] == true,
        receivedAt: DateTime.now(),
      );

  bool get isActive => status == PkBattleStatus.active;
  bool get isEnded => status == PkBattleStatus.ended;
  bool get isPending => status == PkBattleStatus.pending;

  /// Time left right now, counted from the server's `secondsLeft` when it arrived.
  Duration remaining([DateTime? now]) {
    if (!isActive) return Duration.zero;
    final since = (now ?? DateTime.now()).difference(receivedAt ?? DateTime.now());
    final left = Duration(seconds: secondsLeft) - since;
    return left.isNegative ? Duration.zero : left;
  }

  /// The side whose live [roomId] is, or null if that live isn't in this battle.
  PkSide? sideForRoom(String roomId) =>
      hostA.roomId == roomId ? hostA : (hostB.roomId == roomId ? hostB : null);

  PkSide? opponentOfRoom(String roomId) =>
      hostA.roomId == roomId ? hostB : (hostB.roomId == roomId ? hostA : null);

  PkSide? sideOf(String userId) => hostA.id == userId ? hostA : (hostB.id == userId ? hostB : null);

  PkSide? opponentOf(String userId) => hostA.id == userId ? hostB : (hostB.id == userId ? hostA : null);

  bool involves(String userId) => hostA.id == userId || hostB.id == userId;

  PkSide? get winner => winnerId == null ? null : sideOf(winnerId!);
}

/// Answer to a random-match request (backend `PkQueueMatchResponse`).
class PkQueueResult {
  const PkQueueResult({required this.matched, required this.queueStatus, this.battle});

  final bool matched;

  /// waiting | matched | cancelled
  final String queueStatus;
  final PkBattle? battle;

  factory PkQueueResult.fromJson(Map<String, dynamic> json) => PkQueueResult(
        matched: json['matched'] == true,
        queueStatus: _str(json['queueStatus']),
        battle: json['battle'] is Map<String, dynamic>
            ? PkBattle.fromJson(json['battle'] as Map<String, dynamic>)
            : null,
      );
}

/// Watch-only pass to the opponent's live (backend `PkMediaResponse`).
class PkMedia {
  const PkMedia({
    required this.battleId,
    required this.provider,
    required this.roomId,
    required this.hostId,
    required this.identity,
    required this.token,
    required this.serverUrl,
  });

  final String battleId;
  final String provider;
  final String roomId;
  final String hostId;
  final String identity;
  final String token;
  final String serverUrl;

  factory PkMedia.fromJson(Map<String, dynamic> json) => PkMedia(
        battleId: _str(json['battleId']),
        provider: _str(json['provider']),
        roomId: _str(json['roomId']),
        hostId: _str(json['hostId']),
        identity: _str(json['identity']),
        token: _str(json['token']),
        serverUrl: _str(json['serverUrl']),
      );

  bool get canConnect => provider == 'livekit' && serverUrl.isNotEmpty && token.isNotEmpty;
}

/// `pk_invite_updated`: an invite stopped waiting (declined, cancelled or expired).
class PkInviteUpdate {
  const PkInviteUpdate({required this.battleId, required this.status, required this.hostAId, required this.hostBId});

  final String battleId;
  final PkBattleStatus status;
  final String hostAId;
  final String hostBId;

  factory PkInviteUpdate.fromJson(Map<String, dynamic> json) => PkInviteUpdate(
        battleId: _str(json['battleId']),
        status: PkBattleStatus.fromId(json['status']?.toString()),
        hostAId: _str(json['hostAId']),
        hostBId: _str(json['hostBId']),
      );
}
