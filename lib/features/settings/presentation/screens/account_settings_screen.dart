import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/glow_icon_button.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../profile/presentation/controllers/profile_controller.dart';
import '../widgets/settings_tile.dart';

class AccountSettingsScreen extends ConsumerWidget {
  const AccountSettingsScreen({super.key});

  /// Runs a deactivate/delete request and leaves for the login screen only if it worked.
  Future<void> _finishAccountAction(
    BuildContext dialogContext,
    Future<String?> Function() action,
    String successMessage,
  ) async {
    final navigator = Navigator.of(dialogContext, rootNavigator: true);
    final messenger = ScaffoldMessenger.of(dialogContext);
    final error = await action();
    if (error != null) {
      if (dialogContext.mounted) navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
    messenger.showSnackBar(SnackBar(content: Text(successMessage)));
  }

  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July', //
    'August', 'September', 'October', 'November', 'December',
  ];

  void _showDeactivateDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.cardBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Deactivate Account?',
          style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700),
        ),
        content: const Text(
          'Your profile, streams, and posts will be hidden from everyone. You can easily reactivate your account anytime by logging back in.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: AppColors.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orangeAccent,
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => _finishAccountAction(
              ctx,
              ref.read(authControllerProvider.notifier).deactivateAccount,
              'Account deactivated. Log in anytime to restore.',
            ),
            child: const Text('Deactivate', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  void _showDeleteDialog(BuildContext context, WidgetRef ref) {
    final passwordController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.cardBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: const [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFFF453A)),
            SizedBox(width: 8),
            Text(
              'Delete Account',
              style: TextStyle(color: Color(0xFFFF453A), fontWeight: FontWeight.w700),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This action is permanent and cannot be undone. Your videos, comments, messages and followers will be erased, and any coins or diamonds left in your wallet will be lost.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5, height: 1.4),
            ),
            const SizedBox(height: 16),
            const Text(
              'Enter password to confirm deletion:',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: passwordController,
              obscureText: true,
              style: const TextStyle(color: AppColors.textPrimary),
              decoration: InputDecoration(
                hintText: 'Enter your password',
                hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 13),
                filled: true,
                fillColor: AppColors.surfaceColor,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: AppColors.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF453A),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              if (passwordController.text.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Please enter your password to confirm')),
                );
                return;
              }
              _finishAccountAction(
                ctx,
                () => ref
                    .read(authControllerProvider.notifier)
                    .deleteAccount(passwordController.text),
                'Account permanently deleted.',
              );
            },
            child: const Text('Delete Permanently', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileControllerProvider).profile;
    final joined = profile.createdAt;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: GlowIconButton(
          icon: Icons.arrow_back_ios_new_rounded,
          size: 38,
          backgroundColor: AppColors.cardBackground,
          iconColor: AppColors.textPrimary,
          onTap: () => Navigator.pop(context),
        ),
        title: const Text(
          'Account Management',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Column(
          children: [
            // Account Info Card
            SettingsSectionCard(
              title: 'Account Information',
              children: [
                SettingsTile(
                  icon: Icons.badge_outlined,
                  title: 'User ID',
                  trailingText: profile.id,
                  onTap: () {},
                ),
                SettingsTile(
                  icon: Icons.alternate_email_rounded,
                  title: 'Username',
                  trailingText: profile.username,
                  onTap: () {},
                ),
                SettingsTile(
                  icon: Icons.verified_user_outlined,
                  title: 'Verification Status',
                  trailingText: profile.isVerified ? 'Verified Creator' : 'Standard',
                  onTap: () {},
                ),
                SettingsTile(
                  icon: Icons.calendar_today_outlined,
                  title: 'Joined Date',
                  trailingText: joined == null ? '—' : '${_months[joined.month - 1]} ${joined.year}',
                  showDivider: false,
                  onTap: () {},
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Danger Zone
            SettingsSectionCard(
              title: 'Account Actions',
              children: [
                SettingsTile(
                  icon: Icons.pause_circle_outline_rounded,
                  iconColor: Colors.orangeAccent,
                  title: 'Deactivate Account',
                  subtitle: 'Temporarily hide your profile and all content.',
                  onTap: () => _showDeactivateDialog(context, ref),
                ),
                SettingsTile(
                  icon: Icons.delete_forever_rounded,
                  isDestructive: true,
                  title: 'Permanently Delete Account',
                  subtitle: 'Erase all your data, followers, coins, and content.',
                  showDivider: false,
                  onTap: () => _showDeleteDialog(context, ref),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
