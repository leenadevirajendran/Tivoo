import 'dart:async';
import 'package:tivoo/features/reports/data/report_api.dart';
import 'package:tivoo/features/reports/presentation/report_sheet.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:tivoo/core/services/share_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../home/domain/models/live_stream_card_model.dart';
import '../../../../core/widgets/live_video_player.dart';
import '../../../broadcast/presentation/widgets/live_filter_layer.dart';
import '../../data/live_api.dart';
import '../../data/live_media_session.dart';
import '../../domain/models/gift_item.dart';
import '../widgets/host_live_controls.dart';
import '../controllers/live_stream_controller.dart';
import '../widgets/active_gift_animation_overlay.dart';
import '../widgets/floating_hearts_overlay.dart';
import '../widgets/floating_stars_overlay.dart';
import '../widgets/gift_bottom_sheet.dart';
import '../widgets/live_action_bar.dart';
import '../widgets/live_bottom_input_bar.dart';
import '../widgets/live_chat_list_view.dart';
import '../widgets/live_stream_top_bar.dart';
import '../../../home/presentation/widgets/streamer_id_profile_sheet.dart';
import '../../../gift/gift_balance_details_dialog.dart';
import '../../../pk_battle/domain/pk_battle_models.dart';
import '../../../pk_battle/live/pk_live_stage.dart';
import '../../../pk_battle/live/pk_opponent_video.dart';
import '../../../../core/widgets/tivoo_share_sheet.dart';
import '../../../profile/presentation/controllers/follow_controller.dart';
import '../../../profile/presentation/widgets/instagram_follow_actions_sheet.dart';
import '../widgets/viewer_more_options_sheet.dart';
import '../widgets/creator_more_options_sheet.dart';
import '../../../../core/services/screen_awake.dart';

/// Full-screen live viewer, vertically swipeable between [streams] the way
/// TikTok/Bigo Live feeds work — each page plays its own video only while
/// it's the active page (via [LiveVideoPlayer]'s existing visibility-based
/// lazy loading) and keeps independent comment/like/follow state.
class LiveStreamScreen extends StatefulWidget {
  final List<LiveStreamCardModel> streams;
  final int initialIndex;
  final bool isCreator;

  const LiveStreamScreen({
    super.key,
    required this.streams,
    required this.initialIndex,
    this.isCreator = false,
  });

  @override
  State<LiveStreamScreen> createState() => _LiveStreamScreenState();
}

class _LiveStreamScreenState extends State<LiveStreamScreen> {
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: widget.initialIndex);
    // Watching a live: don't let the screen time out.
    ScreenAwake.acquire();
  }

  @override
  void dispose() {
    ScreenAwake.release();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false,
      body: PageView.builder(
        scrollDirection: Axis.vertical,
        controller: _pageController,
        itemCount: widget.streams.length,
        itemBuilder: (context, index) {
          return _LiveStreamPage(
            stream: widget.streams[index],
            isCreator: widget.isCreator,
          );
        },
      ),
    );
  }
}

class _LiveStreamPage extends ConsumerStatefulWidget {
  final LiveStreamCardModel stream;
  final bool isCreator;

  const _LiveStreamPage({
    required this.stream,
    this.isCreator = false,
  });

  @override
  ConsumerState<_LiveStreamPage> createState() => _LiveStreamPageState();
}

class _LiveStreamPageState extends ConsumerState<_LiveStreamPage> {
  final GlobalKey<State<FloatingHeartsOverlay>> _heartsKey = GlobalKey();
  final GlobalKey<FloatingStarsOverlayState> _starsKey = GlobalKey();
  final GlobalKey<ActiveGiftAnimationOverlayState> _activeGiftKey = GlobalKey();
  final FocusNode _commentFocusNode = FocusNode();
  GiftItem? _recentGift;
  String? _recentGiftSender;
  int _recentGiftQuantity = 1;

  /// Watch-only LiveKit connection for this page's live (null for your own live).
  LiveViewerMedia? _media;

  /// Why the video can't be shown (e.g. removed by the host), or null.
  String? _joinError;

  @override
  void initState() {
    super.initState();
    _joinRoomBackend();
  }

  bool get _isOwnLive {
    final me = ref.read(authControllerProvider).currentUser?.id;
    return me != null && me.isNotEmpty && me == widget.stream.userId;
  }

  Future<void> _joinRoomBackend() async {
    // Your own live is already being sent from the Go Live screen; joining again with the same
    // identity would disconnect it.
    if (_isOwnLive) return;
    try {
      final info = await LiveApi.join(widget.stream.id);
      if (!mounted) return;
      if (!info.canConnect) return; // Older rooms without LiveKit keep showing the cover.
      final media = LiveViewerMedia(hostIdentity: widget.stream.userId ?? '');
      setState(() => _media = media);
      await media.connect(url: info.serverUrl, token: info.token);
    } on LiveApiException catch (e) {
      if (!mounted) return;
      // 400: the live already ended (the ended view handles it). 403: removed or blocked.
      if (e.statusCode == 403) setState(() => _joinError = e.message);
    } catch (_) {
      // Network trouble: LiveViewerMedia.status shows "Couldn't load the video".
    }
  }

  Future<void> _leaveRoomBackend() async {
    try {
      final token = await SessionStorage.getAccessToken();
      final url = Uri.parse('${ApiConfig.baseUrl}/api/live/rooms/${widget.stream.id}/leave');
      await TivooHttpClient.instance.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  @override
  void dispose() {
    unawaited(_media?.dispose());
    if (!_isOwnLive) _leaveRoomBackend();
    _commentFocusNode.dispose();
    super.dispose();
  }

  void _triggerHeartAnimation() {
    ref
        .read(liveStreamControllerProvider(widget.stream.id).notifier)
        .incrementLikesQuickTap();
    final heartsState = _heartsKey.currentState as dynamic;
    if (heartsState != null && heartsState.addHeart != null) {
      heartsState.addHeart();
    }
  }

  void _showGiftBanner({
    required GiftItem gift,
    required String senderName,
    int quantity = 1,
  }) {
    if (!mounted) return;
    setState(() {
      _recentGift = gift;
      _recentGiftSender = senderName;
      _recentGiftQuantity = quantity;
    });
    Future.delayed(const Duration(milliseconds: 4500), () {
      if (mounted && _recentGift == gift) {
        setState(() {
          _recentGift = null;
          _recentGiftSender = null;
          _recentGiftQuantity = 1;
        });
      }
    });
  }

  /// Gift button, or a tap on the left side of a PK battle. Gifts always go to the host of this
  /// live (the left side); during a battle they also count as that host's PK points.
  void _handleGiftTap(LiveStreamController controller) {
    final battle = ref.read(liveStreamControllerProvider(widget.stream.id)).pkBattle;
    final inPk = battle != null && battle.isActive && battle.sideForRoom(widget.stream.id) != null;
    final currentUser = ref.read(authControllerProvider).currentUser;
    final senderName = (currentUser?.username.trim().isNotEmpty == true)
        ? currentUser!.username.trim()
        : ((currentUser?.name.trim().isNotEmpty == true)
            ? currentUser!.name.trim()
            : 'Tivoo user');

    GiftBottomSheet.show(
      context,
      receiverId: widget.stream.userId,
      liveRoomId: widget.stream.id,
      pkBattleId: inPk ? battle.id : null,
      (gift) {
        final isStar = gift.id.startsWith('star_') || gift.name.toLowerCase().contains('star');
        if (isStar) {
          final multiplier = (gift.diamonds ~/ 10).clamp(1, 15);
          _starsKey.currentState?.addStars(multiplier);
          Future.delayed(const Duration(milliseconds: 1200), () {
            if (!mounted) return;
            GiftBalanceDetailsDialog.show(
              context: context,
              gift: gift,
              quantity: 1,
              recipient: widget.stream.streamerName,
              deductedStars: gift.diamonds,
              onSendMore: () => _handleGiftTap(controller),
            );
          });
        } else {
          final heartsState = _heartsKey.currentState as dynamic;
          if (heartsState != null && heartsState.addHeart != null) {
            heartsState.addHeart();
          }
          _activeGiftKey.currentState?.playGift(
            gift,
            senderName: senderName,
            recipient: widget.stream.streamerName,
            onComplete: () {
              if (!mounted) return;
              GiftBalanceDetailsDialog.show(
                context: context,
                gift: gift,
                quantity: 1,
                recipient: widget.stream.streamerName,
                deductedStars: gift.diamonds,
                onSendMore: () => _handleGiftTap(controller),
              );
            },
          );
        }
        _showGiftBanner(gift: gift, senderName: senderName, quantity: 1);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.read(
      liveStreamControllerProvider(widget.stream.id).notifier,
    );
    final isRoomEnded = ref.watch(
      liveStreamControllerProvider(widget.stream.id).select((s) => s.isRoomEnded),
    );
    final removedFromLive = ref.watch(
      liveStreamControllerProvider(widget.stream.id).select((s) => s.removedFromLive),
    );

    // Removed by the host: stop the video at once.
    ref.listen<bool>(
      liveStreamControllerProvider(widget.stream.id).select((s) => s.removedFromLive),
      (_, removed) {
        if (removed) unawaited(_media?.dispose());
      },
    );

    // One-off messages from the server, e.g. "The host turned off commenting".
    ref.listen<int>(
      liveStreamControllerProvider(widget.stream.id).select((s) => s.noticeId),
      (_, _) {
        final notice = ref.read(liveStreamControllerProvider(widget.stream.id)).notice;
        if (notice == null || !mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(notice),
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFF1E1840),
            duration: const Duration(seconds: 2),
          ));
      },
    );

    // Play incoming gifts from other viewers via server `gift_sent` event
    ref.listen<LiveGiftEvent?>(
      liveStreamControllerProvider(widget.stream.id).select((s) => s.latestGiftEvent),
      (prev, next) {
        if (next == null || next.transactionId == prev?.transactionId) return;
        final currentUserId = ref.read(authControllerProvider).currentUser?.id;
        if (currentUserId != null && currentUserId.isNotEmpty && next.senderId == currentUserId) {
          return;
        }
        _activeGiftKey.currentState?.playGift(
          next.gift,
          senderName: next.senderName,
          count: next.quantity,
          recipient: widget.stream.streamerName,
        );
        _showGiftBanner(
          gift: next.gift,
          senderName: next.senderName,
          quantity: next.quantity,
        );
      },
    );

    return ActiveGiftAnimationOverlay(
      key: _activeGiftKey,
      child: FloatingStarsOverlay(
        key: _starsKey,
        child: FloatingHeartsOverlay(
          key: _heartsKey,
          child: GestureDetector(
            onDoubleTap: _triggerHeartAnimation,
            onTap: () {
              if (_commentFocusNode.hasFocus) {
                _commentFocusNode.unfocus();
              }
            },
            behavior: HitTestBehavior.opaque,
          child: Stack(
            children: [
              // 1. Full Screen Video Player Background (Video or Image)
              Positioned.fill(child: _buildVideoBackground()),

              // 2. Vertical Gradient Shadows for contrast & readability.
              // IgnorePointer: the shade must not swallow taps meant for the video
              // (the PK split screen needs them to gift and to switch sides).
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color(0x90000000),
                        Colors.transparent,
                        Colors.transparent,
                        Color(0xB5000000),
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.0, 0.20, 0.55, 1.0],
                    ),
                  ),
                ),
                ),
              ),

              // 2b. Ambient neon glow anchored behind the chat feed
              Positioned(
                left: -40,
                right: 0,
                bottom: 0,
                height: 340,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        radius: 1.1,
                        center: Alignment.bottomLeft,
                        colors: [
                          AppColors.glowPurple.withValues(alpha: 0.16),
                          AppColors.glowPurple.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // 3. SVIP Animated Gift Banner Overlay ("Ray send 600 TIMES helicopter x8291")
              if (_recentGift != null)
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 65,
                  left: 14,
                  right: 14,
                  child: TweenAnimationBuilder<double>(
                    duration: const Duration(milliseconds: 400),
                    tween: Tween(begin: 0.0, end: 1.0),
                    curve: Curves.elasticOut,
                    builder: (context, scale, child) {
                      return Transform.scale(
                        scale: scale,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xE67B1FA2),
                                Color(0xE6E91E63),
                                Color(0xE6FFB300),
                              ],
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                            ),
                            borderRadius: BorderRadius.circular(30),
                            border: Border.all(
                              color: const Color(0xFFFFD700),
                              width: 1.5,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x99FF2D55),
                                blurRadius: 18,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white24,
                                ),
                                child: Center(
                                  child: Text(
                                    _recentGift!.icon,
                                    style: const TextStyle(fontSize: 22),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '${_recentGiftSender ?? 'Tivoo user'} sent ${_recentGift!.name}!',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    Text(
                                      '💎 ${_recentGift!.diamonds}${_recentGiftQuantity > 1 ? '  •  x$_recentGiftQuantity' : ''}',
                                      style: const TextStyle(
                                        color: Color(0xFFFFDF00),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFDF00),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Text(
                                  'SVIP GIFT',
                                  style: TextStyle(
                                    color: Colors.black,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),

              // 4. Foreground Live Overlays & Controls
              SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    // Top Bar (Streamer profile, ID, LIVE badge, viewers count, close                     // Top Bar (Streamer profile, ID, LIVE badge, viewers count, close ✕ button)
                    Consumer(
                      builder: (context, ref, _) {
                        final formattedViewers = ref.watch(
                          liveStreamControllerProvider(widget.stream.id)
                              .select((s) => s.formattedViewers),
                        );
                        final followMap = ref.watch(followControllerProvider);
                        final relationship = followMap[_hostUserId] ??
                            ref.read(followControllerProvider.notifier).getRelationship(
                                  _hostUserId,
                                  defaultName: widget.stream.streamerName,
                                  defaultAvatar: widget.stream.streamerAssetPath ??
                                      widget.stream.streamerAvatarUrl ??
                                      '',
                                  initialFollowing: widget.stream.isFollowing,
                                );

                        return LiveStreamTopBar(
                          streamerName: widget.stream.streamerName,
                          streamerId: widget.stream.displayUserId,
                          streamerAvatarAsset: widget.stream.streamerAssetPath,
                          streamerAvatarUrl: widget.stream.streamerAvatarUrl,
                          isFollowing: relationship.isFollowingOrMutual,
                          isRequested: relationship.isRequested,
                          onFollowTap: _handleFollowStreamer,
                          onHostProfileTap: () {
                            StreamerIdProfileSheet.show(
                              context,
                              stream: widget.stream,
                            );
                          },
                          viewersCount: formattedViewers,
                          roomId: widget.stream.id,
                          onCloseTap: () => Navigator.of(context).pop(),
                        );
                      },
                    ),

                    // Middle / Bottom Interactive Live Area (capped width on tablets)
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: context.isTablet ? 700 : double.infinity,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                // Left Side: Live Comments Feed (Smoothly fills down close to input bar)
                                Expanded(
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxHeight: MediaQuery.of(context).viewInsets.bottom > 0 ? 130 : 280,
                                    ),
                                    child: Consumer(
                                      builder: (context, ref, _) {
                                        final comments = ref.watch(
                                          liveStreamControllerProvider(widget.stream.id)
                                              .select((s) => s.comments),
                                        );
                                        final pinned = ref.watch(
                                          liveStreamControllerProvider(widget.stream.id)
                                              .select((s) => s.pinned),
                                        );
                                        final allowChat = ref.watch(
                                          liveStreamControllerProvider(widget.stream.id)
                                              .select((s) => s.allowChat),
                                        );
                                        final controller = ref.read(
                                          liveStreamControllerProvider(widget.stream.id).notifier,
                                        );
                                        return Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            if (pinned != null)
                                              Padding(
                                                padding: const EdgeInsets.fromLTRB(12, 0, 0, 6),
                                                child: LivePinnedBanner(comment: pinned),
                                              ),
                                            if (!allowChat)
                                              const Padding(
                                                padding: EdgeInsets.fromLTRB(14, 0, 0, 4),
                                                child: Text(
                                                  'Commenting is off',
                                                  style: TextStyle(
                                                    color: Colors.white70,
                                                    fontSize: 12.5,
                                                    shadows: [Shadow(blurRadius: 4)],
                                                  ),
                                                ),
                                              ),
                                            Flexible(
                                              child: LiveChatListView(
                                                comments: comments,
                                                isCreator: widget.isCreator,
                                                onPauseComments: controller.pauseIncomingComments,
                                                onResumeComments: controller.resumeIncomingComments,
                                                onDeleteComment: controller.deleteComment,
                                                onReportComment: controller.reportComment,
                                                onBlockUser: controller.blockUser,
                                              ),
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                                  ),
                                ),

                                if (MediaQuery.of(context).viewInsets.bottom == 0) ...[
                                  const SizedBox(width: 8),

                                  // Right Side: Floating Action Controls
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      right: 12,
                                      bottom: 6,
                                    ),
                                    child: Consumer(
                                      builder: (context, ref, _) {
                                        final liveState = ref.watch(
                                          liveStreamControllerProvider(widget.stream.id),
                                        );
                                        final followMap = ref.watch(followControllerProvider);
                                        final relationship = followMap[_hostUserId] ??
                                            ref.read(followControllerProvider.notifier).getRelationship(
                                                  _hostUserId,
                                                  defaultName: widget.stream.streamerName,
                                                  defaultAvatar: widget.stream.streamerAssetPath ??
                                                      widget.stream.streamerAvatarUrl ??
                                                      '',
                                                  initialFollowing: widget.stream.isFollowing,
                                                );

                                        return LiveActionBar(
                                          streamerAvatarAsset: widget.stream.streamerAssetPath,
                                          streamerAvatarUrl: widget.stream.streamerAvatarUrl,
                                          isFollowing: relationship.isFollowingOrMutual,
                                          isRequested: relationship.isRequested,
                                          commentsCount: liveState.formattedComments,
                                          isHost: widget.isCreator || widget.stream.streamerName == 'Me',
                                          onFollowTap: _handleFollowStreamer,
                                          onCommentTap: () => _commentFocusNode.requestFocus(),
                                          onGiftTap: () => _handleGiftTap(controller),
                                          onAvatarTap: () {
                                            StreamerIdProfileSheet.show(
                                              context,
                                              stream: widget.stream,
                                            );
                                          },
                                          onShareTap: _showShareModal,
                                          onMoreTap: _showViewerMoreOptions,
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Bottom Bar: Clean inline comment input with Filter button
                    LiveBottomInputBar(
                      focusNode: _commentFocusNode,
                      onFilterTap: _showBeautyFilterModal,
                      onSendComment: (text) {
                        controller.addUserComment(text);
                      },
                    ),
                  ],
                ),
              ),

              // Video status: connecting / host reconnecting / couldn't load
              if (!isRoomEnded) _buildVideoStatusChip(),

              if (isRoomEnded && !widget.isCreator)
                Positioned.fill(
                  child: _buildLiveEndedOverlay(),
                )
              else if (removedFromLive || _joinError != null)
                Positioned.fill(
                  child: _buildLiveEndedOverlay(
                    title: removedFromLive ? 'You left this live' : "Can't watch this live",
                    message: removedFromLive
                        ? "The host removed you from this live. You can't rejoin it."
                        : _joinError!,
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildVideoStatusChip() {
    final media = _media;
    if (media == null) return const SizedBox.shrink();
    return Consumer(
      builder: (context, ref, _) {
        final hostConnected = ref.watch(
          liveStreamControllerProvider(widget.stream.id).select((s) => s.hostConnected),
        );
        return ValueListenableBuilder<LiveMediaStatus>(
          valueListenable: media.status,
          builder: (context, status, _) {
            return ValueListenableBuilder<lk.VideoTrack?>(
              valueListenable: media.hostVideo,
              builder: (context, track, _) {
                String? text;
                var spinner = true;
                if (status == LiveMediaStatus.failed) {
                  text = "Couldn't load the video. Check your internet.";
                  spinner = false;
                } else if (status == LiveMediaStatus.reconnecting) {
                  text = 'Reconnecting…';
                } else if (!hostConnected) {
                  text = '${widget.stream.streamerName} is reconnecting…';
                } else if (status == LiveMediaStatus.connecting || track == null) {
                  text = 'Connecting to the live…';
                }
                if (text == null) return const SizedBox.shrink();
                return Positioned(
                  left: 0,
                  right: 0,
                  top: MediaQuery.sizeOf(context).height * 0.4,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        decoration: BoxDecoration(
                          color: const Color(0xB3000000),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (spinner)
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            else
                              const Icon(Icons.wifi_off_rounded, color: Colors.white, size: 16),
                            const SizedBox(width: 8),
                            Text(
                              text,
                              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildLiveEndedOverlay({String title = 'Live ended', String? message}) {
    return Container(
      color: Colors.black.withValues(alpha: 0.88),
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white24, width: 2),
                ),
                child: CustomAvatar(
                  radius: 44,
                  imageUrl: widget.stream.streamerAvatarUrl,
                  assetPath: widget.stream.streamerAssetPath,
                  fallbackText: widget.stream.streamerName,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message ?? '${widget.stream.streamerName} has finished this live stream.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryPink,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text(
                  'Back to Home',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVideoBackground() {
    final video = RepaintBoundary(child: _buildVideoContent());
    final battle = ref.watch(liveStreamControllerProvider(widget.stream.id).select((s) => s.pkBattle));
    if (battle == null) return video;
    // PK battle: this host on the left, the opponent on the right. Tap a side to gift them.
    final opponent = battle.opponentOfRoom(widget.stream.id);
    return PkLiveStage(
      battle: battle,
      myRoomId: widget.stream.id,
      leftVideo: video,
      rightVideo: opponent == null
          ? const ColoredBox(color: Colors.black)
          : PkOpponentVideo(
              key: ValueKey('pk_${battle.id}'),
              battleId: battle.id,
              myRoomId: widget.stream.id,
              opponent: opponent,
            ),
      onSideTap: (_) => _handleGiftTap(ref.read(liveStreamControllerProvider(widget.stream.id).notifier)),
      onSwitchSide: (side) => unawaited(_switchToPkSide(battle, side)),
    );
  }


  bool _switchingSide = false;

  Future<bool?> _confirmSwitch(String name) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF1B1638),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: const BorderSide(color: Color(0xFF7B2FF7), width: 1.2),
          ),
          title: const Row(
            children: [
              Icon(Icons.swap_horiz_rounded, color: Color(0xFFFFD700), size: 24),
              SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Switch active profile?',
                  style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          content: Text(
            'Make $name the active host? Gifts, stars and comments will go to $name.',
            style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel', style: TextStyle(color: Colors.white60, fontWeight: FontWeight.bold)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFD700),
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Confirm', style: TextStyle(fontWeight: FontWeight.w900)),
            ),
          ],
        ),
      );

  /// Tap the opponent's (right) side: after a confirm, watch their live instead, so they
  /// become the left side and gifts, stars, likes, follow and comments go to them.
  Future<void> _switchToPkSide(PkBattle battle, PkSide side) async {
    final roomId = side.roomId;
    if (roomId == null || _switchingSide) return;
    _switchingSide = true;
    final ok = await _confirmSwitch(side.displayName);
    _switchingSide = false;
    if (ok != true || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('${side.displayName} is now your active host'),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF1B1638),
        duration: const Duration(seconds: 2),
      ));
    final card = LiveStreamCardModel(
      id: roomId,
      userId: side.id,
      streamerName: side.displayName,
      streamerBio: '${side.displayName} · PK Battle',
      streamTitle: 'PK Battle',
      streamerAvatarUrl: side.avatarUrl.isNotEmpty ? side.avatarUrl : null,
      coverImageUrl: side.coverUrl.isNotEmpty ? side.coverUrl : null,
      isLive: true,
      isPk: true,
      pkBattleId: battle.id,
      viewersCount: '0',
      diamondsCount: '0',
    );
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (_, _, _) => LiveStreamScreen(streams: [card], initialIndex: 0),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  Widget _buildVideoContent() {
    final media = _media;
    if (media != null) {
      return ValueListenableBuilder<lk.VideoTrack?>(
        valueListenable: media.hostVideo,
        builder: (context, track, _) {
          if (track == null) return _buildCoverContent();
          return Consumer(
            builder: (context, ref, _) {
              final filter = ref.watch(
                liveStreamControllerProvider(widget.stream.id).select((s) => s.activeFilter),
              );
              return LiveFilterView(
                filter: filter,
                child: lk.VideoTrackRenderer(track, fit: lk.VideoViewFit.cover),
              );
            },
          );
        },
      );
    }
    return _buildCoverContent();
  }

  /// Cover picture shown before the video arrives, for older rooms, and for your own live.
  Widget _buildCoverContent() {
    if (widget.stream.videoAssetPath != null &&
        widget.stream.videoAssetPath!.isNotEmpty) {
      return LiveVideoPlayer(
        playerId: widget.stream.id,
        videoAssetPath: widget.stream.videoAssetPath!,
        placeholderAssetPath: widget.stream.coverAssetPath,
        placeholderImageUrl: widget.stream.coverImageUrl,
        autoPlay: true,
        isMuted: false,
        showSoundToggle: false,
        fit: BoxFit.cover,
      );
    }
    if (widget.stream.coverAssetPath != null &&
        widget.stream.coverAssetPath!.isNotEmpty) {
      return Image.asset(
        widget.stream.coverAssetPath!,
        fit: BoxFit.cover,
        alignment: Alignment.center,
        cacheWidth: 800,
      );
    }
    if (widget.stream.coverImageUrl != null &&
        widget.stream.coverImageUrl!.isNotEmpty) {
      return CachedNetworkImage(
        imageUrl: widget.stream.coverImageUrl!,
        fit: BoxFit.cover,
        alignment: Alignment.center,
        memCacheWidth: 800,
        memCacheHeight: 1400,
        placeholder: (context, url) => Container(color: AppColors.background),
        errorWidget: (context, url, error) => _buildFallbackBackdrop(),
      );
    }
    return _buildFallbackBackdrop();
  }

  Widget _buildFallbackBackdrop() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1A1436), Color(0xFF0B091D)],
        ),
      ),
    );
  }

  void _showBeautyFilterModal() {
    String selectedFilter = 'Smooth';
    double filterIntensity = 0.70;

    final filters = [
      {'name': 'Original', 'icon': '✨'},
      {'name': 'Smooth', 'icon': '🌸'},
      {'name': 'Whiten', 'icon': '💎'},
      {'name': 'Blush', 'icon': '💖'},
      {'name': 'Slim', 'icon': '🧝'},
      {'name': 'Glow', 'icon': '🌟'},
      {'name': 'Cyberpunk', 'icon': '🔮'},
      {'name': 'Cinematic', 'icon': '🎬'},
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              decoration: const BoxDecoration(
                color: Color(0xFF101018),
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                border: Border(top: BorderSide(color: Color(0x66BA43F6), width: 1.5)),
                boxShadow: [
                  BoxShadow(color: Color(0x33BA43F6), blurRadius: 24, spreadRadius: -2),
                ],
              ),
              child: SafeArea(
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.auto_fix_high_rounded, color: Color(0xFFFF80AB), size: 22),
                              SizedBox(width: 8),
                              Text(
                                'Beauty & Video Filters',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          GestureDetector(
                            onTap: () => Navigator.pop(ctx),
                            child: const Icon(Icons.close_rounded, color: Colors.white70, size: 20),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Filter Intensity Slider
                      Row(
                        children: [
                          const Text('Intensity', style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600)),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                activeTrackColor: const Color(0xFFFF80AB),
                                thumbColor: Colors.white,
                                inactiveTrackColor: Colors.white24,
                                trackHeight: 3,
                              ),
                              child: Slider(
                                value: filterIntensity,
                                min: 0.0,
                                max: 1.0,
                                onChanged: (val) {
                                  setModalState(() => filterIntensity = val);
                                },
                              ),
                            ),
                          ),
                          Text(
                            '${(filterIntensity * 100).toInt()}%',
                            style: const TextStyle(color: Color(0xFFFF80AB), fontSize: 13, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Filter Presets Horizontal List
                      SizedBox(
                        height: 92,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          itemCount: filters.length,
                          separatorBuilder: (context, index) => const SizedBox(width: 12),
                          itemBuilder: (c, idx) {
                            final f = filters[idx];
                            final isSel = f['name'] == selectedFilter;
                            return GestureDetector(
                              onTap: () {
                                setModalState(() => selectedFilter = f['name'] as String);
                              },
                              behavior: HitTestBehavior.opaque,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 200),
                                    curve: Curves.easeOutCubic,
                                    width: isSel ? 52 : 46,
                                    height: isSel ? 52 : 46,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isSel ? const Color(0x44FF80AB) : const Color(0xFF1B1824),
                                      border: Border.all(
                                        color: isSel ? const Color(0xFFFF80AB) : Colors.white12,
                                        width: isSel ? 2 : 1,
                                      ),
                                      boxShadow: isSel
                                          ? const [
                                              BoxShadow(color: Color(0x66FF80AB), blurRadius: 10, spreadRadius: 1),
                                            ]
                                          : null,
                                    ),
                                    child: Center(
                                      child: Text(f['icon'] as String, style: const TextStyle(fontSize: 20)),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  SizedBox(
                                    width: 60,
                                    child: Text(
                                      f['name'] as String,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: isSel ? const Color(0xFFFF80AB) : Colors.white60,
                                        fontSize: 10.5,
                                        fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
                                        height: 1.2,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showShareModal() {
    final stream = widget.stream;
    final shareUrl = ShareLinks.live(stream.id);
    final shareText = 'Watch ${stream.streamerName} live on Tivoo! $shareUrl';

    TivooShareSheet.show(
      context,
      title: 'Share Live Stream',
      subtitle: 'Watch ${stream.streamerName} live on Tivoo',
      shareUrl: shareUrl,
      shareText: shareText,
    );
  }

  void _showViewerMoreOptions() {
    if (widget.isCreator || widget.stream.streamerName == 'Me') {
      CreatorMoreOptionsSheet.show(
        context,
        roomId: widget.stream.id,
        streamTitle: widget.stream.streamerBio.isNotEmpty
            ? widget.stream.streamerBio
            : 'My Live Stream',
      );
      return;
    }
    final stream = widget.stream;
    ViewerMoreOptionsSheet.show(
      context,
      streamerName: stream.streamerName,
      streamerId: stream.id,
      streamerAvatar: stream.streamerAssetPath ?? stream.streamerAvatarUrl,
      category: stream.category,
      onReport: () => ReportSheet.show(
        context,
        targetType: ReportTarget.live,
        targetId: stream.id,
        title: 'Report live',
        userId: _hostUserId,
        username: stream.streamerName,
      ),
      onBlock: () => ref.read(followControllerProvider.notifier).blockUser(_hostUserId),
      onNotInterested: () {},
    );
  }

  /// The host's user id (follow, unfollow and block act on the person, not the room).
  String get _hostUserId {
    final id = widget.stream.userId;
    return (id != null && id.isNotEmpty) ? id : widget.stream.id;
  }

  void _handleFollowStreamer() {
    final stream = widget.stream;
    final hostId = _hostUserId;
    final followMap = ref.read(followControllerProvider);
    final rel = followMap[hostId] ??
        ref.read(followControllerProvider.notifier).getRelationship(
              hostId,
              defaultName: stream.streamerName,
              defaultAvatar: stream.streamerAssetPath ?? stream.streamerAvatarUrl ?? '',
              initialFollowing: stream.isFollowing,
            );

    if (rel.isNotFollowing) {
      ref.read(followControllerProvider.notifier).sendFollowRequest(
            hostId,
            targetName: stream.streamerName,
            targetAvatar: stream.streamerAssetPath ?? stream.streamerAvatarUrl ?? '',
            onStatusNotify: (msg) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(msg),
                  backgroundColor: const Color(0xFF192233),
                  behavior: SnackBarBehavior.floating,
                  duration: const Duration(seconds: 2),
                ),
              );
            },
          );
    } else if (rel.isRequested) {
      InstagramFollowActionsSheet.showRequestedSheet(
        context,
        relationship: rel,
        streamerId: hostId,
        onCancelRequest: () {
          ref.read(followControllerProvider.notifier).cancelFollowRequest(
                hostId,
                onStatusNotify: (msg) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(msg),
                      backgroundColor: const Color(0xFF192233),
                      behavior: SnackBarBehavior.floating,
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
              );
        },
      );
    } else if (rel.isFollowingOrMutual) {
      InstagramFollowActionsSheet.show(
        context,
        relationship: rel,
        streamerId: hostId,
      );
    } else if (rel.isBlocked) {
      ref.read(followControllerProvider.notifier).unblockUser(
            hostId,
            onStatusNotify: (msg) {
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(msg),
                  backgroundColor: const Color(0xFF192233),
                  behavior: SnackBarBehavior.floating,
                  duration: const Duration(seconds: 2),
                ),
              );
            },
          );
    }
  }
}

