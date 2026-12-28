import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/app_colors.dart';

/// Bright confirmation card that slides in under the status bar, above every screen and the
/// bottom navigation, so it is never hidden. Replaces plain snack bars for important results.
class TivooToast {
  TivooToast._();

  static OverlayEntry? _current;
  static Timer? _timer;
  static String? _tag;

  static void show(
    BuildContext context, {
    required String title,
    String? message,
    IconData icon = Icons.check_rounded,
    bool isError = false,
    Duration duration = const Duration(milliseconds: 2800),
    VoidCallback? onTap,
    String? tag,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    // An update to a banner already on screen (same [tag]) keeps its timer, so a run of
    // new messages can't keep it up forever.
    final keepTimer = tag != null && tag == _tag && _current != null && (_timer?.isActive ?? false);
    final timer = keepTimer ? _timer : null;
    if (keepTimer) {
      _timer = null;
      _removeEntry();
    } else {
      dismiss();
    }

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _ToastCard(
        title: title,
        message: message,
        icon: isError ? Icons.error_outline_rounded : icon,
        isError: isError,
        onDismiss: () {
          if (identical(_current, entry)) dismiss();
        },
        onTap: onTap == null
            ? null
            : () {
                if (identical(_current, entry)) dismiss();
                onTap();
              },
      ),
    );
    _current = entry;
    _tag = tag;
    overlay.insert(entry);
    _timer = timer ?? Timer(duration, dismiss);
  }

  static void dismiss() {
    _timer?.cancel();
    _timer = null;
    _tag = null;
    _removeEntry();
  }

  static void _removeEntry() {
    final entry = _current;
    _current = null;
    if (entry != null && entry.mounted) entry.remove();
  }
}

class _ToastCard extends StatefulWidget {
  final String title;
  final String? message;
  final IconData icon;
  final bool isError;
  final VoidCallback onDismiss;
  final VoidCallback? onTap;

  const _ToastCard({
    this.onTap,
    required this.title,
    required this.message,
    required this.icon,
    required this.isError,
    required this.onDismiss,
  });

  @override
  State<_ToastCard> createState() => _ToastCardState();
}

class _ToastCardState extends State<_ToastCard> with SingleTickerProviderStateMixin {
  late final AnimationController _in = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  )..forward();

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top + 10;
    final accent = widget.isError
        ? const LinearGradient(colors: [Color(0xFFFF6B6B), Color(0xFFE53935)])
        : AppColors.vipGoldGradient;
    final curve = CurvedAnimation(parent: _in, curve: Curves.easeOutCubic);

    return Positioned(
      top: top,
      left: 14,
      right: 14,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: FadeTransition(
              opacity: curve,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, -0.6), end: Offset.zero).animate(curve),
                child: Dismissible(
                  key: const ValueKey('tivoo_toast'),
                  direction: DismissDirection.up,
                  onDismissed: (_) => widget.onDismiss(),
                  child: GestureDetector(
                    onTap: widget.onTap ?? widget.onDismiss,
                    child: Material(
                      type: MaterialType.transparency,
                      child: Container(
                        padding: const EdgeInsets.all(1.2),
                        decoration: BoxDecoration(
                          gradient: accent,
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color: (widget.isError ? const Color(0xFFE53935) : AppColors.primaryYellow)
                                  .withValues(alpha: 0.28),
                              blurRadius: 24,
                              offset: const Offset(0, 8),
                            ),
                            const BoxShadow(color: Color(0x99000000), blurRadius: 18, offset: Offset(0, 6)),
                          ],
                        ),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(12, 11, 16, 11),
                          decoration: BoxDecoration(
                            color: const Color(0xFF16161C),
                            borderRadius: BorderRadius.circular(17),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(shape: BoxShape.circle, gradient: accent),
                                child: Icon(
                                  widget.icon,
                                  size: 20,
                                  color: widget.isError ? Colors.white : const Color(0xFF1A1400),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      widget.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        color: Colors.white,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (widget.message != null && widget.message!.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        widget.message!,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          color: const Color(0xFFD6D6DE),
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          height: 1.3,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
