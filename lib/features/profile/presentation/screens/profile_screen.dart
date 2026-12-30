import 'package:tivoo/core/widgets/tivoo_toast.dart';
import 'dart:io';
import 'package:tivoo/core/services/share_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/luxe_theme.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/avatar_photo_viewer.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../../../../core/widgets/tivoo_share_sheet.dart';
import '../../../explore/domain/models/video_post.dart';
import '../../../explore/presentation/controllers/posts_controller.dart';
import '../../../explore/presentation/screens/video_post_viewer_screen.dart';
import '../../../family/presentation/screens/view_family_details_screen.dart';
import '../../../gifter_level/presentation/controllers/gifter_level_controller.dart';
import '../../../gifter_level/presentation/screens/gifter_level_screen.dart';
import '../../../home/domain/models/live_stream_card_model.dart';
import '../../../home/presentation/controllers/home_controller.dart';
import '../../../settings/presentation/screens/edit_profile_screen.dart';
import '../../../settings/presentation/screens/settings_screen.dart';
import '../../../wallet/presentation/screens/wallet_screen.dart';
import '../../data/local_drafts_repository.dart';
import '../../domain/models/follow_relationship.dart';
import '../../domain/models/user_profile_model.dart';
import '../controllers/follow_controller.dart';
import '../controllers/follow_requests_controller.dart';
import '../controllers/profile_controller.dart';
import '../widgets/instagram_follow_button.dart';
import '../widgets/profile_luxe_sections.dart';
import '../widgets/profile_photo_sheet.dart';
import '../widgets/tiki_verification_sheet.dart';
import 'follow_list_screen.dart';
import 'follow_requests_screen.dart';
import 'package:tivoo/features/messages/messages.dart';
import 'package:tivoo/features/reports/data/report_api.dart';
import 'package:tivoo/features/reports/presentation/report_sheet.dart';
import '../../../live_recordings/presentation/my_lives_screen.dart';

/// Profile screen in the Luxe style: top bar, identity header, bio, actions,
/// badges, and real server posts / local phone drafts grid.
class ProfileScreen extends ConsumerStatefulWidget {
  final LiveStreamCardModel? streamer;

  const ProfileScreen({super.key, this.streamer});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _isViewingDrafts = false;
  List<LocalDraft> _drafts = const [];
  UserProfileModel? _viewedProfile;
  List<VideoPost> _viewedVideos = const [];

  /// Someone else's profile and posts are still loading.
  late bool _loadingViewed = widget.streamer != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.streamer == null) {
        ref.read(profileControllerProvider.notifier).fetchMyProfile();
        _loadLocalDrafts();
      } else {
        _loadViewedStreamerProfile();
      }
    });
  }

  Future<void> _loadLocalDrafts() async {
    final drafts = await LocalDraftsRepository.loadDrafts();
    if (mounted) {
      setState(() => _drafts = drafts);
    }
  }

  /// Private account you don't follow: only the counts are shown, not the lists.
  void _showPrivateListNotice() {
    TivooToast.show(
      context,
      title: 'This account is private',
      message: 'Follow this account to see their followers and following.',
      icon: Icons.lock_outline_rounded,
    );
  }

  Future<void> _loadViewedStreamerProfile() async {
    final s = widget.streamer;
    if (s == null) return;
    final identifier = (s.userId != null && s.userId!.trim().isNotEmpty)
        ? s.userId!.trim()
        : s.id;
    final profileCtrl = ref.read(profileControllerProvider.notifier);
    final fetched = await profileCtrl.fetchPublicProfile(identifier);
    if (!mounted) return;
    if (fetched == null) {
      setState(() => _loadingViewed = false);
      return;
    }

    final resolvedId = fetched.id.isNotEmpty ? fetched.id : identifier;
    ref.read(followControllerProvider.notifier).seedRelationships([
      FollowRelationship(
        userId: resolvedId,
        userName: fetched.username,
        userFullName: fetched.name,
        userAvatar: fetched.avatarUrl,
        status: parseFollowStatus(fetched.followStatus),
        followerCount: fetched.followersCountNum,
        isCloseFriend: fetched.isCloseFriend,
        isMuted: fetched.isMuted,
      ),
    ]);

    final myId = ref.read(profileControllerProvider).profile.id;
    final isSelf = myId.isNotEmpty && myId == resolvedId;
    final canSeePosts = !fetched.isPrivate ||
        isSelf ||
        fetched.followStatus == 'following' ||
        fetched.followStatus == 'mutual';

    final videos = canSeePosts
        ? await profileCtrl.fetchUserVideoPosts(resolvedId)
        : const <VideoPost>[];

    if (mounted) {
      setState(() {
        _viewedProfile = fetched;
        _viewedVideos = videos;
        _loadingViewed = false;
      });
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(milliseconds: 1400),
        ),
      );
  }

  /// ⋯ on someone else's profile: Report or Block / Unblock, like Instagram.
  Future<void> _profileOptions(
    BuildContext context,
    String userId,
    String name,
    String username,
    bool isBlocked,
  ) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => ChatOptionsSheet(
        options: [
          ChatSheetOption('report', Icons.flag_outlined, 'Report', danger: true),
          ChatSheetOption(
            'block',
            isBlocked ? Icons.lock_open_rounded : Icons.block_rounded,
            isBlocked ? 'Unblock' : 'Block',
            danger: !isBlocked,
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    if (choice == 'block') {
      _toggleBlock(context, userId, name, isBlocked);
    } else if (choice == 'report') {
      await ReportSheet.show(
        context,
        targetType: ReportTarget.user,
        targetId: userId,
        title: username.isEmpty ? 'Report $name' : 'Report @$username',
        userId: isBlocked ? null : userId,
        username: username.isEmpty ? name : username,
      );
    }
  }

  void _toggleBlock(
    BuildContext context,
    String userId,
    String userName,
    bool isBlocked,
  ) {
    if (isBlocked) {
      ref.read(followControllerProvider.notifier).unblockUser(
        userId,
        onStatusNotify: (msg) => _toast(msg),
      );
    } else {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF141927),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.block_rounded, color: Color(0xFFFF4B6E), size: 24),
              SizedBox(width: 8),
              Text(
                'Block User',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          content: Text(
            'Are you sure you want to block $userName? They will no longer be able to message you, view your profile, or see your activity.',
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFF4B6E),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () {
                Navigator.of(ctx).pop();
                ref.read(followControllerProvider.notifier).blockUser(
                  userId,
                  onStatusNotify: (msg) => _toast(msg),
                );
              },
              child: const Text('Block'),
            ),
          ],
        ),
      );
    }
  }

  void _goBack() {
    if (_isViewingDrafts) {
      setState(() => _isViewingDrafts = false);
      return;
    }
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      ref.read(bottomNavIndexProvider.notifier).state = 0; // Home tab
    }
  }

  void _open(Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  void _openDraftOptions(LocalDraft draft) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
          decoration: const BoxDecoration(
            color: Color(0xFF100D28),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 20)],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: (draft.thumbnailPath != null &&
                            draft.thumbnailPath!.isNotEmpty)
                        ? Image.file(
                            File(draft.thumbnailPath!),
                            width: 50,
                            height: 50,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Container(
                              width: 50,
                              height: 50,
                              color: const Color(0xFF211A45),
                              child: const Icon(
                                Icons.video_file_outlined,
                                color: LuxeColors.gold,
                              ),
                            ),
                          )
                        : Container(
                            width: 50,
                            height: 50,
                            color: const Color(0xFF211A45),
                            child: const Icon(
                              Icons.video_file_outlined,
                              color: LuxeColors.gold,
                            ),
                          ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          draft.caption.isNotEmpty
                              ? draft.caption
                              : 'Saved Draft',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${draft.duration} • Saved ${draft.formattedDate}',
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF2E9BFF).withValues(alpha: 0.2),
                  ),
                  child: const Icon(
                    Icons.publish_rounded,
                    color: Color(0xFF2E9BFF),
                    size: 18,
                  ),
                ),
                title: const Text(
                  'Post to Feed Now',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: const Text(
                  'Publish this draft to your profile',
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  final file = File(draft.videoPath);
                  if (!await file.exists()) {
                    await LocalDraftsRepository.deleteDraft(draft.id);
                    await _loadLocalDrafts();
                    _toast('Draft file is no longer on this device.');
                    return;
                  }
                  _toast('Uploading draft...');
                  try {
                    await ref.read(postsControllerProvider.notifier).upload(
                          file,
                          thumbnail: draft.thumbnailPath != null
                              ? File(draft.thumbnailPath!)
                              : null,
                          caption: draft.caption,
                        );
                    await LocalDraftsRepository.deleteDraft(draft.id);
                    await _loadLocalDrafts();
                    if (mounted) {
                      setState(() => _isViewingDrafts = false);
                    }
                    _toast('Draft posted to your profile.');
                  } catch (e) {
                    _toast('Could not post draft: $e');
                  }
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.redAccent.withValues(alpha: 0.2),
                  ),
                  child: const Icon(
                    Icons.delete_outline_rounded,
                    color: Colors.redAccent,
                    size: 18,
                  ),
                ),
                title: const Text(
                  'Delete Draft',
                  style: TextStyle(
                    color: Colors.redAccent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  final updated =
                      await LocalDraftsRepository.deleteDraft(draft.id);
                  if (mounted) {
                    setState(() => _drafts = updated);
                  }
                  _toast('Draft deleted');
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void _editProfile() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const EditProfileScreen()),
    );
  }

  void _showDeletePostOption(ProfileVideo video) {
    if (video.post == null) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          decoration: const BoxDecoration(
            color: Color(0xFF100D28),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            boxShadow: [
              BoxShadow(
                color: Color(0x99000000),
                blurRadius: 28,
                offset: Offset(0, -4),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'Post Options',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.redAccent.withValues(alpha: 0.16),
                    ),
                    child: const Icon(
                      Icons.delete_forever_rounded,
                      color: Colors.redAccent,
                      size: 22,
                    ),
                  ),
                  title: const Text(
                    'Delete Post',
                    style: TextStyle(
                      color: Colors.redAccent,
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                  subtitle: const Text(
                    'This post will be permanently removed',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final post = video.post;
                    if (post == null) return;

                    try {
                      await ref
                          .read(postsControllerProvider.notifier)
                          .delete(post);
                      ref.read(profileControllerProvider.notifier).deletePost(
                            post.id,
                          );
                      _toast('Post deleted successfully');
                    } catch (e) {
                      _toast('Could not delete: $e');
                    }
                  },
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                    child: const Icon(
                      Icons.close_rounded,
                      color: Colors.white70,
                      size: 22,
                    ),
                  ),
                  title: const Text(
                    'Cancel',
                    style: TextStyle(
                      color: Colors.white70,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  onTap: () => Navigator.pop(ctx),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Opens the tapped post full screen; swipe up/down for the rest of this profile's posts.
  void _openVideo(ProfileVideo video) {
    final post = video.post;
    if (post == null) return;
    final list = widget.streamer != null
        ? _viewedVideos
        : ref.read(postsControllerProvider).myPosts;
    final idx = list.indexWhere((p) => p.id == post.id);
    if (idx < 0) {
      VideoPostViewerScreen.open(context, [post]);
      return;
    }
    VideoPostViewerScreen.open(context, list, initialIndex: idx);
  }

  /// Pull down to refresh.
  Future<void> _refresh() async {
    if (widget.streamer != null) {
      await _loadViewedStreamerProfile();
      return;
    }
    await Future.wait([
      ref.read(profileControllerProvider.notifier).fetchMyProfile(),
      ref.read(postsControllerProvider.notifier).refresh(silent: true),
      _loadLocalDrafts(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final isViewingStreamer = widget.streamer != null;
    final streamer = widget.streamer;
    final ownProfile = ref.watch(profileControllerProvider).profile;
    final followMap = ref.watch(followControllerProvider);

    final targetId = isViewingStreamer
        ? ((streamer!.userId != null && streamer.userId!.trim().isNotEmpty)
            ? streamer.userId!.trim()
            : streamer.id)
        : ownProfile.id;

    final relationship = isViewingStreamer
        ? (followMap[targetId] ??
            ref.read(followControllerProvider.notifier).getRelationship(
                  targetId,
                  defaultName: _viewedProfile?.name ?? streamer!.streamerName,
                  defaultAvatar:
                      _viewedProfile?.avatarUrl ??
                      streamer!.streamerAvatarUrl ??
                      streamer!.streamerAssetPath ??
                      '',
                  initialFollowers: _viewedProfile?.followersCountNum ?? 0,
                  initialFollowing: streamer!.isFollowing,
                ))
        : null;

    final myPosts = ref.watch(postsControllerProvider).myPosts;

    final displayName = isViewingStreamer
        ? (_viewedProfile?.name.isNotEmpty == true
            ? _viewedProfile!.name
            : streamer!.streamerName)
        : (ownProfile.name.isNotEmpty ? ownProfile.name : ownProfile.username);

    final displayUsername = isViewingStreamer
        ? (_viewedProfile?.username.isNotEmpty == true
            ? _viewedProfile!.username
            : streamer!.streamerName.toLowerCase().replaceAll(' ', '_'))
        : (ownProfile.username.isNotEmpty ? ownProfile.username : 'user');

    final displayAvatar = isViewingStreamer
        ? (_viewedProfile?.avatarUrl.isNotEmpty == true
            ? _viewedProfile!.avatarUrl
            : (streamer!.streamerAvatarUrl ?? streamer.streamerAssetPath ?? ''))
        : ownProfile.avatarUrl;

    final displayBio = isViewingStreamer
        ? (_viewedProfile?.bio ?? streamer!.streamerBio)
        : ownProfile.bio;

    final displayCategory = isViewingStreamer
        ? (_viewedProfile?.category ?? '')
        : ownProfile.category;

    final displayLinks = isViewingStreamer
        ? (_viewedProfile?.links ?? const <String>[])
        : ownProfile.links;

    final postsCountStr = isViewingStreamer
        ? '${_viewedProfile?.postsCount ?? _viewedProfile?.posts.length ?? 0}'
        : '${ownProfile.postsCount > myPosts.length ? ownProfile.postsCount : myPosts.length}';

    final hasRelUpdate = isViewingStreamer && followMap.containsKey(targetId);
    final followersCountStr = isViewingStreamer
        ? (hasRelUpdate
            ? relationship!.formattedFollowers
            : (_viewedProfile?.followersCount ??
                relationship?.formattedFollowers ??
                '0'))
        : ownProfile.followersCount;

    final isSelfViewed =
        isViewingStreamer && ownProfile.id.isNotEmpty && ownProfile.id == targetId;
    final isFollowingViewed = relationship?.isFollowingOrMutual ??
        (_viewedProfile?.followStatus == 'following' ||
            _viewedProfile?.followStatus == 'mutual');
    final isPrivateLocked = isViewingStreamer &&
        !isSelfViewed &&
        (_viewedProfile?.isPrivate == true) &&
        !isFollowingViewed;

    final followingCountStr = isViewingStreamer
        ? '${_viewedProfile?.followingCount ?? 0}'
        : '${ownProfile.followingCount}';

    final likesCountStr = isViewingStreamer
        ? (_viewedProfile?.likesCount ?? '0')
        : ownProfile.likesCount;

    final s = profileScale(context);
    final gap = SizedBox(height: 12 * s);

    return PopScope(
      canPop: !_isViewingDrafts,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isViewingDrafts) {
          setState(() => _isViewingDrafts = false);
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF07061A),
        body: Stack(
          children: [
            const Positioned.fill(child: ProfileBackdrop()),
            SafeArea(
              bottom: false,
              child: DefaultTextStyle.merge(
                style: const TextStyle(fontFamily: 'Poppins'),
                child: RefreshIndicator(
                  color: LuxeColors.gold,
                  backgroundColor: const Color(0xFF1A1438),
                  onRefresh: _refresh,
                  child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  padding: EdgeInsets.fromLTRB(
                    14 * s,
                    8,
                    14 * s,
                    120 + MediaQuery.paddingOf(context).bottom,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: context.isTablet ? 680 : double.infinity,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ProfileTopBar(
                            onBack: _goBack,
                            onRequests: isViewingStreamer
                                ? null
                                : () => _open(const FollowRequestsScreen()),
                            pendingRequestsCount: isViewingStreamer
                                ? 0
                                : ref.watch(pendingFollowRequestsCountProvider),
                            onMenu: isViewingStreamer ? null : _showMenu,
                            onSettings: isViewingStreamer
                                ? null
                                : () => _open(const SettingsScreen()),
                            onShare: isViewingStreamer &&
                                    (_viewedProfile?.username.trim().isNotEmpty ?? false)
                                ? () => _shareOtherProfile(displayName, _viewedProfile!.username.trim())
                                : null,
                            showActions: true,
                          ),
                          SizedBox(height: 20 * s),
                          ProfileIdentityHeader(
                            username: displayUsername,
                            fallbackText: displayName.isNotEmpty
                                ? displayName
                                : displayUsername,
                            avatarAsset: displayAvatar,
                            isVerified: isViewingStreamer
                                ? (_viewedProfile?.isVerified ?? streamer!.isVerified)
                                : ownProfile.isVerified,
                            // Other people: their server level, hidden until they have one.
                            level: isViewingStreamer
                                ? ((_viewedProfile?.gifterLevel ?? 0) > 0
                                      ? _viewedProfile!.gifterLevel
                                      : null)
                                : ref
                                      .watch(gifterLevelControllerProvider)
                                      .userStatus
                                      .currentLevel,
                            postsCount: postsCountStr,
                            followersCount: followersCountStr,
                            followingCount: followingCountStr,
                            likesCount: likesCountStr,
                            onFollowersTap: targetId.isEmpty
                                ? null
                                : isPrivateLocked
                                ? _showPrivateListNotice
                                : () => _open(
                                    FollowListScreen(
                                      userId: targetId,
                                      profileName: displayName,
                                      initialShowFollowers: true,
                                      isOwnProfile: !isViewingStreamer,
                                    ),
                                  ),
                            onFollowingTap: targetId.isEmpty
                                ? null
                                : isPrivateLocked
                                ? _showPrivateListNotice
                                : () => _open(
                                    FollowListScreen(
                                      userId: targetId,
                                      profileName: displayName,
                                      initialShowFollowers: false,
                                      isOwnProfile: !isViewingStreamer,
                                    ),
                                  ),
                            onAvatarCamera: isViewingStreamer
                                ? () => AvatarPhotoViewer.show(
                                    context,
                                    imageUrl: displayAvatar,
                                    displayName: displayName,
                                    username: displayUsername,
                                  )
                                : () => showProfilePhotoOptionsSheet(
                                    context,
                                    ref,
                                    avatarUrl: ownProfile.avatarUrl,
                                    displayName: displayName,
                                    username: ownProfile.username,
                                  ),
                            onLevelTap: isViewingStreamer
                                ? null
                                : () => GifterLevelScreen.push(context),
                          ),
                          SizedBox(height: 10 * s),
                          ProfileBio(
                            name: displayName,
                            bio: displayBio,
                            category: displayCategory,
                            links: displayLinks,
                          ),
                          SizedBox(height: 14 * s),
                          if (isViewingStreamer)
                            Row(
                              children: [
                                Expanded(
                                  flex: 4,
                                  child: InstagramFollowButton(
                                    userId: targetId,
                                    userName: displayName,
                                    userAvatar: displayAvatar,
                                    initialFollowers:
                                        _viewedProfile?.followersCountNum ?? 0,
                                    initialFollowing: streamer!.isFollowing,
                                    initialFollowStatus:
                                        _viewedProfile?.followStatus,
                                    height: 44 * s,
                                    onStatusChanged: _loadViewedStreamerProfile,
                                  ),
                                ),
                                SizedBox(width: 8 * s),
                                Expanded(
                                  flex: 4,
                                  child: ProfileMessageButton(
                                    userId: targetId,
                                    userName: displayName,
                                    userAvatar: displayAvatar,
                                    isVerified:
                                        _viewedProfile?.isVerified ??
                                        streamer.isVerified,
                                    height: 44 * s,
                                  ),
                                ),
                                SizedBox(width: 8 * s),
                                SizedBox(
                                  width: 44 * s,
                                  height: 44 * s,
                                  child: IconButton(
                                    style: IconButton.styleFrom(
                                      backgroundColor:
                                          Colors.white.withValues(alpha: 0.08),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    key: const Key('profile_more_button'),
                                    onPressed: () => _profileOptions(
                                      context,
                                      targetId,
                                      displayName,
                                      _viewedProfile?.username ?? '',
                                      relationship?.isBlocked ?? false,
                                    ),
                                    icon: const Icon(
                                      Icons.more_horiz_rounded,
                                      size: 20,
                                      color: Colors.white,
                                    ),
                                    tooltip: 'More options',
                                  ),
                                ),
                              ],
                            )
                          else
                            ProfileActions(
                              onEdit: _editProfile,
                              onMessagesTap: () =>
                                  _open(const MessagesInboxScreen()),
                              unreadCount: ref
                                  .watch(messagesControllerProvider)
                                  .totalUnreadCount,
                            ),
                          if (!isViewingStreamer) ...[
                            gap,
                            ProfileBadgesRow(
                              onTikiStar: () => TivooVerificationSheet.show(
                                context,
                              ),
                              onAngels: () => _toast('Your angels'),
                              onShare: () {
                                final shareUrl = ShareLinks.profile(ownProfile.username);
                                final shareText =
                                    'Check out ${ownProfile.name} (@${ownProfile.username}) on Tivoo! $shareUrl';
                                TivooShareSheet.show(
                                  context,
                                  title: 'Share Profile',
                                  subtitle: '@${ownProfile.username}',
                                  shareUrl: shareUrl,
                                  shareText: shareText,
                                );
                              },
                              onFamily: () => _open(
                                const ViewFamilyDetailsScreen(),
                              ),
                            ),
                          ],
                          SizedBox(height: 24 * s),
                          ProfileContentPanel(
                            isViewingDrafts: _isViewingDrafts,
                            isPrivateLocked: isPrivateLocked,
                            isLoading: isViewingStreamer && _loadingViewed,
                            videos: isViewingStreamer
                                ? (isPrivateLocked
                                    ? const []
                                    : _viewedVideos
                                        .map(ProfileVideo.uploaded)
                                        .toList())
                                : [
                                    const ProfileVideo('', isDraftFolder: true),
                                    ...myPosts.map(ProfileVideo.uploaded),
                                  ],
                            draftVideos: _drafts,
                            onOpen: _openVideo,
                            onLongPressVideo: isViewingStreamer
                                ? null
                                : _showDeletePostOption,
                            onOpenDrafts: () {
                              _loadLocalDrafts();
                              setState(() => _isViewingDrafts = true);
                            },
                            onCloseDrafts: () =>
                                setState(() => _isViewingDrafts = false),
                            onOpenDraft: _openDraftOptions,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Menu sheet
  // ---------------------------------------------------------------------------

  void _shareOtherProfile(String name, String username) {
    final shareUrl = ShareLinks.profile(username);
    TivooShareSheet.show(
      context,
      title: 'Share Profile',
      subtitle: '@$username',
      shareUrl: shareUrl,
      shareText: 'Check out $name (@$username) on Tivoo! $shareUrl',
    );
  }

  void _showMenu() {
    final profile = ref.read(profileControllerProvider).profile;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        void go(VoidCallback action) {
          Navigator.pop(ctx);
          action();
        }

        Widget item(
          IconData icon,
          Color color,
          String title,
          VoidCallback onTap, {
          String? subtitle,
        }) => ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          leading: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          title: Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: subtitle == null
              ? null
              : Text(
                  subtitle,
                  style: const TextStyle(
                    color: LuxeColors.textDim,
                    fontSize: 11,
                  ),
                ),
          trailing: const Icon(
            Icons.arrow_forward_ios_rounded,
            color: Colors.white24,
            size: 14,
          ),
          onTap: () => go(onTap),
        );

        final name = profile.name.isNotEmpty ? profile.name : profile.username;
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
          ),
          padding: const EdgeInsets.only(top: 1.4),
          decoration: const BoxDecoration(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            gradient: LinearGradient(colors: LuxeColors.goldToNeon),
          ),
          child: Container(
            decoration: const BoxDecoration(
              color: LuxeColors.bg,
              borderRadius: BorderRadius.vertical(top: Radius.circular(27)),
            ),
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 12),
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LuxeColors.goldGradient,
                      ),
                      child: CustomAvatar(
                        radius: 22,
                        imageUrl: profile.avatarUrl,
                        fallbackText: name,
                      ),
                    ),
                    title: Text(
                      name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      '@${profile.username}',
                      style: const TextStyle(
                        color: LuxeColors.gold,
                        fontSize: 12,
                      ),
                    ),
                    trailing: IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                  const Divider(color: Colors.white10, height: 1),
                  Flexible(
                    child: Material(
                      type: MaterialType.transparency,
                      child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        children: [
                          item(
                            Icons.account_balance_wallet_rounded,
                            const Color(0xFFFF9100),
                            'Wallet / Balance',
                            () => WalletScreen.push(context),
                            subtitle: 'Coins, Stars',
                          ),
                          item(
                            Icons.military_tech_rounded,
                            LuxeColors.gold,
                            'Gifter Level & Rewards',
                            () => GifterLevelScreen.push(context),
                            subtitle: 'Milestone frames, badges & perks',
                          ),
                          item(
                            Icons.video_library_rounded,
                            const Color(0xFFFF2D78),
                            'My saved lives',
                            () => MyLivesScreen.push(context),
                            subtitle: 'Download or post your recorded lives',
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
