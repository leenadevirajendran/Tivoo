import 'package:flutter/material.dart';
import '../../../../core/widgets/tivoo_toast.dart';
import '../widgets/reel_actions.dart';
import '../../../reports/data/report_api.dart';
import '../../../reports/presentation/report_sheet.dart';
import '../widgets/reel_glass_action.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import 'package:tivoo/core/services/reel_video_manager.dart';
import 'package:tivoo/core/services/session_storage.dart';
import 'package:tivoo/core/theme/luxe_theme.dart';
import 'package:tivoo/core/utils/video_source.dart';
import 'package:tivoo/core/widgets/custom_avatar.dart';
import 'package:tivoo/features/profile/presentation/open_user_profile.dart';
import 'package:tivoo/features/auth/presentation/controllers/auth_controller.dart';
import 'package:tivoo/features/explore/domain/models/video_post.dart';
import 'package:tivoo/features/explore/presentation/controllers/comments_controller.dart';
import 'package:tivoo/features/explore/presentation/controllers/posts_controller.dart';
import 'package:tivoo/features/explore/presentation/widgets/comments_sheet.dart';
import '../../../../core/services/screen_awake.dart';

/// Full-screen vertical player for uploaded video posts with 4K clarity and mobile responsiveness.
class VideoPostViewerScreen extends ConsumerStatefulWidget {
  final List<VideoPost> posts;
  final int initialIndex;

  const VideoPostViewerScreen({super.key, required this.posts, this.initialIndex = 0});

  static Future<void> open(BuildContext context, List<VideoPost> posts, {int initialIndex = 0}) {
    ReelVideoManager.instance.disposeAll();
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VideoPostViewerScreen(posts: posts, initialIndex: initialIndex),
      ),
    );
  }

  @override
  ConsumerState<VideoPostViewerScreen> createState() => _VideoPostViewerScreenState();
}

class _VideoPostViewerScreenState extends ConsumerState<VideoPostViewerScreen> {
  late final PageController _pages = PageController(initialPage: widget.initialIndex);
  late List<VideoPost> _posts = List.of(widget.posts);
  late int _current = widget.initialIndex;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _delete(VideoPost post) async {
    if (!await confirmDeleteReel(context) || !mounted) return;
    final toastContext = Navigator.of(context).context;
    try {
      await ref.read(postsControllerProvider.notifier).delete(post);
      if (toastContext.mounted) TivooToast.show(toastContext, title: 'Reel deleted');
      if (!mounted) return;
      if (_posts.length == 1) {
        Navigator.of(context).pop();
      } else {
        setState(() {
          _posts = _posts.where((p) => p.id != post.id).toList();
          _current = _current.clamp(0, _posts.length - 1);
        });
      }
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

  @override
  Widget build(BuildContext context) {
    final posts = ref.watch(postsControllerProvider);
    final mq = MediaQuery.of(context);
    final isTablet = mq.size.width >= 600;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: isTablet ? 480 : double.infinity),
          child: Stack(
            children: [
              PageView.builder(
                controller: _pages,
                scrollDirection: Axis.vertical,
                itemCount: _posts.length,
                onPageChanged: (i) => setState(() => _current = i),
                itemBuilder: (_, i) => _PostPage(
                  key: ValueKey(_posts[i].id),
                  post: _posts[i],
                  isActive: i == _current,
                  isMine: posts.isMine(_posts[i]),
                  onDelete: () => _delete(_posts[i]),
                ),
              ),
              Positioned(
                top: mq.padding.top + 6,
                left: 8,
                child: IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 22),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PostPage extends ConsumerStatefulWidget {
  final VideoPost post;
  final bool isActive;
  final bool isMine;
  final VoidCallback onDelete;

  const _PostPage({
    super.key,
    required this.post,
    required this.isActive,
    required this.isMine,
    required this.onDelete,
  });

  @override
  ConsumerState<_PostPage> createState() => _PostPageState();
}

class _PostPageState extends ConsumerState<_PostPage> {
  late VideoPlayerController _c;
  bool _ready = false;
  bool _error = false;
  bool _triedMp4Fallback = false;
  bool _viewRecorded = false;
  late bool _liked = widget.post.isLiked;
  late int _likes = widget.post.likes;

  @override
  void initState() {
    super.initState();
    _initController();
    ScreenAwake.liveOpen.addListener(_onLiveOpenChanged);
    ReelVideoManager.instance.isMutedNotifier.addListener(_applyVolume);
  }

  /// Sound on/off is shared with the Explore reels.
  void _applyVolume() {
    if (_ready || _c.value.isInitialized) {
      _c.setVolume(ReelVideoManager.instance.isMuted ? 0.0 : 1.0);
    }
  }

  /// A live opened on top: pause this reel. Back from the live: play again if it's on screen.
  void _onLiveOpenChanged() {
    if (!mounted || !_ready) return;
    if (ScreenAwake.liveOpen.value) {
      _c.pause();
    } else if (widget.isActive) {
      _c.play();
    }
  }

  void _initController({String? overrideSource}) {
    final source = overrideSource ?? widget.post.playbackUrl;
    _c = videoControllerFor(source, preferPlatformView: true);
    _c.addListener(_onTick);
    _c
        .initialize()
        .then((_) {
          if (!mounted) return;
          _c.setLooping(true);
          _applyVolume();
          if (widget.isActive && !ScreenAwake.liveOpen.value) {
            _c.play();
            _markView();
          }
          setState(() {
            _ready = true;
            _error = false;
          });
        })
        .catchError((err) {
          debugPrint('VideoPostViewer: playback init error for $source: $err');
          final alt = (source == widget.post.videoUrl) ? widget.post.hlsUrl : widget.post.videoUrl;
          if (!_triedMp4Fallback && alt != null && alt.isNotEmpty && source != alt) {
            _triedMp4Fallback = true;
            _c.removeListener(_onTick);
            _c.dispose();
            _initController(overrideSource: alt);
            return;
          }
          if (mounted) setState(() => _error = true);
        });
  }

  void _markView() {
    if (_viewRecorded) return;
    _viewRecorded = true;
    ref.read(postsControllerProvider.notifier).recordView(widget.post.id);
  }

  void _retry() {
    _triedMp4Fallback = false;
    setState(() {
      _error = false;
      _ready = false;
    });
    _c.removeListener(_onTick);
    _c.dispose();
    _initController();
  }

  void _onTick() {
    if (!mounted) return;
    if (_c.value.hasError && !_triedMp4Fallback) {
      final alt = (_c.dataSource == widget.post.videoUrl) ? widget.post.hlsUrl : widget.post.videoUrl;
      if (alt != null && alt.isNotEmpty && alt != _c.dataSource) {
        _triedMp4Fallback = true;
        _c.removeListener(_onTick);
        _c.dispose();
        _initController(overrideSource: alt);
        return;
      }
    }
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant _PostPage old) {
    super.didUpdateWidget(old);
    if (old.post.id != widget.post.id ||
        old.post.isLiked != widget.post.isLiked ||
        old.post.likes != widget.post.likes) {
      _liked = widget.post.isLiked;
      _likes = widget.post.likes;
    }
    if (!_ready || old.isActive == widget.isActive) return;
    if (widget.isActive && !ScreenAwake.liveOpen.value) {
      _c.play();
      _markView();
    } else {
      _c.pause();
    }
  }

  @override
  void dispose() {
    ScreenAwake.liveOpen.removeListener(_onLiveOpenChanged);
    ReelVideoManager.instance.isMutedNotifier.removeListener(_applyVolume);
    _c.removeListener(_onTick);
    _c.dispose();
    super.dispose();
  }

  Future<void> _toggleLike() async {
    final prevLiked = _liked;
    final prevLikes = _likes;
    final nextLiked = !prevLiked;
    final nextLikes = (prevLikes + (nextLiked ? 1 : -1)).clamp(0, 1 << 30);
    setState(() {
      _liked = nextLiked;
      _likes = nextLikes;
    });

    try {
      final token = ref.read(authControllerProvider).accessToken ?? await SessionStorage.getAccessToken();
      final res = await ref.read(postsRepositoryProvider).toggleLike(widget.post.id, token: token);
      final serverLiked = res['isLiked'] ?? res['liked'];
      final serverLikes = res['likesCount'] ?? res['likes'];
      final resolvedLiked = serverLiked is bool ? serverLiked : nextLiked;
      final resolvedLikes = serverLikes is num ? serverLikes.toInt() : nextLikes;
      if (mounted) {
        setState(() {
          _liked = resolvedLiked;
          _likes = resolvedLikes;
        });
      }
      ref
          .read(postsControllerProvider.notifier)
          .applyLikeUpdate(widget.post.id, likes: resolvedLikes, isLiked: resolvedLiked);
    } catch (e) {
      if (mounted) {
        setState(() {
          _liked = prevLiked;
          _likes = prevLikes;
        });
        final msg = e.toString().replaceFirst('HttpException: ', '');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(msg.isEmpty ? 'Could not update like' : msg)));
      }
    }
  }

  void _share() {
    final post = widget.post;
    showReelShareSheet(
      context,
      ref,
      videoId: post.id,
      authorName: post.authorName.isNotEmpty ? post.authorName : '@${post.authorUsername}',
      allowShare: post.allowShare,
      allowDownloads: post.allowDownloads,
      videoUrl: post.videoUrl,
      isMine: widget.isMine,
    );
  }

  /// While another screen is on top. Older Android phones draw this video as a native
  /// surface above the app, so it leaves the screen or it would stay stuck on top.
  bool _covered = false;

  Future<void> _openAuthor() async {
    final post = widget.post;
    if (_c.value.isPlaying) await _c.pause();
    if (!mounted) return;
    setState(() => _covered = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await openUserProfile(
      context,
      userId: post.authorId,
      name: post.authorName,
      username: post.authorUsername,
      avatarUrl: post.authorAvatar,
      isVerified: post.authorVerified,
    );
    if (!mounted) return;
    setState(() => _covered = false);
    if (widget.isActive && !ScreenAwake.liveOpen.value) _c.play();
  }

  Future<void> _showOptions() async {
    final action = await ReelOptionsSheet.show(context, [
      const ReelOption('share', Icons.send_outlined, 'Share to…'),
      const ReelOption('copy', Icons.link_rounded, 'Copy link'),
      if (widget.isMine) const ReelOption('delete', Icons.delete_outline_rounded, 'Delete reel', destructive: true),
      if (!widget.isMine) const ReelOption('report', Icons.flag_outlined, 'Report', destructive: true),
    ]);
    if (!mounted) return;
    switch (action) {
      case 'share':
        _share();
      case 'copy':
        await copyReelLink(context, widget.post);
      case 'delete':
        widget.onDelete();
      case 'report':
        await ReportSheet.show(
          context,
          targetType: ReportTarget.reel,
          targetId: widget.post.id,
          title: 'Report reel',
          userId: widget.post.authorId,
          username: widget.post.authorUsername,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final commentsState = ref.watch(commentsProvider((post.id, false)));
    final commentsCount = commentsState.comments.isNotEmpty ? commentsState.comments.length : post.commentsCount;
    final value = _c.value;
    final mq = MediaQuery.of(context);
    final isSmall = mq.size.width < 360;
    final bottomInset = mq.padding.bottom + (isSmall ? 18 : 26);
    final button = (mq.size.width * 0.12).clamp(40.0, 50.0);
    final gap = (mq.size.height * 0.018).clamp(10.0, 16.0);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (!_ready) return;
        value.isPlaying ? _c.pause() : _c.play();
      },
      onDoubleTap: () {
        if (!_liked) _toggleLike();
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_ready && widget.isActive && !_covered) ...[
            FittedBox(
              fit: value.aspectRatio < 0.75 ? BoxFit.cover : BoxFit.contain,
              child: SizedBox(
                width: value.size.width > 0 ? value.size.width : 360.0,
                height: value.size.height > 0 ? value.size.height : 640.0,
                child: VideoPlayer(_c),
              ),
            ),
          ] else if (_error)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline_rounded, color: Colors.white54, size: 36),
                  const SizedBox(height: 10),
                  const Text('Video player initializing...', style: TextStyle(color: Colors.white70, fontSize: 13.5)),
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: _retry,
                    style: TextButton.styleFrom(backgroundColor: Colors.white12, foregroundColor: Colors.white),
                    icon: const Icon(Icons.refresh_rounded, color: LuxeColors.gold, size: 16),
                    label: const Text('Tap to Retry', style: TextStyle(fontSize: 13)),
                  ),
                ],
              ),
            )
          else
            const Center(child: CircularProgressIndicator(color: LuxeColors.gold, strokeWidth: 2.5)),
          if (_ready && !value.isPlaying)
            const Center(child: Icon(Icons.play_arrow_rounded, color: Colors.white70, size: 76)),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x66000000), Colors.transparent, Colors.transparent, Color(0xB3000000)],
                stops: [0, 0.2, 0.6, 1],
              ),
            ),
          ),
          Positioned(
            left: 14,
            right: 80,
            bottom: bottomInset,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Picture and name both open the author's profile.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _openAuthor,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CustomAvatar(
                        radius: isSmall ? 15 : 17,
                        imageUrl: post.authorAvatar,
                        fallbackText: post.authorUsername,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          '@${post.authorUsername}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white, fontSize: isSmall ? 14 : 15, fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (post.authorVerified) ...[
                        const SizedBox(width: 4),
                        const Icon(Icons.verified_rounded, color: Color(0xFF2E9BFF), size: 15),
                      ],
                    ],
                  ),
                ),
                if (post.caption.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    post.caption,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white, fontSize: isSmall ? 12.5 : 13.5),
                  ),
                ],
              ],
            ),
          ),
          // Same buttons as the Explore reels, so every reel screen looks alike.
          Positioned(
            right: 12,
            bottom: bottomInset,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ReelGlassAction(
                  size: button,
                  count: '$_likes',
                  highlighted: _liked,
                  semantics: _liked ? 'Unlike' : 'Like',
                  onTap: _toggleLike,
                  icon: _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                ),
                SizedBox(height: gap),
                ReelGlassAction(
                  size: button,
                  count: '$commentsCount',
                  semantics: 'Comments',
                  onTap: () => CommentsSheet.show(
                    context,
                    itemId: post.id,
                    allowComments: post.allowComments,
                    canModerateComments: widget.isMine,
                  ),
                  icon: Icons.chat_bubble_outline_rounded,
                ),
                SizedBox(height: gap),
                ReelGlassAction(
                  size: button,
                  semantics: 'Share',
                  onTap: _share,
                  icon: Icons.send_outlined,
                  iconTurn: -0.4,
                ),
                SizedBox(height: gap),
                ValueListenableBuilder<bool>(
                  valueListenable: ReelVideoManager.instance.isMutedNotifier,
                  builder: (context, muted, _) => ReelGlassAction(
                    size: button,
                    semantics: muted ? 'Unmute' : 'Mute',
                    onTap: ReelVideoManager.instance.toggleMute,
                    icon: muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                  ),
                ),
                SizedBox(height: gap),
                // Delete lives behind ⋯ with a confirmation, so it can't be hit by accident.
                ReelGlassAction(
                  size: button,
                  semantics: 'More options',
                  onTap: _showOptions,
                  icon: Icons.more_horiz_rounded,
                ),
              ],
            ),
          ),
          if (_ready)
            Positioned(
              left: 0,
              right: 0,
              bottom: mq.padding.bottom,
              child: VideoProgressIndicator(
                _c,
                allowScrubbing: true,
                colors: const VideoProgressColors(playedColor: LuxeColors.gold, bufferedColor: Colors.white24),
              ),
            ),
        ],
      ),
    );
  }
}
