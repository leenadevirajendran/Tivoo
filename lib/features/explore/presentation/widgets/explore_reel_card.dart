import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/reel_video_manager.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../../../../core/widgets/reel_media_view.dart';
import '../../../../core/widgets/tivoo_share_sheet.dart';
import '../../../home/domain/models/live_stream_card_model.dart';
import '../../../home/presentation/widgets/streamer_id_profile_sheet.dart';
import '../../../live_stream/presentation/widgets/floating_hearts_overlay.dart';
import '../../../profile/presentation/controllers/follow_controller.dart';
import '../../../profile/presentation/widgets/instagram_follow_actions_sheet.dart';
import '../../../profile/presentation/widgets/instagram_follow_button.dart';
import '../../domain/models/explore_stream_model.dart';
import '../controllers/comments_controller.dart';
import '../controllers/posts_controller.dart';
import 'comments_sheet.dart';

/// One full-screen Explore video with the creator info and the action rail.
class ExploreReelCard extends ConsumerStatefulWidget {
  final ExploreStreamModel stream;
  final bool isActive;

  const ExploreReelCard({super.key, required this.stream, this.isActive = true});

  @override
  ConsumerState<ExploreReelCard> createState() => _ExploreReelCardState();
}

class _ExploreReelCardState extends ConsumerState<ExploreReelCard> with SingleTickerProviderStateMixin {
  final _heartsKey = GlobalKey<FloatingHeartsOverlayState>();
  late final AnimationController _likePop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  late bool _isLiked = widget.stream.isLiked;
  late int _likes = widget.stream.post?.likes ?? _parseCount(widget.stream.diamondsCount);
  bool _showComments = false;

  ExploreStreamModel get _s => widget.stream;

  (String, bool) get _commentsKey => (_s.id, false);

  String get _authorId => _s.post?.authorId ?? '';

  bool get _isOwnPost => _s.post != null && ref.watch(postsControllerProvider).isMine(_s.post!);

  @override
  void didUpdateWidget(ExploreReelCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isActive && _showComments) {
      _showComments = false;
    }
    if (oldWidget.stream.id != widget.stream.id ||
        oldWidget.stream.isLiked != widget.stream.isLiked ||
        oldWidget.stream.diamondsCount != widget.stream.diamondsCount ||
        oldWidget.stream.post?.likes != widget.stream.post?.likes) {
      _isLiked = widget.stream.isLiked;
      _likes = widget.stream.post?.likes ?? _parseCount(widget.stream.diamondsCount);
    }
  }

  static int _parseCount(String s) {
    final clean = s.trim().toUpperCase().replaceAll(',', '');
    final n = double.tryParse(clean.replaceAll(RegExp('[KM]'), '')) ?? 0;
    return (clean.endsWith('M') ? n * 1e6 : clean.endsWith('K') ? n * 1e3 : n).toInt();
  }

  static String _format(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
    return '$n';
  }

  @override
  void dispose() {
    _likePop.dispose();
    super.dispose();
  }

  Future<void> _like({bool fromDoubleTap = false}) async {
    if (fromDoubleTap && _isLiked) {
      _likePop.forward(from: 0);
      _heartsKey.currentState?.addPinkHearts(count: 3);
      return;
    }

    final targetLiked = fromDoubleTap ? true : !_isLiked;
    setState(() {
      if (_isLiked && !fromDoubleTap) {
        _isLiked = false;
        _likes = (_likes - 1).clamp(0, 1 << 30);
      } else if (!_isLiked) {
        _isLiked = true;
        _likes++;
      }
    });
    if (targetLiked) {
      _likePop.forward(from: 0);
      _heartsKey.currentState?.addPinkHearts(count: fromDoubleTap ? 3 : 1);
    }

    if (_s.post == null) return;
    final err = await ref
        .read(postsControllerProvider.notifier)
        .toggleLike(_s.id, onlyIfUnliked: fromDoubleTap);
    if (err != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err), duration: const Duration(seconds: 2)),
      );
    }
  }

  Future<void> _confirmDelete() async {
    final post = _s.post;
    if (post == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141927),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete video?', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: const Text(
          'This video will be removed from Explore and your profile.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel', style: TextStyle(color: Colors.white60))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(postsControllerProvider.notifier).delete(post);
      messenger.showSnackBar(const SnackBar(content: Text('Video deleted')));
    } catch (e) {
      final msg = e.toString().replaceFirst('HttpException: ', '');
      messenger.showSnackBar(SnackBar(content: Text(msg.isEmpty ? 'Could not delete video' : msg)));
    }
  }

  void _share() {
    if (_s.post != null && !_s.post!.allowShare) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Creator disabled sharing for this video')),
      );
      return;
    }
    final url = 'https://tivoo.app/video/${_s.id}';
    TivooShareSheet.show(
      context,
      title: 'Share Video',
      subtitle: _s.streamerName,
      shareUrl: url,
      shareText: 'Watch ${_s.streamerName}\'s video on Tivoo! $url',
      canDownload: true,
      allowDownload: _s.allowDownloads,
      videoAuthor: _s.streamerName,
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final compact = mq.size.height < 720;
    final button = compact ? 42.0 : 48.0;
    final gap = compact ? 12.0 : 16.0;
    final bottom = (compact ? 78.0 : 92.0) + mq.padding.bottom * 0.5;
    final commentsState = ref.watch(commentsProvider(_commentsKey));
    final comments = commentsState.comments.isNotEmpty
        ? commentsState.comments.length
        : _s.commentsCount;
    final keyboard = mq.viewInsets.bottom;
    final isKeyboardOpen = keyboard > 0;
    final screenH = mq.size.height;
    final topPadding = mq.padding.top;
    final usableHeight = screenH - topPadding;

    if (_showComments) {
      // Responsive video height calculation (like PK Battle):
      // When typing (keyboard is open): shrink so that both the video, comments list,
      // and the active typing field stay above the keyboard.
      final double videoHeight;
      if (isKeyboardOpen) {
        final availableAboveKeyboard = usableHeight - keyboard;
        videoHeight = (availableAboveKeyboard * 0.40).clamp(140.0, 230.0);
      } else {
        videoHeight = (usableHeight * 0.44).clamp(240.0, 360.0);
      }

      return Scaffold(
        backgroundColor: Colors.black,
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // 1. Shrunken video container with smooth AnimatedContainer
              AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                height: videoHeight,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(22)),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.12), width: 1),
                  boxShadow: const [
                    BoxShadow(color: Colors.black87, blurRadius: 18, offset: Offset(0, 6)),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onDoubleTap: () => _like(fromDoubleTap: true),
                      onTap: () => FocusScope.of(context).unfocus(),
                      child: ReelMediaView(
                        videoAssetPath: _s.videoAssetPath,
                        coverAssetPath: _s.coverAssetPath,
                        coverImageUrl: _s.coverImageUrl,
                        isActive: widget.isActive,
                      ),
                    ),
                    const IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x88000000), Colors.transparent, Color(0x66000000)],
                            stops: [0.0, 0.4, 1.0],
                          ),
                        ),
                      ),
                    ),
                    // Header overlay on shrunken video
                    Positioned(
                      top: 10,
                      left: 12,
                      right: 12,
                      child: Row(
                        children: [
                          _buildAvatar(),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _s.streamerName,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.bold,
                                    shadows: [Shadow(color: Colors.black87, blurRadius: 4)],
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  _s.subCategory,
                                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          // Like button pill
                          GestureDetector(
                            onTap: _like,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.white12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _isLiked ? Icons.favorite_rounded : Icons.favorite_outline_rounded,
                                    color: _isLiked ? Colors.redAccent : Colors.white70,
                                    size: 14,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    _format(_likes),
                                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // 2. Comments Inline Section
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(bottom: keyboard),
                  child: CommentsSheet(
                    itemId: _s.id,
                    allowComments: _s.post?.allowComments ?? true,
                    canModerateComments: _isOwnPost,
                    isInline: true,
                    onClose: () {
                      FocusScope.of(context).unfocus();
                      setState(() => _showComments = false);
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return FloatingHeartsOverlay(
      key: _heartsKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Video (double-tap to like). Only this layer listens for double taps so the
          // buttons react instantly.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: () => _like(fromDoubleTap: true),
            child: ReelMediaView(
              videoAssetPath: _s.videoAssetPath,
              fallbackVideoUrl: _s.fallbackVideoUrl,
              coverAssetPath: _s.coverAssetPath,
              coverImageUrl: _s.coverImageUrl,
              isActive: widget.isActive,
            ),
          ),
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x88000000), Colors.transparent, Colors.transparent, Color(0xCC000000)],
                  stops: [0.0, 0.18, 0.6, 1.0],
                ),
              ),
            ),
          ),

          // Action rail
          Positioned(
            right: 10,
            bottom: bottom,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildAvatar(),
                SizedBox(height: gap + 6),
                ScaleTransition(
                  scale: TweenSequence<double>([
                    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.3), weight: 40),
                    TweenSequenceItem(tween: Tween(begin: 1.3, end: 1.0), weight: 60),
                  ]).animate(CurvedAnimation(parent: _likePop, curve: Curves.easeOut)),
                  child: _GlassAction(
                    size: button,
                    count: _format(_likes),
                    highlighted: _isLiked,
                    semantics: _isLiked ? 'Unlike' : 'Like',
                    onTap: _like,
                    icon: _isLiked ? Icons.favorite_rounded : Icons.favorite_outline_rounded,
                  ),
                ),
                SizedBox(height: gap),
                _GlassAction(
                  size: button,
                  count: comments == 0 ? null : _format(comments),
                  semantics: 'Comments',
                  onTap: () => CommentsSheet.show(
                    context,
                    itemId: _s.id,
                    allowComments: _s.post?.allowComments ?? true,
                    canModerateComments: _isOwnPost,
                  ),
                  icon: Icons.mode_comment_outlined,
                  flipIcon: true,
                ),
                SizedBox(height: gap),
                _GlassAction(
                  size: button,
                  semantics: 'Share',
                  onTap: _share,
                  icon: Icons.send_rounded,
                  iconTurn: -0.42,
                ),
                SizedBox(height: gap),
                ValueListenableBuilder<bool>(
                  valueListenable: ReelVideoManager.instance.isMutedNotifier,
                  builder: (context, muted, _) => _GlassAction(
                    size: button,
                    semantics: muted ? 'Unmute' : 'Mute',
                    onTap: ReelVideoManager.instance.toggleMute,
                    icon: muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                  ),
                ),
                if (_isOwnPost) ...[
                  SizedBox(height: gap),
                  _GlassAction(
                    size: button,
                    semantics: 'Delete',
                    onTap: _confirmDelete,
                    icon: Icons.delete_outline_rounded,
                  ),
                ],
                SizedBox(height: gap + 2),
                _SpinningDisc(
                  size: button * 0.8,
                  spinning: widget.isActive,
                  assetPath: _s.avatarAssetPath,
                  imageUrl: _s.avatarUrl,
                ),
              ],
            ),
          ),

          // Creator + caption
          Positioned(
            left: 16,
            right: button + 30,
            bottom: bottom,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        _s.streamerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: compact ? 15 : 16.5,
                          fontWeight: FontWeight.w700,
                          shadows: const [Shadow(color: Colors.black54, blurRadius: 6)],
                        ),
                      ),
                    ),
                    if (_s.isVerified) ...[
                      const SizedBox(width: 5),
                      const Icon(Icons.verified, color: AppColors.primaryYellow, size: 16),
                    ],
                    if (!_isOwnPost && _authorId.isNotEmpty) ...[
                      const SizedBox(width: 10),
                      InstagramFollowButton(
                        userId: _authorId,
                        userName: _s.streamerName,
                        userAvatar: _s.avatarAssetPath ?? _s.avatarUrl ?? '',
                        initialFollowing: _s.isFollowingAuthor,
                        height: 30,
                        fontSize: 11.5,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _s.subCategory,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAvatar() {
    final authorId = _authorId;
    final rel = authorId.isEmpty
        ? null
        : (ref.watch(followControllerProvider)[authorId] ??
            ref
                .read(followControllerProvider.notifier)
                .getRelationship(
                  authorId,
                  defaultName: _s.streamerName,
                  defaultAvatar: _s.avatarAssetPath ?? _s.avatarUrl ?? '',
                  initialFollowing: _s.isFollowingAuthor,
                ));

    void onBadgeTap() {
      if (rel == null || authorId.isEmpty) return;
      final follow = ref.read(followControllerProvider.notifier);
      if (rel.isNotFollowing) {
        follow.sendFollowRequest(
          authorId,
          targetName: _s.streamerName,
          targetAvatar: _s.avatarAssetPath ?? _s.avatarUrl ?? '',
          onStatusNotify: (msg) => ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2))),
        );
      } else if (rel.isRequested) {
        InstagramFollowActionsSheet.showRequestedSheet(
          context,
          relationship: rel,
          streamerId: authorId,
          onCancelRequest: () => follow.cancelFollowRequest(authorId),
        );
      } else {
        InstagramFollowActionsSheet.show(context, relationship: rel, streamerId: authorId);
      }
    }

    return Stack(
      alignment: Alignment.bottomCenter,
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: authorId.isEmpty
              ? null
              : () => StreamerIdProfileSheet.show(
                    context,
                    stream: LiveStreamCardModel(
                      id: _s.id,
                      userId: authorId,
                      streamerName: _s.streamerName,
                      streamerBio: _s.subCategory,
                      streamerAssetPath: _s.avatarAssetPath,
                      streamerAvatarUrl: _s.avatarUrl,
                      viewersCount: _s.viewersCount,
                      diamondsCount: _s.diamondsCount,
                      isFollowing: rel?.isFollowingOrMutual ?? _s.isFollowingAuthor,
                      isVerified: _s.isVerified,
                    ),
                  ),
          child: Container(
            padding: const EdgeInsets.all(2.2),
            decoration: const BoxDecoration(shape: BoxShape.circle, gradient: _ringGradient),
            child: CustomAvatar(
              radius: 22,
              assetPath: _s.avatarAssetPath,
              imageUrl: _s.avatarUrl,
              fallbackText: _s.streamerName,
            ),
          ),
        ),
        if (!_isOwnPost && rel != null)
          Positioned(
            bottom: -7,
            child: GestureDetector(
              onTap: onBadgeTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: rel.isFollowingOrMutual
                      ? const LinearGradient(colors: [Color(0xFF4CD964), Color(0xFF2E7D32)])
                      : _likeGradient,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: Icon(
                  rel.isFollowingOrMutual
                      ? Icons.check_rounded
                      : rel.isRequested
                      ? Icons.schedule_rounded
                      : Icons.add_rounded,
                  color: Colors.white,
                  size: 13,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

const _ringGradient = SweepGradient(colors: [Color(0xFFFFD54F), Color(0xFFFF3B8D), Color(0xFF8E5BFF), Color(0xFFFFD54F)]);
const _likeGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFFFF6A88), Color(0xFFFF2D55), Color(0xFFE0115F)],
);

/// Frosted-glass round button with an optional count under it; springs while pressed.
class _GlassAction extends StatefulWidget {
  final IconData icon;
  final double size;
  final String semantics;
  final VoidCallback onTap;
  final String? count;
  final bool highlighted;
  final bool flipIcon;
  final double iconTurn;

  const _GlassAction({
    required this.icon,
    required this.size,
    required this.semantics,
    required this.onTap,
    this.count,
    this.highlighted = false,
    this.flipIcon = false,
    this.iconTurn = 0,
  });

  @override
  State<_GlassAction> createState() => _GlassActionState();
}

class _GlassActionState extends State<_GlassAction> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    Widget icon = Icon(widget.icon, color: Colors.white, size: s * 0.5);
    if (widget.flipIcon) icon = Transform.flip(flipX: true, child: icon);
    if (widget.iconTurn != 0) icon = Transform.rotate(angle: widget.iconTurn, child: icon);

    return Semantics(
      button: true,
      label: widget.semantics,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedScale(
              scale: _pressed ? 0.86 : 1,
              duration: const Duration(milliseconds: 110),
              child: ClipOval(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: s,
                    height: s,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: widget.highlighted
                          ? _likeGradient
                          : LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Colors.white.withValues(alpha: 0.26), Colors.white.withValues(alpha: 0.08)],
                            ),
                      border: Border.all(color: Colors.white.withValues(alpha: widget.highlighted ? 0.6 : 0.28)),
                    ),
                    child: Center(child: icon),
                  ),
                ),
              ),
            ),
            if (widget.count != null) ...[
              const SizedBox(height: 4),
              Text(
                widget.count!,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  shadows: [Shadow(color: Color(0x99000000), blurRadius: 8)],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Rotating record with the creator's photo, like the sound disc on Reels / TikTok.
class _SpinningDisc extends StatefulWidget {
  final double size;
  final bool spinning;
  final String? assetPath;
  final String? imageUrl;

  const _SpinningDisc({required this.size, required this.spinning, this.assetPath, this.imageUrl});

  @override
  State<_SpinningDisc> createState() => _SpinningDiscState();
}

class _SpinningDiscState extends State<_SpinningDisc> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 5));

  @override
  void initState() {
    super.initState();
    if (widget.spinning) _spin.repeat();
  }

  @override
  void didUpdateWidget(covariant _SpinningDisc old) {
    super.didUpdateWidget(old);
    if (widget.spinning && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!widget.spinning && _spin.isAnimating) {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _spin,
      child: Container(
        width: widget.size,
        height: widget.size,
        padding: EdgeInsets.all(widget.size * 0.2),
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: SweepGradient(
            colors: [Color(0xFF1B1B1F), Color(0xFF3A3A42), Color(0xFF1B1B1F), Color(0xFF3A3A42), Color(0xFF1B1B1F)],
          ),
          boxShadow: [BoxShadow(color: Color(0x88000000), blurRadius: 8)],
        ),
        child: CustomAvatar(radius: widget.size * 0.3, assetPath: widget.assetPath, imageUrl: widget.imageUrl),
      ),
    );
  }
}
