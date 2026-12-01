import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../../../../core/config/api_config.dart';
import '../../../../core/services/session_storage.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../data/mock_profile_data.dart';
import '../../domain/models/user_profile_model.dart';

class ProfileState {
  final UserProfileModel profile;
  final int selectedTab; // 0 = Videos, 1 = Images
  final String selectedSort; // 'Recent', 'Most Viewed', 'Popular'
  final bool isUploading;

  const ProfileState({
    required this.profile,
    this.selectedTab = 0,
    this.selectedSort = 'Recent',
    this.isUploading = false,
  });

  List<ProfileMediaPost> get currentPosts {
    final targetType = selectedTab == 0 ? ProfileMediaType.video : ProfileMediaType.image;
    final list = profile.posts.where((p) => p.type == targetType).toList();

    if (selectedSort == 'Recent') {
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return list;
  }

  ProfileState copyWith({UserProfileModel? profile, int? selectedTab, String? selectedSort, bool? isUploading}) {
    return ProfileState(
      profile: profile ?? this.profile,
      selectedTab: selectedTab ?? this.selectedTab,
      selectedSort: selectedSort ?? this.selectedSort,
      isUploading: isUploading ?? this.isUploading,
    );
  }
}

class ProfileController extends StateNotifier<ProfileState> {
  final Ref _ref;

  ProfileController(this._ref) : super(ProfileState(profile: MockProfileData.emptyProfile)) {
    final token = _ref.read(authControllerProvider).accessToken;
    if (token != null && token.isNotEmpty) {
      fetchMyProfile(token: token);
    }
  }

  void setProfile(UserProfileModel profile) {
    state = state.copyWith(profile: profile);
  }

  Future<void> fetchMyProfile({String? token}) async {
    try {
      String? effectiveToken = (token != null && token.isNotEmpty)
          ? token
          : _ref.read(authControllerProvider).accessToken;

      if (effectiveToken == null || effectiveToken.isEmpty) {
        effectiveToken = await SessionStorage.getAccessToken();
      }

      final url = Uri.parse('${ApiConfig.baseUrl}/api/profiles/me');
      final headers = <String, String>{'Content-Type': 'application/json'};
      if (effectiveToken != null && effectiveToken.isNotEmpty) {
        headers['Authorization'] = 'Bearer $effectiveToken';
      }
      final res = await http.get(url, headers: headers).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          List<ProfileMediaPost> realPosts = const [];
          try {
            final userId = data['id']?.toString() ?? '';
            if (userId.isNotEmpty) {
              final postsUrl = Uri.parse('${ApiConfig.baseUrl}/api/videos?author_id=$userId');
              final postsRes = await http.get(postsUrl).timeout(const Duration(seconds: 10));
              if (postsRes.statusCode == 200) {
                final postsData = jsonDecode(postsRes.body);
                if (postsData is Map<String, dynamic> && postsData['videos'] is List) {
                  realPosts = (postsData['videos'] as List).map((v) {
                    final thumb = v['thumbnailUrl']?.toString() ?? '';
                    final video = v['videoUrl']?.toString() ?? '';
                    return ProfileMediaPost(
                      id: v['id']?.toString() ?? '',
                      type: ProfileMediaType.video,
                      title: (v['caption']?.toString().isNotEmpty == true) ? v['caption'].toString() : 'Reel',
                      mediaUrl: thumb.isNotEmpty ? thumb : video,
                      duration: '${(v['durationSeconds'] as num?)?.toInt() ?? 0}s',
                      viewsCount: '${v['views'] ?? 0}',
                      likesCount: '${v['likes'] ?? 0}',
                      createdAt: DateTime.tryParse(v['createdAt']?.toString() ?? '') ?? DateTime.now(),
                    );
                  }).toList();
                }
              }
            }
          } catch (_) {}

          state = state.copyWith(
            profile: UserProfileModel.fromJson(data, posts: realPosts),
          );
        }
      }
    } catch (_) {}
  }

  /// Persists name, username, bio, and aboutMe to the backend via PATCH /api/profiles/me.
  Future<bool> saveProfile({
    String? name,
    String? username,
    String? bio,
    String? aboutMe,
  }) async {
    String? token = _ref.read(authControllerProvider).accessToken;
    if (token == null || token.isEmpty) {
      token = await SessionStorage.getAccessToken();
    }
    if (token == null || token.isEmpty) return false;

    try {
      final cleanUsername = username?.replaceAll('@', '').trim();
      final body = <String, dynamic>{};
      if (name != null && name.trim().isNotEmpty) body['name'] = name.trim();
      if (cleanUsername != null && cleanUsername.isNotEmpty) body['username'] = cleanUsername;
      if (bio != null) body['bio'] = bio.trim();
      if (aboutMe != null) body['aboutMe'] = aboutMe.trim();

      final res = await http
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
          state = state.copyWith(
            profile: UserProfileModel.fromJson(data, posts: state.profile.posts),
          );
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  /// Uploads avatar image file directly to backend storage via POST /api/profiles/me/avatar.
  Future<bool> uploadAvatar(File imageFile) async {
    String? token = _ref.read(authControllerProvider).accessToken;
    if (token == null || token.isEmpty) {
      token = await SessionStorage.getAccessToken();
    }
    if (token == null || token.isEmpty) return false;

    state = state.copyWith(isUploading: true);
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('${ApiConfig.baseUrl}/api/profiles/me/avatar'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.files.add(await http.MultipartFile.fromPath('file', imageFile.path));

      final streamedRes = await request.send().timeout(const Duration(seconds: 30));
      final res = await http.Response.fromStream(streamedRes);

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          state = state.copyWith(
            profile: UserProfileModel.fromJson(data, posts: state.profile.posts),
            isUploading: false,
          );
          return true;
        }
      }
    } catch (_) {}
    state = state.copyWith(isUploading: false);
    return false;
  }

  void selectTab(int index) {
    if (state.selectedTab != index) {
      state = state.copyWith(selectedTab: index);
    }
  }

  void setSortFilter(String sort) {
    state = state.copyWith(selectedSort: sort);
  }

  void updateProfile({
    String? name,
    String? username,
    String? bio,
    String? aboutMe,
    String? email,
    String? phoneNumber,
    String? avatarUrl,
  }) {
    state = state.copyWith(
      profile: state.profile.copyWith(
        name: name,
        username: username,
        bio: bio,
        aboutMe: aboutMe,
        email: email,
        phoneNumber: phoneNumber,
        avatarUrl: avatarUrl,
      ),
    );
  }

  void addPost({
    required ProfileMediaType type,
    required String title,
    required String mediaUrl,
    String duration = '05:00',
  }) {
    final newPost = ProfileMediaPost(
      id: 'post_${DateTime.now().millisecondsSinceEpoch}',
      type: type,
      title: title,
      mediaUrl: mediaUrl,
      duration: duration,
      viewsCount: '1.1K',
      likesCount: '450',
      createdAt: DateTime.now(),
    );

    final updatedPosts = [newPost, ...state.profile.posts];
    state = state.copyWith(profile: state.profile.copyWith(posts: updatedPosts));
  }

  void deletePost(String postId) {
    final updatedPosts = state.profile.posts.where((p) => p.id != postId).toList();
    state = state.copyWith(profile: state.profile.copyWith(posts: updatedPosts));
  }

  void modifyFollowing(int delta) {
    final nextFollowing = (state.profile.followingCount + delta).clamp(0, 9999999);
    state = state.copyWith(profile: state.profile.copyWith(followingCount: nextFollowing));
  }

  void modifyFollowers(int delta) {
    int current = int.tryParse(state.profile.followersCount.replaceAll(RegExp(r'[^0-9]'), '')) ?? 4700;
    int next = (current + delta).clamp(0, 9999999);
    String formatted = next >= 1000 ? '${(next / 1000).toStringAsFixed(1)}K' : '$next';
    state = state.copyWith(profile: state.profile.copyWith(followersCount: formatted));
  }
}

final profileControllerProvider = StateNotifierProvider<ProfileController, ProfileState>((ref) {
  return ProfileController(ref);
});
