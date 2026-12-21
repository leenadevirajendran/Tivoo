import 'package:flutter/material.dart';

import '../../../../core/theme/luxe_theme.dart';
import '../../domain/models/live_filter.dart';

/// Colour matrices for the live filters. They run on the GPU as one cheap pass, so they stay
/// smooth on older phones. The host and every viewer use the same values, so everyone sees the
/// same picture.
const Map<LiveFilter, List<double>> _matrices = {
  LiveFilter.warm: [
    1.10, 0.04, 0.00, 0, 8, //
    0.02, 1.02, 0.00, 0, 4,
    0.00, 0.00, 0.88, 0, -4,
    0, 0, 0, 1, 0,
  ],
  LiveFilter.cool: [
    0.90, 0.00, 0.02, 0, -4, //
    0.00, 1.00, 0.04, 0, 0,
    0.02, 0.06, 1.12, 0, 10,
    0, 0, 0, 1, 0,
  ],
  LiveFilter.vintage: [
    0.62, 0.32, 0.10, 0, 14, //
    0.30, 0.56, 0.10, 0, 8,
    0.24, 0.26, 0.40, 0, 4,
    0, 0, 0, 1, 0,
  ],
  LiveFilter.mono: [
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ],
  LiveFilter.glow: [
    1.16, 0.00, 0.00, 0, 12, //
    0.00, 1.12, 0.00, 0, 12,
    0.00, 0.00, 1.10, 0, 14,
    0, 0, 0, 1, 0,
  ],
  // Soft beauty tone: lower contrast, a little lift and a gentle rosy warmth.
  LiveFilter.soft: [
    0.92, 0.04, 0.02, 0, 22, //
    0.02, 0.90, 0.02, 0, 16,
    0.02, 0.02, 0.88, 0, 18,
    0, 0, 0, 1, 0,
  ],
};

/// Draws [child] (the camera or the host's video) with [filter] on top.
class LiveFilterView extends StatelessWidget {
  const LiveFilterView({super.key, required this.filter, required this.child});

  final LiveFilter filter;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final matrix = _matrices[filter];
    Widget view = matrix == null ? child : ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: child);
    if (filter.isFrame) {
      view = Stack(
        fit: StackFit.expand,
        children: [
          view,
          IgnorePointer(child: _Frame(filter: filter)),
        ],
      );
    }
    return view;
  }
}

class _Frame extends StatelessWidget {
  const _Frame({required this.filter});

  final LiveFilter filter;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final stroke = (width * 0.016).clamp(4.0, 8.0);
    final gold = filter == LiveFilter.frameGold;
    final colors = gold
        ? const [Color(0xFFFFE29A), LuxeColors.gold, Color(0xFFB8862B), LuxeColors.gold]
        : const [Color(0xFFFF2DC0), Color(0xFF7B5CFF), Color(0xFF00E5FF), Color(0xFFFF2DC0)];
    return CustomPaint(painter: _FramePainter(colors: colors, stroke: stroke, glow: !gold));
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter({required this.colors, required this.stroke, required this.glow});

  final List<Color> colors;
  final double stroke;
  final bool glow;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = stroke / 2 + 2;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(inset, inset, size.width - inset * 2, size.height - inset * 2),
      Radius.circular(stroke * 3),
    );
    final shader = SweepGradient(colors: colors).createShader(Offset.zero & size);
    if (glow) {
      canvas.drawRRect(
        rect,
        Paint()
          ..shader = shader
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke * 2.2
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
    }
    canvas.drawRRect(
      rect,
      Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.stroke != stroke || old.glow != glow || old.colors != colors;
}

/// The host's filter row: round previews of each filter, the chosen one ringed in gold.
class LiveFilterPicker extends StatelessWidget {
  const LiveFilterPicker({super.key, required this.selected, required this.onSelected});

  final LiveFilter selected;
  final ValueChanged<LiveFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final size = (width * 0.13).clamp(44.0, 56.0);
    return SizedBox(
      height: size + 30,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: LiveFilter.values.length,
        separatorBuilder: (context, index) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final filter = LiveFilter.values[index];
          final isSelected = filter == selected;
          return Semantics(
            button: true,
            selected: isSelected,
            label: '${filter.label} filter',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelected(filter),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: size,
                    height: size,
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected ? LuxeColors.gold : Colors.white.withValues(alpha: 0.35),
                        width: isSelected ? 2.5 : 1,
                      ),
                    ),
                    child: ClipOval(child: _Swatch(filter: filter)),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    filter.label,
                    maxLines: 1,
                    style: TextStyle(
                      color: isSelected ? LuxeColors.gold : Colors.white,
                      fontSize: 11,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      shadows: const [Shadow(color: Colors.black54, blurRadius: 4)],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A small sample picture (a skin-tone gradient) with the filter applied, so each circle
/// shows what the filter does.
class _Swatch extends StatelessWidget {
  const _Swatch({required this.filter});

  final LiveFilter filter;

  @override
  Widget build(BuildContext context) {
    if (filter == LiveFilter.none) {
      return const ColoredBox(
        color: Color(0x66000000),
        child: Center(child: Icon(Icons.block_rounded, color: Colors.white70, size: 20)),
      );
    }
    const sample = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF3C9A8), Color(0xFFC98C6B), Color(0xFF6A7FB0)],
        ),
      ),
    );
    return LiveFilterView(filter: filter, child: sample);
  }
}
