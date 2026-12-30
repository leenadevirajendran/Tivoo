import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/custom_avatar.dart';
import '../../../profile/presentation/open_user_profile.dart';
import '../../../profile/presentation/controllers/profile_controller.dart';
import '../../domain/models/post_comment.dart';
import '../controllers/comments_controller.dart';
import '../../../reports/data/report_api.dart';
import '../../../reports/presentation/report_sheet.dart';

const _gold = Color(0xFFFFC928);
const _sheetBg = Color(0xFF121218);
const _muted = Color(0xFF9A98AE);

/// Instagram-style comments sheet backed by `/api/videos/{id}/comments` and `/api/comments/{id}`.
class CommentsSheet extends ConsumerStatefulWidget {
  final String itemId;
  final bool allowComments;
  final bool canModerateComments;
  final bool isInline;
  final VoidCallback? onClose;

  const CommentsSheet({
    super.key,
    required this.itemId,
    this.allowComments = true,
    this.canModerateComments = false,
    this.isInline = false,
    this.onClose,
  });

  static Future<void> show(
    BuildContext context, {
    required String itemId,
    bool allowComments = true,
    bool canModerateComments = false,
  }) {
    return showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (_) => CommentsSheet(
        itemId: itemId,
        allowComments: allowComments,
        canModerateComments: canModerateComments,
      ),
    );
  }

  @override
  ConsumerState<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<CommentsSheet> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  PostComment? _replyingTo;
  Timer? _livePollTimer;
  String? _error;

  static const _quickEmojis = ['❤️', '🙌', '🔥', '👏', '😢', '😍', '😮', '😂'];

  (String, bool) get _key => (widget.itemId, false);

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
    Future.microtask(() {
      if (!mounted) return;
      final existing = ref.read(commentsProvider(_key));
      ref.read(commentsProvider(_key).notifier).loadRealComments(
            silent: existing.comments.isNotEmpty,
          );
    });
    _livePollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      ref.read(commentsProvider(_key).notifier).loadRealComments(silent: true);
    });
  }

  @override
  void dispose() {
    _livePollTimer?.cancel();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Shown inside the sheet: a SnackBar would be hidden behind it.
  void _showError(String message) {
    if (mounted) setState(() => _error = message);
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || !widget.allowComments) return;
    final replyingTo = _replyingTo;
    _input.clear();
    setState(() {
      _replyingTo = null;
      _error = null;
    });

    final err = await ref
        .read(commentsProvider(_key).notifier)
        .add(text, parentCommentId: replyingTo?.id);
    if (err != null && mounted) {
      // Give the text back so a failed comment isn't lost.
      if (_input.text.isEmpty) {
        _input.text = text;
        _input.selection = TextSelection.collapsed(offset: text.length);
        _replyingTo = replyingTo;
      }
      _showError(err);
    }
  }

  void _reply(PostComment c) {
    if (!widget.allowComments) return;
    setState(() => _replyingTo = c);
    final mention = '@${c.authorName} ';
    if (!_input.text.startsWith(mention)) {
      _input.text = mention;
      _input.selection = TextSelection.collapsed(offset: _input.text.length);
    }
    _focus.requestFocus();
  }

  Future<void> _likeComment(PostComment c) async {
    final err = await ref
        .read(commentsProvider(_key).notifier)
        .toggleLike(c.id);
    if (err != null) {
      _showError(err);
    }
  }

  /// Long-press: Delete (own comment or reel owner) and Report (someone else's comment).
  Future<void> _commentOptions(PostComment c, bool canDelete) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF1C1C24),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!c.isMine)
              ListTile(
                key: const Key('comment_report'),
                leading: const Icon(Icons.flag_outlined, color: Colors.redAccent),
                title: const Text('Report comment',
                    style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w600)),
                onTap: () => Navigator.pop(ctx, 'report'),
              ),
            if (canDelete)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                title: const Text('Delete comment',
                    style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w600)),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'delete') {
      final err = await ref.read(commentsProvider(_key).notifier).delete(c.id);
      if (err != null) _showError(err);
    } else if (choice == 'report') {
      await ReportSheet.show(
        context,
        targetType: ReportTarget.comment,
        targetId: c.id,
        title: 'Report comment',
        userId: c.authorId,
        username: c.authorName,
      );
    }
  }

  Future<void> _confirmDelete(PostComment c) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: const Color(0xFF1C1C24),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
          title: const Text(
            'Delete comment',
            style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w600),
          ),
          onTap: () => Navigator.pop(ctx, true),
        ),
      ),
    );
    if (ok == true) {
      final err = await ref
          .read(commentsProvider(_key).notifier)
          .delete(c.id);
      if (err != null) {
        _showError(err);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final maxWidth = MediaQuery.sizeOf(context).width > 700 ? 600.0 : double.infinity;

    if (widget.isInline) {
      return Container(
        decoration: const BoxDecoration(
          color: _sheetBg,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          boxShadow: [
            BoxShadow(color: Colors.black87, blurRadius: 18, offset: Offset(0, -4)),
          ],
        ),
        child: _buildSheetBody(context, null),
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: keyboard > 0 ? 0.92 : 0.68,
            minChildSize: 0.4,
            maxChildSize: 0.95,
            builder: (context, scroll) => Container(
              decoration: const BoxDecoration(
                color: _sheetBg,
                borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
              ),
              child: _buildSheetBody(context, scroll),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSheetBody(BuildContext context, ScrollController? scroll) {
    final state = ref.watch(commentsProvider(_key));
    final comments = threadComments(state.comments);
    final profile = ref.watch(profileControllerProvider).profile;

    return Column(
      children: [
        // Handle + Header with Title and Close Button
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
          child: Row(
            children: [
              const SizedBox(width: 28),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      comments.isEmpty ? 'Comments' : 'Comments  ·  ${comments.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: () {
                  FocusScope.of(context).unfocus();
                  if (widget.onClose != null) {
                    widget.onClose!();
                  } else {
                    Navigator.of(context).pop();
                  }
                },
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                  child: const Icon(Icons.close_rounded, color: Colors.white70, size: 16),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),

        // Comments List
        Expanded(
          child: state.isLoading && comments.isEmpty
              ? const Center(
                  child: CircularProgressIndicator(color: _gold, strokeWidth: 2.2),
                )
              : state.errorMessage != null && comments.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              color: Colors.white38,
                              size: 40,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              state.errorMessage!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: _muted, fontSize: 13),
                            ),
                            const SizedBox(height: 12),
                            TextButton(
                              onPressed: () => ref
                                  .read(commentsProvider(_key).notifier)
                                  .loadRealComments(),
                              child: const Text(
                                'Retry',
                                style: TextStyle(
                                  color: _gold,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : comments.isEmpty
                      ? ListView(
                          controller: scroll,
                          children: const [SizedBox(height: 60), _EmptyState()],
                        )
                      : RefreshIndicator(
                          color: _gold,
                          backgroundColor: const Color(0xFF1A1A26),
                          onRefresh: () => ref
                              .read(commentsProvider(_key).notifier)
                              .loadRealComments(),
                          child: ListView.builder(
                            controller: scroll,
                            padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
                            itemCount: comments.length,
                            itemBuilder: (_, i) {
                              final c = comments[i];
                              final canDelete = c.isMine || widget.canModerateComments;
                              return _CommentTile(
                                comment: c,
                                onLike: () => _likeComment(c),
                                onReply: widget.allowComments ? () => _reply(c) : null,
                                onDelete: canDelete ? () => _confirmDelete(c) : null,
                                onLongPress: (canDelete || !c.isMine) ? () => _commentOptions(c, canDelete) : null,
                              );
                            },
                          ),
                        ),
        ),
        Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),

        if (_error != null)
          Container(
            width: double.infinity,
            color: const Color(0x33FF453A),
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 12.5),
                  ),
                ),
                GestureDetector(
                  onTap: () => setState(() => _error = null),
                  child: const Icon(Icons.close_rounded, color: _muted, size: 16),
                ),
              ],
            ),
          ),

        if (!widget.allowComments)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: const [
                  Icon(Icons.comments_disabled_outlined, color: _muted, size: 16),
                  SizedBox(width: 8),
                  Text(
                    'Comments are turned off for this reel.',
                    style: TextStyle(color: _muted, fontSize: 12.5, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          )
        else ...[
          if (_replyingTo != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              color: Colors.white.withValues(alpha: 0.04),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Replying to @${_replyingTo!.authorName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _gold,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => setState(() => _replyingTo = null),
                    child: const Icon(Icons.close_rounded, color: _muted, size: 16),
                  ),
                ],
              ),
            ),

          // Quick emoji row
          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final e in _quickEmojis)
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () {
                      _input.text += e;
                      _input.selection = TextSelection.collapsed(offset: _input.text.length);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Center(child: Text(e, style: const TextStyle(fontSize: 20))),
                    ),
                  ),
              ],
            ),
          ),

          // Input bar
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 8, 8),
              child: Row(
                children: [
                  CustomAvatar(
                    radius: 16,
                    imageUrl: profile.avatarUrl,
                    fallbackText: profile.name.isNotEmpty ? profile.name : profile.username,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _input,
                      focusNode: _focus,
                      minLines: 1,
                      maxLines: 3,
                      maxLength: 500,
                      textCapitalization: TextCapitalization.sentences,
                      style: const TextStyle(color: Colors.white, fontSize: 13.5),
                      cursorColor: _gold,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        counterText: '',
                        isDense: true,
                        hintText: _replyingTo != null
                            ? 'Reply to @${_replyingTo!.authorName}…'
                            : 'Add a comment…',
                        hintStyle: const TextStyle(color: _muted, fontSize: 13.5),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.07),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide(color: _gold.withValues(alpha: 0.6)),
                        ),
                      ),
                    ),
                  ),
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 150),
                    opacity: _input.text.trim().isEmpty ? 0.35 : 1,
                    child: IconButton(
                      tooltip: 'Post',
                      onPressed: _input.text.trim().isEmpty ? null : _send,
                      icon: const Icon(Icons.arrow_upward_rounded),
                      style: IconButton.styleFrom(
                        backgroundColor: _gold,
                        foregroundColor: const Color(0xFF1A1300),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _CommentTile extends StatelessWidget {
  final PostComment comment;
  final VoidCallback onLike;
  final VoidCallback? onReply;
  final VoidCallback? onLongPress;

  /// The "Delete" link under the comment (own comments, or the reel owner).
  final VoidCallback? onDelete;

  const _CommentTile({
    required this.comment,
    required this.onLike,
    this.onReply,
    this.onLongPress,
    this.onDelete,
  });

  /// Name or picture: open the commenter's profile (above the comments, like Instagram).
  void _openAuthor(BuildContext context) {
    if (comment.authorId.isEmpty) return;
    openUserProfile(
      context,
      userId: comment.authorId,
      username: comment.authorName,
      avatarUrl: comment.authorAvatar,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        comment.parentCommentId != null ? 24 : 0,
        9,
        0,
        9,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => _openAuthor(context),
            child: CustomAvatar(
              radius: comment.parentCommentId != null ? 14 : 17,
              imageUrl: comment.authorAvatar,
              fallbackText: comment.authorName,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onLongPress: onLongPress,
                  onDoubleTap: comment.isLiked ? null : onLike,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: GestureDetector(
                              onTap: () => _openAuthor(context),
                              child: Text(
                                comment.authorName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(comment.age, style: const TextStyle(color: _muted, fontSize: 12)),
                          if (comment.isMine) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: _gold.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                'You',
                                style: TextStyle(
                                  color: _gold,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        comment.text,
                        style: const TextStyle(
                          color: Color(0xFFEDEDF5),
                          fontSize: 14,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (onReply != null)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onReply,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            'Reply',
                            style: TextStyle(
                              color: _muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    if (onDelete != null) ...[
                      if (onReply != null) const SizedBox(width: 14),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onDelete,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            'Delete',
                            style: TextStyle(
                              color: _muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          SizedBox(
            width: 44,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onLike,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      transitionBuilder: (child, a) =>
                          ScaleTransition(scale: a, child: child),
                      child: Icon(
                        comment.isLiked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        key: ValueKey(comment.isLiked),
                        size: 17,
                        color: comment.isLiked ? const Color(0xFFFF3B5C) : _muted,
                      ),
                    ),
                    if (comment.likes > 0) ...[
                      const SizedBox(height: 2),
                      Text(
                        '${comment.likes}',
                        style: const TextStyle(color: _muted, fontSize: 11),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        Icon(Icons.chat_bubble_outline_rounded, color: Colors.white24, size: 54),
        SizedBox(height: 14),
        Text(
          'No comments yet',
          style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
        ),
        SizedBox(height: 6),
        Text('Start the conversation.', style: TextStyle(color: _muted, fontSize: 13.5)),
      ],
    );
  }
}
