import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_assets.dart';
import '../../../../core/services/session_storage.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../profile/presentation/controllers/profile_controller.dart';
import '../../data/posts_repository.dart';
import '../../domain/models/post_comment.dart';

/// Real-time Comments controller for an Explore video post (keyed by video ID).
/// Synchronizes directly with the MySQL database via FastAPI comments APIs.
class CommentsController extends StateNotifier<List<PostComment>> {
  final Ref _ref;
  final String itemId;
  final PostsRepository _repo = PostsRepository.create();

  CommentsController(this._ref, this.itemId, {required bool seed}) : super(const []) {
    loadRealComments();
  }

  Future<void> loadRealComments() async {
    try {
      String? token = _ref.read(authControllerProvider).accessToken;
      if (token == null || token.isEmpty) {
        token = await SessionStorage.getAccessToken();
      }
      final currentUserId = _ref.read(authControllerProvider).currentUser?.id;
      final serverComments = await _repo.fetchComments(
        itemId,
        token: token,
        currentUserId: currentUserId,
      );
      state = serverComments;
    } catch (_) {}
  }

  Future<void> add(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final profile = _ref.read(profileControllerProvider).profile;
    final tempId = 'temp_${DateTime.now().microsecondsSinceEpoch}';

    // Optimistic UI insert
    final optimisticComment = PostComment(
      id: tempId,
      authorName: profile.username.isNotEmpty ? profile.username : 'You',
      authorAvatar: profile.avatarUrl.isNotEmpty ? profile.avatarUrl : AppAssets.status5,
      text: trimmed,
      createdAt: DateTime.now(),
      isMine: true,
    );
    state = [optimisticComment, ...state];

    try {
      String? token = _ref.read(authControllerProvider).accessToken;
      if (token == null || token.isEmpty) {
        token = await SessionStorage.getAccessToken();
      }
      final currentUserId = _ref.read(authControllerProvider).currentUser?.id;
      final realComment = await _repo.addComment(
        itemId,
        trimmed,
        token: token,
        currentUserId: currentUserId,
      );

      // Replace optimistic comment with confirmed server comment
      state = [
        for (final c in state)
          if (c.id == tempId) realComment else c,
      ];
    } catch (_) {
      // Keep optimistic or reload
      loadRealComments();
    }
  }

  void toggleLike(String id) {
    state = [
      for (final c in state)
        if (c.id == id) c.copyWith(isLiked: !c.isLiked, likes: c.likes + (c.isLiked ? -1 : 1)) else c,
    ];
  }

  void delete(String id) => state = state.where((c) => c.id != id).toList();
}

/// Arguments: (item id, whether to add sample comments).
final commentsProvider = StateNotifierProvider.family<CommentsController, List<PostComment>, (String, bool)>(
  (ref, args) => CommentsController(ref, args.$1, seed: args.$2),
);
