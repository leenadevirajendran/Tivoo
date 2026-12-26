import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/luxe_theme.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../../../home/domain/models/live_stream_card_model.dart';
import '../../domain/models/follow_relationship.dart';
import '../../domain/models/user_profile_model.dart';
import '../controllers/follow_controller.dart';
import '../controllers/profile_controller.dart';
import '../widgets/instagram_follow_button.dart';
import 'profile_screen.dart';

class FindPeopleScreen extends ConsumerStatefulWidget {
  final bool autoFocus;

  const FindPeopleScreen({
    super.key,
    this.autoFocus = true,
  });

  @override
  ConsumerState<FindPeopleScreen> createState() => _FindPeopleScreenState();
}

class _FindPeopleScreenState extends ConsumerState<FindPeopleScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;
  List<UserProfileModel> _results = const [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadProfiles('');
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        _loadProfiles(value);
      }
    });
  }

  Future<void> _loadProfiles(String query) async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final result = await ref
        .read(profileControllerProvider.notifier)
        .searchProfiles(query);
    if (!mounted) return;

    if (result.errorMessage == null && result.profiles.isNotEmpty) {
      final rels = result.profiles
          .map(
            (user) => FollowRelationship(
              userId: user.id,
              userName: user.username,
              userFullName: user.name,
              userAvatar: user.avatarUrl,
              status: parseFollowStatus(user.followStatus),
              followerCount: user.followersCountNum,
              isCloseFriend: user.isCloseFriend,
              isMuted: user.isMuted,
            ),
          )
          .toList();
      ref.read(followControllerProvider.notifier).seedRelationships(rels);
    }

    setState(() {
      _results = result.profiles;
      _errorMessage = result.errorMessage;
      _isLoading = false;
    });
  }

  void _openUserProfile(UserProfileModel user) {
    final displayName = user.name.trim().isNotEmpty
        ? user.name.trim()
        : (user.username.trim().isNotEmpty ? user.username.trim() : 'Tivoo user');
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          streamer: LiveStreamCardModel(
            id: user.id,
            userId: user.id,
            streamerName: displayName,
            streamerBio: user.bio,
            streamerAvatarUrl: user.avatarUrl,
            viewersCount: '0',
            diamondsCount: '0',
            isFollowing: user.followStatus == 'following' ||
                user.followStatus == 'mutual',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasQuery = _searchCtrl.text.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: const Color(0xFF07061A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF07061A),
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text(
          'Find people',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Container(
              height: 46,
              decoration: BoxDecoration(
                color: const Color(0xFF100D28),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: LuxeColors.gold.withValues(alpha: 0.28),
                ),
              ),
              child: TextField(
                controller: _searchCtrl,
                autofocus: widget.autoFocus,
                onChanged: _onQueryChanged,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                textInputAction: TextInputAction.search,
                onSubmitted: _loadProfiles,
                decoration: InputDecoration(
                  hintText: 'Search by name or username',
                  hintStyle: const TextStyle(color: Colors.white54, fontSize: 14),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    color: LuxeColors.gold,
                    size: 20,
                  ),
                  suffixIcon: hasQuery
                      ? IconButton(
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.white60,
                            size: 18,
                          ),
                          onPressed: () {
                            _debounce?.cancel();
                            _searchCtrl.clear();
                            _loadProfiles('');
                          },
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ),
          if (_errorMessage == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  hasQuery ? 'Search results' : 'Suggested for you',
                  style: TextStyle(
                    color: LuxeColors.gold.withValues(alpha: 0.9),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ),
          Expanded(child: _buildBody(hasQuery)),
        ],
      ),
    );
  }

  Widget _buildBody(bool hasQuery) {
    if (_isLoading && _results.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: LuxeColors.gold),
      );
    }

    if (_errorMessage != null && _results.isEmpty) {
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
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => _loadProfiles(_searchCtrl.text),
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

    if (_results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.person_search_rounded,
                color: LuxeColors.gold.withValues(alpha: 0.75),
                size: 44,
              ),
              const SizedBox(height: 12),
              const Text(
                'No users found',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                hasQuery
                    ? 'Try a different name or username.'
                    : 'No suggested people available right now.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white54, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: LuxeColors.gold,
      backgroundColor: const Color(0xFF100D28),
      onRefresh: () => _loadProfiles(_searchCtrl.text),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: _results.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final user = _results[index];
          final displayName = user.name.trim().isNotEmpty
              ? user.name.trim()
              : (user.username.trim().isNotEmpty
                  ? user.username.trim()
                  : 'Tivoo user');
          final username = user.username.trim();
          return InkWell(
            onTap: () => _openUserProfile(user),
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
                    imageUrl: user.avatarUrl,
                    radius: 23,
                    fallbackText: displayName,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (user.isVerified) ...[
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.verified_rounded,
                                color: LuxeColors.gold,
                                size: 15,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          username.isNotEmpty
                              ? (user.followersCountNum > 0
                                  ? '@$username • ${user.followersCount} followers'
                                  : '@$username')
                              : '${user.followersCount} followers',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 96, maxWidth: 120),
                    child: InstagramFollowButton(
                      userId: user.id,
                      userName: displayName,
                      userAvatar: user.avatarUrl,
                      initialFollowers: user.followersCountNum,
                      initialFollowStatus: user.followStatus,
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
