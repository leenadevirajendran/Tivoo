import 'package:tivoo/core/services/share_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/tivoo_share_sheet.dart';
import '../../../../core/widgets/tivoo_toast.dart';
import '../../../messages/presentation/controllers/messages_controller.dart';
import '../../domain/models/video_post.dart';

/// Shared reel actions: share (sends the reel itself in messages), the ⋯ options sheet and the
/// delete confirmation. Used by the profile reel viewer.

TextStyle reelFont(
  double size,
  FontWeight weight, {
  Color color = Colors.white,
  double? height,
  bool shadow = false,
}) =>
    GoogleFonts.plusJakartaSans(
      color: color,
      fontSize: size,
      fontWeight: weight,
      height: height,
      shadows: shadow ? const [Shadow(color: Color(0x99000000), blurRadius: 8)] : null,
    );

String reelShareUrl(String videoId) => ShareLinks.reel(videoId);

/// Opens the share sheet. "Send" delivers the reel as a message that opens inside Tivoo.
void showReelShareSheet(
  BuildContext context,
  WidgetRef ref, {
  required String videoId,
  required String authorName,
  required bool allowShare,
  required bool allowDownloads,
  required bool isMine,
  String? videoUrl,
}) {
  if (!allowShare && !isMine) {
    TivooToast.show(context, title: 'Sharing is turned off', message: 'The creator turned off sharing for this reel.');
    return;
  }
  final url = reelShareUrl(videoId);
  final messages = ref.read(messagesControllerProvider.notifier);
  TivooShareSheet.show(
    context,
    title: 'Share reel',
    subtitle: authorName,
    shareUrl: url,
    shareText: 'Watch $authorName\'s reel on Tivoo! $url',
    canDownload: true,
    allowDownload: allowDownloads,
    videoAuthor: authorName,
    downloadUrl: videoUrl,
    downloadId: videoId,
    onSendToUser: (userId) => messages.sendReel(peerId: userId, videoId: videoId),
  );
}

Future<void> copyReelLink(BuildContext context, VideoPost post) async {
  await Clipboard.setData(ClipboardData(text: reelShareUrl(post.id)));
  if (context.mounted) TivooToast.show(context, title: 'Link copied', icon: Icons.link_rounded);
}

class ReelOption {
  final String id;
  final IconData icon;
  final String label;
  final bool destructive;

  const ReelOption(this.id, this.icon, this.label, {this.destructive = false});
}

/// Bottom sheet behind the ⋯ button. Returns the chosen option's id, or null.
class ReelOptionsSheet extends StatelessWidget {
  final List<ReelOption> options;

  const ReelOptionsSheet({super.key, required this.options});

  static Future<String?> show(BuildContext context, List<ReelOption> options) {
    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => ReelOptionsSheet(options: options),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: Material(
        color: const Color(0xFF16161C),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                ),
                for (final option in options)
                  ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    leading: Icon(
                      option.icon,
                      color: option.destructive ? const Color(0xFFFF6B6B) : AppColors.primaryYellow,
                    ),
                    title: Text(
                      option.label,
                      style: reelFont(
                        15,
                        FontWeight.w600,
                        color: option.destructive ? const Color(0xFFFF6B6B) : Colors.white,
                      ),
                    ),
                    onTap: () => Navigator.of(context).pop(option.id),
                  ),
                const Divider(color: Colors.white12, height: 12),
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  title: Center(
                    child: Text('Cancel', style: reelFont(15, FontWeight.w600, color: const Color(0xFFB0B0B8))),
                  ),
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Delete this reel?" with Cancel / Delete. Returns true only when Delete was tapped.
Future<bool> confirmDeleteReel(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: const Color(0xFF16161C),
      insetPadding: const EdgeInsets.symmetric(horizontal: 36),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFFFF4D4F).withValues(alpha: 0.14),
              ),
              child: const Icon(Icons.delete_outline_rounded, color: Color(0xFFFF6B6B), size: 26),
            ),
            const SizedBox(height: 14),
            Text('Delete this reel?', style: reelFont(17, FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
              'It will be removed from Explore and your profile. This can\'t be undone.',
              textAlign: TextAlign.center,
              style: reelFont(13, FontWeight.w500, color: const Color(0xFFB0B0B8), height: 1.4),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white24),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text('Cancel', style: reelFont(14, FontWeight.w600)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFE5484D),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text('Delete', style: reelFont(14, FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  return ok == true;
}
