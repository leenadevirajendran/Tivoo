import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../../../../core/widgets/glow_icon_button.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../profile/presentation/controllers/profile_controller.dart';
import '../../../profile/presentation/widgets/profile_photo_sheet.dart';
import '../controllers/settings_controller.dart';
import '../widgets/settings_tile.dart';

import 'change_password_screen.dart';
import 'edit_profile_screen.dart';
import 'help_support_screen.dart';
import 'legal_policy_screen.dart';
import 'live_content_settings_screen.dart';
import 'notifications_settings_screen.dart';
import 'privacy_security_screen.dart';
import '../../../messages/domain/models/message_privacy_settings.dart';
import '../../../messages/presentation/controllers/messages_controller.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  void _showLogoutDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.cardBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Row(
          children: const [
            Icon(Icons.logout_rounded, color: Color(0xFFFF453A)),
            SizedBox(width: 10),
            Text(
              'Log Out of Tivoo?',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 18,
              ),
            ),
          ],
        ),
        content: const Text(
          'Are you sure you want to log out? You will need to enter your password to log back in.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: AppColors.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF453A),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            ),
            onPressed: () {
              ref.read(authControllerProvider.notifier).logout();
              Navigator.pop(ctx);
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const LoginScreen()),
                (route) => false,
              );
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Logged out successfully.')),
              );
            },
            child: const Text('Log Out', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  void _showChangeProfilePictureSheet(
    BuildContext context,
    WidgetRef ref,
    String currentAvatar,
  ) {
    final profile = ref.read(profileControllerProvider).profile;
    showProfilePhotoOptionsSheet(
      context,
      ref,
      avatarUrl: currentAvatar,
      displayName: profile.name.isNotEmpty ? profile.name : profile.username,
      username: profile.username,
    );
  }

  void _showDirectMessagePrivacySheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.cardBackground,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Consumer(
        builder: (context, ref, _) {
          final currentMode =
              ref.watch(messagesControllerProvider).privacySettings.mode;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: const [
                      Icon(Icons.chat_bubble_outline_rounded,
                          color: AppColors.primaryYellow, size: 22),
                      SizedBox(width: 10),
                      Text(
                        'Direct Messaging Privacy',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Choose who can send you direct private messages on Tivoo.',
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 18),
                  _buildPrivacyOptionTile(
                    context,
                    ref,
                    mode: MessagePrivacyMode.everyone,
                    title: 'Everyone (Open DMs) 🌐',
                    subtitle:
                        'Receive messages from anyone on Tivoo, even if you are not following each other.',
                    badge: 'POPULAR & OPEN',
                    isSelected: currentMode == MessagePrivacyMode.everyone,
                  ),
                  const SizedBox(height: 12),
                  _buildPrivacyOptionTile(
                    context,
                    ref,
                    mode: MessagePrivacyMode.followersOnly,
                    title: 'Followers Only (Protected) 🔒',
                    subtitle:
                        'Only accounts that follow you can send you direct messages. Keep your inbox safe.',
                    badge: 'SAFE & FOCUSED',
                    isSelected: currentMode == MessagePrivacyMode.followersOnly,
                  ),
                  const SizedBox(height: 14),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPrivacyOptionTile(
    BuildContext context,
    WidgetRef ref, {
    required MessagePrivacyMode mode,
    required String title,
    required String subtitle,
    required String badge,
    required bool isSelected,
  }) {
    return Material(
      color: isSelected
          ? AppColors.primaryYellow.withValues(alpha: 0.12)
          : Colors.white.withValues(alpha: 0.04),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          ref.read(messagesControllerProvider.notifier).setPrivacyMode(mode);
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(mode == MessagePrivacyMode.everyone
                  ? 'Private messages are now OPEN to everyone!'
                  : 'Private messages are now restricted to FOLLOWERS only!'),
              backgroundColor: const Color(0xFF192233),
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 2),
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected
                  ? AppColors.primaryYellow
                  : Colors.white.withValues(alpha: 0.08),
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isSelected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: isSelected ? AppColors.primaryYellow : Colors.white38,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: TextStyle(
                              color: isSelected ? Colors.white : Colors.white70,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? AppColors.primaryYellow
                                : Colors.white12,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badge,
                            style: TextStyle(
                              color: isSelected
                                  ? const Color(0xFF161200)
                                  : Colors.white70,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // This screen stays open under every settings page, so it reports failed saves for all of them.
    ref.listen(settingsControllerProvider.select((s) => s.saveError), (_, error) {
      if (error != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(error), behavior: SnackBarBehavior.floating));
      }
    });
    final profile = ref.watch(profileControllerProvider).profile;
    final messagePrivacy = ref.watch(messagesControllerProvider).privacySettings;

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
          'Settings & Privacy',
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
            // User Mini Header Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.cardBackground,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: AppColors.primaryYellow.withValues(alpha: 0.25),
                  width: 0.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primaryYellow.withValues(alpha: 0.08),
                    blurRadius: 18,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => _showChangeProfilePictureSheet(context, ref, profile.avatarUrl),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(2),
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: AppColors.storyRingGradient,
                          ),
                          child: CustomAvatar(
                            radius: 28,
                            imageUrl: profile.avatarUrl,
                            fallbackText: profile.name.isNotEmpty
                                ? profile.name
                                : profile.username,
                          ),
                        ),
                        Positioned(
                          right: -2,
                          bottom: -2,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: AppColors.primaryYellow,
                              shape: BoxShape.circle,
                              border: Border.all(color: AppColors.cardBackground, width: 2),
                            ),
                            child: const Icon(
                              Icons.camera_alt_rounded,
                              size: 11,
                              color: Colors.black,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              profile.name,
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (profile.isVerified) ...[
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.verified_rounded,
                                color: AppColors.primaryYellow,
                                size: 16,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          profile.username,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primaryYellow,
                      side: const BorderSide(color: AppColors.primaryYellow, width: 1),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    ),
                    onPressed: () {
                      _showChangeProfilePictureSheet(context, ref, profile.avatarUrl);
                    },
                    child: const Text('Edit', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // 1. Account & Security
            SettingsSectionCard(
              title: 'Account & Security',
              children: [
                SettingsTile(
                  icon: Icons.person_outline_rounded,
                  title: 'Edit Profile',
                  subtitle: 'Name, username, bio, links, category, and photo',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const EditProfileScreen()),
                    );
                  },
                ),
                SettingsTile(
                  icon: Icons.lock_outline_rounded,
                  title: 'Change Password',
                  subtitle: 'Update your security credentials',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ChangePasswordScreen()),
                    );
                  },
                ),
                SettingsTile(
                  icon: Icons.verified_user_outlined,
                  title: 'Privacy & Security',
                  subtitle: profile.isPrivate
                      ? 'Private account • Approved followers only'
                      : 'Public account • Anyone can see posts',
                  showDivider: false,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const PrivacySecurityScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),

            const SizedBox(height: 12),

            // 2. Preferences & Interactions
            SettingsSectionCard(
              title: 'Preferences & Interactions',
              children: [
                SettingsTile(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: 'Direct Messaging',
                  subtitle: messagePrivacy.isEveryoneAllowed
                      ? 'Everyone • Open DMs from anyone on Tivoo'
                      : 'Followers Only • Messages from followers only',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: messagePrivacy.isEveryoneAllowed
                              ? AppColors.primaryYellow.withValues(alpha: 0.18)
                              : Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: messagePrivacy.isEveryoneAllowed
                                ? AppColors.primaryYellow.withValues(alpha: 0.4)
                                : Colors.white12,
                          ),
                        ),
                        child: Text(
                          messagePrivacy.badgeLabel,
                          style: TextStyle(
                            color: messagePrivacy.isEveryoneAllowed
                                ? AppColors.primaryYellow
                                : Colors.white70,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Switch(
                        value: messagePrivacy.isEveryoneAllowed,
                        activeThumbColor: AppColors.primaryYellow,
                        onChanged: (val) {
                          ref.read(messagesControllerProvider.notifier).setPrivacyMode(
                                val ? MessagePrivacyMode.everyone : MessagePrivacyMode.followersOnly,
                              );
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(val
                                  ? 'Private messaging is now OPEN to everyone! 🌐'
                                  : 'Private messaging is now restricted to FOLLOWERS only! 🔒'),
                              backgroundColor: const Color(0xFF192233),
                              behavior: SnackBarBehavior.floating,
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  onTap: () => _showDirectMessagePrivacySheet(context, ref),
                ),
                SettingsTile(
                  icon: Icons.notifications_none_rounded,
                  title: 'Notifications',
                  subtitle: 'Likes, comments, followers, live alerts, gifts',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const NotificationsSettingsScreen()),
                    );
                  },
                ),
                SettingsTile(
                  icon: Icons.live_tv_rounded,
                  title: 'Live & Content Settings',
                  subtitle: 'Live comments, co-hosting, virtual gifts, filters',
                  showDivider: false,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const LiveContentSettingsScreen()),
                    );
                  },
                ),
              ],
            ),

            const SizedBox(height: 12),

            // 3. Support & Legal
            SettingsSectionCard(
              title: 'Support & Legal',
              children: [
                SettingsTile(
                  icon: Icons.help_outline_rounded,
                  title: 'Help & Support',
                  subtitle: 'Help Center & Report Problem',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const HelpSupportScreen()),
                    );
                  },
                ),
                SettingsTile(
                  icon: Icons.policy_outlined,
                  title: 'Legal & Policies',
                  subtitle: 'Privacy Policy, Terms of Use, Community Guidelines',
                  showDivider: false,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const LegalPolicyScreen()),
                    );
                  },
                ),
              ],
            ),

            const SizedBox(height: 16),

            // 4. Logout Section
            SettingsSectionCard(
              children: [
                SettingsTile(
                  icon: Icons.logout_rounded,
                  isDestructive: true,
                  title: 'Log Out',
                  subtitle: 'Sign out of @${profile.username}',
                  showDivider: false,
                  onTap: () => _showLogoutDialog(context, ref),
                ),
              ],
            ),

            const SizedBox(height: 24),

            // Footer Version Info
            Column(
              children: const [
                Text(
                  'Tivoo Live',
                  style: TextStyle(
                    color: AppColors.primaryYellow,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Version 1.0.0 (Build 2026.09) • Made with 💛',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}
