import '../../../core/config/api_config.dart';
import '../../../core/utils/server_time.dart';
import '../../live_stream/data/live_api.dart';

/// Chat (party) room models, matching `backend/app/modules/party_rooms/schemas.py`.

const int kPartySeatCount = 9;

/// A person as the party endpoints describe them (`PartyUser`).
class PartyUser {
  final String userId;
  final String name;
  final String username;
  final String avatarUrl;
  final bool isVerified;

  const PartyUser({
    required this.userId,
    required this.name,
    required this.username,
    this.avatarUrl = '',
    this.isVerified = false,
  });

  /// Name shown in the room: the @username, else the full name.
  String get displayName => username.isNotEmpty ? username : (name.isNotEmpty ? name : 'Tivoo user');

  factory PartyUser.fromJson(Map<String, dynamic> json) => PartyUser(
        userId: json['userId']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        username: json['username']?.toString() ?? '',
        avatarUrl: ApiConfig.resolveMediaUrl(json['avatarUrl']?.toString()),
        isVerified: json['isVerified'] == true,
      );
}

/// Someone on a seat (`PartySeatResponse`). Seat 0 is the host's.
class PartySeat {
  final PartyUser user;
  final int index;
  final bool isHost;
  final bool micOn;

  const PartySeat({required this.user, required this.index, this.isHost = false, this.micOn = true});

  factory PartySeat.fromJson(Map<String, dynamic> json) => PartySeat(
        user: PartyUser.fromJson(json),
        index: (json['index'] as num?)?.toInt() ?? 0,
        isHost: json['isHost'] == true,
        micOn: json['micOn'] != false,
      );
}

/// A listener asking for a seat (`PartySeatRequestResponse`).
class PartySeatRequest {
  final String id;
  final PartyUser user;
  final int? seatIndex;
  final String status;
  final DateTime? createdAt;

  const PartySeatRequest({
    required this.id,
    required this.user,
    this.seatIndex,
    this.status = 'pending',
    this.createdAt,
  });

  factory PartySeatRequest.fromJson(Map<String, dynamic> json) => PartySeatRequest(
        id: json['id']?.toString() ?? '',
        user: PartyUser.fromJson(json),
        seatIndex: (json['seatIndex'] as num?)?.toInt(),
        status: json['status']?.toString() ?? 'pending',
        createdAt: parseServerTime(json['createdAt']),
      );
}

/// A room (`PartyRoomResponse`), plus the asker's own view when it comes from
/// `GET /rooms/{id}`, join or a seat action (`PartyRoomDetailResponse`).
class PartyRoom {
  /// The live room id: comments, gifts, viewers, heartbeat and leave use it.
  final String id;
  final PartyUser host;
  final String topic;
  final String tag;
  final String status;
  final int seatCount;
  final List<PartySeat> seats;
  final int listenerCount;
  final DateTime? startedAt;
  final bool allowChat;
  final bool allowGifts;

  final bool isHost;
  final int? mySeatIndex;
  final String? myRequestStatus;
  final List<PartySeatRequest> pendingRequests;

  const PartyRoom({
    required this.id,
    required this.host,
    required this.topic,
    this.tag = 'Audio Party',
    this.status = 'live',
    this.seatCount = kPartySeatCount,
    this.seats = const [],
    this.listenerCount = 0,
    this.startedAt,
    this.allowChat = true,
    this.allowGifts = true,
    this.isHost = false,
    this.mySeatIndex,
    this.myRequestStatus,
    this.pendingRequests = const [],
  });

  bool get isEnded => status == 'ended';
  bool get isSeated => mySeatIndex != null;
  bool get isRequestPending => myRequestStatus == 'pending' && !isSeated;

  PartySeat? seatAt(int index) {
    for (final s in seats) {
      if (s.index == index) return s;
    }
    return null;
  }

  PartySeat? seatOf(String userId) {
    for (final s in seats) {
      if (s.user.userId == userId) return s;
    }
    return null;
  }

  factory PartyRoom.fromJson(Map<String, dynamic> json) => PartyRoom(
        id: json['id']?.toString() ?? '',
        host: PartyUser.fromJson((json['host'] as Map?)?.cast<String, dynamic>() ?? const {}),
        topic: json['topic']?.toString() ?? '',
        tag: json['tag']?.toString() ?? 'Audio Party',
        status: json['status']?.toString() ?? 'live',
        seatCount: (json['seatCount'] as num?)?.toInt() ?? kPartySeatCount,
        seats: _seats(json['seats']),
        listenerCount: (json['listenerCount'] as num?)?.toInt() ?? 0,
        startedAt: parseServerTime(json['startedAt']),
        allowChat: json['allowChat'] != false,
        allowGifts: json['allowGifts'] != false,
        isHost: json['isHost'] == true,
        mySeatIndex: (json['mySeatIndex'] as num?)?.toInt(),
        myRequestStatus: json['myRequestStatus']?.toString(),
        pendingRequests: (json['pendingRequests'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(PartySeatRequest.fromJson)
            .toList(),
      );

  /// Same room with new seats (from `party_seats_updated`); my seat is worked out again.
  PartyRoom withSeats(List<PartySeat> next, {required String? myId}) {
    int? mine;
    for (final s in next) {
      if (s.user.userId == myId) mine = s.index;
    }
    return _copy(seats: next, mySeatIndex: mine, clearMySeat: mine == null);
  }

  PartyRoom withListeners(int count) => _copy(listenerCount: count);

  PartyRoom ended() => _copy(status: 'ended', seats: const [], clearMySeat: true);

  PartyRoom _copy({
    String? status,
    List<PartySeat>? seats,
    int? listenerCount,
    int? mySeatIndex,
    bool clearMySeat = false,
  }) =>
      PartyRoom(
        id: id,
        host: host,
        topic: topic,
        tag: tag,
        status: status ?? this.status,
        seatCount: seatCount,
        seats: seats ?? this.seats,
        listenerCount: listenerCount ?? this.listenerCount,
        startedAt: startedAt,
        allowChat: allowChat,
        allowGifts: allowGifts,
        isHost: isHost,
        mySeatIndex: clearMySeat ? null : (mySeatIndex ?? this.mySeatIndex),
        myRequestStatus: myRequestStatus,
        pendingRequests: pendingRequests,
      );

  static List<PartySeat> _seats(Object? raw) => (raw as List? ?? const [])
      .whereType<Map<String, dynamic>>()
      .map(PartySeat.fromJson)
      .toList();

  static List<PartySeat> seatsFromEvent(Object? raw) => _seats(raw);
}

/// `POST /rooms` and `POST /rooms/{id}/join`: the room and a LiveKit pass.
class PartyJoin {
  final PartyRoom room;
  final LiveConnectInfo rtc;

  const PartyJoin({required this.room, required this.rtc});

  factory PartyJoin.fromJson(Map<String, dynamic> json) => PartyJoin(
        room: PartyRoom.fromJson((json['room'] as Map?)?.cast<String, dynamic>() ?? const {}),
        rtc: LiveConnectInfo.fromJson((json['rtc'] as Map?)?.cast<String, dynamic>() ?? const {}),
      );
}

/// `party_seat_request_updated` (to the asker and the host).
class PartyRequestUpdate {
  final String roomId;
  final String userId;
  final String status; // approved | rejected | cancelled | removed
  final int? seatIndex;

  const PartyRequestUpdate({required this.roomId, required this.userId, required this.status, this.seatIndex});

  factory PartyRequestUpdate.fromJson(Map<String, dynamic> json) => PartyRequestUpdate(
        roomId: json['roomId']?.toString() ?? '',
        userId: json['userId']?.toString() ?? '',
        status: json['status']?.toString() ?? '',
        seatIndex: (json['seatIndex'] as num?)?.toInt(),
      );
}
