import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/theme/luxe_theme.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../controllers/messages_controller.dart';
import '../screens/direct_chat_screen.dart';

class NewChatSheet extends ConsumerStatefulWidget {
  const NewChatSheet({super.key});

  static void show(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const NewChatSheet(),
    );
  }

  @override
  ConsumerState<NewChatSheet> createState() => _NewChatSheetState();
}

class _NewChatSheetState extends ConsumerState<NewChatSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _creators = [];
  bool _isLoading = false;
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    _searchCreators('');
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _searchCreators(String query) async {
    setState(() => _isLoading = true);
    try {
      final url = Uri.parse(
        '${ApiConfig.baseUrl}/api/profiles/search?q=${Uri.encodeComponent(query.trim())}&limit=20',
      );
      final res = await TivooHttpClient.instance.get(url).timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic> && data['profiles'] is List) {
          final list = (data['profiles'] as List).map<Map<String, dynamic>>((p) {
            String avatar = p['avatarUrl']?.toString() ?? '';
            if (avatar.startsWith('/')) {
              avatar = '${ApiConfig.baseUrl}$avatar';
            }
            final rawUsername = p['username']?.toString() ?? '';
            final username = rawUsername.startsWith('@') ? rawUsername : '@$rawUsername';
            return {
              'id': p['id']?.toString() ?? '',
              'name': p['name']?.toString() ?? 'Creator',
              'username': username,
              'avatar': avatar,
              'bio': p['bio']?.toString() ?? 'Tivoo Creator',
              'verified': p['isVerified'] == true,
            };
          }).toList();

          if (mounted) {
            setState(() {
              _creators = list;
              _isLoading = false;
            });
            return;
          }
        }
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  void _onSearchChanged(String val) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      _searchCreators(val);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: BoxDecoration(
        color: LuxeColors.bgTop,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(
          color: LuxeColors.purple.withValues(alpha: 0.35),
          width: 1.2,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66100A2A),
            blurRadius: 24,
            offset: Offset(0, -6),
          ),
        ],
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 12),
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  gradient: LuxeColors.goldGradient,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      gradient: LuxeColors.goldGradient,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.chat_rounded,
                      color: Color(0xFF161200),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'New Direct Message',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // In-sheet search bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: LuxeColors.panel.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: LuxeColors.purple.withValues(alpha: 0.28),
                    width: 1,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.search_rounded, color: LuxeColors.gold, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        style: const TextStyle(color: Colors.white, fontSize: 13.5),
                        cursorColor: LuxeColors.gold,
                        decoration: const InputDecoration(
                          hintText: 'Search creators by name or @username...',
                          hintStyle: TextStyle(color: LuxeColors.textDim, fontSize: 13),
                          border: InputBorder.none,
                          isDense: true,
                        ),
                        onChanged: _onSearchChanged,
                      ),
                    ),
                    if (_searchCtrl.text.isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          _searchCtrl.clear();
                          _searchCreators('');
                        },
                        child: const Icon(Icons.clear, color: LuxeColors.textDim, size: 16),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: const [
                  Text(
                    'CREATORS & STREAMERS',
                    style: TextStyle(
                      color: LuxeColors.textDim,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            Flexible(
              child: _isLoading
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: CircularProgressIndicator(color: LuxeColors.gold),
                      ),
                    )
                  : _creators.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.person_search_rounded, size: 44, color: LuxeColors.purple.withValues(alpha: 0.5)),
                                const SizedBox(height: 10),
                                const Text(
                                  'No creators found',
                                  style: TextStyle(color: LuxeColors.textMuted, fontSize: 14, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          physics: const BouncingScrollPhysics(),
                          itemCount: _creators.length,
                          itemBuilder: (context, index) {
                            final creator = _creators[index];
                            final avatar = creator['avatar'] as String;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    LuxeColors.panel.withValues(alpha: 0.45),
                                    LuxeColors.panelDeep.withValues(alpha: 0.65),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: LuxeColors.purple.withValues(alpha: 0.2),
                                  width: 1,
                                ),
                              ),
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                leading: Container(
                                  padding: const EdgeInsets.all(1.8),
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: SweepGradient(
                                      colors: [
                                        LuxeColors.goldLight,
                                        LuxeColors.pink,
                                        LuxeColors.violet,
                                        LuxeColors.goldLight,
                                      ],
                                    ),
                                  ),
                                  child: CustomAvatar(
                                    radius: 22,
                                    imageUrl: avatar.isNotEmpty ? avatar : null,
                                    assetPath: avatar.startsWith('assets/') ? avatar : null,
                                    fallbackText: creator['name'] as String,
                                  ),
                                ),
                                title: Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        creator['name'] as String,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.bold,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (creator['verified'] == true) ...[
                                      const SizedBox(width: 4),
                                      const Icon(Icons.verified_rounded, color: LuxeColors.gold, size: 14),
                                    ],
                                  ],
                                ),
                                subtitle: Text(
                                  '${creator['username']} • ${creator['bio']}',
                                  style: const TextStyle(color: LuxeColors.textDim, fontSize: 11.5),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: GestureDetector(
                                  onTap: () {
                                    Navigator.pop(context);
                                    final conv = ref.read(messagesControllerProvider.notifier).getOrCreateConversation(
                                          peerId: creator['id'] as String,
                                          peerName: creator['name'] as String,
                                          peerAvatar: creator['avatar'] as String,
                                          peerUsername: creator['username'] as String,
                                          isVerified: creator['verified'] as bool,
                                        );
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => DirectChatScreen(
                                          peerId: conv.peerId,
                                          peerName: conv.peerName,
                                          peerAvatar: conv.peerAvatar,
                                          peerUsername: conv.peerUsername,
                                          isVerified: conv.isVerified,
                                          isOnline: conv.isOnline,
                                        ),
                                      ),
                                    );
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                    decoration: LuxeDecor.goldButton(radius: 12),
                                    child: const Text(
                                      'Chat',
                                      style: TextStyle(
                                        color: Color(0xFF161200),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
