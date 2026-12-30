import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/api_config.dart';
import '../../../../core/constants/app_assets.dart';
import '../../domain/models/home_banner.dart';
import '../../../../core/theme/luxe_theme.dart';

class _Slide {
  /// Built-in artwork, or [imageUrl] for banners from the admin panel.
  final String? image;
  final String? imageUrl;
  final String tag;
  final IconData tagIcon;
  final List<Color> tagColors;
  final String title;
  final String highlight;
  final String subtitle;
  final String cta;
  final IconData ctaIcon;
  final String linkType;
  final String linkValue;

  const _Slide({
    this.image,
    this.imageUrl,
    required this.tag,
    required this.tagIcon,
    required this.tagColors,
    required this.title,
    required this.highlight,
    required this.subtitle,
    required this.cta,
    required this.ctaIcon,
    required this.linkType,
    this.linkValue = '',
  });

  factory _Slide.fromBanner(HomeBanner b) {
    final (icon, colors, ctaIcon) = switch (b.linkType) {
      BannerLink.pk => (Icons.bolt_rounded, const [Color(0xFFFF4FB8), Color(0xFF4F8BFF)], Icons.sports_kabaddi_rounded),
      BannerLink.wallet => (
        Icons.auto_awesome_rounded,
        const [LuxeColors.goldDeep, LuxeColors.gold],
        Icons.card_giftcard_rounded,
      ),
      BannerLink.live => (Icons.sensors_rounded, const [Color(0xFFFF2D55), LuxeColors.pink], Icons.play_arrow_rounded),
      _ => (Icons.star_rounded, const [Color(0xFFFF2D55), LuxeColors.pink], Icons.arrow_forward_rounded),
    };
    return _Slide(
      imageUrl: b.imageUrl,
      tag: b.tag,
      tagIcon: icon,
      tagColors: colors,
      title: b.title,
      highlight: b.highlight,
      subtitle: b.subtitle,
      cta: b.ctaText,
      ctaIcon: ctaIcon,
      linkType: b.linkType,
      linkValue: b.linkValue,
    );
  }
}

/// Built-in slides, shown when the admin panel has no active banners. Only real numbers.
List<_Slide> _builtInSlides(int livesNow) => [
  _Slide(
    image: AppAssets.bannerLive,
    tag: 'LIVE NOW',
    tagIcon: Icons.sensors_rounded,
    tagColors: const [Color(0xFFFF2D55), LuxeColors.pink],
    title: 'Real People',
    highlight: 'Live Moments',
    subtitle: livesNow > 0 ? '$livesNow live right now' : 'Be the first to go live',
    cta: livesNow > 0 ? 'Watch Now' : 'Start a Live',
    ctaIcon: livesNow > 0 ? Icons.play_arrow_rounded : Icons.videocam_rounded,
    linkType: livesNow > 0 ? BannerLink.live : BannerLink.goLive,
  ),
  const _Slide(
    image: AppAssets.bannerPk,
    tag: 'PK BATTLE',
    tagIcon: Icons.bolt_rounded,
    tagColors: [Color(0xFFFF4FB8), Color(0xFF4F8BFF)],
    title: 'Battle of',
    highlight: 'the Stars',
    subtitle: 'Pick a side & send power',
    cta: 'Join PK',
    ctaIcon: Icons.sports_kabaddi_rounded,
    linkType: BannerLink.pk,
  ),
  const _Slide(
    image: AppAssets.bannerGifts,
    tag: '3D GIFTS',
    tagIcon: Icons.auto_awesome_rounded,
    tagColors: [LuxeColors.goldDeep, LuxeColors.gold],
    title: 'Send 3D Gifts',
    highlight: 'Win Rewards',
    subtitle: 'Crowns, castles & rockets',
    cta: 'Get Coins',
    ctaIcon: Icons.card_giftcard_rounded,
    linkType: BannerLink.wallet,
  ),
];

/// Hero carousel: full-bleed banner artwork with parallax between slides and a slow
/// zoom on the active one, a tag chip, title with a gold script highlight, subtitle and
/// a gold call-to-action. Dots sit under the card.
///
/// Shows the banners made in the admin panel; with none, the built-in slides. A tap calls
/// [onLink] with the slide's link (see [BannerLink]).
class HomeHeroBanner extends ConsumerStatefulWidget {
  final void Function(String linkType, String linkValue) onLink;
  final int livesNow;
  const HomeHeroBanner({super.key, required this.onLink, this.livesNow = 0});

  @override
  ConsumerState<HomeHeroBanner> createState() => _HomeHeroBannerState();
}

class _HomeHeroBannerState extends ConsumerState<HomeHeroBanner> with SingleTickerProviderStateMixin {
  final PageController _pages = PageController();
  Timer? _auto;
  int _index = 0;
  List<_Slide> _slides = const [];

  @override
  void initState() {
    super.initState();
    _auto = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_pages.hasClients || _slides.length < 2) return;
      _pages.animateToPage(
        (_index + 1) % _slides.length,
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final slide in _builtInSlides(0)) {
      precacheImage(AssetImage(slide.image!), context);
    }
  }

  @override
  void dispose() {
    _auto?.cancel();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final banners = ref.watch(homeBannersProvider).valueOrNull ?? const <HomeBanner>[];
    _slides = banners.isNotEmpty ? banners.map(_Slide.fromBanner).toList() : _builtInSlides(widget.livesNow);
    if (_index >= _slides.length) _index = 0;
    final width = MediaQuery.sizeOf(context).width;
    return Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 280),
          child: AspectRatio(
            aspectRatio: width >= 600 ? 2.8 : 2.2,
            child: Container(
              padding: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [LuxeColors.goldLight, LuxeColors.gold, LuxeColors.violet, LuxeColors.blue],
                  stops: [0, 0.25, 0.65, 1],
                ),
                boxShadow: const [
                  BoxShadow(color: Color(0x55FFC928), blurRadius: 18, offset: Offset(-4, 4)),
                  BoxShadow(color: Color(0x557B4DFF), blurRadius: 18, offset: Offset(4, 4)),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20.5),
                child: PageView.builder(
                  controller: _pages,
                  itemCount: _slides.length,
                  physics: const BouncingScrollPhysics(),
                  onPageChanged: (i) {
                    setState(() => _index = i);
                  },
                  itemBuilder: (_, i) => GestureDetector(
                    key: Key('home_banner_$i'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => widget.onLink(_slides[i].linkType, _slides[i].linkValue),
                    child: _SlideView(slide: _slides[i]),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < _slides.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _index ? 22 : 7,
                height: 6,
                decoration: BoxDecoration(
                  gradient: i == _index ? LuxeColors.goldGradient : null,
                  color: i == _index ? null : Colors.white24,
                  borderRadius: BorderRadius.circular(3),
                  boxShadow: i == _index ? const [BoxShadow(color: Color(0x99FFC928), blurRadius: 6)] : null,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _SlideView extends StatelessWidget {
  final _Slide slide;

  const _SlideView({required this.slide});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final h = c.maxHeight;
        final w = c.maxWidth;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (slide.imageUrl != null)
              CachedNetworkImage(
                imageUrl: ApiConfig.resolveMediaUrl(slide.imageUrl!),
                fit: BoxFit.cover,
                placeholder: (_, _) => const ColoredBox(color: LuxeColors.bgTop),
                errorWidget: (_, _, _) => const ColoredBox(color: LuxeColors.bgTop),
              )
            else
              Image.asset(
                slide.image!,
                fit: BoxFit.cover,
                alignment: Alignment.center,
                errorBuilder: (_, _, _) => const ColoredBox(color: LuxeColors.bgTop),
              ),
            // Bottom vignette
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0x660A0820)],
                  stops: [0.55, 1],
                ),
              ),
            ),
            Positioned(
              left: h * 0.09,
              top: h * 0.09,
              bottom: h * 0.09,
              width: w * 0.58,
              child: DefaultTextStyle.merge(
                style: const TextStyle(fontFamily: 'Poppins'),
                child: _Copy(slide: slide, h: h),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Copy extends StatelessWidget {
  final _Slide slide;
  final double h;
  const _Copy({required this.slide, required this.h});

  @override
  Widget build(BuildContext context) {
    const shadow = [Shadow(color: Color(0xCC000000), blurRadius: 8, offset: Offset(0, 2))];
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Tag chip
          if (slide.tag.isNotEmpty) ...[
            Container(
              padding: EdgeInsets.symmetric(horizontal: h * 0.05, vertical: h * 0.015),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: slide.tagColors),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [BoxShadow(color: slide.tagColors.first.withValues(alpha: 0.55), blurRadius: 10)],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(slide.tagIcon, color: Colors.white, size: h * 0.075),
                  SizedBox(width: h * 0.02),
                  Text(
                    slide.tag,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: h * 0.058,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: h * 0.05),
          ],
          if (slide.title.isNotEmpty)
            Text(
              slide.title,
              style: TextStyle(
                color: Colors.white,
                fontSize: h * 0.12,
                fontWeight: FontWeight.w700,
                height: 1.05,
                shadows: shadow,
              ),
            ),
          if (slide.highlight.isNotEmpty)
            LuxeGoldText(
              slide.highlight,
              style: TextStyle(
                fontFamily: 'Pacifico',
                fontSize: h * 0.115,
                height: 1.35,
                shadows: const [Shadow(color: Color(0x99FFC928), blurRadius: 10)],
              ),
            ),
          if (slide.subtitle.isNotEmpty)
            Text(
              slide.subtitle,
              style: TextStyle(color: const Color(0xFFDCD6F5), fontSize: h * 0.062, shadows: shadow),
            ),
          if (slide.cta.isNotEmpty) ...[
            SizedBox(height: h * 0.06),
            // Call to action
            Container(
              padding: EdgeInsets.fromLTRB(h * 0.05, h * 0.025, h * 0.06, h * 0.025),
              decoration: LuxeDecor.goldButton(radius: 30),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(slide.ctaIcon, color: const Color(0xFF241500), size: h * 0.08),
                  SizedBox(width: h * 0.02),
                  Text(
                    slide.cta,
                    style: TextStyle(color: const Color(0xFF241500), fontSize: h * 0.065, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(width: h * 0.02),
                  Icon(Icons.arrow_forward_rounded, color: const Color(0xFF241500), size: h * 0.07),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
