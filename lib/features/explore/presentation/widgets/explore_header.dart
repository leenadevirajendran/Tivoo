import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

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
        ],
      ),
    );
  }
}
