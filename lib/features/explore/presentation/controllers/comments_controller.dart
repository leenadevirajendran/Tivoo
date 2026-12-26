import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/session_storage.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../profile/presentation/controllers/profile_controller.dart';
import '../../data/posts_repository.dart';
import '../../domain/models/post_comment.dart';
import 'posts_controller.dart';

class CommentsState {
  final List<PostComment> comments;
  final bool isLoading;
  final bool isSubmitting;
  final String? errorMessage;

  const CommentsState({
    this.comments = const [],
    this.isLoading = false,
    this.isSubmitting = false,
    this.errorMessage,
  });

  CommentsState copyWith({
    List<PostComment>? comments,
    bool? isLoading,
    bool? isSubmitting,
    String? errorMessage,
    bool clearError = false,
  }) {
    return CommentsState(
      comments: comments ?? this.comments,
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Real-time Comments controller for a VideoPost (keyed by `(videoId, allowComments)`).
/// Synchronizes list, create, reply, like, and delete with MySQL via FastAPI.
class CommentsController extends StateNotifier<CommentsState> {
  final Ref _ref;
  final String itemId;
  final PostsRepository _repo;

  int _pendingChanges = 0;
  int _changes = 0;

  CommentsController(this._ref, this.itemId, this._repo)
    : super(const CommentsState(isLoading: true)) {
    loadRealComments();
  }

  Future<String?> _resolveToken() async {
    final token = _ref.read(authControllerProvider).accessToken;
    if (token != null && token.isNotEmpty) return token;
    return SessionStorage.getAccessToken();
  }

  String? _resolveCurrentUserId() {
    final authId = _ref.read(authControllerProvider).currentUser?.id;
    if (authId != null && authId.isNotEmpty) return authId;
    final profileId = _ref.read(profileControllerProvider).profile.id;
    return profileId.isNotEmpty ? profileId : null;
  }

  /// Tracks a local change so a poll that overlaps it can't hide or duplicate comments.
  Future<String?> _change(Future<String?> Function() run) async {
    _pendingChanges++;
    _changes++;
    try {
      return await run();
    } finally {
      _pendingChanges--;
      _changes++;
    }
  }

  Future<void> loadRealComments({bool silent = false}) async {
    final changesBefore = _changes;
    if (!silent || state.comments.isEmpty) {
      state = state.copyWith(isLoading: true, clearError: true);
    }
    try {
      final token = await _resolveToken();
      final currentUserId = _resolveCurrentUserId();
      final serverComments = await _repo.fetchComments(
        itemId,
        token: token,
        currentUserId: currentUserId,
      );
      if (!mounted) return;
      if (_pendingChanges > 0 || changesBefore != _changes) {
        // This answer is older than what's on screen; the next poll picks up the rest.
        state = state.copyWith(isLoading: false);
        return;
      }
      state = state.copyWith(comments: serverComments, isLoading: false, clearError: true);
      _ref.read(postsControllerProvider.notifier).setCommentsCount(itemId, serverComments.length);
    } catch (e) {
      if (!mounted) return;
      if (silent && state.comments.isNotEmpty) return;
      state = state.copyWith(isLoading: false, errorMessage: PostsController.formatError(e));
    }
  }

  /// Adds a comment or reply and returns null on success or a readable error message.
  Future<String?> add(String text, {String? parentCommentId}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    final token = await _resolveToken();
    if (token == null || token.isEmpty) {
      return 'Please log in to post a comment.';
    }

    final profile = _ref.read(profileControllerProvider).profile;
    final optimistic = PostComment(
      id: 'temp_${DateTime.now().microsecondsSinceEpoch}',
      authorId: profile.id,
      authorName: profile.username.isNotEmpty
          ? profile.username
          : (profile.name.isNotEmpty ? profile.name : 'You'),
      authorAvatar: profile.avatarUrl,
      text: trimmed,
      createdAt: DateTime.now(),
      isMine: true,
      parentCommentId: parentCommentId,
    );

    return _change(() => _submit(optimistic, token));
  }

  Future<String?> _submit(PostComment optimistic, String token) async {
    final tempId = optimistic.id;
    state = state.copyWith(
      comments: [optimistic, ...state.comments],
      isSubmitting: true,
      clearError: true,
    );

    try {
      final currentUserId = _resolveCurrentUserId();
      final realComment = await _repo.addComment(
        itemId,
        optimistic.text,
        parentCommentId: optimistic.parentCommentId,
        token: token,
        currentUserId: currentUserId,
      );
      if (!mounted) return null;
      final updated = [
        for (final c in state.comments)
          if (c.id == tempId) realComment else c,
      ];
      state = state.copyWith(comments: updated, isSubmitting: false);
      _ref.read(postsControllerProvider.notifier).setCommentsCount(itemId, updated.length);
      return null;
    } catch (e) {
      if (!mounted) return PostsController.formatError(e);
      state = state.copyWith(
        comments: state.comments.where((c) => c.id != tempId).toList(),
        isSubmitting: false,
      );
      return PostsController.formatError(e);
    }
  }

  /// Toggles comment like via POST /api/comments/{commentId}/like with optimistic UI
  /// and server reconciliation. Returns null on success or error message on failure.
  Future<String?> toggleLike(String id) async {
    if (id.startsWith('temp_')) return null;
    final token = await _resolveToken();
    if (token == null || token.isEmpty) {
      return 'Please log in to like comments.';
    }

    final idx = state.comments.indexWhere((c) => c.id == id);
    if (idx < 0) return null;
    final previous = state.comments[idx];
    final optimisticLiked = !previous.isLiked;
    final optimisticLikes = (previous.likes + (optimisticLiked ? 1 : -1)).clamp(0, 1 << 30);

    return _change(() async {
      _replaceComment(previous.copyWith(isLiked: optimisticLiked, likes: optimisticLikes));

      try {
        final res = await _repo.toggleCommentLike(id, token: token);
        if (!mounted) return null;
        final serverLiked = res['isLiked'] == true || res['liked'] == true;
        final serverLikes = (res['likesCount'] as num?)?.toInt() ?? (res['likes'] as num?)?.toInt();
        _replaceComment(
          previous.copyWith(isLiked: serverLiked, likes: serverLikes ?? optimisticLikes),
        );
        return null;
      } catch (e) {
        if (mounted) _replaceComment(previous);
        return PostsController.formatError(e);
      }
    });
  }

  /// Deletes a comment via DELETE /api/comments/{commentId} with rollback on error.
  Future<String?> delete(String id) async {
    if (id.startsWith('temp_')) {
      state = state.copyWith(comments: state.comments.where((c) => c.id != id).toList());
      return null;
    }
    final token = await _resolveToken();
    if (token == null || token.isEmpty) {
      return 'Please log in to delete comments.';
    }

    return _change(() async {
      final prevComments = state.comments;
      // The server removes replies together with their parent.
      final removed = commentWithReplies(prevComments, id);
      final nextComments = prevComments.where((c) => !removed.contains(c.id)).toList();
      state = state.copyWith(comments: nextComments);

      try {
        await _repo.deleteComment(id, token: token);
        if (!mounted) return null;
        _ref.read(postsControllerProvider.notifier).setCommentsCount(itemId, nextComments.length);
        return null;
      } catch (e) {
        if (mounted) {
          state = state.copyWith(comments: prevComments);
        }
        return PostsController.formatError(e);
      }
    });
  }

  void _replaceComment(PostComment updated) {
    state = state.copyWith(
      comments: [
        for (final c in state.comments)
          if (c.id == updated.id) updated else c,
      ],
    );
  }
}

/// Arguments: `(videoId, isReelOwnerOrLegacySeedFlag)`.
final commentsProvider =
    StateNotifierProvider.family<CommentsController, CommentsState, (String, bool)>((ref, args) {
      // Reload per account: "mine" and "liked" belong to the signed-in user.
      ref.watch(authControllerProvider.select((s) => s.currentUser?.id));
      return CommentsController(ref, args.$1, ref.watch(postsRepositoryProvider));
    });
