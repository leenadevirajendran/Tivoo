import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lottie/lottie.dart';
import 'package:video_player/video_player.dart';
import '../../core/services/gift_video_pool.dart';
import '../../core/utils/responsive.dart';
import '../../core/widgets/live_video_player.dart';
import '../wallet/controllers/wallet_controller.dart';
import '../wallet/models/wallet_models.dart';
import '../wallet/presentation/screens/wallet_screen.dart';
import 'gift_options.dart';
import 'realistic_3d_star.dart';

/// The recipient chip that sends one gift to every person in [GiftBottomSheet.recipientIds].
/// Each person is charged as a separate gift on the server.
const String kAllRecipients = 'All';

/// Tiki Live Gift Bottom Sheet with complete Coin Top-Up Flow matching Image 2:
/// - Screen 4 & 8: Gift Store with Coin balance (`🪙 350 +`), tabs (`All`, `Popular`, `Luxury`, `Love`),
///   quantity counter (`[- 1 +]`), and Send / Recharge buttons.
/// - Screen 6: "Buy Coins" Pack selector sheet (`70 Coins ₹49`, `350 Coins ₹249 Popular`, etc.).
/// - Screen 5: "Top Up Coins" Payment Method sheet (Google Pay, PhonePe, Paytm, UPI, Cards, Net Banking).
/// - Screen 7: "Payment Successful!" popup dialog with 3D coin stack illustration.
class GiftBottomSheet extends ConsumerStatefulWidget {
  final Function(GiftItem gift) onGiftSelected;
  final Function(GiftItem gift, int quantity)? onGiftWithQuantitySelected;
  final List<String>? recipients;
  final String? initialRecipient;
  final Function(GiftItem gift, int quantity, String recipient)? onGiftWithRecipientSelected;
  final bool dismissOnSend;
  final String? receiverId;
  final Map<String, String>? recipientIds;
  final Map<String, String>? recipientRoomIds;
  final String? liveRoomId;
  final String? pkBattleId;

  const GiftBottomSheet({
    super.key,
    required this.onGiftSelected,
    this.onGiftWithQuantitySelected,
    this.recipients,
    this.initialRecipient,
    this.onGiftWithRecipientSelected,
    this.dismissOnSend = false,
    this.receiverId,
    this.recipientIds,
    this.recipientRoomIds,
    this.liveRoomId,
    this.pkBattleId,
  });

  static void show(
    BuildContext context,
    Function(GiftItem gift) onGiftSelected, {
    Function(GiftItem gift, int quantity)? onGiftWithQuantitySelected,
    List<String>? recipients,
    String? initialRecipient,
    Function(GiftItem gift, int quantity, String recipient)? onGiftWithRecipientSelected,
    bool dismissOnSend = true,
    String? receiverId,
    Map<String, String>? recipientIds,
    Map<String, String>? recipientRoomIds,
    String? liveRoomId,
    String? pkBattleId,
  }) {
    GiftVideoPool.instance.warmUp();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => GiftBottomSheet(
        onGiftSelected: onGiftSelected,
        onGiftWithQuantitySelected: onGiftWithQuantitySelected,
        recipients: recipients,
        initialRecipient: initialRecipient,
        onGiftWithRecipientSelected: onGiftWithRecipientSelected,
        dismissOnSend: dismissOnSend,
        receiverId: receiverId,
        recipientIds: recipientIds,
        recipientRoomIds: recipientRoomIds,
        liveRoomId: liveRoomId,
        pkBattleId: pkBattleId,
      ),
    );
  }

  @override
  ConsumerState<GiftBottomSheet> createState() => _GiftBottomSheetState();
}

class _GiftBottomSheetState extends ConsumerState<GiftBottomSheet> {
  GiftItem? _selectedGift;
  late String _selectedRecipient;
  final int _quantity = 1;
  String _selectedCategory = 'All';
  bool _showPreviewAndSend = false;
  bool _isSending = false;
  String? _deductionFeedbackMessage;
  String? _sendErrorMessage;
  int? _lastDeductedAmount;

  final List<String> _categories = GiftCategoryOption.labels;

  @override
  void initState() {
    super.initState();
    GiftVideoPool.instance.warmUp();
    _selectedRecipient = widget.initialRecipient ??
        (widget.recipients != null && widget.recipients!.isNotEmpty
            ? widget.recipients!.first
            : 'Host');
    Future.microtask(() {
      if (!mounted) return;
      final notifier = ref.read(walletProvider.notifier);
      notifier.fetchWallet();
      notifier.fetchGifts();
    });
  }

  @override
  void dispose() {
    GiftVideoPool.instance.pauseAll();
    super.dispose();
  }

  List<GiftItem> _getFilteredGifts(List<GiftItem> serverGifts) {
    return GiftCatalog.filterListByCategory(serverGifts, _selectedCategory);
  }

  void _handleGiftTap(GiftItem gift) {
    setState(() {
      _selectedGift = gift;
      _showPreviewAndSend = true;
      _deductionFeedbackMessage = null;
      _sendErrorMessage = null;
      _lastDeductedAmount = null;
    });
    if (gift.isVideo && gift.effectiveVideoPath != null) {
      GiftVideoPool.instance.pauseAll();
      GiftVideoPool.instance.play(gift.effectiveVideoPath!, isMuted: true);
    }
  }

  /// Who the selected chip sends to: one person, or everyone for "All".
  List<MapEntry<String, String>> _targets() {
    final ids = widget.recipientIds;
    if (_selectedRecipient == kAllRecipients &&
        ids != null &&
        !ids.containsKey(kAllRecipients)) {
      final seen = <String>{};
      return [
        for (final e in ids.entries)
          if (e.value.isNotEmpty && seen.add(e.value)) e,
      ];
    }
    final id = ids?[_selectedRecipient] ?? widget.receiverId ?? '';
    return id.isEmpty ? const [] : [MapEntry(_selectedRecipient, id)];
  }

  int get _peopleCount =>
      _selectedRecipient == kAllRecipients ? math.max<int>(1, _targets().length) : 1;

  Future<void> _sendSelectedGift() async {
    final gift = _selectedGift;
    if (gift == null || _isSending) return;

    final wallet = ref.read(walletProvider);
    final targets = _targets();
    final totalCost = gift.diamonds * _quantity * math.max<int>(1, targets.length);

    if (wallet.starBalance < totalCost) {
      _showInsufficientBalanceDialog(totalCost, wallet.starBalance);
      return;
    }

    if (targets.isEmpty) {
      setState(() {
        _sendErrorMessage = 'Cannot send gift: host recipient ID unavailable.';
      });
      return;
    }

    setState(() {
      _isSending = true;
      _sendErrorMessage = null;
      _deductionFeedbackMessage = null;
    });

    // One server call per person; each call gets its own idempotency key.
    var sent = 0;
    String? error;
    var remaining = wallet.starBalance;
    for (final target in targets) {
      final result = await ref.read(walletProvider.notifier).sendGift(
            recipientId: target.value,
            giftId: gift.id,
            quantity: _quantity,
            liveRoomId: widget.recipientRoomIds?[target.key] ?? widget.liveRoomId,
            pkBattleId: widget.pkBattleId,
          );
      if (!result.success) {
        error = result.errorMessage;
        break;
      }
      sent++;
      remaining = result.remainingCoins;
      if (widget.onGiftWithRecipientSelected != null) {
        widget.onGiftWithRecipientSelected!(gift, _quantity, target.key);
      }
    }

    if (!mounted) return;
    setState(() => _isSending = false);

    if (sent == 0) {
      final errLower = (error ?? '').toLowerCase();
      if (errLower.contains('insufficient') ||
          errLower.contains('coin') ||
          errLower.contains('balance')) {
        setState(() {
          _sendErrorMessage = 'Not enough coins. Please Recharge to send ${gift.name}.';
        });
        _showInsufficientBalanceDialog(totalCost, ref.read(walletProvider).starBalance);
      } else {
        setState(() {
          _sendErrorMessage = error ?? 'Failed to send gift. Please try again.';
        });
      }
      return;
    }

    if (sent < targets.length) {
      setState(() {
        _sendErrorMessage =
            'Sent to $sent of ${targets.length} people. ${error ?? 'The rest failed.'}';
      });
      return;
    }

    if (widget.dismissOnSend && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }

    if (widget.onGiftWithRecipientSelected == null) {
      if (widget.onGiftWithQuantitySelected != null) {
        widget.onGiftWithQuantitySelected!(gift, _quantity);
      } else {
        widget.onGiftSelected(gift);
      }
    }

    HapticFeedback.lightImpact();

    if (mounted) {
      final spent = gift.diamonds * _quantity * sent;
      final who = targets.length > 1 ? 'everyone ($sent)' : _selectedRecipient;
      setState(() {
        _lastDeductedAmount = spent;
        _deductionFeedbackMessage =
            'Sent ${gift.name} to $who! -${_formatCost(spent)} ⭐ deducted. Remaining: ${_formatCost(remaining)} ⭐';
      });
    }
  }

  void _showInsufficientBalanceDialog(int needed, int available) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16123D),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: Color(0x66FFC928), width: 1.5),
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Text('⭐ ', style: TextStyle(fontSize: 22)),
            Flexible(
              child: Text(
                'Recharge Required',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Not enough coins. This gift requires ${_formatCost(needed)} ⭐, but your wallet has ${_formatCost(available)} ⭐.',
              style: const TextStyle(color: Colors.white70, fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  const Text('Missing Coins:', style: TextStyle(color: Colors.white60, fontSize: 13)),
                  Text(
                    '${_formatCost((needed - available).clamp(0, needed))} ⭐',
                    style: const TextStyle(
                      color: Color(0xFFFF5252),
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFFC928),
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _showBuyCoinsSheet(context);
            },
            child: const Text(
              'Recharge ⭐',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  // Opens Wallet / Recharge screen backed by the server (no local coin credit).
  void _showBuyCoinsSheet(BuildContext parentContext) {
    WalletScreen.push(parentContext);
  }

  String _formatCost(int cost) {
    return cost.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]},',
    );
  }

  @override
  Widget build(BuildContext context) {
    final wallet = ref.watch(walletProvider);
    final currentStarBalance = wallet.starBalance;
    final filteredGifts = _getFilteredGifts(wallet.gifts);
    final selectedGift = _selectedGift;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final totalCost = (selectedGift?.diamonds ?? 0) * _quantity * _peopleCount;
    final bool hasEnoughCoins = currentStarBalance >= totalCost;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.86,
      ),
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        bottomPadding > 0 ? bottomPadding + 8 : 16,
      ),
      decoration: const BoxDecoration(
        color: Color(0xF00E0B2C),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(color: Color(0x55FFC928), width: 1.5),
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x33FFC928),
            blurRadius: 36,
            spreadRadius: -6,
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: _showPreviewAndSend && selectedGift != null
                ? _buildPreviewAndSendView(
                    context,
                    selectedGift,
                    totalCost,
                    hasEnoughCoins,
                    currentStarBalance,
                  )
                : _buildChooseAGiftView(
                    context,
                    wallet,
                    filteredGifts,
                    totalCost,
                    hasEnoughCoins,
                    currentStarBalance,
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildChooseAGiftView(
    BuildContext context,
    WalletState wallet,
    List<GiftItem> filteredGifts,
    int totalCost,
    bool hasEnoughCoins,
    int currentStarBalance,
  ) {
    return Column(
      key: const ValueKey('choose_gift_view'),
      mainAxisSize: MainAxisSize.min,
      children: [
            // Handle bar
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),

            // Header: `< Send Gift` + Recipient pill & Star balance matching Image 2 Panel 2
            Row(
              children: [
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: Colors.white,
                      size: 14,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  'Stars',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (widget.recipients != null && widget.recipients!.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFF2D78), Color(0xFFBA43F6)],
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'To: ${_selectedRecipient.split(' ').first}',
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
                ] else
                  const Spacer(),
                const SizedBox(width: 6),

                // Top balance indicator with prominent star balance and plus button
                GestureDetector(
                  onTap: () => _showBuyCoinsSheet(context),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 4, 5, 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2A2008),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFFFC928), width: 1.3),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x33FFC928),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Realistic3DStar(size: 16),
                        const SizedBox(width: 5),
                        Text(
                          _formatCost(currentStarBalance),
                          style: const TextStyle(
                            color: Color(0xFFFFC928),
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          width: 22,
                          height: 22,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: [Color(0xFFFFDF00), Color(0xFFFF9100)],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x66FFD700),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                          child: const Center(
                            child: Icon(
                              Icons.add_rounded,
                              color: Colors.black,
                              size: 16,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Category Tabs: All | Popular | Love | Premium matching Image 2 Panel 2
            SizedBox(
              height: 34,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _categories.length,
                separatorBuilder: (context, index) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final cat = _categories[index];
                  final isCatSel = _selectedCategory == cat;

                  return GestureDetector(
                    onTap: () => setState(() => _selectedCategory = cat),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      decoration: BoxDecoration(
                        gradient: isCatSel
                            ? const LinearGradient(
                                colors: [Color(0xFFFF2D78), Color(0xFFBA43F6)],
                              )
                            : null,
                        color: isCatSel ? null : const Color(0xFF1A1548),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isCatSel ? Colors.transparent : Colors.white12,
                          width: 1,
                        ),
                        boxShadow: isCatSel
                            ? const [
                                BoxShadow(
                                  color: Color(0x55FF2D78),
                                  blurRadius: 8,
                                  offset: Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: Text(
                        cat,
                        style: TextStyle(
                          color: isCatSel ? Colors.white : Colors.white70,
                          fontSize: 12.5,
                          fontWeight: isCatSel ? FontWeight.w900 : FontWeight.w600,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),

            // Grid of Gifts (Loaded strictly from GET /api/gifts — no local fallback)
            if (wallet.isLoadingGifts && wallet.gifts.isEmpty)
              const SizedBox(
                height: 220,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: Color(0xFFFFC928)),
                      SizedBox(height: 12),
                      Text(
                        'Loading gifts...',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              )
            else if (wallet.giftsError != null && wallet.gifts.isEmpty)
              SizedBox(
                height: 220,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline_rounded, color: Color(0xFFFF5252), size: 36),
                        const SizedBox(height: 10),
                        Text(
                          wallet.giftsError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                        const SizedBox(height: 14),
                        ElevatedButton.icon(
                          onPressed: () {
                            ref.read(walletProvider.notifier).fetchGifts();
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFFFC928),
                            foregroundColor: Colors.black,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Retry', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else if (filteredGifts.isEmpty)
              SizedBox(
                height: 220,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.card_giftcard_rounded, color: Colors.white38, size: 36),
                      const SizedBox(height: 10),
                      const Text(
                        'No gifts available in this category.',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                      const SizedBox(height: 12),
                      TextButton.icon(
                        onPressed: () => ref.read(walletProvider.notifier).fetchGifts(),
                        icon: const Icon(Icons.refresh_rounded, color: Color(0xFFFFC928)),
                        label: const Text('Refresh', style: TextStyle(color: Color(0xFFFFC928))),
                      ),
                    ],
                  ),
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final crossAxisCount = context.isTablet ? 4 : 3;
                  const crossSpacing = 10.0;
                  const mainSpacing = 10.0;
                  const childAspectRatio = 0.81;

                  // Calculate card dimensions from the available width
                  final totalWidth = constraints.maxWidth - 4; // grid padding horizontal: 2
                  final cardWidth = (totalWidth - (crossAxisCount - 1) * crossSpacing) / crossAxisCount;
                  final cardHeight = cardWidth / childAspectRatio;

                  // Exactly 3 rows (9 items on mobile) visible at screen start; scroll down for more
                  final totalRows = (filteredGifts.length / crossAxisCount).ceil();
                  final visibleRows = totalRows.clamp(1, 3);
                  final targetGridHeight = (visibleRows * cardHeight) + ((visibleRows - 1) * mainSpacing);

                  return SizedBox(
                    height: targetGridHeight,
                    child: GridView.builder(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      itemCount: filteredGifts.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        mainAxisSpacing: mainSpacing,
                        crossAxisSpacing: crossSpacing,
                        childAspectRatio: childAspectRatio,
                      ),
                      itemBuilder: (context, index) {
                        final gift = filteredGifts[index];
                        final isSelected = _selectedGift?.id == gift.id;

                        return _InteractiveGiftGridCard(
                          gift: gift,
                          isSelected: isSelected,
                          onTap: () => _handleGiftTap(gift),
                        );
                      },
                    ),
                  );
                },
              ),
            const SizedBox(height: 12),

            // Bottom Footer matching Image 2 Panel 2:
            // Left: `⭐ 2,500`  |  Right: `Top Up` (Purple pill button)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Balance Star pill
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A1548),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white12, width: 1),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('⭐', style: TextStyle(fontSize: 14)),
                        const SizedBox(width: 6),
                        Text(
                          _formatCost(currentStarBalance),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // "Top Up" purple gradient pill CTA matching Image 2 Panel 2
                  GestureDetector(
                    onTap: () => _showBuyCoinsSheet(context),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF8E24AA), Color(0xFF5E35B1)],
                        ),
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x668E24AA),
                            blurRadius: 10,
                            offset: Offset(0, 3),
                          ),
                        ],
                      ),
                      child: const Text(
                        'Top Up',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
  }

  Widget _buildPreviewAndSendView(
    BuildContext context,
    GiftItem selectedGift,
    int totalCost,
    bool hasEnoughCoins,
    int currentStarBalance,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Handle bar
        Container(
          width: 38,
          height: 4,
          decoration: BoxDecoration(
            color: Colors.white24,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(height: 12),

        // Header: <  selectedGift.name  ✕
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            GestureDetector(
              onTap: () => setState(() => _showPreviewAndSend = false),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.1),
                ),
                child: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: Colors.white,
                  size: 16,
                ),
              ),
            ),
            Text(
              selectedGift.name,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.1),
                ),
                child: const Icon(
                  Icons.close_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // PK Recipient Selector (Allows switching between hosts)
        if (widget.recipients != null && widget.recipients!.length > 1) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: widget.recipients!.map((r) {
                final isSel = _selectedRecipient == r;
                final isLeft = widget.recipients!.indexOf(r) == 0;
                return GestureDetector(
                  onTap: () => setState(() => _selectedRecipient = r),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      gradient: isSel
                          ? LinearGradient(
                              colors: isLeft
                                  ? [const Color(0xFFFF2D78), const Color(0xFFFF5252)]
                                  : [const Color(0xFF2979FF), const Color(0xFF00E5FF)],
                            )
                          : null,
                      color: isSel ? null : Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSel ? Colors.white : Colors.white24,
                        width: 1.2,
                      ),
                      boxShadow: isSel
                          ? [
                              BoxShadow(
                                color: (isLeft ? const Color(0xFFFF2D78) : const Color(0xFF2979FF))
                                    .withValues(alpha: 0.45),
                                blurRadius: 10,
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('👑 ', style: TextStyle(fontSize: 12)),
                        Text(
                          r,
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: isSel ? FontWeight.w900 : FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],

        // Center 3D Animation Preview with interactive touch-to-pop animation
        _GiftInteractivePreviewPop(gift: selectedGift),
        const SizedBox(height: 10),

        // Gift Name & Star Value
        Text(
          selectedGift.name,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 19,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 3),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('⭐', style: TextStyle(fontSize: 14)),
            const SizedBox(width: 4),
            Text(
              '${selectedGift.diamonds}',
              style: const TextStyle(
                color: Color(0xFFFFC928),
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),

        // "Send [Gift Name] to [Recipient Name]"
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0x44FFC928), width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Send ${selectedGift.name} to ',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Flexible(
                child: Text(
                  _selectedRecipient,
                  style: const TextStyle(
                    color: Color(0xFFFFD54F),
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Server / Balance error banner (e.g. Recharge prompt or API error)
        if (_sendErrorMessage != null) ...[
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF331420),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFFF5252), width: 1.2),
            ),
            child: Row(
              children: [
                const Icon(Icons.error_outline_rounded, color: Color(0xFFFF5252), size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _sendErrorMessage!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (_sendErrorMessage!.toLowerCase().contains('recharge') ||
                    _sendErrorMessage!.toLowerCase().contains('coin'))
                  TextButton(
                    onPressed: () => _showBuyCoinsSheet(context),
                    child: const Text(
                      'Recharge',
                      style: TextStyle(
                        color: Color(0xFFFFC928),
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],

        // Live deduction feedback banner
        if (_deductionFeedbackMessage != null) ...[
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1B3B2B), Color(0xFF132B1E)],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF00E676), width: 1.2),
              boxShadow: const [
                BoxShadow(color: Color(0x3300E676), blurRadius: 10),
              ],
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Color(0xFF00E676), size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _deductionFeedbackMessage!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        // Big Send Gift CTA button: "Send [Gift Name] to [Recipient]"
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: hasEnoughCoins
                  ? const Color(0xFFFF2D78)
                  : const Color(0xFF7A1B38),
              foregroundColor: Colors.white,
              elevation: 8,
              shadowColor: hasEnoughCoins
                  ? const Color(0xAAFF2D78)
                  : Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 12),
            ),
            onPressed: _isSending ? null : _sendSelectedGift,
            child: _isSending
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    hasEnoughCoins
                        ? 'Send ${selectedGift.name} to ${_selectedRecipient.split(' ').first} (${_formatCost(totalCost)} ⭐)'
                        : 'Recharge Stars (Need ${_formatCost(totalCost)} ⭐)',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.3,
                    ),
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
        ),
        const SizedBox(height: 10),

        // Remaining Balance & Top Up footer
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('⭐', style: TextStyle(fontSize: 14)),
                const SizedBox(width: 5),
                Text(
                  '${_formatCost(currentStarBalance)} ⭐',
                  style: const TextStyle(
                    color: Color(0xFFFFC928),
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (_lastDeductedAmount != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF1744).withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '-${_formatCost(_lastDeductedAmount!)} ⭐',
                      style: const TextStyle(
                        color: Color(0xFFFF5252),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            GestureDetector(
              onTap: () => _showBuyCoinsSheet(context),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF2979FF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Top Up',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Interactive 3D Gift Grid Card with tap bounce micro-animation
class _InteractiveGiftGridCard extends StatefulWidget {
  final GiftItem gift;
  final bool isSelected;
  final VoidCallback onTap;

  const _InteractiveGiftGridCard({
    required this.gift,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_InteractiveGiftGridCard> createState() => _InteractiveGiftGridCardState();
}

class _InteractiveGiftGridCardState extends State<_InteractiveGiftGridCard> {
  bool _isDown = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _isDown = true),
      onTapUp: (_) {
        setState(() => _isDown = false);
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      onTapCancel: () => setState(() => _isDown = false),
      child: AnimatedScale(
        scale: _isDown ? 0.92 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            color: widget.isSelected
                ? const Color(0x33FF2D78)
                : const Color(0xFF100D33),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: widget.isSelected
                  ? const Color(0xFFFF2D78)
                  : Colors.white.withValues(alpha: 0.08),
              width: widget.isSelected ? 2.0 : 0.8,
            ),
            boxShadow: widget.isSelected
                ? const [
                    BoxShadow(
                      color: Color(0x44FF2D78),
                      blurRadius: 12,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Center(
                          child: widget.gift.isLottie && widget.gift.effectiveLottiePath != null
                              ? Lottie.asset(
                                  widget.gift.effectiveLottiePath!,
                                  width: 76,
                                  height: 76,
                                  fit: BoxFit.contain,
                                  errorBuilder: (context, error, stackTrace) =>
                                      Text(widget.gift.icon, style: const TextStyle(fontSize: 40)),
                                )
                              : (widget.gift.imageAssetPath != null
                                  ? Image.asset(
                                      widget.gift.imageAssetPath!,
                                      width: 76,
                                      height: 76,
                                      fit: BoxFit.contain,
                                      filterQuality: FilterQuality.medium,
                                      errorBuilder: (context, error, stackTrace) =>
                                          Text(widget.gift.icon, style: const TextStyle(fontSize: 40)),
                                    )
                                  : Text(widget.gift.icon, style: const TextStyle(fontSize: 40))),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.gift.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('⭐', style: TextStyle(fontSize: 11)),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              _formatCost(widget.gift.diamonds),
                              style: const TextStyle(
                                color: Color(0xFFFFC928),
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (widget.gift.isVideo)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFF2D78), Color(0xFFFF8E3C)],
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.play_arrow_rounded, color: Colors.white, size: 10),
                          SizedBox(width: 1),
                          Text(
                            'VIDEO',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (widget.gift.isLottie)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF8B5CF6), Color(0xFF3B82F6)],
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        '3D',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ),
                if (widget.isSelected)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: const BoxDecoration(
                        color: Color(0xFFFF2D78),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        color: Colors.white,
                        size: 14,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatCost(int cost) {
    if (cost >= 1000) {
      final s = cost.toString();
      final lastThree = s.substring(s.length - 3);
      final rest = s.substring(0, s.length - 3);
      return '$rest,$lastThree';
    }
    return '$cost';
  }
}

/// Interactive 3D Gift Preview widget:
/// - Springs in on entry
/// - Ambient hover float and radiant glow
/// - **Pop animation when touched by the user** (scales up, wobbles, bursts particles, haptic feedback)
class _GiftInteractivePreviewPop extends StatefulWidget {
  final GiftItem gift;
  const _GiftInteractivePreviewPop({required this.gift});

  @override
  State<_GiftInteractivePreviewPop> createState() => _GiftInteractivePreviewPopState();
}

class _GiftInteractivePreviewPopState extends State<_GiftInteractivePreviewPop>
    with TickerProviderStateMixin {
  late AnimationController _entryController;
  late Animation<double> _entryScale;

  late AnimationController _popController;
  late Animation<double> _popScale;
  late Animation<double> _popRotation;

  late AnimationController _floatController;
  late Animation<double> _floatOffset;

  late AnimationController _burstController;
  late Animation<double> _burstProgress;

  int _popCount = 0;

  @override
  void initState() {
    super.initState();
    // Entrance elastic pop
    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _entryScale = CurvedAnimation(
      parent: _entryController,
      curve: Curves.elasticOut,
    );
    _entryController.forward();

    // Tap to pop animation
    _popController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _popScale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 1.36).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 30,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.36, end: 1.0).chain(CurveTween(curve: Curves.elasticOut)),
        weight: 70,
      ),
    ]).animate(_popController);

    _popRotation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.0, end: -0.12).chain(CurveTween(curve: Curves.easeOutQuad)),
        weight: 25,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: -0.12, end: 0.12).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 35,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.12, end: 0.0).chain(CurveTween(curve: Curves.elasticOut)),
        weight: 40,
      ),
    ]).animate(_popController);

    // Particle burst on pop
    _burstController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _burstProgress = CurvedAnimation(
      parent: _burstController,
      curve: Curves.easeOutQuad,
    );

    // Ambient floating
    _floatController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);
    _floatOffset = Tween<double>(begin: -6.0, end: 6.0).animate(
      CurvedAnimation(parent: _floatController, curve: Curves.easeInOutSine),
    );

    if (widget.gift.isVideo && widget.gift.effectiveVideoPath != null) {
      GiftVideoPool.instance.play(widget.gift.effectiveVideoPath!, isMuted: true);
    }
  }

  @override
  void didUpdateWidget(covariant _GiftInteractivePreviewPop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.gift.id != widget.gift.id) {
      _entryController.forward(from: 0.0);
      if (widget.gift.isVideo && widget.gift.effectiveVideoPath != null) {
        GiftVideoPool.instance.pauseAll();
        GiftVideoPool.instance.play(widget.gift.effectiveVideoPath!, isMuted: true);
      }
    }
  }

  @override
  void dispose() {
    GiftVideoPool.instance.pauseAll();
    _entryController.dispose();
    _popController.dispose();
    _floatController.dispose();
    _burstController.dispose();
    super.dispose();
  }

  void _triggerPop() {
    HapticFeedback.mediumImpact();
    setState(() => _popCount++);
    _popController.forward(from: 0.0);
    _burstController.forward(from: 0.0);
  }

  Widget _buildVideoPreview(String videoPath, String? placeholderPath) {
    final poolCtrl = GiftVideoPool.instance.getController(videoPath);
    if (poolCtrl != null && poolCtrl.value.isInitialized) {
      poolCtrl.setLooping(true);
      try {
        poolCtrl.setVolume(0.0);
      } catch (_) {}
      if (!poolCtrl.value.isPlaying) {
        poolCtrl.play();
      }
      return SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: poolCtrl.value.size.width > 0 ? poolCtrl.value.size.width : 720,
            height: poolCtrl.value.size.height > 0 ? poolCtrl.value.size.height : 1280,
            child: VideoPlayer(poolCtrl),
          ),
        ),
      );
    }

    return LiveVideoPlayer(
      key: ValueKey('sheet_preview_${widget.gift.id}_$videoPath'),
      playerId: 'sheet_preview_${widget.gift.id}',
      videoAssetPath: videoPath,
      placeholderAssetPath: placeholderPath,
      autoPlay: true,
      isMuted: true,
      fit: BoxFit.cover,
      enableVisibilityDetection: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _triggerPop,
      child: Container(
        height: 180,
        width: double.infinity,
        decoration: BoxDecoration(
          color: const Color(0xFF100D33),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: const Color(0x66FF2D78),
            width: 1.4,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33FF2D78),
              blurRadius: 28,
              spreadRadius: -2,
            ),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Radial glow background
            Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFFFF2D78).withValues(alpha: 0.35),
                    Colors.transparent,
                  ],
                ),
              ),
            ),

            // Particle Burst Canvas
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _burstProgress,
                builder: (context, _) => CustomPaint(
                  painter: _GiftBurstPainter(
                    progress: _burstProgress.value,
                    color: const Color(0xFFFFC928),
                  ),
                ),
              ),
            ),

            // Animated Gift Image with Entrance, Tap-Pop, and Hover Float
            AnimatedBuilder(
              animation: Listenable.merge([_entryScale, _popScale, _popRotation, _floatOffset]),
              builder: (context, child) {
                final scale = _entryScale.value * _popScale.value;
                final rot = _popRotation.value;
                final offsetY = _floatOffset.value;

                return Transform.translate(
                  offset: Offset(0, offsetY),
                  child: Transform.rotate(
                    angle: rot,
                    child: Transform.scale(
                      scale: scale,
                      child: child,
                    ),
                  ),
                );
              },
              child: widget.gift.isVideo && widget.gift.effectiveVideoPath != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: SizedBox(
                        width: 105,
                        height: 105,
                        child: _buildVideoPreview(
                          widget.gift.effectiveVideoPath!,
                          widget.gift.imageAssetPath,
                        ),
                      ),
                    )
                  : widget.gift.isLottie && widget.gift.effectiveLottiePath != null
                      ? Lottie.asset(
                          widget.gift.effectiveLottiePath!,
                          width: 105,
                          height: 105,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => Text(
                            widget.gift.icon,
                            style: const TextStyle(fontSize: 72),
                          ),
                        )
                      : (widget.gift.imageAssetPath != null
                          ? Image.asset(
                              widget.gift.imageAssetPath!,
                              width: 105,
                              height: 105,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => Text(
                                widget.gift.icon,
                                style: const TextStyle(fontSize: 72),
                              ),
                            )
                          : Text(
                              widget.gift.icon,
                              style: const TextStyle(fontSize: 72),
                            )),
            ),

            // Bottom pill indicator: "✨ Tap to Pop Animation"
            Positioned(
              bottom: 8,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _popController.isAnimating
                        ? const Color(0xFFFF2D78)
                        : const Color(0xFFFFC928),
                    width: 1.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: (_popController.isAnimating
                              ? const Color(0xFFFF2D78)
                              : const Color(0xFFFFC928))
                          .withValues(alpha: 0.3),
                      blurRadius: 8,
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _popController.isAnimating ? '🎉 POP!' : '✨ Tap to Pop Animation',
                      style: TextStyle(
                        color: _popController.isAnimating
                            ? const Color(0xFFFF2D78)
                            : const Color(0xFFFFC928),
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.3,
                      ),
                    ),
                    if (_popCount > 0) ...[
                      const SizedBox(width: 4),
                      Text(
                        'x$_popCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Custom painter for the sparkling stars burst when touching the 3D gift
class _GiftBurstPainter extends CustomPainter {
  final double progress;
  final Color color;

  _GiftBurstPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;

    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.width * 0.48;
    final currentRadius = maxRadius * progress;
    final alpha = (1.0 - progress).clamp(0.0, 1.0);

    final paint = Paint()
      ..color = color.withValues(alpha: alpha)
      ..style = PaintingStyle.fill;

    // Draw 8 sparkle stars expanding outwards
    const count = 8;
    for (int i = 0; i < count; i++) {
      final angle = (i * 2 * math.pi / count) + (progress * 0.5);
      final x = center.dx + currentRadius * math.cos(angle);
      final y = center.dy + currentRadius * math.sin(angle);
      final starSize = (6.0 * (1.0 - progress * 0.5)).clamp(2.0, 6.0);

      canvas.drawCircle(Offset(x, y), starSize * 0.6, paint);
      // Sparkle cross
      final linePaint = Paint()
        ..color = Colors.white.withValues(alpha: alpha)
        ..strokeWidth = 1.5;
      canvas.drawLine(Offset(x - starSize, y), Offset(x + starSize, y), linePaint);
      canvas.drawLine(Offset(x, y - starSize), Offset(x, y + starSize), linePaint);
    }

    // Outer expanding shockwave ring
    final ringPaint = Paint()
      ..color = color.withValues(alpha: alpha * 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 * (1.0 - progress);
    canvas.drawCircle(center, currentRadius * 0.9, ringPaint);
  }

  @override
  bool shouldRepaint(covariant _GiftBurstPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
