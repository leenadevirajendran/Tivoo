import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';

/// Where a banner tap goes. Matches `linkType` of GET /api/home/banners
/// (backend banners module); `goLive` is only used by the built-in slides.
class BannerLink {
  static const none = 'none';
  static const live = 'live';
  static const goLive = 'go_live';
  static const pk = 'pk';
  static const chatRoom = 'chat_room';
  static const wallet = 'wallet';
  static const profile = 'profile';
  static const reel = 'reel';
  static const url = 'url';
}

/// A Home banner made in the admin panel. {viewers} and {lives} are filled in by the server.
class HomeBanner {
  final String id;
  final String imageUrl;
  final String tag;
  final String title;
  final String highlight;
  final String subtitle;
  final String ctaText;
  final String linkType;
  final String linkValue;

  const HomeBanner({
    required this.id,
    required this.imageUrl,
    this.tag = '',
    this.title = '',
    this.highlight = '',
    this.subtitle = '',
    this.ctaText = '',
    this.linkType = BannerLink.none,
    this.linkValue = '',
  });

  factory HomeBanner.fromJson(Map<String, dynamic> json) => HomeBanner(
    id: json['id']?.toString() ?? '',
    imageUrl: json['imageUrl']?.toString() ?? '',
    tag: json['tag']?.toString() ?? '',
    title: json['title']?.toString() ?? '',
    highlight: json['highlight']?.toString() ?? '',
    subtitle: json['subtitle']?.toString() ?? '',
    ctaText: json['ctaText']?.toString() ?? '',
    linkType: json['linkType']?.toString() ?? BannerLink.none,
    linkValue: json['linkValue']?.toString() ?? '',
  );
}

/// Loads the active banners. Any failure gives an empty list, so Home falls back to its
/// built-in slides instead of showing an error.
final homeBannersProvider = FutureProvider<List<HomeBanner>>((ref) async {
  try {
    final res = await TivooHttpClient.instance
        .get(Uri.parse('${ApiConfig.baseUrl}/api/home/banners'))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return const [];
    final data = jsonDecode(res.body);
    final list = data is Map<String, dynamic> ? data['banners'] : null;
    if (list is! List) return const [];
    return [
      for (final raw in list)
        if (raw is Map<String, dynamic>) HomeBanner.fromJson(raw),
    ].where((b) => b.imageUrl.isNotEmpty).toList();
  } catch (_) {
    return const [];
  }
});
