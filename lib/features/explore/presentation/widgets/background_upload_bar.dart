import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../controllers/background_upload_controller.dart';

/// Small bar at the top of the app while a post uploads in the background.
class BackgroundUploadBar extends ConsumerWidget {
  const BackgroundUploadBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final upload = ref.watch(backgroundUploadProvider);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      transitionBuilder: (child, animation) => SizeTransition(sizeFactor: animation, child: child),
      child: upload == null ? const SizedBox.shrink() : _Bar(upload: upload),
    );
  }
}

class _Bar extends ConsumerWidget {
  const _Bar({required this.upload});

  final BackgroundUpload upload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(backgroundUploadProvider.notifier);
    final failed = upload.phase == UploadPhase.failed;
    final done = upload.phase == UploadPhase.done;
    final percent = (upload.progress * 100).round();
    final accent = failed
        ? const Color(0xFFFF5A5F)
        : done
            ? const Color(0xFF00E676)
            : const Color(0xFFFFD600);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Material(
        color: const Color(0xF2141328),
        borderRadius: BorderRadius.circular(16),
        elevation: 6,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accent.withValues(alpha: 0.5)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 34,
                      height: 46,
                      child: upload.thumbnail != null
                          ? Image.file(upload.thumbnail!, fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black26))
                          : const ColoredBox(
                              color: Color(0xFF2C1654),
                              child: Icon(Icons.movie_creation_rounded, color: Colors.white54, size: 18),
                            ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          done
                              ? 'Posted ✓'
                              : failed
                                  ? "Couldn't post"
                                  : 'Posting… $percent%',
                          style: TextStyle(color: accent, fontSize: 13.5, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          failed ? (upload.error ?? 'Check your internet and try again.') : upload.status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  if (failed) ...[
                    TextButton(
                      onPressed: () async {
                        await controller.saveFailedAsDraft();
                        if (context.mounted) {
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            const SnackBar(content: Text('Saved to Drafts on this phone.')),
                          );
                        }
                      },
                      child: const Text('Save draft', style: TextStyle(color: Colors.white70, fontSize: 12)),
                    ),
                    TextButton(
                      onPressed: controller.retry,
                      child: const Text('Retry',
                          style: TextStyle(color: Color(0xFFFFD600), fontSize: 12.5, fontWeight: FontWeight.w800)),
                    ),
                  ] else if (done)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 18),
                      onPressed: controller.dismiss,
                    ),
                ],
              ),
              if (!done && !failed) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: upload.progress,
                    minHeight: 4,
                    backgroundColor: Colors.white12,
                    valueColor: AlwaysStoppedAnimation(accent),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
