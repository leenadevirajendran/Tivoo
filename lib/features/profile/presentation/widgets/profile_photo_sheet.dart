import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/avatar_photo_viewer.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../../domain/models/follow_relationship.dart';
import '../controllers/profile_controller.dart';
import '../screens/profile_screen.dart';
import '../../../home/domain/models/live_stream_card_model.dart';
import 'profile_photo_editor_screen.dart';

/// Opens Instagram-style profile picture action sheet:
/// "View photo", "Choose from gallery", "Take photo", and "Remove photo" (when a photo exists).
Future<void> showProfilePhotoOptionsSheet(
  BuildContext context,
  WidgetRef ref, {
  required String avatarUrl,
  required String displayName,
  String? username,
}) {
  final hasPhoto = avatarUrl.trim().isNotEmpty;

  void showToast(String message, {bool isError = false}) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor:
              isError ? const Color(0xFFFF453A) : const Color(0xFF1A1636),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Future<void> editAndUploadFile(File rawFile) async {
    if (!context.mounted) return;
    final editedFile = await ProfilePhotoEditorScreen.open(
      context,
      imageFile: rawFile,
    );
    if (editedFile == null || !context.mounted) return;
    showToast('Uploading profile photo...');
    final success = await ref
        .read(profileControllerProvider.notifier)
        .uploadAvatar(editedFile);
    if (success) {
      showToast('Profile photo updated.');
    } else {
      final err =
          ref.read(profileControllerProvider).errorMessage ??
          'Could not upload photo.';
      showToast(err, isError: true);
    }
  }

  Future<void> pickAndUpload(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 95,
      );
      if (picked == null) return;
      await editAndUploadFile(File(picked.path));
    } catch (_) {
      showToast('Could not access photo picker.', isError: true);
    }
  }

  Future<void> adjustCurrentPhoto() async {
    try {
      showToast('Loading current photo...');
      final resolved = ApiConfig.resolveMediaUrl(avatarUrl);
      final res = await TivooHttpClient.instance
          .get(Uri.parse(resolved))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
        showToast('Could not load current photo to edit.', isError: true);
        return;
      }
      final tmpFile = File(
        '${Directory.systemTemp.path}/tivoo_current_avatar_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await tmpFile.writeAsBytes(res.bodyBytes, flush: true);
      await editAndUploadFile(tmpFile);
    } catch (_) {
      showToast('Could not load current photo to edit.', isError: true);
    }
  }

  Future<void> removePhoto() async {
    showToast('Removing profile photo...');
    final success = await ref
        .read(profileControllerProvider.notifier)
        .deleteAvatar();
    if (success) {
      showToast('Profile photo removed.');
    } else {
      final err =
          ref.read(profileControllerProvider).errorMessage ??
          'Could not remove photo.';
      showToast(err, isError: true);
    }
  }

  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) {
      return Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        decoration: const BoxDecoration(
          color: Color(0xFF100D28),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(
            top: BorderSide(color: Color(0x33FFC928), width: 1),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Profile Photo',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              _PhotoOptionTile(
                icon: Icons.fullscreen_rounded,
                iconColor: AppColors.primaryYellow,
                title: 'View photo',
                onTap: () {
                  Navigator.pop(ctx);
                  AvatarPhotoViewer.show(
                    context,
                    imageUrl: avatarUrl,
                    displayName: displayName,
                    username: username,
                  );
                },
              ),
              _PhotoOptionTile(
                icon: Icons.photo_library_outlined,
                iconColor: AppColors.primaryYellow,
                title: 'Choose from gallery',
                onTap: () {
                  Navigator.pop(ctx);
                  pickAndUpload(ImageSource.gallery);
                },
              ),
              _PhotoOptionTile(
                icon: Icons.camera_alt_outlined,
                iconColor: AppColors.glowPink,
                title: 'Take photo',
                onTap: () {
                  Navigator.pop(ctx);
                  pickAndUpload(ImageSource.camera);
                },
              ),
              if (hasPhoto)
                _PhotoOptionTile(
                  icon: Icons.crop_rotate_rounded,
                  iconColor: AppColors.primaryYellow,
                  title: 'Crop, rotate & resize photo',
                  onTap: () {
                    Navigator.pop(ctx);
                    adjustCurrentPhoto();
                  },
                ),
              if (hasPhoto)
                _PhotoOptionTile(
                  icon: Icons.delete_outline_rounded,
                  iconColor: const Color(0xFFFF453A),
                  title: 'Remove photo',
                  textColor: const Color(0xFFFF453A),
                  onTap: () {
                    Navigator.pop(ctx);
                    removePhoto();
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _PhotoOptionTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final Color textColor;
  final VoidCallback onTap;

  const _PhotoOptionTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.onTap,
    this.textColor = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.14),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: iconColor, size: 20),
        ),
        title: Text(
          title,
          style: TextStyle(
            color: textColor,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        onTap: onTap,
      ),
    );
  }
}

/// Shows real Followers or Following users fetched from GET /api/follows/{userId}/followers|following.
Future<void> showFollowersListSheet(
  BuildContext context,
  WidgetRef ref, {
  required String userId,
  required bool showFollowers,
  required String profileName,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => _FollowersListModal(
      userId: userId,
      showFollowers: showFollowers,
      profileName: profileName,
    ),
  );
}

class _FollowersListModal extends ConsumerStatefulWidget {
  final String userId;
  final bool showFollowers;
  final String profileName;

  const _FollowersListModal({
    required this.userId,
    required this.showFollowers,
    required this.profileName,
  });

  @override
  ConsumerState<_FollowersListModal> createState() => _FollowersListModalState();
}

class _FollowersListModalState extends ConsumerState<_FollowersListModal> {
  bool _loading = true;
  List<FollowRelationship> _items = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final result = await ref
        .read(profileControllerProvider.notifier)
        .fetchFollowList(widget.userId, followers: widget.showFollowers);
    if (mounted) {
      setState(() {
        _items = result;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.showFollowers ? 'Followers' : 'Following';
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.72,
      ),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      decoration: const BoxDecoration(
        color: Color(0xFF100D28),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(color: Color(0x33FFC928), width: 1),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '$title • ${widget.profileName}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 36),
                child: CircularProgressIndicator(color: AppColors.primaryYellow),
              )
            else if (_items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 36),
                child: Text(
                  widget.showFollowers
                      ? 'No followers yet'
                      : 'Not following anyone yet',
                  style: const TextStyle(color: Colors.white54, fontSize: 14),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _items.length,
                  separatorBuilder: (_, _) => Divider(
                    color: Colors.white.withValues(alpha: 0.06),
                    height: 1,
                  ),
                  itemBuilder: (context, index) {
                    final item = _items[index];
                    final displayName = item.userName.isNotEmpty
                        ? item.userName
                        : 'Creator';
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(vertical: 4),
                      leading: CustomAvatar(
                        radius: 22,
                        imageUrl: item.userAvatar,
                        fallbackText: displayName,
                      ),
                      title: Text(
                        displayName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        '${item.formattedFollowers} followers',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ProfileScreen(
                              streamer: LiveStreamCardModel(
                                id: item.userId,
                                userId: item.userId,
                                streamerName: displayName,
                                streamerBio: '',
                                streamerAvatarUrl: item.userAvatar,
                                category: 'Live',
                                viewersCount: '0',
                                diamondsCount: '0',
                                isLive: false,
                                isFollowing: item.isFollowingOrMutual,
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
