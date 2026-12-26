import 'party_models.dart';

/// A chat room as the room widgets show it (built from the server's [PartyRoom]).
class ChatRoom {
  final String id;
  final String? hostId;
  final String hostName;
  final String tagline;
  final String tag;
  final String tagIcon;

  /// Host's picture: a web address, or empty for the default picture.
  final String avatar;
  final bool isVerified;
  final bool isVideo;

  /// People on seats (host included).
  final int members;

  /// People in the room right now (listening or speaking).
  final int viewers;

  static const int seatCount = kPartySeatCount;

  const ChatRoom({
    required this.id,
    this.hostId,
    required this.hostName,
    required this.tagline,
    required this.tag,
    required this.avatar,
    required this.members,
    required this.viewers,
    this.tagIcon = '👑',
    this.isVerified = false,
    this.isVideo = false,
  });

  factory ChatRoom.fromParty(PartyRoom room) => ChatRoom(
        id: room.id,
        hostId: room.host.userId,
        hostName: room.host.displayName,
        tagline: room.topic,
        tag: room.tag,
        avatar: room.host.avatarUrl,
        isVerified: room.host.isVerified,
        members: room.seats.length,
        viewers: room.listenerCount,
      );

  String get capacity => '$members/$seatCount';
}

/// Someone on one of the nine seats.
class ChatSeat {
  final String userId;
  final String name;
  final String avatar;
  final bool isHost;
  final bool micOn;

  /// LiveKit hears them talking right now.
  final bool isSpeaking;

  const ChatSeat({
    this.userId = '',
    required this.name,
    required this.avatar,
    this.isHost = false,
    this.micOn = true,
    this.isSpeaking = false,
  });

  factory ChatSeat.fromParty(PartySeat seat, {bool speaking = false}) => ChatSeat(
        userId: seat.user.userId,
        name: seat.user.displayName,
        avatar: seat.user.avatarUrl,
        isHost: seat.isHost,
        micOn: seat.micOn,
        isSpeaking: speaking && seat.micOn,
      );

  String get status {
    if (!micOn) return 'Muted';
    return isSpeaking ? 'Speaking' : (isHost ? 'Host' : 'Listening');
  }

  /// The nine seats in order, empty seats as null.
  static List<ChatSeat?> grid(PartyRoom room, Set<String> speaking) {
    final slots = List<ChatSeat?>.filled(ChatRoom.seatCount, null);
    for (final s in room.seats) {
      if (s.index >= 0 && s.index < slots.length) {
        slots[s.index] = ChatSeat.fromParty(s, speaking: speaking.contains(s.user.userId));
      }
    }
    return slots;
  }
}

/// Someone asking the host for a speaker seat.
class JoinRequest {
  final String userId;
  final String name;
  final String avatar;

  /// Level badge; empty when unknown (the badge is hidden).
  final String level;

  const JoinRequest({this.userId = '', required this.name, required this.avatar, this.level = ''});

  factory JoinRequest.fromParty(PartySeatRequest request) => JoinRequest(
        userId: request.user.userId,
        name: request.user.displayName,
        avatar: request.user.avatarUrl,
      );
}
