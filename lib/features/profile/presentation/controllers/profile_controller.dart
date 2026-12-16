import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../explore/domain/models/video_post.dart';
import '../../domain/models/follow_relationship.dart';
import '../../domain/models/user_profile_model.dart';

class UsernameCheckResult {
  final bool available;
  final String message;

  const UsernameCheckResult({required this.available, required this.message});
}

class ProfileSearchResult {
  final List<UserProfileModel> profiles;
  final String? errorMessage;

  const ProfileSearchResult({
    this.profiles = const [],
    this.errorMessage,
  });
}

class FollowListResult {
  final List<FollowRelationship> items;
  final String? errorMessage;

  const FollowListResult({
    this.items = const [],
    this.errorMessage,
  });
}

class ProfileState {
  final UserProfileModel profile;
  final int selectedTab; // 0 = Videos, 1 = Images
  final String selectedSort; // 'Recent', 'Most Viewed', 'Popular'
  final bool isUploading;
  final String? errorMessage;

  const ProfileState({
    required this.profile,
    this.selectedTab = 0,
    this.selectedSort = 'Recent',
    this.isUploading = false,
    this.errorMessage,
  });

  List<ProfileMediaPost> get currentPosts {
    final targetType =
        selectedTab == 0 ? ProfileMediaType.video : ProfileMediaType.image;
    final list = profile.posts.where((p) => p.type == targetType).toList();

    if (selectedSort == 'Recent') {
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return list;
  }

  ProfileState copyWith({
    UserProfileModel? profile,
    int? selectedTab,
    String? selectedSort,
    bool? isUploading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ProfileState(
      profile: profile ?? this.profile,
      selectedTab: selectedTab ?? this.selectedTab,
      selectedSort: selectedSort ?? this.selectedSort,
      isUploading: isUploading ?? this.isUploading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class ProfileController extends StateNotifier<ProfileState> {
  final Ref _ref;
  final http.Client _httpClient;

  ProfileController(
    this._ref, {
    http.Client? httpClient,
    bool autoFetch = true,
  })  : _httpClient = httpClient ?? TivooHttpClient.instance,
        super(ProfileState(profile: UserProfileModel.empty())) {
    if (autoFetch) {
      final token = _ref.read(authControllerProvider).accessToken;
      if (token != null && token.isNotEmpty) {
        fetchMyProfile(token: token);
      }
    }
  }

  Future<String?> _resolveToken([String? token]) async {
    if (token != null && token.isNotEmpty) return token;
    final stateToken = _ref.read(authControllerProvider).accessToken;
    if (stateToken != null && stateToken.isNotEmpty) return stateToken;
    return SessionStorage.getAccessToken();
  }

  void setProfile(UserProfileModel profile) {
    state = state.copyWith(profile: profile, clearError: true);
  }

  String _absolutizeUrl(String url) {
    final clean = url.trim();
    if (clean.isEmpty) return '';
    return clean.startsWith('/') ? '${ApiConfig.baseUrl}$clean' : clean;
  }

  VideoPost _parseVideoPost(Map<String, dynamic> raw) {
    final post = VideoPost.fromJson(raw);
    final thumb = _absolutizeUrl(post.thumbnailUrl ?? '');
    final hls = _absolutizeUrl(post.hlsUrl ?? '');
    return post.copyWith(
      authorAvatar: _absolutizeUrl(post.authorAvatar),
      videoUrl: _absolutizeUrl(post.videoUrl),
      hlsUrl: hls.isEmpty ? null : hls,
      thumbnailUrl: thumb.isEmpty ? null : thumb,
    );
  }

  Future<List<VideoPost>> fetchUserVideoPosts(String userId) async {
    if (userId.trim().isEmpty) return const [];
    try {
      final token = await _resolveToken();
      final postsUrl =
          Uri.parse('${ApiConfig.baseUrl}/api/videos?author_id=${Uri.encodeComponent(userId)}');
      final res = await _httpClient
          .get(
            postsUrl,
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic> && data['videos'] is List) {
          return (data['videos'] as List)
              .whereType<Map<String, dynamic>>()
              .map(_parseVideoPost)
              .toList();
        }
      }
    } catch (_) {}
    return const [];
  }

  Future<VideoPost?> fetchVideoById(String videoId) async {
    if (videoId.trim().isEmpty) return null;
    try {
      final token = await _resolveToken();
      final res = await _httpClient
          .get(
            Uri.parse('${ApiConfig.baseUrl}/api/videos/${Uri.encodeComponent(videoId)}'),
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          return _parseVideoPost(data);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<List<ProfileMediaPost>> fetchUserPosts(String userId) async {
    if (userId.trim().isEmpty) return const [];
    try {
      final token = await _resolveToken();
      final postsUrl =
          Uri.parse('${ApiConfig.baseUrl}/api/videos?author_id=${Uri.encodeComponent(userId)}');
      final postsRes = await _httpClient
          .get(
            postsUrl,
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (postsRes.statusCode == 200) {
        final postsData = jsonDecode(postsRes.body);
        if (postsData is Map<String, dynamic> && postsData['videos'] is List) {
          return (postsData['videos'] as List).map((v) {
            final thumb = v['thumbnailUrl']?.toString() ?? '';
            final video = v['videoUrl']?.toString() ?? '';
            return ProfileMediaPost(
              id: v['id']?.toString() ?? '',
              type: ProfileMediaType.video,
              title: (v['caption']?.toString().isNotEmpty == true)
                  ? v['caption'].toString()
                  : 'Reel',
              mediaUrl: thumb.isNotEmpty ? thumb : video,
              duration: '${(v['durationSeconds'] as num?)?.toInt() ?? 0}s',
              viewsCount: '${v['views'] ?? 0}',
              likesCount: '${v['likes'] ?? 0}',
              createdAt:
                  DateTime.tryParse(v['createdAt']?.toString() ?? '') ??
                  DateTime.now(),
            );
          }).toList();
        }
      }
    } catch (_) {}
    return const [];
  }

  Future<void> fetchMyProfile({String? token}) async {
    try {
      final effectiveToken = await _resolveToken(token);
      if (effectiveToken == null || effectiveToken.isEmpty) return;

      final res = await _httpClient
          .get(
            Uri.parse('${ApiConfig.baseUrl}/api/profiles/me'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $effectiveToken',
            },
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          final userId = data['id']?.toString() ?? '';
          if (userId.isEmpty) return;
          final realPosts = await fetchUserPosts(userId);
          final parsed = UserProfileModel.fromJson(data, posts: realPosts);
          state = state.copyWith(profile: parsed, clearError: true);
          await _ref.read(authControllerProvider.notifier).updateCachedUser(parsed);
        }
      }
    } catch (_) {}
  }

  Future<UserProfileModel?> fetchPublicProfile(String identifier) async {
    final clean = identifier.trim();
    if (clean.isEmpty) return null;
    try {
      final token = await _resolveToken();
      final res = await _httpClient
          .get(
            Uri.parse(
              '${ApiConfig.baseUrl}/api/profiles/${Uri.encodeComponent(clean)}',
            ),
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          final userId = data['id']?.toString() ?? '';
          final posts = await fetchUserPosts(userId);
          return UserProfileModel.fromJson(data, posts: posts);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<List<FollowRelationship>> fetchFollowList(
    String userId, {
    required bool followers,
  }) async {
    final result = await fetchFollowListResult(userId, followers: followers);
    return result.items;
  }

  Future<FollowListResult> fetchFollowListResult(
    String userId, {
    required bool followers,
  }) async {
    if (userId.trim().isEmpty) {
      return const FollowListResult();
    }
    try {
      final token = await _resolveToken();
      final suffix = followers ? 'followers' : 'following';
      final res = await _httpClient
          .get(
            Uri.parse('${ApiConfig.baseUrl}/api/follows/$userId/$suffix'),
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final items =
            decoded is Map<String, dynamic> ? decoded['items'] : null;
        if (items is List) {
          return FollowListResult(
            items: items
                .whereType<Map<String, dynamic>>()
                .map(FollowRelationship.fromJson)
                .toList(),
          );
        }
      }
      return FollowListResult(
        errorMessage: _extractError(
          res,
          followers
              ? 'Could not load followers.'
              : 'Could not load following list.',
        ),
      );
    } catch (e) {
      return FollowListResult(errorMessage: _formatNetworkError(e));
    }
  }

  /// Searches profiles or returns suggested creators when [query] is empty.
  /// Always filters out the logged-in user on the client as a safeguard.
  Future<ProfileSearchResult> searchProfiles(
    String query, {
    int limit = 25,
  }) async {
    try {
      final token = await _resolveToken();
      final trimmed = query.trim();
      final uri = Uri.parse('${ApiConfig.baseUrl}/api/profiles/search').replace(
        queryParameters: {
          if (trimmed.isNotEmpty) 'q': trimmed,
          'limit': '$limit',
        },
      );
      final res = await _httpClient
          .get(
            uri,
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final rawProfiles =
            decoded is Map<String, dynamic> ? decoded['profiles'] : null;
        if (rawProfiles is List) {
          final myId = state.profile.id.isNotEmpty
              ? state.profile.id
              : (_ref.read(authControllerProvider).currentUser?.id ?? '');
          final profiles = rawProfiles
              .whereType<Map<String, dynamic>>()
              .map((json) => UserProfileModel.fromJson(json))
              .where((p) => myId.isEmpty || p.id != myId)
              .toList();
          return ProfileSearchResult(profiles: profiles);
        }
      }

      return ProfileSearchResult(
        errorMessage: _extractError(res, 'Could not load people.'),
      );
    } catch (e) {
      return ProfileSearchResult(errorMessage: _formatNetworkError(e));
    }
  }

  /// Checks handle syntax + uniqueness via GET /api/profiles/check-username.
  Future<UsernameCheckResult?> checkUsernameAvailability(
    String username,
  ) async {
    final clean = username.replaceAll('@', '').trim();
    if (clean.isEmpty) return null;
    try {
      final token = await _resolveToken();
      final uri = Uri.parse(
        '${ApiConfig.baseUrl}/api/profiles/check-username',
      ).replace(queryParameters: {'username': clean});
      final res = await _httpClient
          .get(
            uri,
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return UsernameCheckResult(
            available: decoded['available'] == true,
            message: decoded['message']?.toString() ?? '',
          );
        }
      }
    } catch (_) {}
    return null;
  }

  /// Updates the authenticated user's private-account flag via PATCH /api/profiles/me.
  Future<bool> updatePrivateAccount(bool isPrivate) {
    return saveProfile(isPrivate: isPrivate);
  }

  /// Persists profile fields to the backend via PATCH /api/profiles/me.
  Future<bool> saveProfile({
    String? name,
    String? username,
    String? bio,
    String? aboutMe,
    List<String>? links,
    String? gender,
    DateTime? dateOfBirth,
    bool clearDateOfBirth = false,
    String? category,
    bool? isPrivate,
  }) async {
    state = state.copyWith(clearError: true);
    final token = await _resolveToken();
    if (token == null || token.isEmpty) {
      state = state.copyWith(errorMessage: 'Please log in to edit your profile.');
      return false;
    }

    try {
      final cleanUsername = username?.replaceAll('@', '').trim();
      final body = <String, dynamic>{};
      if (name != null && name.trim().isNotEmpty) body['name'] = name.trim();
      if (cleanUsername != null && cleanUsername.isNotEmpty) {
        body['username'] = cleanUsername;
      }
      if (bio != null) body['bio'] = bio.trim();
      if (aboutMe != null) body['aboutMe'] = aboutMe.trim();
      if (links != null) body['links'] = links;
      if (gender != null) body['gender'] = gender.trim();
      if (clearDateOfBirth) {
        body['dateOfBirth'] = '';
      } else if (dateOfBirth != null) {
        final y = dateOfBirth.year.toString().padLeft(4, '0');
        final m = dateOfBirth.month.toString().padLeft(2, '0');
        final d = dateOfBirth.day.toString().padLeft(2, '0');
        body['dateOfBirth'] = '$y-$m-$d';
      }
      if (category != null) body['category'] = category.trim();
      if (isPrivate != null) body['isPrivate'] = isPrivate;

      final res = await _httpClient
          .patch(
            Uri.parse('${ApiConfig.baseUrl}/api/profiles/me'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          final updated =
              UserProfileModel.fromJson(data, posts: state.profile.posts);
          state = state.copyWith(profile: updated, clearError: true);
          await _ref
              .read(authControllerProvider.notifier)
              .updateCachedUser(updated);
          return true;
        }
      }

      state = state.copyWith(
        errorMessage: _extractError(res, 'Could not update profile.'),
      );
      return false;
    } catch (e) {
      state = state.copyWith(errorMessage: _formatNetworkError(e));
      return false;
    }
  }

  /// Uploads avatar image file directly to backend storage via POST /api/profiles/me/avatar.
  Future<bool> uploadAvatar(File imageFile) async {
    final token = await _resolveToken();
    if (token == null || token.isEmpty) {
      state = state.copyWith(errorMessage: 'Please log in to update your photo.');
      return false;
    }

    state = state.copyWith(isUploading: true, clearError: true);
    try {
      await ApiConfig.selectHealthyBaseUrl();
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('${ApiConfig.baseUrl}/api/profiles/me/avatar'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.files.add(
        await http.MultipartFile.fromPath('file', imageFile.path),
      );

      final streamedRes =
          await _httpClient.send(request).timeout(const Duration(seconds: 30));
      final res = await http.Response.fromStream(streamedRes);

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          final updated =
              UserProfileModel.fromJson(data, posts: state.profile.posts);
          state = state.copyWith(
            profile: updated,
            isUploading: false,
            clearError: true,
          );
          await _ref
              .read(authControllerProvider.notifier)
              .updateCachedUser(updated);
          return true;
        }
      }
      state = state.copyWith(
        isUploading: false,
        errorMessage: _extractError(res, 'Could not upload photo.'),
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isUploading: false,
        errorMessage: _formatNetworkError(e),
      );
      return false;
    }
  }

  /// Clears avatar URL on the server via DELETE /api/profiles/me/avatar.
  Future<bool> deleteAvatar() async {
    return _deleteProfileMedia('avatar');
  }

  /// Clears cover URL on the server via DELETE /api/profiles/me/cover.
  Future<bool> deleteCover() async {
    return _deleteProfileMedia('cover');
  }

  Future<bool> _deleteProfileMedia(String kind) async {
    final token = await _resolveToken();
    if (token == null || token.isEmpty) {
      state = state.copyWith(errorMessage: 'Please log in to remove your photo.');
      return false;
    }

    state = state.copyWith(isUploading: true, clearError: true);
    try {
      final res = await _httpClient
          .delete(
            Uri.parse('${ApiConfig.baseUrl}/api/profiles/me/$kind'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          final updated =
              UserProfileModel.fromJson(data, posts: state.profile.posts);
          state = state.copyWith(
            profile: updated,
            isUploading: false,
            clearError: true,
          );
          await _ref
              .read(authControllerProvider.notifier)
              .updateCachedUser(updated);
          return true;
        }
      }

      state = state.copyWith(
        isUploading: false,
        errorMessage: _extractError(res, 'Could not remove photo.'),
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isUploading: false,
        errorMessage: _formatNetworkError(e),
      );
      return false;
    }
  }

  void selectTab(int index) {
    if (state.selectedTab != index) {
      state = state.copyWith(selectedTab: index);
    }
  }

  void setSortFilter(String sort) {
    state = state.copyWith(selectedSort: sort);
  }

  void addPost({
    required ProfileMediaType type,
    required String title,
    required String mediaUrl,
    String duration = '0s',
  }) {
    final newPost = ProfileMediaPost(
      id: 'post_${DateTime.now().millisecondsSinceEpoch}',
      type: type,
      title: title,
      mediaUrl: mediaUrl,
      duration: duration,
      viewsCount: '0',
      likesCount: '0',
      createdAt: DateTime.now(),
    );

    final updatedPosts = [newPost, ...state.profile.posts];
    state = state.copyWith(
      profile: state.profile.copyWith(
        posts: updatedPosts,
        postsCount: updatedPosts.length,
      ),
    );
  }

  void deletePost(String postId) {
    final updatedPosts =
        state.profile.posts.where((p) => p.id != postId).toList();
    state = state.copyWith(
      profile: state.profile.copyWith(
        posts: updatedPosts,
        postsCount: updatedPosts.length,
      ),
    );
  }

  void modifyFollowing(int delta) {
    final nextFollowing =
        (state.profile.followingCount + delta).clamp(0, 9999999);
    state = state.copyWith(
      profile: state.profile.copyWith(followingCount: nextFollowing),
    );
  }

  void modifyFollowers(int delta) {
    final next = (state.profile.followersCountNum + delta).clamp(0, 9999999);
    final formatted = next >= 1000
        ? '${(next / 1000).toStringAsFixed(1)}K'
        : '$next';
    state = state.copyWith(
      profile: state.profile.copyWith(
        followersCount: formatted,
        followersCountNum: next,
      ),
    );
  }

  String _extractError(http.Response res, String fallback) {
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) {
        for (final key in const ['error', 'message']) {
          final raw = decoded[key]?.toString().trim() ?? '';
          if (raw.isNotEmpty && raw.toLowerCase() != 'null') return raw;
        }
        final detail = decoded['detail'];
        if (detail is String &&
            detail.trim().isNotEmpty &&
            detail.trim().toLowerCase() != 'null') {
          return detail.trim();
        }
        if (detail is List && detail.isNotEmpty) {
          final first = detail.first;
          if (first is Map && first['msg'] != null) {
            return first['msg'].toString();
          }
        }
      }
    } catch (_) {}
    if (res.statusCode >= 500) {
      return 'Server is temporarily unavailable. Please try again.';
    }
    return '$fallback (Error ${res.statusCode})';
  }

  String _formatNetworkError(Object error) {
    final str = error.toString().toLowerCase();
    if (str.contains('socketexception') ||
        str.contains('failed host lookup') ||
        str.contains('network is unreachable')) {
      return 'No internet connection. Please check your Wi-Fi or mobile data.';
    }
    if (str.contains('timeout') || str.contains('timed out')) {
      return 'Request timed out. Please try again.';
    }
    return 'Unable to connect to the server. Please try again.';
  }
}

final profileControllerProvider =
    StateNotifierProvider<ProfileController, ProfileState>((ref) {
  return ProfileController(ref);
});
