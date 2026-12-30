import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../../../../core/widgets/glow_icon_button.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../profile/domain/models/follow_relationship.dart';
import '../../../profile/presentation/controllers/follow_controller.dart';
import '../../../profile/presentation/controllers/profile_controller.dart';
import '../../../profile/presentation/open_user_profile.dart';
import '../controllers/settings_controller.dart';
import '../widgets/settings_tile.dart';

class PrivacySecurityScreen extends ConsumerStatefulWidget {
  const PrivacySecurityScreen({super.key});

  @override
  ConsumerState<PrivacySecurityScreen> createState() =>
      _PrivacySecurityScreenState();
}

class _PrivacySecurityScreenState extends ConsumerState<PrivacySecurityScreen> {
  bool _isSavingPrivacy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(profileControllerProvider.notifier).fetchMyProfile();
      ref.read(settingsControllerProvider.notifier).loadBlockedUsers();
    });
  }

  Future<void> _onTogglePrivateAccount(bool value) async {
    if (_isSavingPrivacy) return;
    setState(() => _isSavingPrivacy = true);
    final profileNotifier = ref.read(profileControllerProvider.notifier);
    final ok = await profileNotifier.updatePrivateAccount(value);
    if (!mounted) return;
    setState(() => _isSavingPrivacy = false);

    if (ok) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              value
                  ? 'Private account enabled. Only approved followers can see your posts.'
                  : 'Account is now public.',
            ),
            backgroundColor: const Color(0xFF192233),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
          ),
        );
    } else {
      final err = ref.read(profileControllerProvider).errorMessage;
      final message = (err != null &&
              err.trim().isNotEmpty &&
              err.trim().toLowerCase() != 'null')
          ? err.trim()
          : 'Could not update privacy setting.';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: const Color(0xFFB3261E),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
    }
  }

  void _confirmLogoutOthers() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.cardBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Log out other devices?',
          style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700),
        ),
        content: const Text(
          'Every other phone or browser signed in to this account will need to log in again.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final messenger = ScaffoldMessenger.of(context);
              final error = await ref.read(authControllerProvider.notifier).logoutOtherDevices();
              messenger.showSnackBar(
                SnackBar(content: Text(error ?? 'All other devices have been logged out.')),
              );
            },
            child: const Text('Log out others', style: TextStyle(color: AppColors.primaryYellow)),
          ),
        ],
      ),
    );
  }

  void _showBlockedUsersSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Consumer(
        builder: (context, ref, _) {
          final currentBlocked =
              ref.watch(settingsControllerProvider).privacy.blockedUsers;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Blocked Accounts (${currentBlocked.length})',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: AppColors.textSecondary),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (currentBlocked.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: Text(
                        'No blocked users.',
                        style: TextStyle(color: AppColors.textMuted),
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: currentBlocked.length,
                      separatorBuilder: (context, index) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final user = currentBlocked[index];
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceColor,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              CustomAvatar(radius: 20, imageUrl: user.avatarUrl),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      user.name,
                                      style: const TextStyle(
                                        color: AppColors.textPrimary,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                      ),
                                    ),
                                    Text(
                                      user.username,
                                      style: const TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 12,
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
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                ),
                                onPressed: () async {
                                  final messenger = ScaffoldMessenger.of(context);
                                  final ok = await ref
                                      .read(settingsControllerProvider.notifier)
                                      .unblockUser(user.id);
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        ok
                                            ? 'Unblocked ${user.username}'
                                            : 'Could not unblock ${user.username}. Please try again.',
                                      ),
                                    ),
                                  );
                                },
                                child: const Text('Unblock', style: TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final profile = ref.watch(profileControllerProvider).profile;
    final privacy = settings.privacy;
    final isPrivateAccount = profile.isPrivate;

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
          'Privacy & Security',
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
            // Privacy Section
            SettingsSectionCard(
              title: 'Account Privacy',
              children: [
                SettingsSwitchTile(
                  icon: Icons.lock_outline_rounded,
                  title: 'Private account',
                  subtitle: 'Only approved followers can see your posts',
                  value: isPrivateAccount,
                  onChanged: _isSavingPrivacy
                      ? (_) {}
                      : (val) => _onTogglePrivateAccount(val),
                ),
                SettingsSwitchTile(
                  icon: Icons.brightness_1_rounded,
                  iconColor: Colors.greenAccent,
                  title: 'Activity Status',
                  subtitle:
                      'Let others see when you are online on Tivoo.',
                  value: privacy.showActivityStatus,
                  onChanged: (val) => controller.toggleActivityStatus(val),
                ),
                SettingsSwitchTile(
                  key: const Key('allow_reel_downloads_switch'),
                  icon: Icons.download_rounded,
                  title: 'Allow downloads of my reels',
                  subtitle: privacy.allowReelDownloads
                      ? 'People can save your reels, only the video. Turn off per reel when posting.'
                      : 'Nobody else can save your reels to their phone.',
                  value: privacy.allowReelDownloads,
                  showDivider: false,
                  onChanged: (val) => controller.toggleReelDownloads(val),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // Security Section
            SettingsSectionCard(
              title: 'Security Protection',
              children: [
                SettingsTile(
                  icon: Icons.security_rounded,
                  title: 'Two-Factor Authentication',
                  subtitle: 'Not available yet',
                  trailingText: 'Off',
                  onTap: () {},
                ),
                SettingsTile(
                  icon: Icons.devices_rounded,
                  title: 'Log Out Other Devices',
                  subtitle: 'Stay signed in on this device only',
                  onTap: _confirmLogoutOthers,
                ),
                SettingsTile(
                  icon: Icons.stars_rounded,
                  iconColor: const Color(0xFF00E676),
                  title: 'Close Friends',
                  subtitle: 'People you follow and keep close',
                  onTap: () => _CloseFriendsSheet.show(context),
                ),
                SettingsTile(
                  icon: Icons.block_rounded,
                  iconColor: Colors.orangeAccent,
                  title: 'Blocked Accounts',
                  subtitle: '${privacy.blockedUsers.length} users blocked',
                  trailingText: '${privacy.blockedUsers.length}',
                  showDivider: false,
                  onTap: () => _showBlockedUsersSheet(context, ref),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Your Close Friends list from the server; remove people here, add them from the
/// Following menu on their profile.
class _CloseFriendsSheet extends ConsumerStatefulWidget {
  const _CloseFriendsSheet();

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.cardBackground,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => const _CloseFriendsSheet(),
  );

  @override
  ConsumerState<_CloseFriendsSheet> createState() => _CloseFriendsSheetState();
}

class _CloseFriendsSheetState extends ConsumerState<_CloseFriendsSheet> {
  List<FollowRelationship>? _friends;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await ref.read(followControllerProvider.notifier).fetchCloseFriends();
      if (mounted) setState(() => _friends = list);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _remove(FollowRelationship friend) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await ref.read(followControllerProvider.notifier).toggleCloseFriend(
          friend.userId,
          onStatusNotify: (msg) => messenger.showSnackBar(SnackBar(content: Text(msg))),
        );
    if (ok && mounted) {
      setState(() => _friends = _friends?.where((f) => f.userId != friend.userId).toList());
    }
  }

  @override
  Widget build(BuildContext context) {
    final friends = _friends;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.stars_rounded, color: Color(0xFF00E676)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      friends == null ? 'Close Friends' : 'Close Friends (${friends.length})',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: AppColors.textSecondary),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const Text(
                'To add someone, open their profile, tap Following and turn on Close Friends.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12.5, height: 1.4),
              ),
              const SizedBox(height: 14),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: Text(_error!, style: const TextStyle(color: AppColors.textMuted))),
                )
              else if (friends == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: CircularProgressIndicator(color: AppColors.primaryYellow)),
                )
              else if (friends.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(
                    child: Text('No one on your Close Friends list yet.', style: TextStyle(color: AppColors.textMuted)),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: friends.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, i) {
                      final f = friends[i];
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceColor,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => openUserProfile(
                                  context,
                                  userId: f.userId,
                                  name: f.userFullName,
                                  username: f.userName,
                                  avatarUrl: f.userAvatar,
                                ),
                                child: Row(
                                  children: [
                                    CustomAvatar(radius: 20, imageUrl: f.userAvatar, fallbackText: f.userName),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            f.userName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: AppColors.textPrimary,
                                              fontWeight: FontWeight.w600,
                                              fontSize: 14,
                                            ),
                                          ),
                                          if (f.userFullName.isNotEmpty)
                                            Text(
                                              f.userFullName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.primaryYellow,
                                side: const BorderSide(color: AppColors.primaryYellow),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                              ),
                              onPressed: () => _remove(f),
                              child: const Text('Remove', style: TextStyle(fontSize: 12)),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
