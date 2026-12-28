import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../messages/presentation/controllers/messages_controller.dart';
import '../../../messages/presentation/screens/messages_inbox_screen.dart';

import '../../../../core/theme/app_colors.dart';

/// Floating title on the Reels screen. Pull down on the first reel to refresh; uploading lives
/// in the centre + button of the bottom bar.
class ExploreHeader extends StatelessWidget {
  final VoidCallback? onBack;

  const ExploreHeader({super.key, this.onBack});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final titleSize = (width * 0.062).clamp(20.0, 26.0);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Row(
        children: [
          if (onBack != null) ...[
            Semantics(
              button: true,
              label: 'Back',
              child: InkWell(
                onTap: onBack,
                customBorder: const CircleBorder(),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: 0.35),
                    border: Border.all(color: AppColors.primaryYellow.withValues(alpha: 0.35)),
                  ),
                  child: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 18),
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Text(
            'Reels',
            style: GoogleFonts.outfit(
              color: Colors.white,
              fontSize: titleSize,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              shadows: const [Shadow(color: Color(0x99000000), blurRadius: 10)],
            ),
          ),
          const SizedBox(width: 6),
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.only(top: 8),
            decoration: const BoxDecoration(shape: BoxShape.circle, gradient: AppColors.vipGoldGradient),
          ),
          const Spacer(),
          const MessagesButton(),
        ],
      ),
    );
  }
}

/// Paper-plane button with the number of unread chats, like Instagram's.
class MessagesButton extends ConsumerWidget {
  const MessagesButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadChatsCountProvider);
    return Semantics(
      button: true,
      label: unread > 0 ? 'Messages, $unread unread' : 'Messages',
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const MessagesInboxScreen()),
        ),
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: 0.35),
                    border: Border.all(color: AppColors.primaryYellow.withValues(alpha: 0.35)),
                  ),
                  child: Transform.rotate(
                    angle: -0.4,
                    child: const Icon(Icons.forum_outlined, color: Colors.white, size: 21),
                  ),
                ),
              ),
              if (unread > 0)
                Positioned(
                  right: -2,
                  top: -2,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 19, minHeight: 19),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF2D55),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.black, width: 1.5),
                    ),
                    child: Text(
                      unread > 9 ? '9+' : '$unread',
                      style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
