import 'package:flutter/material.dart';

import '../../../../core/theme/luxe_theme.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../../data/live_api.dart';
import '../../domain/models/live_comment.dart';
import '../../domain/models/live_room_models.dart';

const _sheetColor = Color(0xFF120E2E);

Widget _handle() => Center(
      child: Container(
        width: 38,
        height: 4,
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
      ),
    );

Future<T?> _showSheet<T>(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: _sheetColor,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => Material(
      color: Colors.transparent,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.paddingOf(ctx).bottom + 12),
        child: builder(ctx),
      ),
    ),
  );
}

Future<bool> _confirmRemove(BuildContext context, String name) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: _sheetColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text('Remove $name?', style: const TextStyle(color: Colors.white, fontSize: 18)),
      content: const Text(
        "They'll leave your live and can't come back or comment in it. They won't be told who removed them.",
        style: TextStyle(color: Colors.white70, fontSize: 14, height: 1.4),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel', style: TextStyle(color: Colors.white60)),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Remove', style: TextStyle(color: Color(0xFFFF5A5F), fontWeight: FontWeight.w700)),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Host long-presses a comment: pin or unpin it, or remove the person from the live.
class HostCommentActions {
  static Future<void> show(
    BuildContext context, {
    required LiveComment comment,
    required bool isPinned,
    required Future<void> Function(LiveComment? comment) onPin,
    required Future<bool> Function(String userId) onRemove,
    String? hostId,
  }) async {
    final senderId = comment.senderId;
    final canRemove = senderId != null && senderId.isNotEmpty && senderId != hostId;
    final canPin = comment.type == LiveCommentType.chat && comment.id.isNotEmpty && !comment.id.startsWith('gift_');
    await _showSheet<void>(context, (ctx) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _handle(),
          Text(
            '${comment.userName}: ${comment.message}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.35),
          ),
          const SizedBox(height: 10),
          if (canPin)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(isPinned ? Icons.push_pin_outlined : Icons.push_pin_rounded, color: LuxeColors.gold),
              title: Text(
                isPinned ? 'Unpin comment' : 'Pin comment',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                isPinned ? 'Remove it from the top of your live' : 'Everyone sees it at the top of your live',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                onPin(isPinned ? null : comment);
              },
            ),
          if (canRemove)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.person_remove_alt_1_rounded, color: Color(0xFFFF5A5F)),
              title: Text(
                'Remove ${comment.userName}',
                style: const TextStyle(color: Color(0xFFFF5A5F), fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                "They can't rejoin or comment in this live",
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
              onTap: () async {
                Navigator.of(ctx).pop();
                if (await _confirmRemove(context, comment.userName)) {
                  await onRemove(senderId);
                }
              },
            ),
        ],
      );
    });
  }
}

/// The pinned comment shown above the comments. The host can tap × to unpin.
class LivePinnedBanner extends StatelessWidget {
  const LivePinnedBanner({super.key, required this.comment, this.onUnpin});

  final LiveComment comment;
  final VoidCallback? onUnpin;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 340),
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      decoration: BoxDecoration(
        color: const Color(0xCC120E2E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: LuxeColors.gold.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.push_pin_rounded, color: LuxeColors.gold, size: 16),
          const SizedBox(width: 8),
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${comment.userName}  ',
                    style: const TextStyle(color: LuxeColors.goldLight, fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: comment.message),
                ],
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.3),
            ),
          ),
          if (onUnpin != null)
            IconButton(
              tooltip: 'Unpin',
              visualDensity: VisualDensity.compact,
              onPressed: onUnpin,
              icon: const Icon(Icons.close_rounded, color: Colors.white60, size: 18),
            ),
        ],
      ),
    );
  }
}

/// Host's live settings: commenting switch and the viewer list.
class HostLiveSettingsSheet {
  static Future<void> show(
    BuildContext context, {
    required String roomId,
    required bool allowChat,
    required Future<bool> Function(bool enabled) onCommentsChanged,
    required Future<bool> Function(String userId) onRemoveViewer,
  }) {
    var commentsOn = allowChat;
    return _showSheet<void>(context, (ctx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _handle(),
            const Text(
              'Live settings',
              style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: LuxeColors.gold,
              value: commentsOn,
              title: const Text('Commenting', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              subtitle: Text(
                commentsOn ? 'Viewers can comment' : 'Comments are off for everyone',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
              onChanged: (value) async {
                setSheetState(() => commentsOn = value);
                final ok = await onCommentsChanged(value);
                if (!ok && ctx.mounted) setSheetState(() => commentsOn = !value);
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.groups_rounded, color: Colors.white),
              title: const Text('Viewers', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              subtitle: const Text('See who is watching and remove people',
                  style: TextStyle(color: Colors.white54, fontSize: 12)),
              trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white38),
              onTap: () {
                Navigator.of(ctx).pop();
                LiveViewersSheet.show(context, roomId: roomId, onRemove: onRemoveViewer);
              },
            ),
          ],
        ),
      );
    });
  }
}

/// Who is watching right now. The host sees a Remove button next to each person.
class LiveViewersSheet extends StatefulWidget {
  const LiveViewersSheet({super.key, required this.roomId, this.onRemove});

  final String roomId;
  final Future<bool> Function(String userId)? onRemove;

  static Future<void> show(
    BuildContext context, {
    required String roomId,
    Future<bool> Function(String userId)? onRemove,
  }) {
    return _showSheet<void>(context, (ctx) => LiveViewersSheet(roomId: roomId, onRemove: onRemove));
  }

  @override
  State<LiveViewersSheet> createState() => _LiveViewersSheetState();
}

class _LiveViewersSheetState extends State<LiveViewersSheet> {
  LiveViewerList? _list;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await LiveApi.viewers(widget.roomId);
      if (mounted) {
        setState(() {
          _list = list;
          _error = null;
        });
      }
    } on LiveApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _remove(LiveViewer viewer) async {
    final onRemove = widget.onRemove;
    if (onRemove == null) return;
    final name = viewer.username.isNotEmpty ? viewer.username : viewer.name;
    if (!await _confirmRemove(context, name)) return;
    if (await onRemove(viewer.userId)) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.6;
    final list = _list;
    return SizedBox(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _handle(),
          Text(
            list == null ? 'Viewers' : 'Viewers · ${list.viewers.length}',
            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: _error != null
                ? Center(child: Text(_error!, style: const TextStyle(color: Colors.white60)))
                : list == null
                    ? const Center(child: CircularProgressIndicator(color: LuxeColors.gold))
                    : list.viewers.isEmpty
                        ? const Center(
                            child: Text('No one is watching yet', style: TextStyle(color: Colors.white60)),
                          )
                        : RefreshIndicator(
                            color: LuxeColors.gold,
                            onRefresh: _load,
                            child: ListView.builder(
                              itemCount: list.viewers.length,
                              itemBuilder: (context, index) {
                                final viewer = list.viewers[index];
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: CustomAvatar(
                                    radius: 20,
                                    imageUrl: viewer.avatarUrl,
                                    fallbackText: viewer.name,
                                  ),
                                  title: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          viewer.username.isNotEmpty ? viewer.username : viewer.name,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      if (viewer.isVerified) ...[
                                        const SizedBox(width: 4),
                                        const Icon(Icons.verified_rounded, color: Color(0xFF3D9BFF), size: 15),
                                      ],
                                    ],
                                  ),
                                  subtitle: Text(
                                    viewer.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                                  ),
                                  trailing: widget.onRemove == null
                                      ? null
                                      : TextButton(
                                          onPressed: () => _remove(viewer),
                                          child: const Text('Remove', style: TextStyle(color: Color(0xFFFF5A5F))),
                                        ),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}

/// Shown to the host after they end the live.
class LiveSummarySheet extends StatefulWidget {
  const LiveSummarySheet({super.key, required this.roomId});

  final String roomId;

  /// True when the host tapped "My saved lives" (the caller opens it after closing the live).
  static Future<bool?> show(BuildContext context, {required String roomId}) {
    return _showSheet<bool>(context, (ctx) => LiveSummarySheet(roomId: roomId));
  }

  @override
  State<LiveSummarySheet> createState() => _LiveSummarySheetState();
}

class _LiveSummarySheetState extends State<LiveSummarySheet> {
  LiveSummary? _summary;
  String? _error;

  @override
  void initState() {
    super.initState();
    LiveApi.summary(widget.roomId).then(
      (s) => mounted ? setState(() => _summary = s) : null,
      onError: (Object e) => mounted ? setState(() => _error = e.toString()) : null,
    );
  }

  String _duration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes % 60;
    final s = d.inSeconds % 60;
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _handle(),
        const Icon(Icons.check_circle_rounded, color: LuxeColors.gold, size: 40),
        const SizedBox(height: 8),
        const Text(
          'Your live has ended',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 16),
        if (_error != null)
          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60))
        else if (summary == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator(color: LuxeColors.gold)),
          )
        else
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.15,
            children: [
              _Stat('Duration', _duration(summary.duration)),
              _Stat('Viewers', '${summary.totalViewers}'),
              _Stat('Peak', '${summary.peakViewers}'),
              _Stat('Likes', '${summary.likesCount}'),
              _Stat('Comments', '${summary.commentsCount}'),
              _Stat('New followers', '${summary.newFollowers}'),
            ],
          ),
        if (summary != null && summary.recordingStatus.isNotEmpty) ...[
          const SizedBox(height: 12),
          _RecordingRow(status: summary.recordingStatus),
        ],
        const SizedBox(height: 18),
        SizedBox(
          height: 48,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: LuxeColors.gold,
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ),
      ],
    );
  }
}

/// "Save this live" result on the summary, with a way to the saved lives.
class _RecordingRow extends StatelessWidget {
  const _RecordingRow({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final failed = status == 'failed';
    final text = failed
        ? "Your live couldn't be saved."
        : (status == 'ready' ? 'Your live is saved.' : 'Saving your live… it will be ready in a minute.');
    return Container(
      key: const Key('summary_recording'),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(failed ? Icons.error_outline_rounded : Icons.video_library_rounded,
              color: failed ? const Color(0xFFFF7A7A) : LuxeColors.gold, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 13))),
          if (!failed)
            TextButton(
              key: const Key('summary_open_saved_lives'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('My saved lives', style: TextStyle(color: LuxeColors.gold, fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FittedBox(
            child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white54, fontSize: 11.5),
          ),
        ],
      ),
    );
  }
}
