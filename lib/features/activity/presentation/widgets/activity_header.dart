import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';

class ActivityHeader extends StatelessWidget {
  final VoidCallback? onNotificationTap;

  /// Shown as "Clear all" on the right when there is something to clear.
  final VoidCallback? onClearAll;

  const ActivityHeader({super.key, this.onNotificationTap, this.onClearAll});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canPop = Navigator.canPop(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (canPop) ...[
            GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                width: 36,
                height: 36,
                margin: const EdgeInsets.only(right: 12),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.08),
                  border: Border.all(color: Colors.white12),
                ),
                child: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: Colors.white,
                  size: 16,
                ),
              ),
            ),
          ],
          // Title & Subtitle in Expanded to prevent text overflow
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Notifications',
                  style: AppTextStyles.heroHeading.copyWith(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: isDark ? Colors.white : const Color(0xFF161622),
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Stay updated with your activities & requests',
                  style: AppTextStyles.heroSubtitle.copyWith(
                    fontSize: 13.5,
                    color: isDark
                        ? AppColors.textSecondary
                        : const Color(0xFF6B6B78),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (onClearAll != null)
            TextButton(
              key: const Key('clear_all_notifications'),
              onPressed: onClearAll,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFFFD600),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: const Text('Clear all', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            ),
        ],
      ),
    );
  }
}
