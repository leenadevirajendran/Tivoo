import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/api_config.dart';
import '../../../core/theme/luxe_theme.dart';
import '../../../core/widgets/tivoo_toast.dart';
import '../../explore/data/reel_downloader.dart';
import '../../explore/presentation/controllers/posts_controller.dart';
import '../data/live_recordings_api.dart';

/// Called with the new reel's id after a saved live is posted, so it shows on the profile right away.
final liveReelPostedProvider = Provider<Future<void> Function(String videoId)>(
  (ref) => (videoId) => ref.read(postsControllerProvider.notifier).addMyPost(videoId),
);

/// "My saved lives": recordings of the host's lives. Download, post as a reel, or delete.
class MyLivesScreen extends ConsumerWidget {
  const MyLivesScreen({super.key});

  static Future<void> push(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MyLivesScreen()));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(liveRecordingsProvider);
    return Scaffold(
      backgroundColor: LuxeColors.bg,
      appBar: AppBar(
        backgroundColor: LuxeColors.bg,
        foregroundColor: Colors.white,
        title: const Text('My saved lives', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: RefreshIndicator(
        color: LuxeColors.gold,
        onRefresh: () => ref.refresh(liveRecordingsProvider.future),
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator(color: LuxeColors.gold)),
          error: (e, _) => _Message(icon: Icons.cloud_off_rounded, text: e.toString()),
          data: (list) {
            if (list.recordings.isEmpty) {
              return _Message(
                icon: Icons.video_library_outlined,
                text: list.enabled
                    ? 'No saved lives yet.\nTurn on "Save" before you go live and your live is kept here '
                        'for ${list.keepDays} days.'
                    : 'Saving lives is not available yet.',
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: list.recordings.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Text(
                    'Only you can see these. They are deleted after ${list.keepDays} days unless you post them.',
                    style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                  );
                }
                return _RecordingCard(recording: list.recordings[i - 1]);
              },
            );
          },
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 120),
          Icon(icon, color: Colors.white38, size: 56),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, height: 1.4)),
          ),
        ],
      );
}

String formatLength(double seconds) {
  final total = seconds.round();
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  if (h > 0) return '${h}h ${m}m';
  if (m > 0) return '${m}m ${s.toString().padLeft(2, '0')}s';
  return '${s}s';
}

String _daysLeft(DateTime? expires) {
  if (expires == null) return '';
  final days = expires.difference(DateTime.now()).inHours / 24;
  if (days < 1) return 'Deleted today';
  return 'Deleted in ${days.ceil()} days';
}

class _RecordingCard extends ConsumerStatefulWidget {
  const _RecordingCard({required this.recording});
  final LiveRecording recording;

  @override
  ConsumerState<_RecordingCard> createState() => _RecordingCardState();
}

class _RecordingCardState extends ConsumerState<_RecordingCard> {
  bool _busy = false;

  LiveRecording get r => widget.recording;

  Future<void> _download() async {
    final messenger = ScaffoldMessenger.of(context);
    final progress = ValueNotifier<double?>(null);
    setState(() => _busy = true);
    messenger.showSnackBar(SnackBar(
      duration: const Duration(minutes: 30),
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF1B1638),
      content: Row(children: [
        SizedBox(
          width: 16,
          height: 16,
          child: ValueListenableBuilder<double?>(
            valueListenable: progress,
            builder: (_, p, _) => CircularProgressIndicator(strokeWidth: 2, value: p, color: LuxeColors.gold),
          ),
        ),
        const SizedBox(width: 10),
        const Expanded(child: Text('Downloading your live...')),
      ]),
    ));
    String? error;
    try {
      final url = await ref.read(liveRecordingsApiProvider).downloadLink(r.id);
      await ReelDownloader.saveToGallery(url, videoId: 'live_${r.id}', onProgress: (p) => progress.value = p);
    } on ReelDownloadException catch (e) {
      error = e.message;
    } catch (e) {
      error = e.toString();
    }
    progress.dispose();
    if (mounted) setState(() => _busy = false);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(error ?? 'Saved to your gallery (Tivoo album).'),
      ));
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1B1638),
        title: const Text('Delete this live?', style: TextStyle(color: Colors.white)),
        content: const Text('The saved video is deleted for good.', style: TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            key: const Key('recording_delete_confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Color(0xFFFF5252))),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(liveRecordingsApiProvider).delete(r.id);
      if (mounted) TivooToast.show(context, title: 'Live deleted', icon: Icons.delete_outline_rounded);
    } catch (e) {
      if (mounted) TivooToast.show(context, title: 'Could not delete', message: e.toString(), icon: Icons.error_outline);
    }
    if (mounted) setState(() => _busy = false);
    ref.invalidate(liveRecordingsProvider);
  }

  Future<void> _post() async {
    final posted = await PostRecordingSheet.show(context, recording: r);
    if (posted == true) ref.invalidate(liveRecordingsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final thumb = ApiConfig.resolveMediaUrl(r.thumbnailUrl);
    final date = r.endedAt ?? r.createdAt;
    final sub = [
      if (date != null) MaterialLocalizations.of(context).formatMediumDate(date.toLocal()),
      if (r.isReady) formatLength(r.durationSeconds),
      if (r.isReady) _daysLeft(r.expiresAt),
    ].join(' · ');
    return Container(
      key: Key('recording_${r.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 64,
                  height: 86,
                  child: thumb.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: thumb,
                          // The link changes on every load; cache by recording.
                          cacheKey: 'live_rec_thumb_${r.id}',
                          fit: BoxFit.cover,
                          errorWidget: (_, _, _) => const ColoredBox(color: Colors.white10),
                        )
                      : ColoredBox(
                          color: Colors.white10,
                          child: Icon(
                            r.isSaving ? Icons.hourglass_top_rounded : Icons.videocam_off_rounded,
                            color: Colors.white38,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.title.isNotEmpty ? r.title : 'My live',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                    const SizedBox(height: 4),
                    Text(sub, style: const TextStyle(color: Colors.white60, fontSize: 12)),
                    const SizedBox(height: 6),
                    if (r.isSaving)
                      const Text('Saving your live… pull down to refresh.',
                          style: TextStyle(color: LuxeColors.gold, fontSize: 12.5))
                    else if (!r.isReady)
                      Text(
                        "Couldn't save this live.${r.error.isNotEmpty ? ' (${r.error})' : ''}",
                        style: const TextStyle(color: Color(0xFFFF7A7A), fontSize: 12.5),
                      )
                    else if (!r.canPostAsReel)
                      Text(
                        'Longer than ${r.maxReelSeconds ~/ 60} minutes: download only.',
                        style: const TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (!r.isSaving) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (r.isReady && r.canPostAsReel)
                  _Action(key: const Key('recording_post'), icon: Icons.movie_creation_outlined, label: 'Post as reel',
                      onTap: _busy ? null : _post, primary: true),
                if (r.isReady)
                  _Action(key: const Key('recording_download'), icon: Icons.download_rounded, label: 'Download',
                      onTap: _busy ? null : _download),
                _Action(key: const Key('recording_delete'), icon: Icons.delete_outline_rounded, label: 'Delete',
                    onTap: _busy ? null : _delete, danger: true),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({super.key, required this.icon, required this.label, this.onTap, this.primary = false, this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? const Color(0xFFFF7A7A) : (primary ? Colors.black : Colors.white);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: primary ? LuxeColors.gold : Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12.5)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Caption and audience, then posts the saved live as a reel.
class PostRecordingSheet extends ConsumerStatefulWidget {
  const PostRecordingSheet({super.key, required this.recording});
  final LiveRecording recording;

  static Future<bool?> show(BuildContext context, {required LiveRecording recording}) => showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: const Color(0xFF14102E),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => PostRecordingSheet(recording: recording),
      );

  @override
  ConsumerState<PostRecordingSheet> createState() => _PostRecordingSheetState();
}

class _PostRecordingSheetState extends ConsumerState<PostRecordingSheet> {
  late final TextEditingController _caption = TextEditingController(text: widget.recording.title);
  String _audience = 'Public';
  bool _posting = false;
  String? _error;

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _posting = true;
      _error = null;
    });
    try {
      final videoId = await ref
          .read(liveRecordingsApiProvider)
          .postAsReel(widget.recording.id, caption: _caption.text.trim(), audience: _audience);
      // Show the new reel on the profile now; if this fails it still appears after a refresh.
      try {
        await ref.read(liveReelPostedProvider)(videoId);
      } catch (_) {}
      if (!mounted) return;
      Navigator.of(context).pop(true);
      TivooToast.show(context, title: 'Posted as a reel', message: 'It shows on your profile once it is processed.');
    } catch (e) {
      if (mounted) {
        setState(() {
          _posting = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const audiences = {'Public': 'Everyone', 'Followers Only': 'Followers', 'Only Me': 'Only me'};
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Post your live as a reel',
              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('${formatLength(widget.recording.durationSeconds)} · the saved copy is removed after posting',
              style: const TextStyle(color: Colors.white60, fontSize: 12.5)),
          const SizedBox(height: 14),
          TextField(
            key: const Key('recording_caption'),
            controller: _caption,
            maxLength: 2200,
            maxLines: 3,
            minLines: 1,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Write a caption…',
              hintStyle: const TextStyle(color: Colors.white38),
              counterText: '',
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.07),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final e in audiences.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: _audience == e.key,
                  onSelected: (_) => setState(() => _audience = e.key),
                  selectedColor: LuxeColors.gold,
                  labelStyle: TextStyle(color: _audience == e.key ? Colors.black : Colors.white),
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Color(0xFFFF7A7A))),
          ],
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: FilledButton(
              key: const Key('recording_post_submit'),
              style: FilledButton.styleFrom(
                backgroundColor: LuxeColors.gold,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              ),
              onPressed: _posting ? null : _submit,
              child: _posting
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Post', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }
}
