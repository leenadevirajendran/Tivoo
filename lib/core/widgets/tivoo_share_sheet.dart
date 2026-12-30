import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../../features/auth/presentation/controllers/auth_controller.dart';
import '../../features/explore/data/reel_downloader.dart';
import '../config/api_config.dart';
import '../constants/app_assets.dart';
import '../services/session_storage.dart';
import '../theme/luxe_theme.dart';
import 'custom_avatar.dart';
import 'tivoo_toast.dart';

/// Sends the shared item to one user. Returns null on success, or a message to show.
typedef ShareToUser = Future<String?> Function(String userId);

/// Unified Instagram-style Share Bottom Sheet for Tivoo.
/// Used across Live Stream, PK Battle, Chat Room, Explore Reels, and Profile.
///
/// Features:
/// 1. Followers section FIRST with direct message "Send" / "Sent" toggle (Instagram DM style).
/// 2. Search bar to quickly filter followers.
/// 3. Share to external apps (WhatsApp, Instagram, Telegram, X, Copy Link, SMS).
/// 4. Direct link box with instant Copy button.
class TivooShareSheet extends StatefulWidget {
  final String title;
  final String? subtitle;
  final String shareUrl;
  final String shareText;
  final bool canDownload;
  final bool allowDownload;
  final String? videoAuthor;

  /// The reel's MP4 and id, for Download.
  final String? downloadUrl;
  final String? downloadId;

  /// Sends the item to a person from the list. Without it, [shareText] is sent as a message.
  final ShareToUser? onSendToUser;

  const TivooShareSheet({
    super.key,
    required this.title,
    this.subtitle,
    required this.shareUrl,
    required this.shareText,
    this.canDownload = false,
    this.allowDownload = true,
    this.videoAuthor,
    this.downloadUrl,
    this.downloadId,
    this.onSendToUser,
  });

  static Future<void> show(
    BuildContext context, {
    String title = 'Share to',
    String? subtitle,
    required String shareUrl,
    required String shareText,
    bool canDownload = false,
    bool allowDownload = true,
    String? videoAuthor,
    String? downloadUrl,
    String? downloadId,
    ShareToUser? onSendToUser,
  }) {
    HapticFeedback.lightImpact();
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => TivooShareSheet(
        title: title,
        subtitle: subtitle,
        shareUrl: shareUrl,
        shareText: shareText,
        canDownload: canDownload,
        allowDownload: allowDownload,
        videoAuthor: videoAuthor,
        downloadUrl: downloadUrl,
        downloadId: downloadId,
        onSendToUser: onSendToUser,
      ),
    );
  }

  @override
  State<TivooShareSheet> createState() => _TivooShareSheetState();
}

class _ShareFollower {
  final String id;
  final String name;
  final String username;
  final String avatar;
  final bool isOnline;

  const _ShareFollower({
    required this.id,
    required this.name,
    required this.username,
    required this.avatar,
    this.isOnline = true,
  });
}

class _TivooShareSheetState extends State<TivooShareSheet> {
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _sentFollowerIds = {};
  final Set<String> _sendingIds = {};
  List<_ShareFollower> _allFollowers = const [];
  String _searchQuery = '';
  bool _showAllFollowers = false;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(() => _searchQuery = _searchController.text.trim().toLowerCase());
    });
    _loadRealFollowers();
  }

  Future<void> _loadRealFollowers() async {
    try {
      String? userId;
      String? token;
      try {
        final container = ProviderScope.containerOf(context, listen: false);
        final auth = container.read(authControllerProvider);
        userId = auth.currentUser?.id;
        token = auth.accessToken;
      } catch (_) {}

      token ??= await SessionStorage.getAccessToken();
      if (userId == null || userId.isEmpty) {
        final userData = await SessionStorage.getUserData();
        userId = userData?['id']?.toString();
      }
      if (userId == null || userId.isEmpty) return;

      // People you follow first, then your followers, each person once.
      final items = <Map<String, dynamic>>[];
      for (final list in ['following', 'followers']) {
        final res = await http
            .get(
              Uri.parse('${ApiConfig.baseUrl}/api/follows/$userId/$list'),
              headers: {
                'Content-Type': 'application/json',
                if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
              },
            )
            .timeout(const Duration(seconds: 10));
        if (res.statusCode != 200) continue;
        final decoded = jsonDecode(res.body);
        final rows = decoded is Map<String, dynamic> ? decoded['items'] : null;
        if (rows is List) items.addAll(rows.whereType<Map<String, dynamic>>());
      }

      if (mounted) {
        final seen = <String>{};
        setState(() {
          _allFollowers = items.map((item) {
            final fullName = item['userFullName']?.toString().trim() ?? '';
            final handle = item['userName']?.toString().trim() ?? 'user';
            return _ShareFollower(
              id: item['userId']?.toString() ?? '',
              name: fullName.isNotEmpty ? fullName : handle,
              username: handle.startsWith('@') ? handle : '@$handle',
              avatar: item['userAvatar']?.toString() ?? '',
              isOnline: false,
            );
          }).where((f) => f.id.isNotEmpty && f.id != userId && seen.add(f.id)).toList();
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<_ShareFollower> get _filteredFollowers {
    if (_searchQuery.isEmpty) return _allFollowers;
    return _allFollowers.where((f) {
      return f.name.toLowerCase().contains(_searchQuery) ||
          f.username.toLowerCase().contains(_searchQuery);
    }).toList();
  }

  Future<void> _sendToFollower(_ShareFollower follower) async {
    if (_sendingIds.contains(follower.id) || _sentFollowerIds.contains(follower.id)) return;
    HapticFeedback.lightImpact();
    setState(() => _sendingIds.add(follower.id));
    final send = widget.onSendToUser ?? _sendLinkAsMessage;
    final error = await send(follower.id);
    if (!mounted) return;
    setState(() {
      _sendingIds.remove(follower.id);
      if (error == null) _sentFollowerIds.add(follower.id);
    });
    if (error == null) {
      HapticFeedback.mediumImpact();
    } else {
      TivooToast.show(context, title: 'Not sent to ${follower.name}', message: error, isError: true);
    }
  }

  /// Default for items without their own sender: the share text goes as a normal message.
  Future<String?> _sendLinkAsMessage(String userId) async {
    String? token;
    try {
      token = ProviderScope.containerOf(context, listen: false).read(authControllerProvider).accessToken;
    } catch (_) {}
    token ??= await SessionStorage.getAccessToken();
    if (token == null || token.isEmpty) return 'Please log in to send messages.';
    try {
      final res = await http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/api/dm/with/${Uri.encodeComponent(userId)}/messages'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
            body: jsonEncode({'messageType': 'text', 'content': widget.shareText}),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 201) return null;
      final body = res.body.isEmpty ? null : jsonDecode(res.body);
      final error = body is Map<String, dynamic> ? body['error'] : null;
      return error is String && error.isNotEmpty ? error : 'Could not send. Please try again.';
    } catch (_) {
      return 'Unable to reach server. Please check your internet connection.';
    }
  }

  Widget _sendButton(_ShareFollower follower, {required bool compact}) {
    final isSent = _sentFollowerIds.contains(follower.id);
    final isSending = _sendingIds.contains(follower.id);
    final fontSize = compact ? 11.0 : 12.0;
    return GestureDetector(
      onTap: isSent || isSending ? null : () => _sendToFollower(follower),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: compact ? double.infinity : null,
        height: compact ? 26 : 30,
        padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(15),
          gradient: isSent ? null : LuxeColors.goldGradient,
          color: isSent ? Colors.white.withValues(alpha: 0.10) : null,
          border: isSent ? Border.all(color: Colors.white24, width: 0.8) : null,
        ),
        child: Center(
          child: isSending
              ? const SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF1F1500)),
                )
              : isSent
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.check_rounded, color: Color(0xFFFFD600), size: 13),
                        const SizedBox(width: 3),
                        Text(
                          'Sent',
                          style: TextStyle(color: Colors.white70, fontSize: fontSize, fontWeight: FontWeight.w700),
                        ),
                      ],
                    )
                  : Text(
                      'Send',
                      style: TextStyle(
                        color: const Color(0xFF1F1500),
                        fontSize: fontSize,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                      ),
                    ),
        ),
      ),
    );
  }

  Future<void> _launchSocial(BuildContext context, String appName) async {
    Navigator.of(context).pop();

    switch (appName) {
      case 'WhatsApp':
        final waAppUri = Uri.parse('whatsapp://send?text=${Uri.encodeComponent(widget.shareText)}');
        final waWebUri = Uri.parse('https://api.whatsapp.com/send?text=${Uri.encodeComponent(widget.shareText)}');
        try {
          if (await canLaunchUrl(waAppUri)) {
            await launchUrl(waAppUri, mode: LaunchMode.externalApplication);
          } else {
            await launchUrl(waWebUri, mode: LaunchMode.externalApplication);
          }
        } catch (_) {
          await launchUrl(waWebUri, mode: LaunchMode.externalApplication);
        }
        break;

      case 'Telegram':
        final tgAppUri = Uri.parse('tg://msg_url?url=${Uri.encodeComponent(widget.shareUrl)}&text=${Uri.encodeComponent(widget.shareText)}');
        final tgWebUri = Uri.parse('https://t.me/share/url?url=${Uri.encodeComponent(widget.shareUrl)}&text=${Uri.encodeComponent(widget.shareText)}');
        try {
          if (await canLaunchUrl(tgAppUri)) {
            await launchUrl(tgAppUri, mode: LaunchMode.externalApplication);
          } else {
            await launchUrl(tgWebUri, mode: LaunchMode.externalApplication);
          }
        } catch (_) {
          await launchUrl(tgWebUri, mode: LaunchMode.externalApplication);
        }
        break;

      case 'Instagram':
        await Clipboard.setData(ClipboardData(text: widget.shareText));
        final igAppUri = Uri.parse('instagram://');
        final igWebUri = Uri.parse('https://instagram.com');
        try {
          if (await canLaunchUrl(igAppUri)) {
            await launchUrl(igAppUri, mode: LaunchMode.externalApplication);
          } else {
            await launchUrl(igWebUri, mode: LaunchMode.externalApplication);
          }
        } catch (_) {
          await launchUrl(igWebUri, mode: LaunchMode.externalApplication);
        }
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('📋 Link copied! Opening Instagram... 📸'),
              backgroundColor: Color(0xFF1B1638),
              behavior: SnackBarBehavior.floating,
              duration: Duration(seconds: 2),
            ),
          );
        }
        break;

      case 'X':
        final xAppUri = Uri.parse('twitter://post?message=${Uri.encodeComponent(widget.shareText)}');
        final xDirectUri = Uri.parse('x://post?message=${Uri.encodeComponent(widget.shareText)}');
        final xWebUri = Uri.parse('https://x.com/intent/tweet?text=${Uri.encodeComponent(widget.shareText)}');
        try {
          if (await canLaunchUrl(xAppUri)) {
            await launchUrl(xAppUri, mode: LaunchMode.externalApplication);
          } else if (await canLaunchUrl(xDirectUri)) {
            await launchUrl(xDirectUri, mode: LaunchMode.externalApplication);
          } else {
            await launchUrl(xWebUri, mode: LaunchMode.externalApplication);
          }
        } catch (_) {
          await launchUrl(xWebUri, mode: LaunchMode.externalApplication);
        }
        break;

      case 'Copy Link':
      default:
        await Clipboard.setData(ClipboardData(text: widget.shareUrl));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('📋 Link copied to clipboard!'),
              backgroundColor: Color(0xFF1B1638),
              behavior: SnackBarBehavior.floating,
              duration: Duration(seconds: 2),
            ),
          );
        }
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bottomInset = mq.padding.bottom;
    final viewInsetBottom = mq.viewInsets.bottom;
    final followers = _filteredFollowers;
    final maxHeight = (mq.size.height * 0.84).clamp(420.0, 680.0);

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + (viewInsetBottom > 0 ? viewInsetBottom : bottomInset)),
      decoration: const BoxDecoration(
        color: Color(0xFF120E2E),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(color: Color(0x66FFC928), width: 1.2),
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x99000000),
            blurRadius: 32,
            offset: Offset(0, -8),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top pill handle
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
              const SizedBox(height: 12),

              // Header Row: Title + Close Button
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LuxeColors.goldGradient,
                    ),
                    child: const Icon(Icons.send_rounded, color: Color(0xFF1F1500), size: 16),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                        if (widget.subtitle != null) ...[
                          const SizedBox(height: 1),
                          Text(
                            widget.subtitle!,
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                      child: const Icon(Icons.close_rounded, color: Colors.white70, size: 16),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Search Bar (Instagram style)
              Container(
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFF1C1642),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    const Icon(Icons.search_rounded, color: Colors.white54, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        cursorColor: const Color(0xFFFFD700),
                        decoration: const InputDecoration(
                          hintText: 'Search people...',
                          hintStyle: TextStyle(color: Colors.white38, fontSize: 13),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    if (_searchQuery.isNotEmpty)
                      GestureDetector(
                        onTap: () => _searchController.clear(),
                        child: const Icon(Icons.cancel_rounded, color: Colors.white38, size: 16),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // SECTION 1 (FIRST): Followers Direct Message List
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _showAllFollowers ? 'Everyone (${followers.length})' : 'Send to',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _showAllFollowers = !_showAllFollowers);
                    },
                    behavior: HitTestBehavior.opaque,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _showAllFollowers ? 'Show less' : 'View all',
                          style: const TextStyle(
                            color: Color(0xFFFFD700),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Icon(
                          _showAllFollowers ? Icons.keyboard_arrow_up_rounded : Icons.arrow_forward_ios_rounded,
                          color: const Color(0xFFFFD700),
                          size: _showAllFollowers ? 15 : 10.5,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Followers List (Horizontal Cards or Full Vertical List when 'View all' is selected)
              if (followers.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  alignment: Alignment.center,
                  child: const Text(
                    'Follow people to send them reels and links',
                    style: TextStyle(color: Colors.white38, fontSize: 12.5),
                  ),
                )
              else if (_showAllFollowers)
                Container(
                  constraints: const BoxConstraints(maxHeight: 260),
                  decoration: BoxDecoration(
                    color: const Color(0xFF161138),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                    itemCount: followers.length,
                    separatorBuilder: (_, _) => Divider(color: Colors.white.withValues(alpha: 0.06), height: 1),
                    itemBuilder: (context, index) {
                      final follower = followers[index];
                      final isSent = _sentFollowerIds.contains(follower.id);

                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                        child: Row(
                          children: [
                            // Avatar with online status
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(1.5),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: isSent
                                        ? const LinearGradient(colors: [Colors.white24, Colors.white12])
                                        : const LinearGradient(colors: [Color(0xFFFF2A85), Color(0xFFFFD700)]),
                                  ),
                                  child: CustomAvatar(
                                    radius: 20,
                                    imageUrl: follower.avatar,
                                    fallbackText: follower.name,
                                  ),
                                ),
                                if (follower.isOnline)
                                  Positioned(
                                    right: 0,
                                    bottom: 0,
                                    child: Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF00E676),
                                        shape: BoxShape.circle,
                                        border: Border.all(color: const Color(0xFF161138), width: 1.8),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(width: 12),
                            // Follower details
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    follower.name,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    follower.username,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.5),
                                      fontSize: 11.5,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            // Send / Sent Button
                            _sendButton(follower, compact: false),
                          ],
                        ),
                      );
                    },
                  ),
                )
              else
                SizedBox(
                  height: 124,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    itemCount: followers.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 14),
                    itemBuilder: (context, index) {
                      final follower = followers[index];
                      final isSent = _sentFollowerIds.contains(follower.id);

                      return SizedBox(
                        width: 76,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Avatar with online status
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: isSent
                                        ? const LinearGradient(colors: [Colors.white24, Colors.white12])
                                        : const LinearGradient(colors: [Color(0xFFFF2A85), Color(0xFFFFD700)]),
                                  ),
                                  child: CustomAvatar(
                                    radius: 25,
                                    imageUrl: follower.avatar,
                                    fallbackText: follower.name,
                                  ),
                                ),
                                if (follower.isOnline)
                                  Positioned(
                                    right: 2,
                                    bottom: 2,
                                    child: Container(
                                      width: 11,
                                      height: 11,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF00E676),
                                        shape: BoxShape.circle,
                                        border: Border.all(color: const Color(0xFF120E2E), width: 2),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            // Follower Name
                            Text(
                              follower.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 5),
                            // Send / Sent Button (Instagram style)
                            _sendButton(follower, compact: true),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 16),
              const Divider(color: Colors.white12, height: 1),
              const SizedBox(height: 16),

              // SECTION 2: External Apps (Instagram, WhatsApp, Telegram, X, Copy Link)
              const Text(
                'Share to other apps',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(height: 12),

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildOption(
                    context: context,
                    name: 'WhatsApp',
                    assetPath: AppAssets.iconWhatsapp,
                  ),
                  _buildOption(
                    context: context,
                    name: 'Instagram',
                    assetPath: AppAssets.iconInstagram,
                  ),
                  _buildOption(
                    context: context,
                    name: 'Telegram',
                    assetPath: AppAssets.iconTelegram,
                  ),
                  _buildOption(
                    context: context,
                    name: 'X',
                    assetPath: AppAssets.iconX,
                  ),
                  _buildCopyLinkOption(context),
                  if (widget.canDownload) _buildDownloadOption(context),
                ],
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleDownload(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    Navigator.of(context).pop();
    if (!widget.allowDownload) {
      messenger.showSnackBar(
        const SnackBar(
          content: Row(
            children: [
              Icon(Icons.lock_rounded, color: Color(0xFFFF5252), size: 18),
              SizedBox(width: 8),
              Expanded(
                child: Text("The creator hasn't allowed downloads of this reel."),
              ),
            ],
          ),
          backgroundColor: Color(0xFF2E1A29),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 3),
        ),
      );
      return;
    }

    final url = widget.downloadUrl ?? '';
    final videoId = widget.downloadId ?? '';
    if (url.isEmpty || videoId.isEmpty) {
      messenger.showSnackBar(const SnackBar(
        content: Text('This video can\'t be downloaded.'),
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }

    HapticFeedback.mediumImpact();
    final progress = ValueNotifier<double?>(null);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: ValueListenableBuilder<double?>(
                valueListenable: progress,
                builder: (_, p, _) =>
                    CircularProgressIndicator(strokeWidth: 2, value: p, color: const Color(0xFFFFD700)),
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(child: Text('Downloading video...')),
          ],
        ),
        backgroundColor: const Color(0xFF1B1638),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(minutes: 5),
      ));

    String? error;
    try {
      if (url.endsWith('.m3u8')) {
        throw const ReelDownloadException('This reel is still processing. Try again in a minute.');
      }
      // The server checks the rules again and gives a link that works for 5 minutes.
      final signed = await ReelDownloader.fetchSignedUrl(
        videoId,
        (path) => container.read(authControllerProvider.notifier).sendAuthorized('GET', path),
      );
      await ReelDownloader.saveToGallery(
        signed,
        videoId: videoId,
        onProgress: (p) => progress.value = p,
      );
    } on ReelDownloadException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Could not download the video.';
    }
    progress.dispose();
    HapticFeedback.heavyImpact();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Row(
          children: [
            Icon(error == null ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                color: error == null ? const Color(0xFF00E676) : const Color(0xFFFF5252), size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(error ?? 'Saved to your gallery (Tivoo album)')),
          ],
        ),
        backgroundColor: error == null ? const Color(0xFF10281E) : const Color(0xFF2E1A29),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ));
  }

  Widget _buildDownloadOption(BuildContext context) {
    final enabled = widget.allowDownload;
    return GestureDetector(
      onTap: () => unawaited(_handleDownload(context)),
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: enabled
                  ? const LinearGradient(
                      colors: [Color(0xFFFFD700), Color(0xFFFF9100)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : const LinearGradient(
                      colors: [Color(0xFF4A4458), Color(0xFF2C2836)],
                    ),
              border: Border.all(
                color: (enabled ? const Color(0xFFFFD700) : Colors.white24).withValues(alpha: 0.6),
                width: 1.2,
              ),
              boxShadow: enabled
                  ? [
                      BoxShadow(
                        color: const Color(0xFFFFD700).withValues(alpha: 0.35),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: Center(
              child: Icon(
                enabled ? Icons.download_rounded : Icons.file_download_off_rounded,
                color: enabled ? const Color(0xFF1F1500) : Colors.white38,
                size: 24,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            enabled ? 'Download' : 'Locked',
            style: TextStyle(
              color: enabled ? Colors.white70 : Colors.white38,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOption({
    required BuildContext context,
    required String name,
    required String assetPath,
  }) {
    return GestureDetector(
      onTap: () => _launchSocial(context, name),
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.black.withValues(alpha: 0.35),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.16),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.4),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: ClipOval(
              child: Image.asset(
                assetPath,
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Center(
                  child: Text(
                    name.substring(0, 1),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            name,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCopyLinkOption(BuildContext context) {
    return GestureDetector(
      onTap: () => _launchSocial(context, 'Copy Link'),
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [Color(0xFF00E5FF), Color(0xFF2979FF)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(
                color: const Color(0xFF00E5FF).withValues(alpha: 0.6),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF00E5FF).withValues(alpha: 0.35),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: const Center(
              child: Icon(Icons.link_rounded, color: Colors.white, size: 24),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Copy Link',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
