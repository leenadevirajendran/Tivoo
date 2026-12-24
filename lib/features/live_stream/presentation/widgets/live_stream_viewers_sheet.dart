import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/custom_avatar.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../profile/presentation/controllers/follow_controller.dart';
import '../../data/live_api.dart';
import '../../domain/models/live_room_models.dart';
import 'user_profile_bottom_sheet.dart';

/// Viewers of a live, from `GET /api/live/rooms/{id}/viewers`.
///
/// Ranked by how long they have been watching (longest first). Follow / Following
/// is the real follow state; tapping a viewer opens their profile.
class LiveStreamViewersSheet extends ConsumerStatefulWidget {
  final String roomId;

  /// Count shown in the title until the list loads.
  final String totalViewersCount;

  const LiveStreamViewersSheet({
    super.key,
    required this.roomId,
    this.totalViewersCount = '0',
  });

  static Future<void> show(
    BuildContext context, {
    required String roomId,
    String totalViewersCount = '0',
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => LiveStreamViewersSheet(
        roomId: roomId,
        totalViewersCount: totalViewersCount,
      ),
    );
  }

  @override
  ConsumerState<LiveStreamViewersSheet> createState() => _LiveStreamViewersSheetState();
}

class _LiveStreamViewersSheetState extends ConsumerState<LiveStreamViewersSheet> {
  List<LiveViewer>? _viewers;
  int? _count;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await LiveApi.viewers(widget.roomId);
      final viewers = [...list.viewers]
        ..sort((a, b) {
          final ta = a.joinedAt, tb = b.joinedAt;
          if (ta == null || tb == null) return 0;
          return ta.compareTo(tb); // joined earliest = watching longest
        });
      if (!mounted) return;
      setState(() {
        _viewers = viewers;
        _count = list.viewerCount;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is LiveApiException ? e.message : 'Could not load viewers');
    }
  }

  static String _watching(DateTime? joinedAt) {
    if (joinedAt == null) return 'Watching now';
    final d = DateTime.now().toUtc().difference(joinedAt.toUtc());
    if (d.inMinutes < 1) return 'Just joined';
    if (d.inHours < 1) return 'Watching for ${d.inMinutes}m';
    return 'Watching for ${d.inHours}h ${d.inMinutes % 60}m';
  }

  @override
  Widget build(BuildContext context) {
    final sheetHeight = MediaQuery.sizeOf(context).height * 0.78;
    final title = _count != null ? '$_count' : widget.totalViewersCount;

    return Container(
      height: sheetHeight,
      decoration: const BoxDecoration(
        color: Color(0xFF0F0E18),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(top: BorderSide(color: Color(0x3300E5FF), width: 1.2)),
        boxShadow: [BoxShadow(color: Colors.black87, blurRadius: 30, offset: Offset(0, -6))],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const SizedBox(width: 32),
                  Text(
                    'Viewers ($title)',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                      child: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    final viewers = _viewers;
    if (viewers == null) {
      if (_error != null) return _message(_error!, retry: true);
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF00E5FF), strokeWidth: 2.5),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      color: const Color(0xFF00E5FF),
      child: viewers.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [SizedBox(height: 160, child: _message('No one else is watching yet'))],
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              itemCount: viewers.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (_, index) => _buildViewerItem(viewers[index], index + 1),
            ),
    );
  }

  Widget _message(String text, {bool retry = false}) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, style: const TextStyle(color: Colors.white54, fontSize: 13.5)),
            if (retry)
              TextButton(
                onPressed: () {
                  setState(() => _error = null);
                  _load();
                },
                child: const Text('Try again', style: TextStyle(color: Color(0xFF00E5FF))),
              ),
          ],
        ),
      );

  Widget _buildViewerItem(LiveViewer viewer, int rank) {
    final name = viewer.username.isNotEmpty ? viewer.username : viewer.name;
    final myId = ref.watch(authControllerProvider.select((s) => s.currentUser?.id));
    final isMe = myId != null && myId == viewer.userId;

    final Color badgeColor;
    if (rank == 1) {
      badgeColor = const Color(0xFFFFD700);
    } else if (rank == 2) {
      badgeColor = const Color(0xFFE0E0E0);
    } else if (rank == 3) {
      badgeColor = const Color(0xFFCD7F32);
    } else {
      badgeColor = Colors.white24;
    }

    return GestureDetector(
      onTap: () {
        Navigator.of(context).pop();
        UserProfileBottomSheet.show(
          context,
          userName: name,
          avatarUrl: viewer.avatarUrl,
          userId: viewer.userId,
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: rank <= 3 ? badgeColor.withValues(alpha: 0.3) : Colors.white.withValues(alpha: 0.05),
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(shape: BoxShape.circle, color: rank <= 3 ? badgeColor : Colors.white10),
              child: Center(
                child: Text(
                  '$rank',
                  style: TextStyle(
                    color: rank <= 3 ? Colors.black : Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: rank <= 3 ? badgeColor : const Color(0xFF00E5FF), width: 1.5),
              ),
              child: CustomAvatar(radius: 20, imageUrl: viewer.avatarUrl, fallbackText: name),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          isMe ? '$name (you)' : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (viewer.isVerified) ...[
                        const SizedBox(width: 4),
                        const Icon(Icons.verified_rounded, color: Color(0xFF2196F3), size: 14),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _watching(viewer.joinedAt),
                    style: const TextStyle(color: Colors.white54, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            if (!isMe) ...[
              const SizedBox(width: 8),
              _followButton(viewer, name),
            ],
          ],
        ),
      ),
    );
  }

  Widget _followButton(LiveViewer viewer, String name) {
    final rel = ref.watch(followControllerProvider)[viewer.userId] ??
        ref.read(followControllerProvider.notifier).getRelationship(
              viewer.userId,
              defaultName: name,
              defaultAvatar: viewer.avatarUrl,
            );
    final following = rel.isFollowingOrMutual;
    final requested = rel.isRequested;
    final filled = !following && !requested;

    void notify(String msg) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor: const Color(0xFF192233),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ));
    }

    return GestureDetector(
      onTap: () {
        final follow = ref.read(followControllerProvider.notifier);
        if (following) {
          follow.unfollow(viewer.userId, onStatusNotify: notify);
        } else if (requested) {
          follow.cancelFollowRequest(viewer.userId, onStatusNotify: notify);
        } else {
          follow.sendFollowRequest(
            viewer.userId,
            targetName: name,
            targetAvatar: viewer.avatarUrl,
            onStatusNotify: notify,
          );
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        decoration: BoxDecoration(
          gradient: filled ? const LinearGradient(colors: [Color(0xFFFF2D78), Color(0xFFE91E63)]) : null,
          color: filled ? null : const Color(0xFF1E2846),
          borderRadius: BorderRadius.circular(18),
          border: filled ? null : Border.all(color: const Color(0xFF2979FF), width: 1),
        ),
        child: Text(
          following ? 'Following' : (requested ? 'Requested' : 'Follow'),
          style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}
