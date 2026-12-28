import 'dart:async';

import 'package:tivoo/core/services/share_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/screen_awake.dart';
import '../../core/theme/luxe_theme.dart';
import '../../core/widgets/comment_action_sheet.dart';
import '../../core/widgets/tivoo_share_sheet.dart';
import '../home/domain/models/live_stream_card_model.dart';
import '../home/presentation/widgets/streamer_id_profile_sheet.dart';
import '../live_stream/domain/models/gift_item.dart';
import '../live_stream/domain/models/live_comment.dart';
import '../live_stream/presentation/widgets/active_gift_animation_overlay.dart';
import '../live_stream/presentation/widgets/floating_hearts_overlay.dart';
import '../live_stream/presentation/widgets/floating_stars_overlay.dart';
import '../live_stream/presentation/widgets/gift_bottom_sheet.dart';
import '../messages/presentation/controllers/messages_controller.dart';
import '../profile/presentation/controllers/follow_controller.dart';
import '../profile/presentation/widgets/instagram_follow_actions_sheet.dart';
import 'data/chat_room_data.dart';
import 'data/party_models.dart';
import 'presentation/chat_room_controller.dart';
import 'widgets/chat_room_common.dart';
import 'widgets/create_room_sheet.dart';
import 'widgets/room_dialogs.dart';
import 'widgets/room_ended_view.dart';
import 'widgets/room_list_view.dart';
import 'widgets/room_stage_view.dart';

/// Chat rooms: the list of open rooms, inside a room (nine seats, comments, gifts,
/// audio), "End room?" / "Leave room?", and the room-ended summary.
///
/// Everything comes from the server through [ChatRoomController]: who is on which seat,
/// seat requests and approvals, mics, comments, gifts and listener counts.
class ChatRoomPartyScreen extends ConsumerStatefulWidget {
  /// Kept for callers; the screen always opens on the room list.
  final int initialStage;
  final VoidCallback? onBack;

  /// Join this room straight away (from an invite). Falls back to the room list if it
  /// has ended or can't be joined.
  final String? openRoomId;

  const ChatRoomPartyScreen({super.key, this.initialStage = 1, this.onBack, this.openRoomId});

  @override
  ConsumerState<ChatRoomPartyScreen> createState() => _ChatRoomPartyScreenState();
}

class _ChatRoomPartyScreenState extends ConsumerState<ChatRoomPartyScreen> {
  final _giftKey = GlobalKey<ActiveGiftAnimationOverlayState>();
  final _heartsKey = GlobalKey<FloatingHeartsOverlayState>();
  final _starsKey = GlobalKey<FloatingStarsOverlayState>();
  final List<GlobalKey> _seatKeys = List.generate(kPartySeatCount, (_) => GlobalKey());

  bool _confirmLeave = false;
  int _selectedSeatIndex = 0;
  bool _isCommentsPaused = false;
  final Set<String> _hiddenCommentIds = {};
  final Set<String> _reportedCommentIds = {};

  ChatRoomController get _controller => ref.read(chatRoomControllerProvider.notifier);
  PartyRoom? get _room => ref.read(chatRoomControllerProvider).room;
  String get _myId => _controller.myId ?? '';

  @override
  void initState() {
    super.initState();
    ScreenAwake.acquire();
    final roomId = widget.openRoomId?.trim() ?? '';
    if (roomId.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || ref.read(chatRoomControllerProvider).room?.id == roomId) return;
        final ok = await _controller.open(roomId);
        if (ok && mounted) setState(() => _selectedSeatIndex = 0);
      });
    }
  }

  @override
  void dispose() {
    ScreenAwake.release();
    super.dispose();
  }

  void _exit() {
    if (widget.onBack != null) {
      widget.onBack!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  // --- Room list ------------------------------------------------------------

  Future<void> _openRoom(ChatRoom room) async {
    final ok = await _controller.open(room.id);
    if (ok && mounted) setState(() => _selectedSeatIndex = 0);
  }

  void _createRoom() {
    CreateRoomSheet.show(context, (topic) async {
      final ok = await _controller.create(topic);
      if (ok && mounted) {
        setState(() => _selectedSeatIndex = 0);
        showChatToast(context, '🎉 Chat room created! You are the host.');
      }
    });
  }

  // --- Seats and requests ---------------------------------------------------

  /// The floating "Join" button: ask for any free seat, or manage a pending ask.
  void _onJoinConversation() {
    final room = _room;
    if (room == null || room.isSeated) return;
    if (room.isRequestPending) {
      showRequestPendingSheet(context, hostName: room.host.displayName, onCancel: _controller.cancelRequest);
      return;
    }
    unawaited(_controller.requestSeat());
  }

  void _onSeatTap(int index) {
    final room = _room;
    if (room == null) return;
    final seat = room.seatAt(index);
    if (seat != null) {
      setState(() => _selectedSeatIndex = index);
      _openSeatSheet(seat);
      return;
    }
    // Empty seat: listeners ask for it, people already on a seat invite friends.
    if (room.isSeated) {
      _inviteFriends();
    } else if (room.isRequestPending) {
      showRequestPendingSheet(context, hostName: room.host.displayName, onCancel: _controller.cancelRequest);
    } else {
      unawaited(_controller.requestSeat(seatIndex: index == 0 ? null : index));
    }
  }

  void _openSeatSheet(PartySeat seat) {
    final room = _room;
    if (room == null) return;
    final isMe = seat.user.userId == _myId;
    final rel = ref.read(followControllerProvider.notifier).getRelationship(
          seat.user.userId,
          defaultName: seat.user.displayName,
          defaultAvatar: seat.user.avatarUrl,
        );
    final live = ref.read(followControllerProvider)[seat.user.userId] ?? rel;
    final chatSeat = ChatSeat.fromParty(seat);

    VoidCallback? toggleMic;
    if (isMe) {
      toggleMic = _controller.toggleMic;
    } else if (room.isHost && seat.micOn) {
      toggleMic = () => _controller.muteSeat(seat.index);
    }

    showSeatSheet(
      context,
      seat: chatSeat,
      isMe: isMe,
      isFollowing: live.isFollowingOrMutual,
      isRequested: live.isRequested,
      onGift: () => _openGifts(initialRecipientId: seat.user.userId),
      onStar: () => _openGifts(initialRecipientId: seat.user.userId),
      onToggleMic: toggleMic,
      onFollow: () => _handleFollowUser(seat.user),
      onViewProfile: () => _openProfile(seat.user),
      isHostWhoCreated: room.isHost,
      onMoveToAudience: room.isHost && !seat.isHost ? () => _controller.removeFromSeat(seat.index) : null,
      onLeaveSeat: isMe && !seat.isHost ? _controller.leaveSeat : null,
      onRemove: () => _removePerson(seat.user, isSpeaker: true),
    );
  }

  void _reviewRequests() {
    final room = _room;
    if (room == null || room.pendingRequests.isEmpty) return;
    var closing = false;
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        void close() {
          // Only pop this panel, and only once (it may already be gone).
          if (closing || ModalRoute.of(dialogContext)?.isCurrent != true) return;
          closing = true;
          Navigator.of(dialogContext).pop();
        }

        // Rebuilds as requests arrive, are cancelled or are handled.
        return Consumer(
          builder: (context, ref, _) {
            final s = ref.watch(chatRoomControllerProvider);
            final live = s.room;
            if (live == null || s.ended || live.pendingRequests.isEmpty) {
              // Nothing left to review: close by itself.
              WidgetsBinding.instance.addPostFrameCallback((_) => close());
            }
            return JoinRequestsPanel(
              requests: [for (final r in live?.pendingRequests ?? const <PartySeatRequest>[]) JoinRequest.fromParty(r)],
              freeSeats: live == null ? 0 : live.seatCount - live.seats.length,
              onAccept: (r) => _controller.approve(r.userId),
              onReject: (r) => _controller.reject(r.userId),
              onClose: close,
            );
          },
        );
      },
    ).then((_) => closing = true);
  }

  void _removePerson(PartyUser user, {bool isSpeaker = false}) {
    final room = _room;
    if (room == null || !room.isHost) {
      showChatToast(context, 'Only the host can remove people.');
      return;
    }
    if (user.userId == room.host.userId) return;
    showRemovePersonDialog(
      context,
      name: user.displayName,
      avatar: user.avatarUrl,
      isSpeaker: isSpeaker,
      onConfirm: () async {
        await _controller.removePerson(user.userId);
        if (mounted) showChatToast(context, '${user.displayName} was removed from the room');
      },
    );
  }

  Future<void> _openRoomMembers() async {
    final room = _room;
    if (room == null) return;
    final members = <RoomMemberItem>[
      for (final s in room.seats)
        RoomMemberItem(
          id: s.user.userId,
          name: s.user.displayName,
          avatar: s.user.avatarUrl,
          role: s.isHost ? 'Host' : 'Speaker',
          isHost: s.isHost,
          isSpeaker: !s.isHost,
          seatIndex: s.index,
        ),
    ];
    try {
      final listeners = await _controller.listeners();
      final seated = {for (final s in room.seats) s.user.userId};
      for (final v in listeners) {
        if (seated.contains(v.userId)) continue;
        members.add(RoomMemberItem(
          id: v.userId,
          name: v.username.isNotEmpty ? v.username : v.name,
          avatar: v.avatarUrl,
          role: 'Listener',
        ));
      }
    } catch (_) {}
    if (!mounted) return;
    PartyUser userOf(RoomMemberItem item) => PartyUser(
          userId: item.id,
          name: item.name,
          username: item.name,
          avatarUrl: item.avatar,
        );
    showRoomMembersSheet(
      context,
      members: members,
      isHostWhoCreated: room.isHost,
      onRemoveMember: (item) => _removePerson(userOf(item), isSpeaker: item.isSpeaker),
      onViewProfile: (item) => _openProfile(userOf(item)),
    );
  }

  // --- People ---------------------------------------------------------------

  void _openProfile(PartyUser user) {
    final rel = ref.read(followControllerProvider)[user.userId];
    StreamerIdProfileSheet.show(
      context,
      stream: LiveStreamCardModel(
        id: user.userId,
        userId: user.userId,
        streamerName: user.displayName,
        streamerBio: user.name,
        streamerAvatarUrl: user.avatarUrl.isNotEmpty ? user.avatarUrl : null,
        viewersCount: '0',
        diamondsCount: '0',
        category: 'Chat Room',
        isVerified: user.isVerified,
        isFollowing: rel?.isFollowingOrMutual ?? false,
      ),
    );
  }

  void _notify(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  void _handleFollowUser(PartyUser user) {
    final follow = ref.read(followControllerProvider.notifier);
    final rel = ref.read(followControllerProvider)[user.userId] ??
        follow.getRelationship(user.userId, defaultName: user.displayName, defaultAvatar: user.avatarUrl);
    if (rel.isNotFollowing) {
      follow.sendFollowRequest(
        user.userId,
        targetName: user.displayName,
        targetAvatar: user.avatarUrl,
        onStatusNotify: _notify,
      );
    } else if (rel.isRequested) {
      InstagramFollowActionsSheet.showRequestedSheet(
        context,
        relationship: rel,
        streamerId: user.userId,
        onCancelRequest: () => follow.cancelFollowRequest(user.userId, onStatusNotify: _notify),
      );
    } else if (rel.isFollowingOrMutual) {
      InstagramFollowActionsSheet.show(context, relationship: rel, streamerId: user.userId);
    } else if (rel.isBlocked) {
      follow.unblockUser(user.userId, onStatusNotify: _notify);
    }
  }

  // --- Comments -------------------------------------------------------------

  void _onCommentLongPress(LiveComment comment) {
    final room = _room;
    final senderId = comment.senderId ?? '';
    if (room != null && room.isHost && senderId.isNotEmpty && senderId != _myId) {
      _showHostCommentOptions(comment);
      return;
    }
    CommentActionSheet.show(
      context,
      comment: comment,
      onPause: () => setState(() => _isCommentsPaused = true),
      onResume: () => setState(() => _isCommentsPaused = false),
      onReported: () => setState(() => _reportedCommentIds.add(comment.id)),
      onBlocked: () => setState(() => _hiddenCommentIds.add(comment.id)),
    );
  }

  void _showHostCommentOptions(LiveComment comment) {
    final user = PartyUser(
      userId: comment.senderId ?? '',
      name: comment.userName,
      username: comment.userName,
      avatarUrl: comment.userAvatarUrl ?? '',
    );
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ChatSheetFrame(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.person_remove_rounded, color: Color(0xFFFF2D55)),
              title: Text(
                'Remove ${comment.userName} from room',
                style: const TextStyle(color: Color(0xFFFF2D55), fontSize: 14.5, fontWeight: FontWeight.w700),
              ),
              subtitle: const Text("They can't come back to this room",
                  style: TextStyle(color: Colors.white54, fontSize: 11)),
              onTap: () {
                Navigator.pop(ctx);
                _removePerson(user);
              },
            ),
            ListTile(
              leading: const Icon(Icons.person_rounded, color: Colors.white70),
              title: const Text('View profile',
                  style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w600)),
              onTap: () {
                Navigator.pop(ctx);
                _openProfile(user);
              },
            ),
            ListTile(
              leading: const Icon(Icons.visibility_off_rounded, color: Colors.white70),
              title: const Text('Hide comment',
                  style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w600)),
              onTap: () {
                Navigator.pop(ctx);
                setState(() => _hiddenCommentIds.add(comment.id));
              },
            ),
          ],
        ),
      ),
    );
  }

  List<LiveComment> _visibleComments(List<LiveComment> all) {
    final shown = <LiveComment>[];
    for (final c in all) {
      if (_hiddenCommentIds.contains(c.id)) continue;
      shown.add(_reportedCommentIds.contains(c.id)
          ? c.copyWith(message: 'This comment has been reported', isReported: true)
          : c);
    }
    return shown;
  }

  // --- Gifts ----------------------------------------------------------------

  /// Gifts go to someone on a seat (the server refuses anyone else). "All" sends one
  /// gift to each person on a seat except you.
  void _openGifts({String? initialRecipientId}) {
    final room = _room;
    if (room == null) return;
    final targets = room.seats.where((s) => s.user.userId != _myId).toList();
    if (targets.isEmpty) {
      showChatToast(context, 'No one else is on a seat yet');
      return;
    }
    final ids = <String, String>{for (final s in targets) s.user.displayName: s.user.userId};
    final names = ids.keys.toList();
    String? initial;
    if (initialRecipientId != null) {
      for (final s in targets) {
        if (s.user.userId == initialRecipientId) initial = s.user.displayName;
      }
    }
    initial ??= room.seatAt(_selectedSeatIndex)?.user.userId == _myId
        ? names.first
        : (room.seatAt(_selectedSeatIndex)?.user.displayName ?? names.first);
    if (!ids.containsKey(initial)) initial = names.first;

    GiftBottomSheet.show(
      context,
      (_) {},
      recipients: names.length > 1 ? [...names, kAllRecipients] : names,
      initialRecipient: initial,
      recipientIds: ids,
      receiverId: ids[initial],
      liveRoomId: room.id,
      // Called once for each person who got the gift ("All" calls it per person).
      onGiftWithRecipientSelected: (GiftItem gift, int quantity, String recipient) {
        _controller.recordMyGift(quantity: quantity, coins: gift.diamonds * quantity);
      },
    );
  }

  /// Everyone sees each gift fly to the person who got it.
  void _playGift(ChatRoomGift event) {
    final room = _room;
    if (room == null) return;
    final seat = room.seatOf(event.receiverId);
    Offset? target;
    if (seat != null && seat.index < _seatKeys.length) {
      final box = _seatKeys[seat.index].currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) target = box.localToGlobal(box.size.center(Offset.zero));
    }
    _giftKey.currentState?.playGift(
      event.gift,
      senderName: event.senderId == _myId ? 'You' : event.senderName,
      count: event.quantity,
      toLeft: seat == null || seat.index % 3 == 0,
      recipient: seat?.user.displayName ?? room.host.displayName,
      target: target,
    );
    _heartsKey.currentState?.addHeart();
  }

  // --- More -----------------------------------------------------------------

  void _inviteFriends() {
    final room = _room;
    if (room == null) return;
    final text = 'Join my chat room "${room.topic}" on Tivoo with ${room.host.displayName}!';
    final messages = ref.read(messagesControllerProvider.notifier);
    TivooShareSheet.show(
      context,
      title: 'Invite to Chat Room',
      subtitle: room.topic,
      shareUrl: ShareLinks.room(room.id),
      shareText: text,
      // A real invite: a card with a Join button, and a notification that opens this room.
      onSendToUser: (userId) => messages.sendRoomInvite(peerId: userId, roomId: room.id),
    );
  }

  void _openMore() {
    final room = _room;
    if (room == null) return;
    showRoomMoreMenu(
      context,
      pendingRequestsCount: room.isHost ? room.pendingRequests.length : 0,
      onReviewRequests: room.isHost && room.pendingRequests.isNotEmpty ? _reviewRequests : null,
      onShowMembers: _openRoomMembers,
      onShare: _inviteFriends,
    );
  }

  // --- Leaving --------------------------------------------------------------

  Future<void> _leave() async {
    setState(() => _confirmLeave = false);
    await _controller.leaveRoom();
    if (mounted) showChatToast(context, 'You left the room');
  }

  Future<void> _end() async {
    setState(() => _confirmLeave = false);
    await _controller.endRoom();
  }

  // --- Build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(chatRoomControllerProvider);

    ref.listen<int>(chatRoomControllerProvider.select((v) => v.noticeId), (_, _) {
      final notice = ref.read(chatRoomControllerProvider).notice;
      if (notice != null && mounted) showChatToast(context, notice);
    });
    ref.listen<int>(chatRoomControllerProvider.select((v) => v.giftId), (_, _) {
      final gift = ref.read(chatRoomControllerProvider).gift;
      if (gift != null) _playGift(gift);
    });
    ref.listen<int>(chatRoomControllerProvider.select((v) => v.approvedId), (_, _) {
      final room = ref.read(chatRoomControllerProvider).room;
      if (room == null || !mounted) return;
      showRequestApprovedDialog(
        context,
        hostName: room.host.displayName,
        hostAvatar: room.host.avatarUrl,
        onParticipate: () {},
      );
    });

    final room = s.room;
    final Widget page;
    if (room == null) {
      page = Stack(
        children: [
          RefreshIndicator(
            onRefresh: _controller.loadRooms,
            child: RoomListView(
              rooms: s.rooms.map(ChatRoom.fromParty).toList(),
              onBack: _exit,
              onJoin: _openRoom,
              onCreate: _createRoom,
            ),
          ),
          if (s.busy || (s.roomsLoading && s.rooms.isEmpty))
            const Center(child: CircularProgressIndicator(color: LuxeColors.gold)),
        ],
      );
    } else if (s.ended) {
      page = RoomEndedView(
        room: ChatRoom.fromParty(room),
        summary: s.summary,
        endedAt: s.endedAt,
        userGiftsSent: s.myGiftsSent,
        userStarsSpent: s.myCoinsSpent,
        onHome: _controller.backToList,
      );
    } else {
      final follow = ref.watch(followControllerProvider);
      final hostRel = follow[room.host.userId] ??
          ref.read(followControllerProvider.notifier).getRelationship(
                room.host.userId,
                defaultName: room.host.displayName,
                defaultAvatar: room.host.avatarUrl,
              );
      final mySeat = room.seatOf(_myId);
      final comments = _isCommentsPaused ? const <LiveComment>[] : _visibleComments(s.comments);
      page = RoomStageView(
        room: ChatRoom.fromParty(room),
        seats: ChatSeat.grid(room, s.speaking),
        seatKeys: _seatKeys,
        messages: comments,
        isVideo: false,
        isHost: room.isHost,
        onShowMembers: _openRoomMembers,
        micMuted: mySeat == null || !mySeat.micOn,
        soundMuted: s.soundMuted,
        isJoined: room.isSeated,
        isJoinRequested: room.isRequestPending,
        pendingRequestsCount: room.isHost ? room.pendingRequests.length : 0,
        selectedSeatIndex: _selectedSeatIndex,
        isHostFollowing: hostRel.isFollowingOrMutual,
        isHostRequested: hostRel.isRequested,
        onHostFollowTap: room.isHost ? null : () => _handleFollowUser(room.host),
        onHostProfileTap: () => _openProfile(room.host),
        onCommentTap: (c) {
          final id = c.senderId ?? '';
          if (id.isEmpty) return;
          _openProfile(PartyUser(userId: id, name: c.userName, username: c.userName, avatarUrl: c.userAvatarUrl ?? ''));
        },
        onCommentLongPress: _onCommentLongPress,
        onJoinConversation: _onJoinConversation,
        onCancelJoinRequest: _controller.cancelRequest,
        onReviewRequests: room.isHost && room.pendingRequests.isNotEmpty ? _reviewRequests : null,
        onSeatSelected: _onSeatTap,
        onSeatLongPress: _onSeatTap,
        onBack: () => setState(() => _confirmLeave = true),
        onLeave: () => setState(() => _confirmLeave = true),
        onMore: _openMore,
        onSeatTap: _onSeatTap,
        onInvite: room.isSeated ? _inviteFriends : _onJoinConversation,
        onMic: _controller.toggleMic,
        onSound: _controller.toggleSound,
        onGift: _openGifts,
        onStar: _openGifts,
        onSend: _controller.sendComment,
      );
    }

    return PopScope(
      // Back button inside a room asks first, like the on-screen back arrow.
      canPop: room == null || s.ended,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && room != null && !s.ended) setState(() => _confirmLeave = true);
      },
      child: ActiveGiftAnimationOverlay(
        key: _giftKey,
        child: FloatingStarsOverlay(
          key: _starsKey,
          child: FloatingHeartsOverlay(
            key: _heartsKey,
            child: Scaffold(
              backgroundColor: LuxeColors.bg,
              resizeToAvoidBottomInset: false,
              body: Stack(
                fit: StackFit.expand,
                children: [
                  const LuxeBackdrop(),
                  SafeArea(child: page),
                  if (_confirmLeave && room != null && !s.ended)
                    room.isHost
                        ? EndRoomModal(onEnd: _end, onCancel: () => setState(() => _confirmLeave = false))
                        : LeaveRoomModal(
                            onLeave: _leave,
                            onCancel: () => setState(() => _confirmLeave = false),
                            wasSpeaker: room.isSeated,
                          ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
