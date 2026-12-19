import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/services/reel_video_manager.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../../../../core/widgets/reel_media_view.dart';
import '../../../../core/widgets/tivoo_share_sheet.dart';
import '../../../../core/widgets/tivoo_toast.dart';
import '../../../home/domain/models/live_stream_card_model.dart';
import '../../../home/presentation/widgets/streamer_id_profile_sheet.dart';
import '../../../live_stream/presentation/widgets/floating_hearts_overlay.dart';
import '../../../messages/presentation/controllers/messages_controller.dart';
import '../../../profile/presentation/controllers/follow_controller.dart';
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
    return (clean.endsWith('M')
            ? n * 1e6
            : clean.endsWith('K')
            ? n * 1e3
            : n)
        .toInt();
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
      TivooToast.show(context, title: 'Could not update like', message: err, isError: true);
    }
  }

  Future<void> _confirmDelete() async {
    final post = _s.post;
    if (post == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF16161C),
        insetPadding: const EdgeInsets.symmetric(horizontal: 36),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFFFF4D4F).withValues(alpha: 0.14),
                ),
                child: const Icon(Icons.delete_outline_rounded, color: Color(0xFFFF6B6B), size: 26),
              ),
              const SizedBox(height: 14),
              Text('Delete this reel?', style: _font(17, FontWeight.w700)),
              const SizedBox(height: 6),
              Text(
                'It will be removed from Explore and your profile. This can\'t be undone.',
                textAlign: TextAlign.center,
                style: _font(13, FontWeight.w500, color: const Color(0xFFB0B0B8), height: 1.4),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white24),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text('Cancel', style: _font(14, FontWeight.w600)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFE5484D),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text('Delete', style: _font(14, FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final toastContext = Navigator.of(context).context;
    try {
      await ref.read(postsControllerProvider.notifier).delete(post);
      if (toastContext.mounted) TivooToast.show(toastContext, title: 'Reel deleted');
    } catch (e) {
      if (toastContext.mounted) {
        TivooToast.show(
          toastContext,
          title: 'Could not delete reel',
          message: PostsController.formatError(e),
          isError: true,
        );
      }
    }
  }

  String get _shareUrl => 'https://tivoo.app/video/${_s.id}';

  void _share() {
    if (_s.post != null && !_s.post!.allowShare && !_isOwnPost) {
      TivooToast.show(
        context,
        title: 'Sharing is turned off',
        message: 'The creator turned off sharing for this reel.',
      );
      return;
    }
    final videoId = _s.post?.id;
    final messages = ref.read(messagesControllerProvider.notifier);
    TivooShareSheet.show(
      context,
      title: 'Share reel',
      subtitle: _s.streamerName,
      shareUrl: _shareUrl,
      shareText: 'Watch ${_s.streamerName}\'s reel on Tivoo! $_shareUrl',
      canDownload: true,
      allowDownload: _s.allowDownloads,
      videoAuthor: _s.streamerName,
      // Sends the reel itself, so it opens inside Tivoo messages.
      onSendToUser: videoId == null ? null : (userId) => messages.sendReel(peerId: userId, videoId: videoId),
    );
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: _shareUrl));
    if (mounted) TivooToast.show(context, title: 'Link copied', icon: Icons.link_rounded);
  }

  void _notInterested() {
    ref.read(postsControllerProvider.notifier).hidePost(_s.id);
    TivooToast.show(
      context,
      title: 'Reel hidden',
      message: 'You won\'t see it again in this session.',
      icon: Icons.visibility_off_rounded,
    );
  }

  Future<void> _showMoreSheet() async {
    final own = _isOwnPost;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ReelOptionsSheet(
        options: [
          const _ReelOption('share', Icons.send_outlined, 'Share to…'),
          const _ReelOption('copy', Icons.link_rounded, 'Copy link'),
          if (!own && _s.post != null)
            const _ReelOption('hide', Icons.visibility_off_outlined, 'Not interested'),
          if (own && _s.post != null)
            const _ReelOption('delete', Icons.delete_outline_rounded, 'Delete reel', destructive: true),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'share':
        _share();
      case 'copy':
        await _copyLink();
      case 'hide':
        _notInterested();
      case 'delete':
        await _confirmDelete();
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final compact = mq.size.height < 720;
    final button = compact ? 42.0 : 48.0;
    final gap = compact ? 12.0 : 16.0;
    final bottom = (compact ? 78.0 : 92.0) + mq.padding.bottom * 0.5;
    final comments = _s.post != null
        ? _s.commentsCount
        : ref.watch(commentsProvider(_commentsKey)).comments.length;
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
                  boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 18, offset: Offset(0, 6))],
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
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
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

    final post = _s.post;
    final username = post?.authorUsername ?? '';
    final caption = post != null ? post.caption.trim() : _s.subCategory;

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
                  colors: [Color(0x99000000), Colors.transparent, Colors.transparent, Color(0xD9000000)],
                  stops: [0.0, 0.16, 0.55, 1.0],
                ),
              ),
            ),
          ),

          // Action rail
          Positioned(
            right: 12,
            bottom: bottom,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ScaleTransition(
                  scale: TweenSequence<double>([
                    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.25), weight: 40),
                    TweenSequenceItem(tween: Tween(begin: 1.25, end: 1.0), weight: 60),
                  ]).animate(CurvedAnimation(parent: _likePop, curve: Curves.easeOut)),
                  child: _GlassAction(
                    size: button,
                    count: _format(_likes),
                    highlighted: _isLiked,
                    semantics: _isLiked ? 'Unlike' : 'Like',
                    onTap: _like,
                    icon: _isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  ),
                ),
                SizedBox(height: gap),
                _GlassAction(
                  size: button,
                  count: _format(comments),
                  semantics: 'Comments',
                  onTap: () => CommentsSheet.show(
                    context,
                    itemId: _s.id,
                    allowComments: _s.post?.allowComments ?? true,
                    canModerateComments: _isOwnPost,
                  ),
                  icon: Icons.chat_bubble_outline_rounded,
                ),
                SizedBox(height: gap),
                _GlassAction(
                  size: button,
                  semantics: 'Share',
                  onTap: _share,
                  icon: Icons.send_outlined,
                  iconTurn: -0.4,
                ),
                SizedBox(height: gap),
                _GlassAction(
                  size: button,
                  semantics: 'More options',
                  onTap: _showMoreSheet,
                  icon: Icons.more_horiz_rounded,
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
                SizedBox(height: gap + 4),
                _SpinningDisc(
                  size: button * 0.78,
                  spinning: widget.isActive,
                  assetPath: _s.avatarAssetPath,
                  imageUrl: _s.avatarUrl,
                ),
              ],
            ),
          ),

          // Creator + caption
          Positioned(
            left: 14,
            right: button + 30,
            bottom: bottom,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    _buildAvatar(radius: 19),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  _s.streamerName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _font(compact ? 14.5 : 15.5, FontWeight.w700, shadow: true),
                                ),
                              ),
                              if (_s.isVerified) ...[
                                const SizedBox(width: 4),
                                const Icon(Icons.verified_rounded, color: AppColors.primaryYellow, size: 15),
                              ],
                            ],
                          ),
                          if (username.isNotEmpty)
                            Text(
                              '@$username',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _font(12, FontWeight.w500, color: const Color(0xD9FFFFFF), shadow: true),
                            ),
                        ],
                      ),
                    ),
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
                if (caption.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    caption,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _font(13.5, FontWeight.w500, height: 1.35, shadow: true),
                  ),
                ],
                if (post?.musicTitle != null && post!.musicTitle!.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.music_note_rounded, color: AppColors.primaryYellow, size: 14),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          post.musicTitle!.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _font(12, FontWeight.w600, color: const Color(0xE6FFFFFF), shadow: true),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAvatar({double radius = 22}) {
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

    return GestureDetector(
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
        padding: const EdgeInsets.all(2),
        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: AppColors.vipGoldGradient),
        child: Container(
          padding: const EdgeInsets.all(1.5),
          decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.black),
          child: CustomAvatar(
            radius: radius,
            assetPath: _s.avatarAssetPath,
            imageUrl: _s.avatarUrl,
            fallbackText: _s.streamerName,
          ),
        ),
      ),
    );
  }
}

TextStyle _font(
  double size,
  FontWeight weight, {
  Color color = Colors.white,
  double? height,
  bool shadow = false,
}) => GoogleFonts.plusJakartaSans(
  color: color,
  fontSize: size,
  fontWeight: weight,
  height: height,
  shadows: shadow ? const [Shadow(color: Color(0x99000000), blurRadius: 8)] : null,
);

class _ReelOption {
  final String id;
  final IconData icon;
  final String label;
  final bool destructive;

  const _ReelOption(this.id, this.icon, this.label, {this.destructive = false});
}

/// Bottom sheet behind the ⋯ button. Delete lives here (with a confirmation) so it can't be
/// tapped by accident while watching.
class _ReelOptionsSheet extends StatelessWidget {
  final List<_ReelOption> options;

  const _ReelOptionsSheet({required this.options});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: Material(
        color: const Color(0xFF16161C),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                ),
                for (final option in options)
                  ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    leading: Icon(
                      option.icon,
                      color: option.destructive ? const Color(0xFFFF6B6B) : AppColors.primaryYellow,
                    ),
                    title: Text(
                      option.label,
                      style: _font(
                        15,
                        FontWeight.w600,
                        color: option.destructive ? const Color(0xFFFF6B6B) : Colors.white,
                      ),
                    ),
                    onTap: () => Navigator.of(context).pop(option.id),
                  ),
                const Divider(color: Colors.white12, height: 12),
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  title: Center(
                    child: Text('Cancel', style: _font(15, FontWeight.w600, color: const Color(0xFFB0B0B8))),
                  ),
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const _likeColor = AppColors.accentPink;

/// Frosted-glass round button with an optional count under it; springs while pressed.
class _GlassAction extends StatefulWidget {
  final IconData icon;
  final double size;
  final String semantics;
  final VoidCallback onTap;
  final String? count;
  final bool highlighted;
  final double iconTurn;

  const _GlassAction({
    required this.icon,
    required this.size,
    required this.semantics,
    required this.onTap,
    this.count,
    this.highlighted = false,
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
    final on = widget.highlighted;
    Widget icon = Icon(widget.icon, color: on ? _likeColor : Colors.white, size: s * 0.5);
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
              scale: _pressed ? 0.88 : 1,
              duration: const Duration(milliseconds: 110),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: on ? _likeColor.withValues(alpha: 0.35) : const Color(0x55000000),
                      blurRadius: on ? 16 : 10,
                    ),
                  ],
                ),
                child: ClipOval(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      width: s,
                      height: s,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.black.withValues(alpha: 0.28),
                        border: Border.all(
                          color: on
                              ? _likeColor.withValues(alpha: 0.75)
                              : AppColors.primaryYellow.withValues(alpha: 0.28),
                          width: 1,
                        ),
                      ),
                      child: Center(child: icon),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.count != null) ...[
              const SizedBox(height: 5),
              Text(widget.count!, style: _font(12, FontWeight.w700, shadow: true)),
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
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );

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
            colors: [
              Color(0xFF1B1B1F),
              Color(0xFF3A3A42),
              Color(0xFF1B1B1F),
              Color(0xFF3A3A42),
              Color(0xFF1B1B1F),
            ],
          ),
          boxShadow: [BoxShadow(color: Color(0x88000000), blurRadius: 8)],
          border: Border.fromBorderSide(BorderSide(color: Color(0x66FFD600), width: 1)),
        ),
        child: CustomAvatar(
          radius: widget.size * 0.3,
          assetPath: widget.assetPath,
          imageUrl: widget.imageUrl,
        ),
      ),
    );
  }
}
