import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import 'reel_actions.dart';

/// The round reel buttons (like, comments, share, sound) used by every reel screen.
const reelLikeColor = AppColors.accentPink;

/// Frosted-glass round button with an optional count under it; springs while pressed.
class ReelGlassAction extends StatefulWidget {
  final IconData icon;
  final double size;
  final String semantics;
  final VoidCallback onTap;
  final String? count;
  final bool highlighted;
  final double iconTurn;

  const ReelGlassAction({
    super.key,
    required this.icon,
    required this.size,
    required this.semantics,
    required this.onTap,
    this.count,
    this.highlighted = false,
    this.iconTurn = 0,
  });

  @override
  State<ReelGlassAction> createState() => _ReelGlassActionState();
}

class _ReelGlassActionState extends State<ReelGlassAction> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final on = widget.highlighted;
    Widget icon = Icon(widget.icon, color: on ? reelLikeColor : Colors.white, size: s * 0.5);
    if (widget.iconTurn != 0) icon = Transform.rotate(angle: widget.iconTurn, child: icon);

    return Semantics(
      button: true,
      label: widget.semantics,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedScale(
              scale: _pressed ? 0.88 : 1,
              duration: const Duration(milliseconds: 110),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: on ? reelLikeColor.withValues(alpha: 0.35) : const Color(0x55000000),
                      blurRadius: on ? 16 : 10,
                    ),
                  ],
                ),
                // Solid translucent fill instead of a blur: blurs cost a lot on older phones.
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: s,
                  height: s,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: 0.38),
                    border: Border.all(
                      color: on ? reelLikeColor.withValues(alpha: 0.75) : AppColors.primaryYellow.withValues(alpha: 0.30),
                      width: 1,
                    ),
                  ),
                  child: Center(child: icon),
                ),
              ),
            ),
            if (widget.count != null) ...[
              const SizedBox(height: 5),
              Text(widget.count!, style: reelFont(12, FontWeight.w700, shadow: true)),
            ],
          ],
        ),
      ),
    );
  }
}
