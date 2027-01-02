import 'package:flutter/material.dart';

import '../theme/luxe_theme.dart';

/// The Tivoo logo picture (crown, "Tivoo", play shape), made from the approved logo by
/// tool/branding/make_brand_assets.py. It keeps its own dark background with softly faded
/// edges, so it sits on Tivoo's dark screens without a box.
class TivooLogoImage extends StatelessWidget {
  final double height;
  const TivooLogoImage({super.key, required this.height});

  static const String asset = 'assets/branding/tivoo_logo.png';

  /// Width / height of the picture.
  static const double aspectRatio = 1131 / 736;

  @override
  Widget build(BuildContext context) => Image.asset(
        asset,
        height: height,
        width: height * aspectRatio,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        semanticLabel: 'Tivoo',
      );
}

/// The Tivoo logo with the optional "LIVE • CONNECT • BE REAL" tagline under it.
class LuxeTivooLogo extends StatelessWidget {
  /// The old wordmark's font size; the picture scales from it so callers keep their layout.
  final double size;
  final bool showTagline;

  /// Kept for older callers; the logo picture already has its play shape.
  final bool showEmblem;

  const LuxeTivooLogo({super.key, this.size = 34, this.showTagline = true, this.showEmblem = false});

  @override
  Widget build(BuildContext context) {
    final logo = TivooLogoImage(height: size * 1.9);
    if (!showTagline) return logo;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        logo,
        Transform.translate(
          offset: Offset(0, -size * 0.2),
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'LIVE '),
                _dot(),
                const TextSpan(text: ' CONNECT '),
                _dot(),
                const TextSpan(text: ' BE REAL'),
              ],
            ),
            style: TextStyle(
              color: LuxeColors.textMuted,
              fontSize: size * 0.2,
              fontWeight: FontWeight.w700,
              letterSpacing: size * 0.02,
              height: 1.0,
            ),
          ),
        ),
      ],
    );
  }

  static TextSpan _dot() => const TextSpan(
        text: '•',
        style: TextStyle(color: LuxeColors.gold),
      );
}
