import 'dart:async';
import 'package:tivoo/features/reports/data/report_api.dart';
import 'package:tivoo/features/reports/presentation/report_sheet.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tivoo/features/profile/presentation/open_user_profile.dart';
import '../../../../core/config/api_config.dart';
import '../../../chat_room/chat_room_party_screen.dart';
import '../../../../core/theme/luxe_theme.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../../../../core/widgets/tivoo_toast.dart';
import '../../../explore/presentation/controllers/posts_controller.dart';
import '../../../explore/presentation/screens/video_post_viewer_screen.dart';
import '../../../profile/presentation/controllers/follow_controller.dart';
import '../../domain/models/chat_message.dart';
import '../controllers/messages_controller.dart';

class DirectChatScreen extends ConsumerStatefulWidget {
  final String peerId;
  final String peerName;
  final String peerAvatar;
  final String peerUsername;
  final bool isVerified;
  /// Not used for the status any more (that comes from the server); kept for callers.
  final bool isOnline;

  const DirectChatScreen({
    super.key,
    required this.peerId,
    required this.peerName,
    required this.peerAvatar,
    this.peerUsername = '',
    this.isVerified = false,
    this.isOnline = false,
  });

  @override
  ConsumerState<DirectChatScreen> createState() => _DirectChatScreenState();
}

class _DirectChatScreenState extends ConsumerState<DirectChatScreen> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _isComposing = false;
  late final MessagesController _messages;
  Timer? _activityTimer;

  /// Unread messages when the chat opened, and the first of them: the "N new messages"
  /// divider sits above it (Instagram style) and the chat opens there.
  int _unreadAtOpen = 0;
  String? _firstUnreadId;
  bool _threadLoaded = false;
  final GlobalKey _unreadDividerKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _messages = ref.read(messagesControllerProvider.notifier);
    for (final c in ref.read(messagesControllerProvider).conversations) {
      if (c.peerId == widget.peerId) _unreadAtOpen = c.unreadCount;
    }
    _messages.setOpenChat(widget.peerId);
    _activityTimer = Timer.periodic(const Duration(minutes: 1), (_) => _messages.refreshActivity());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final load = _messages.fetchThreadMessages(widget.peerId);
      _messages.markAsRead(widget.peerId);
      _jumpToBottom();
      await load;
      if (!mounted) return;
      setState(() => _threadLoaded = true);
      await WidgetsBinding.instance.endOfFrame;
      await _openAtUnread();
    });
  }

  void _jumpToBottom() {
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
    }
  }

  /// Opens at the newest messages, or at the unread divider when there is one.
  Future<void> _openAtUnread() async {
    _jumpToBottom();
    if (_firstUnreadId == null) return;
    // The list builds lazily: step up until the divider is built, then bring it into view.
    for (var i = 0; i < 30 && mounted; i++) {
      await WidgetsBinding.instance.endOfFrame;
      final ctx = _unreadDividerKey.currentContext;
      if (ctx != null) {
        if (!ctx.mounted) return;
        await Scrollable.ensureVisible(ctx, alignment: 0.15, duration: Duration.zero);
        return;
      }
      if (!_scrollController.hasClients) return;
      final pos = _scrollController.position;
      if (pos.pixels <= pos.minScrollExtent) return;
      _scrollController.jumpTo((pos.pixels - pos.viewportDimension * 0.8).clamp(pos.minScrollExtent, pos.maxScrollExtent));
    }
  }

  @override
  void dispose() {
    _activityTimer?.cancel();
    _messages.setOpenChat(null);
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent + 90,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  void _handleSend() {
    final text = _textController.text.trim();
    if (text.isEmpty) return;

    _textController.clear();
    setState(() => _isComposing = false);

    ref.read(messagesControllerProvider.notifier).sendMessage(
          peerId: widget.peerId,
          text: text,
        );

    Future.delayed(const Duration(milliseconds: 100), _scrollToBottom);
  }

  void _handleSendHeart() {
    ref.read(messagesControllerProvider.notifier).sendMessage(
          peerId: widget.peerId,
          text: '❤️',
          type: MessageType.heart,
        );
    Future.delayed(const Duration(milliseconds: 100), _scrollToBottom);
  }

  Future<void> _handlePickImage() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery, imageQuality: 80);
      if (picked != null) {
        ref.read(messagesControllerProvider.notifier).sendImage(
              peerId: widget.peerId,
              localPath: picked.path,
            );
        Future.delayed(const Duration(milliseconds: 100), _scrollToBottom);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final messagesState = ref.watch(messagesControllerProvider);
    final followState = ref.watch(followControllerProvider);
    final rel = followState[widget.peerId];
    final isFollowing = rel?.isFollowingOrMutual ?? false;

    final canMessage = ref
        .read(messagesControllerProvider.notifier)
        .canMessageUser(widget.peerId, isFollowing: isFollowing);

    final thread = messagesState.threadMessages[widget.peerId] ?? [];
    if (_threadLoaded && _firstUnreadId == null && _unreadAtOpen > 0 && thread.isNotEmpty) {
      final i = firstUnreadIndex(thread, _unreadAtOpen);
      if (i >= 0) _firstUnreadId = thread[i].id;
    }
    // Instagram-style "Seen" / "Sent" goes under my latest message only.
    final lastMine = thread.lastIndexWhere((m) => m.isMe);

    return Scaffold(
      backgroundColor: LuxeColors.bg,
      body: Stack(
        children: [
          // 1. Global Luxe Atmosphere Backdrop
          const Positioned.fill(
            child: LuxeBackdrop(),
          ),

          // 2. Chat Layout
          SafeArea(
            child: Column(
              children: [
                _buildAppBar(context),
                if (!canMessage) _buildFollowersOnlyWarning(context),
                Expanded(
                  child: thread.isEmpty
                      ? _buildEmptyChatPrompt()
                      : ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          physics: const BouncingScrollPhysics(),
                          itemCount: thread.length,
                          itemBuilder: (context, index) {
                            final msg = thread[index];
                            final showDateHeader = index == 0 ||
                                _isDifferentDay(thread[index - 1].timestamp, msg.timestamp);
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (showDateHeader) _buildDateHeader(msg.timestamp),
                                if (msg.id == _firstUnreadId) _buildUnreadDivider(),
                                GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onLongPress: () => _showMessageOptions(msg),
                                  child: _buildMessageBubble(msg),
                                ),
                                if (index == lastMine || msg.status == MessageStatus.failed) _buildSeenLabel(msg),
                              ],
                            );
                          },
                        ),
                ),
                _buildInputBar(canMessage),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// "──── 3 new messages ────" above the first message that was unread when the chat opened.
  Widget _buildUnreadDivider() {
    final label = _unreadAtOpen == 1 ? '1 new message' : '$_unreadAtOpen new messages';
    final line = Expanded(
      child: Container(height: 1, color: LuxeColors.purple.withValues(alpha: 0.45)),
    );
    return Padding(
      key: _unreadDividerKey,
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          line,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          line,
        ],
      ),
    );
  }

  bool _isDifferentDay(DateTime a, DateTime b) {
    return a.year != b.year || a.month != b.month || a.day != b.day;
  }

  Widget _buildDateHeader(DateTime timestamp) {
    final now = DateTime.now();
    String label;
    if (now.difference(timestamp).inDays == 0 && now.day == timestamp.day) {
      label = 'Today';
    } else if (now.difference(timestamp).inDays <= 1) {
      label = 'Yesterday';
    } else {
      label = '${timestamp.day}/${timestamp.month}/${timestamp.year}';
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: LuxeColors.panel.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: LuxeColors.purple.withValues(alpha: 0.25),
          width: 1,
        ),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: LuxeColors.textDim,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  /// Their picture or name opens their profile.
  void _openPeerProfile() {
    openUserProfile(
      context,
      userId: widget.peerId,
      name: widget.peerName,
      username: widget.peerUsername,
      avatarUrl: widget.peerAvatar.startsWith('assets/') ? '' : widget.peerAvatar,
      isVerified: widget.isVerified,
    );
  }

  Widget _buildAppBar(BuildContext context) {
    // Real status from the server (refreshed every minute), not what the opener guessed.
    final peerConv = ref.watch(
      messagesControllerProvider.select(
        (s) => s.conversations.where((c) => c.peerId == widget.peerId).firstOrNull,
      ),
    );
    final online = peerConv?.isOnline ?? false;
    final activity = activityLabel(isOnline: online, lastActiveAt: peerConv?.lastActiveAt);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: LuxeColors.bgTop.withValues(alpha: 0.8),
        border: Border(
          bottom: BorderSide(
            color: LuxeColors.purple.withValues(alpha: 0.22),
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          LuxeCircleButton(
            icon: Icons.arrow_back_ios_new_rounded,
            label: 'Back',
            size: 38,
            onTap: () => Navigator.pop(context),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: _openPeerProfile,
            child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                padding: const EdgeInsets.all(2),
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: SweepGradient(
                    colors: [
                      LuxeColors.goldLight,
                      LuxeColors.pink,
                      LuxeColors.violet,
                      LuxeColors.blue,
                      LuxeColors.goldLight,
                    ],
                  ),
                ),
                child: CustomAvatar(
                  radius: 19,
                  assetPath: widget.peerAvatar.startsWith('assets/') ? widget.peerAvatar : null,
                  imageUrl: !widget.peerAvatar.startsWith('assets/') ? widget.peerAvatar : null,
                ),
              ),
              if (online)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      color: const Color(0xFF00E676),
                      shape: BoxShape.circle,
                      border: Border.all(color: LuxeColors.bgTop, width: 2),
                      boxShadow: const [
                        BoxShadow(color: Color(0x8800E676), blurRadius: 4),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _openPeerProfile,
              child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.peerName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (widget.isVerified) ...[
                      const SizedBox(width: 4),
                      const Icon(Icons.verified_rounded, color: LuxeColors.gold, size: 15),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    if (online) ...[
                      Container(
                        width: 6,
                        height: 6,
                        margin: const EdgeInsets.only(right: 5),
                        decoration: const BoxDecoration(
                          color: Color(0xFF00E676),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                    Text(
                      activity ?? (widget.peerUsername.isNotEmpty ? widget.peerUsername : ''),
                      style: TextStyle(
                        color: online ? const Color(0xFF00E676) : LuxeColors.textDim,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            ),
          ),
          LuxeCircleButton(
            icon: Icons.call_rounded,
            label: 'Voice call',
            size: 38,
            onTap: () {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  backgroundColor: LuxeColors.panel,
                  content: Text('Starting audio call with ${widget.peerName}...', style: const TextStyle(color: Colors.white)),
                ),
              );
            },
          ),
          const SizedBox(width: 6),
          LuxeCircleButton(
            icon: Icons.videocam_rounded,
            label: 'Video call',
            size: 38,
            onTap: () {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  backgroundColor: LuxeColors.panel,
                  content: Text('Calling ${widget.peerName} in HD video...', style: const TextStyle(color: Colors.white)),
                ),
              );
            },
          ),
          const SizedBox(width: 6),
          LuxeCircleButton(
            key: const Key('chat_more_button'),
            icon: Icons.more_vert_rounded,
            label: 'More',
            size: 38,
            onTap: _showChatOptions,
          ),
        ],
      ),
    );
  }

  /// Long-press on a message: Copy, Unsend (my own) and Delete for you, like Instagram.
  Future<void> _showMessageOptions(ChatMessage msg) async {
    if (msg.status == MessageStatus.sending) return;
    final failed = msg.status == MessageStatus.failed;
    final canCopy = msg.type == MessageType.text && msg.text.trim().isNotEmpty;
    HapticFeedback.mediumImpact();
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ChatOptionsSheet(
        options: [
          if (canCopy) const ChatSheetOption('copy', Icons.copy_rounded, 'Copy'),
          if (msg.isMe && !failed) const ChatSheetOption('unsend', Icons.undo_rounded, 'Unsend', danger: true),
          const ChatSheetOption('delete', Icons.delete_outline_rounded, 'Delete for you', danger: true),
          if (!msg.isMe && !failed) const ChatSheetOption('report', Icons.flag_outlined, 'Report', danger: true),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'report':
        await ReportSheet.show(
          context,
          targetType: ReportTarget.message,
          targetId: msg.id,
          title: 'Report message',
          userId: widget.peerId,
          username: widget.peerUsername.isNotEmpty ? widget.peerUsername : widget.peerName,
        );
      case 'copy':
        await Clipboard.setData(ClipboardData(text: msg.text));
        if (mounted) TivooToast.show(context, title: 'Copied');
      case 'unsend':
        final error = await _messages.unsendMessage(msg.id);
        if (mounted && error != null) TivooToast.show(context, title: error, isError: true, icon: Icons.error_outline_rounded);
      case 'delete':
        if (failed) {
          _messages.removeMessageLocally(msg.id); // never reached the server
          return;
        }
        final error = await _messages.deleteMessageForMe(msg.id);
        if (mounted && error != null) TivooToast.show(context, title: error, isError: true, icon: Icons.error_outline_rounded);
    }
  }

  /// The ⋮ button: report the person, or delete the whole chat for me.
  Future<void> _showChatOptions() async {
    final name = widget.peerUsername.isNotEmpty ? widget.peerUsername : widget.peerName;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ChatOptionsSheet(
        options: [
          ChatSheetOption('report', Icons.flag_outlined, 'Report @$name', danger: true),
          const ChatSheetOption('delete_chat', Icons.delete_outline_rounded, 'Delete chat', danger: true),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'report') {
      await ReportSheet.show(
        context,
        targetType: ReportTarget.user,
        targetId: widget.peerId,
        title: 'Report @$name',
        userId: widget.peerId,
        username: name,
      );
      return;
    }
    if (choice != 'delete_chat') return;
    final ok = await confirmDeleteChat(context, widget.peerName);
    if (!mounted || !ok) return;
    final error = await _messages.deleteChat(widget.peerId);
    if (!mounted) return;
    if (error != null) {
      TivooToast.show(context, title: error, isError: true, icon: Icons.error_outline_rounded);
      return;
    }
    Navigator.of(context).pop();
  }

  Widget _buildFollowersOnlyWarning(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: LuxeColors.panel.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: LuxeColors.gold.withValues(alpha: 0.35), width: 1.1),
        boxShadow: const [
          BoxShadow(color: Color(0x33FFC928), blurRadius: 10),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: LuxeColors.gold.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.lock_rounded, color: LuxeColors.gold, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${widget.peerName} only accepts messages from followers.',
              style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.3),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () {
              ref.read(followControllerProvider.notifier).sendFollowRequest(
                    widget.peerId,
                    targetName: widget.peerName,
                    targetAvatar: widget.peerAvatar,
                  );
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: LuxeDecor.goldButton(radius: 12),
              child: const Text(
                'Follow',
                style: TextStyle(
                  color: Color(0xFF161200),
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyChatPrompt() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: SweepGradient(
                colors: [
                  LuxeColors.goldLight,
                  LuxeColors.pink,
                  LuxeColors.violet,
                  LuxeColors.blue,
                  LuxeColors.goldLight,
                ],
              ),
            ),
            child: CustomAvatar(
              radius: 44,
              assetPath: widget.peerAvatar.startsWith('assets/') ? widget.peerAvatar : null,
              imageUrl: !widget.peerAvatar.startsWith('assets/') ? widget.peerAvatar : null,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.peerName,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (widget.isVerified) ...[
                const SizedBox(width: 4),
                const Icon(Icons.verified_rounded, color: LuxeColors.gold, size: 16),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            widget.peerUsername.isNotEmpty ? widget.peerUsername : 'VIP Creator',
            style: const TextStyle(color: LuxeColors.textDim, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: LuxeColors.panel.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: LuxeColors.purple.withValues(alpha: 0.3)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.waving_hand_rounded, color: LuxeColors.gold, size: 18),
                const SizedBox(width: 8),
                Text(
                  'Say hello to ${widget.peerName.split(' ').first}!',
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openSharedReel(SharedReel reel) async {
    try {
      final post = await ref.read(postsControllerProvider.notifier).findVideo(reel.videoId);
      if (!mounted) return;
      // Frees the Reels video decoder first; older phones can only run one at a time.
      await VideoPostViewerScreen.open(context, [post]);
    } catch (e) {
      if (!mounted) return;
      TivooToast.show(
        context,
        title: 'Reel unavailable',
        message: PostsController.formatError(e),
        isError: true,
      );
    }
  }

  /// A chat room invite: who's hosting, the topic, and a Join button while it's open.
  Widget _buildRoomInviteBubble(ChatMessage msg) {
    final invite = msg.roomInvite;
    final open = invite != null && invite.isOpen;
    final time =
        '${msg.timestamp.hour.toString().padLeft(2, '0')}:${msg.timestamp.minute.toString().padLeft(2, '0')}';
    final card = Container(
      width: 240,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [const Color(0xFF2A1458), LuxeColors.panelDeep.withValues(alpha: 0.95)],
        ),
        border: Border.all(color: const Color(0x66FFD600)),
        boxShadow: const [BoxShadow(color: Color(0x33B455FF), blurRadius: 14, offset: Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Row(
            children: [
              Icon(Icons.graphic_eq_rounded, color: Color(0xFFFFD600), size: 16),
              SizedBox(width: 6),
              Text('Chat room invite',
                  style: TextStyle(color: Color(0xFFFFD600), fontSize: 11.5, fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              CustomAvatar(radius: 18, imageUrl: invite?.hostAvatar),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      invite?.topic.isNotEmpty == true ? invite!.topic : 'Chat room',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w800),
                    ),
                    if (invite != null && invite.hostName.isNotEmpty)
                      Text('Hosted by ${invite.hostName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: LuxeColors.textDim, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 38,
            child: open
                ? ElevatedButton.icon(
                    onPressed: () => _joinInvitedRoom(invite.roomId),
                    icon: const Icon(Icons.login_rounded, size: 17),
                    label: const Text('Join room', style: TextStyle(fontWeight: FontWeight.w800)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFFD600),
                      foregroundColor: const Color(0xFF161200),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  )
                : Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text('This room has ended',
                        style: TextStyle(color: Colors.white60, fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ),
          ),
        ],
      ),
    );
    return Align(
      alignment: msg.isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: msg.isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            card,
            const SizedBox(height: 4),
            Text(time, style: const TextStyle(color: LuxeColors.textDim, fontSize: 10.5, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  void _joinInvitedRoom(String roomId) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ChatRoomPartyScreen(openRoomId: roomId)),
    );
  }

  Widget _buildReelBubble(ChatMessage msg) {
    final reel = msg.reel;
    final time =
        '${msg.timestamp.hour.toString().padLeft(2, '0')}:${msg.timestamp.minute.toString().padLeft(2, '0')}';
    const radius = BorderRadius.all(Radius.circular(18));

    final Widget card;
    if (reel == null) {
      card = Container(
        width: 210,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: LuxeColors.panel.withValues(alpha: 0.85),
          borderRadius: radius,
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: const Row(
          children: [
            Icon(Icons.videocam_off_outlined, color: Colors.white54, size: 20),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Reel unavailable',
                style: TextStyle(color: Colors.white70, fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
    } else {
      final thumb = reel.thumbnailUrl;
      card = GestureDetector(
        onTap: () => _openSharedReel(reel),
        child: Container(
          width: 210,
          height: 300,
          decoration: BoxDecoration(
            borderRadius: radius,
            color: const Color(0xFF111116),
            border: Border.all(color: const Color(0x66FFD600), width: 1),
            boxShadow: const [BoxShadow(color: Color(0x33FFD600), blurRadius: 14, offset: Offset(0, 4))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (thumb != null)
                Image.network(
                  thumb,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x99000000), Colors.transparent, Colors.transparent, Color(0xE6000000)],
                    stops: [0, 0.25, 0.55, 1],
                  ),
                ),
              ),
              Positioned(
                top: 10,
                left: 10,
                right: 10,
                child: Row(
                  children: [
                    CustomAvatar(
                      radius: 13,
                      imageUrl: reel.authorAvatar.isEmpty ? null : reel.authorAvatar,
                      fallbackText: reel.authorName,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        reel.authorUsername.isEmpty ? reel.authorName : '@${reel.authorUsername}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
              Center(
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: 0.45),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.7), width: 1.4),
                  ),
                  child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 30),
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (reel.caption.isNotEmpty)
                      Text(
                        reel.caption,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 12.5, height: 1.3),
                      ),
                    const SizedBox(height: 6),
                    const Row(
                      children: [
                        Icon(Icons.movie_filter_rounded, color: Color(0xFFFFD600), size: 14),
                        SizedBox(width: 5),
                        Text(
                          'Reel',
                          style: TextStyle(color: Color(0xFFFFD600), fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Align(
      alignment: msg.isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: msg.isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            card,
            const SizedBox(height: 4),
            Text(time, style: const TextStyle(color: LuxeColors.textDim, fontSize: 10.5, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  bool _isRemote(String path) =>
      kIsWeb || path.startsWith('http') || path.startsWith('blob:') || path.startsWith('/media/');

  Widget _photoImage(String path, {BoxFit fit = BoxFit.cover, double? height, double? width}) {
    Widget broken(BuildContext _, Object _, StackTrace? _) => SizedBox(
          height: height,
          width: width,
          child: const Center(child: Icon(Icons.broken_image, color: Colors.white54)),
        );
    return _isRemote(path)
        ? Image.network(ApiConfig.resolveMediaUrl(path),
            fit: fit, height: height, width: width, errorBuilder: broken)
        : Image.file(File(path), fit: fit, height: height, width: width, errorBuilder: broken);
  }

  /// The photo in a bubble: tap to view it full screen; a spinner while it sends.
  Widget _buildPhoto(ChatMessage msg) {
    final path = msg.mediaPath!;
    final sending = msg.status == MessageStatus.sending;
    return GestureDetector(
      onTap: sending ? null : () => _openPhoto(path),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Hero(
              tag: 'dm_photo_${msg.id}',
              child: _photoImage(path, height: 240, width: 220),
            ),
            if (sending)
              Positioned.fill(
                child: Container(
                  color: Colors.black38,
                  alignment: Alignment.center,
                  child: const SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _openPhoto(String path) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.black,
        pageBuilder: (context, _, _) => Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: Center(child: _photoImage(path, fit: BoxFit.contain)),
                ),
              ),
              SafeArea(
                child: IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        ),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  /// Under my latest message: "Seen", "Sent", "Sending…" or "Not sent · Tap to retry".
  Widget _buildSeenLabel(ChatMessage msg) {
    final failed = msg.status == MessageStatus.failed;
    final label = switch (msg.status) {
      MessageStatus.read => 'Seen',
      MessageStatus.sending => 'Sending…',
      MessageStatus.failed => 'Not sent · Tap to retry',
      _ => 'Sent',
    };
    return Align(
      alignment: Alignment.centerRight,
      child: GestureDetector(
        onTap: failed
            ? () => ref.read(messagesControllerProvider.notifier).retry(peerId: widget.peerId, messageId: msg.id)
            : null,
        child: Padding(
          padding: const EdgeInsets.only(right: 4, bottom: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (failed) ...[
                const Icon(Icons.error_outline_rounded, size: 13, color: Color(0xFFFF5A5F)),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  color: failed ? const Color(0xFFFF5A5F) : LuxeColors.textDim,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessageBubble(ChatMessage msg) {
    final isMe = msg.isMe;
    final isHeart = msg.type == MessageType.heart;

    if (msg.type == MessageType.reel) return _buildReelBubble(msg);
    if (msg.type == MessageType.roomInvite) return _buildRoomInviteBubble(msg);

    if (isHeart) {
      return Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: LuxeColors.panel.withValues(alpha: 0.4),
              border: Border.all(color: LuxeColors.pink.withValues(alpha: 0.4)),
              boxShadow: const [
                BoxShadow(color: Color(0x44FF2D78), blurRadius: 12),
              ],
            ),
            child: const Text('❤️', style: TextStyle(fontSize: 32)),
          ),
        ),
      );
    }

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.76),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        decoration: BoxDecoration(
          gradient: isMe
              ? LuxeColors.goldGradient
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    LuxeColors.panel.withValues(alpha: 0.85),
                    LuxeColors.panelDeep.withValues(alpha: 0.95),
                  ],
                ),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isMe ? 18 : 4),
            bottomRight: Radius.circular(isMe ? 4 : 18),
          ),
          border: isMe
              ? null
              : Border.all(
                  color: LuxeColors.purple.withValues(alpha: 0.35),
                  width: 1.1,
                ),
          boxShadow: [
            BoxShadow(
              color: isMe
                  ? const Color(0x4DFFC928)
                  : LuxeColors.purple.withValues(alpha: 0.15),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (msg.mediaPath != null && msg.mediaPath!.isNotEmpty) ...[
              _buildPhoto(msg),
              const SizedBox(height: 6),
            ],
            if (msg.text.isNotEmpty)
              Text(
                msg.text,
                style: TextStyle(
                  color: isMe ? const Color(0xFF161200) : Colors.white,
                  fontSize: 14.5,
                  fontWeight: isMe ? FontWeight.w700 : FontWeight.w500,
                  height: 1.35,
                ),
              ),
            const SizedBox(height: 3),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${msg.timestamp.hour.toString().padLeft(2, '0')}:${msg.timestamp.minute.toString().padLeft(2, '0')}',
                  style: TextStyle(
                    color: isMe ? const Color(0x99161200) : LuxeColors.textDim,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (isMe) ...[
                  const SizedBox(width: 4),
                  Icon(
                    msg.status == MessageStatus.read
                        ? Icons.done_all_rounded
                        : Icons.done_rounded,
                    size: 13,
                    color: isMe ? const Color(0xCC161200) : Colors.white54,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputBar(bool canMessage) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: LuxeColors.bgTop.withValues(alpha: 0.9),
        border: Border(
          top: BorderSide(
            color: LuxeColors.purple.withValues(alpha: 0.25),
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          LuxeCircleButton(
            icon: Icons.photo_camera_back_rounded,
            label: 'Send photo',
            size: 38,
            onTap: canMessage ? _handlePickImage : null,
          ),
          const SizedBox(width: 6),
          LuxeCircleButton(
            icon: Icons.favorite_rounded,
            label: 'Send heart',
            size: 38,
            iconColor: const Color(0xFFFF2D78),
            onTap: canMessage ? _handleSendHeart : null,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: LuxeColors.panel.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: LuxeColors.purple.withValues(alpha: 0.3),
                  width: 1,
                ),
              ),
              child: TextField(
                controller: _textController,
                enabled: canMessage,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                cursorColor: LuxeColors.gold,
                decoration: InputDecoration(
                  hintText: canMessage ? 'Message ${widget.peerName}...' : 'Follow to send messages',
                  hintStyle: const TextStyle(color: LuxeColors.textDim, fontSize: 13),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onChanged: (val) {
                  setState(() => _isComposing = val.trim().isNotEmpty);
                },
                onSubmitted: (_) => _handleSend(),
              ),
            ),
          ),
          const SizedBox(width: 8),
          LuxeCircleButton(
            icon: Icons.send_rounded,
            label: 'Send',
            size: 40,
            gold: true,
            iconColor: const Color(0xFF161200),
            onTap: (_isComposing && canMessage) ? _handleSend : null,
          ),
        ],
      ),
    );
  }
}

/// "Delete chat?" with the reason it only affects you. True when confirmed.
Future<bool> confirmDeleteChat(BuildContext context, String peerName) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: LuxeColors.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('Delete chat?', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
      content: Text(
        'This deletes the chat only for you. $peerName can still see it. '
        'If they message you again, the chat comes back with the new messages.',
        style: const TextStyle(color: Colors.white70, height: 1.4),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
        ),
        TextButton(
          key: const Key('confirm_delete_chat'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Delete', style: TextStyle(color: Color(0xFFFF4B6E), fontWeight: FontWeight.w800)),
        ),
      ],
    ),
  );
  return ok ?? false;
}

class ChatSheetOption {
  const ChatSheetOption(this.id, this.icon, this.label, {this.danger = false});
  final String id;
  final IconData icon;
  final String label;
  final bool danger;
}

/// A short list of actions in a bottom sheet; pops with the chosen option's id.
class ChatOptionsSheet extends StatelessWidget {
  const ChatOptionsSheet({super.key, required this.options});
  final List<ChatSheetOption> options;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(12, 10, 12, 12 + MediaQuery.paddingOf(context).bottom),
      decoration: const BoxDecoration(
        color: Color(0xFF141226),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
          ),
          for (final o in options)
            ListTile(
              key: Key('option_${o.id}'),
              leading: Icon(o.icon, color: o.danger ? const Color(0xFFFF4B6E) : Colors.white),
              title: Text(
                o.label,
                style: TextStyle(
                  color: o.danger ? const Color(0xFFFF4B6E) : Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onTap: () => Navigator.of(context).pop(o.id),
            ),
        ],
      ),
    );
  }
}
