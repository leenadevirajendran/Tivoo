import 'package:tivoo/core/utils/server_time.dart';

/// A comment on an Explore video.
class PostComment {
  final String id;

  /// Commenter's account id (empty for old local comments).
  final String authorId;
  final String authorName;

  /// URL of the commenter's avatar (empty when none).
  final String authorAvatar;
  final String text;
  final DateTime createdAt;
  final int likes;
  final bool isLiked;
  final bool isMine;
  final String? parentCommentId;

  const PostComment({
    required this.id,
    this.authorId = '',
    required this.authorName,
    required this.authorAvatar,
    required this.text,
    required this.createdAt,
    this.likes = 0,
    this.isLiked = false,
    this.isMine = false,
    this.parentCommentId,
  });

  factory PostComment.fromJson(
    Map<String, dynamic> json, {
    String? currentUserId,
    String? baseUrl,
  }) {
    final uid = json['userId']?.toString() ?? '';
    var avatar = json['authorAvatar']?.toString() ?? '';
    if (baseUrl != null && avatar.startsWith('/')) {
      avatar = '$baseUrl$avatar';
    }
    final handle = json['authorUsername']?.toString().trim() ?? '';
    final name = json['authorName']?.toString().trim() ?? '';
    final fullName = json['authorFullName']?.toString().trim() ?? '';
    final resolvedAuthor = name.isNotEmpty
        ? name
        : (handle.isNotEmpty
            ? handle
            : (fullName.isNotEmpty ? fullName : 'Tivoo user'));

    final serverLikes =
        (json['likes'] as num?)?.toInt() ??
        (json['likesCount'] as num?)?.toInt() ??
        0;
    final serverLiked = json['isLiked'] == true || json['liked'] == true;
    final mine =
        json['isMine'] == true ||
        (currentUserId != null && currentUserId.isNotEmpty && uid == currentUserId);

    return PostComment(
      id: json['id']?.toString() ?? '',
      authorId: uid,
      authorName: resolvedAuthor,
      authorAvatar: avatar,
      text: json['text']?.toString() ?? '',
      createdAt: parseServerTime(json['createdAt']) ?? DateTime.now(),
      likes: serverLikes,
      isLiked: serverLiked,
      isMine: mine,
      parentCommentId: json['parentCommentId']?.toString(),
    );
  }

  PostComment copyWith({
    String? id,
    int? likes,
    bool? isLiked,
    bool? isMine,
    String? parentCommentId,
  }) => PostComment(
    id: id ?? this.id,
    authorId: authorId,
    authorName: authorName,
    authorAvatar: authorAvatar,
    text: text,
    createdAt: createdAt,
    likes: likes ?? this.likes,
    isLiked: isLiked ?? this.isLiked,
    isMine: isMine ?? this.isMine,
    parentCommentId: parentCommentId ?? this.parentCommentId,
  );

  /// Instagram-style age: "now", "5m", "3h", "2d", "4w".
  String get age {
    final d = DateTime.now().difference(createdAt);
    if (d.inMinutes < 1) return 'now';
    if (d.inHours < 1) return '${d.inMinutes}m';
    if (d.inDays < 1) return '${d.inHours}h';
    if (d.inDays < 7) return '${d.inDays}d';
    return '${d.inDays ~/ 7}w';
  }
}

/// [rootId] plus every reply below it, at any depth.
Set<String> commentWithReplies(List<PostComment> comments, String rootId) {
  final ids = <String>{rootId};
  var grew = true;
  while (grew) {
    grew = false;
    for (final c in comments) {
      if (ids.contains(c.parentCommentId) && ids.add(c.id)) grew = true;
    }
  }
  return ids;
}

/// Orders a flat, newest-first list for display: each top-level comment is followed by its
/// replies, oldest first. Replies whose parent is missing are shown as top-level comments.
List<PostComment> threadComments(List<PostComment> comments) {
  final byId = {for (final c in comments) c.id: c};
  final roots = <PostComment>[];
  final replies = <String, List<PostComment>>{};
  for (final c in comments) {
    var root = c;
    final seen = <String>{c.id};
    while (true) {
      final parent = byId[root.parentCommentId];
      if (parent == null || !seen.add(parent.id)) break;
      root = parent;
    }
    if (identical(root, c)) {
      roots.add(c);
    } else {
      replies.putIfAbsent(root.id, () => []).add(c);
    }
  }
  return [
    for (final root in roots) ...[
      root,
      ...(replies[root.id] ?? <PostComment>[])
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt)),
    ],
  ];
}
