import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/luxe_theme.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../home/domain/models/live_stream_card_model.dart';
import '../../domain/models/follow_relationship.dart';
import '../controllers/follow_controller.dart';
import '../controllers/follow_requests_controller.dart';
import '../controllers/profile_controller.dart';
import '../widgets/instagram_follow_button.dart';
import 'find_people_screen.dart';
import 'follow_requests_screen.dart';
import 'profile_screen.dart';

class FollowListScreen extends ConsumerStatefulWidget {
  final String userId;
  final String profileName;
  final bool initialShowFollowers;
  final bool isOwnProfile;

  const FollowListScreen({
    super.key,
    required this.userId,
    required this.profileName,
    this.initialShowFollowers = true,
    this.isOwnProfile = false,
  });

  @override
  ConsumerState<FollowListScreen> createState() => _FollowListScreenState();
}

class _FollowListScreenState extends ConsumerState<FollowListScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  late bool _showFollowers;
  List<FollowRelationship> _followers = const [];
  List<FollowRelationship> _following = const [];
  bool _loadingFollowers = true;
  bool _loadingFollowing = true;
  String? _followersError;
  String? _followingError;
  final Set<String> _busyIds = <String>{};

  @override
  void initState() {
    super.initState();
    _showFollowers = widget.initialShowFollowers;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadTab(true);
      _loadTab(false);
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: const Color(0xFF192233),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _loadTab(bool followers) async {
    if (!mounted) return;
    setState(() {
      if (followers) {
        _loadingFollowers = true;
        _followersError = null;
      } else {
        _loadingFollowing = true;
        _followingError = null;
      }
    });

    final result = await ref
        .read(profileControllerProvider.notifier)
        .fetchFollowListResult(widget.userId, followers: followers);
    if (!mounted) return;

    if (result.errorMessage == null && result.items.isNotEmpty) {
      ref.read(followControllerProvider.notifier).seedRelationships(result.items);
    }

    setState(() {
      if (followers) {
        _followers = result.items;
        _followersError = result.errorMessage;
        _loadingFollowers = false;
      } else {
        _following = result.items;
        _followingError = result.errorMessage;
        _loadingFollowing = false;
      }
    });
  }

  Future<void> _removeFollower(FollowRelationship item) async {
    setState(() => _busyIds.add(item.userId));
    final ok = await ref
        .read(followControllerProvider.notifier)
        .removeFollower(item.userId, onStatusNotify: _toast);
    if (!mounted) return;
    setState(() {
      _busyIds.remove(item.userId);
      if (ok) {
        _followers = _followers.where((u) => u.userId != item.userId).toList();
      }
    });
  }

  Future<void> _unfollow(FollowRelationship item) async {
    setState(() => _busyIds.add(item.userId));
    final ok = await ref
        .read(followControllerProvider.notifier)
        .unfollow(item.userId, onStatusNotify: _toast);
    if (!mounted) return;
    setState(() {
      _busyIds.remove(item.userId);
      if (ok) {
        _following = _following.where((u) => u.userId != item.userId).toList();
      }
    });
  }

  void _openUserProfile(FollowRelationship item, String myUserId) {
    if (myUserId.isNotEmpty && item.userId == myUserId) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          streamer: LiveStreamCardModel(
            id: item.userId,
            userId: item.userId,
            streamerName: item.displayName,
            streamerBio: item.userName.isNotEmpty ? '@${item.userName}' : '',
            streamerAvatarUrl: item.userAvatar,
            viewersCount: '0',
            diamondsCount: '0',
            isFollowing: item.isFollowingOrMutual,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final myId = ref.watch(profileControllerProvider).profile.id.isNotEmpty
        ? ref.watch(profileControllerProvider).profile.id
        : (ref.watch(authControllerProvider).currentUser?.id ?? '');
    final pendingReqCount = widget.isOwnProfile
        ? ref.watch(pendingFollowRequestsCountProvider)
        : 0;

    final query = _searchCtrl.text.trim().toLowerCase();
    final activeItems = _showFollowers ? _followers : _following;
    final isLoading = _showFollowers ? _loadingFollowers : _loadingFollowing;
    final errorMsg = _showFollowers ? _followersError : _followingError;

    final filtered = query.isEmpty
        ? activeItems
        : activeItems.where((item) {
            return item.displayName.toLowerCase().contains(query) ||
                item.userName.toLowerCase().contains(query);
          }).toList();

    return Scaffold(
      backgroundColor: const Color(0xFF07061A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF07061A),
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          widget.profileName.trim().isNotEmpty
              ? widget.profileName.trim()
              : 'Connections',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const FindPeopleScreen()),
              );
            },
            icon: const Icon(
              Icons.person_add_alt_1_rounded,
              color: LuxeColors.gold,
              size: 18,
            ),
            label: const Text(
              'Find people',
              style: TextStyle(
                color: LuxeColors.gold,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: _TabPill(
                    label: 'Followers',
                    selected: _showFollowers,
                    onTap: () => setState(() => _showFollowers = true),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _TabPill(
                    label: 'Following',
                    selected: !_showFollowers,
                    onTap: () => setState(() => _showFollowers = false),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Container(
              height: 42,
              decoration: BoxDecoration(
                color: const Color(0xFF100D28),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: LuxeColors.gold.withValues(alpha: 0.24),
                ),
              ),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: InputDecoration(
                  hintText: _showFollowers
                      ? 'Search followers...'
                      : 'Search following...',
                  hintStyle: const TextStyle(color: Colors.white54, fontSize: 13),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    color: LuxeColors.gold,
                    size: 19,
                  ),
                  suffixIcon: query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.white60,
                            size: 18,
                          ),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() {});
                          },
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                ),
              ),
            ),
          ),
          if (widget.isOwnProfile && _showFollowers && pendingReqCount > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: InkWell(
                onTap: () {
                  Navigator.of(context)
                      .push(
                        MaterialPageRoute(
                          builder: (_) => const FollowRequestsScreen(),
                        ),
                      )
                      .then((_) => _loadTab(true));
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF19143A),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: LuxeColors.gold.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.person_add_rounded,
                        color: LuxeColors.gold,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Follow requests',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: LuxeColors.gold,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$pendingReqCount',
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: Colors.white70,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(
            child: _buildListBody(
              filtered: filtered,
              hasRawItems: activeItems.isNotEmpty,
              isLoading: isLoading,
              errorMessage: errorMsg,
              query: query,
              myId: myId,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildListBody({
    required List<FollowRelationship> filtered,
    required bool hasRawItems,
    required bool isLoading,
    required String? errorMessage,
    required String query,
    required String myId,
  }) {
    if (isLoading && !hasRawItems) {
      return const Center(
        child: CircularProgressIndicator(color: LuxeColors.gold),
      );
    }

    if (errorMessage != null && !hasRawItems) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                color: LuxeColors.gold,
                size: 40,
              ),
              const SizedBox(height: 12),
              Text(
                errorMessage,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => _loadTab(_showFollowers),
                style: ElevatedButton.styleFrom(
                  backgroundColor: LuxeColors.gold,
                  foregroundColor: Colors.black,
                ),
                child: const Text(
                  'Retry',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (filtered.isEmpty) {
      final isFilteredEmpty = query.isNotEmpty && hasRawItems;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _showFollowers ? Icons.group_outlined : Icons.person_outline,
                color: Colors.white38,
                size: 44,
              ),
              const SizedBox(height: 12),
              Text(
                isFilteredEmpty
                    ? 'No users found'
                    : (_showFollowers
                        ? 'No followers yet'
                        : 'Not following anyone yet'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: LuxeColors.gold,
      backgroundColor: const Color(0xFF100D28),
      onRefresh: () => _loadTab(_showFollowers),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: filtered.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final item = filtered[index];
          final isSelf = myId.isNotEmpty && item.userId == myId;
          final isBusy = _busyIds.contains(item.userId);
          final showHandle = item.userName.trim().isNotEmpty &&
              item.userName.trim() != item.displayName;

          return InkWell(
            onTap: isSelf ? null : () => _openUserProfile(item, myId),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF100D28),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white10),
              ),
              child: Row(
                children: [
                  CustomAvatar(
                    imageUrl: item.userAvatar,
                    radius: 22,
                    fallbackText: item.displayName,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (showHandle) ...[
                          const SizedBox(height: 2),
                          Text(
                            '@${item.userName.trim()}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (isBusy)
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: LuxeColors.gold,
                      ),
                    )
                  else if (isSelf)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white10,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        'You',
                        style: TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  else if (widget.isOwnProfile && _showFollowers)
                    OutlinedButton(
                      onPressed: () => _removeFollower(item),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white24),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        minimumSize: const Size(0, 34),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text(
                        'Remove',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  else if (widget.isOwnProfile && !_showFollowers)
                    OutlinedButton(
                      onPressed: () => _unfollow(item),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color: LuxeColors.gold.withValues(alpha: 0.45),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        minimumSize: const Size(0, 34),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text(
                        'Unfollow',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 96,
                        maxWidth: 118,
                      ),
                      child: InstagramFollowButton(
                        userId: item.userId,
                        userName: item.displayName,
                        userAvatar: item.userAvatar,
                        initialFollowers: item.followerCount,
                        initialFollowStatus: item.status.name,
                        height: 34,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? LuxeColors.gold : const Color(0xFF100D28),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? LuxeColors.gold : Colors.white12,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.black : Colors.white70,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}
