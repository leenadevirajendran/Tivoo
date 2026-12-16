/// A comment on an Explore video.
class PostComment {
  final String id;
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
      authorName: resolvedAuthor,
      authorAvatar: avatar,
      text: json['text']?.toString() ?? '',
      createdAt: json['createdAt'] != null
          ? (DateTime.tryParse(json['createdAt'].toString())?.toLocal() ??
              DateTime.now())
          : DateTime.now(),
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
