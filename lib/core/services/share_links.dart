import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

/// What a https://tivoo.in link points at.
enum ShareLinkKind { live, room, reel, profile }

@immutable
class ShareLinkTarget {
  final ShareLinkKind kind;

  /// Room id, reel id or username.
  final String value;

  const ShareLinkTarget(this.kind, this.value);

  @override
  bool operator ==(Object other) =>
      other is ShareLinkTarget && other.kind == kind && other.value == value;

  @override
  int get hashCode => Object.hash(kind, value);

  @override
  String toString() => 'ShareLinkTarget(${kind.name}, $value)';
}

/// Share links on tivoo.in. The server shows a preview page for each one, and Android
/// opens them straight in the app (see AndroidManifest.xml and /.well-known/assetlinks.json).
class ShareLinks {
  ShareLinks._();

  static const String base = 'https://tivoo.in';
  static const Set<String> _hosts = {'tivoo.in', 'www.tivoo.in'};

  static String live(String roomId) => '$base/live/${Uri.encodeComponent(roomId)}';
  static String room(String roomId) => '$base/room/${Uri.encodeComponent(roomId)}';
  static String reel(String videoId) => '$base/reel/${Uri.encodeComponent(videoId)}';
  static String profile(String username) =>
      '$base/u/${Uri.encodeComponent(username.trim().replaceFirst('@', ''))}';

  /// The target of a tivoo.in link, or null for anything else.
  static ShareLinkTarget? parse(Uri uri) {
    if (uri.scheme != 'https' && uri.scheme != 'http') return null;
    if (!_hosts.contains(uri.host.toLowerCase())) return null;
    final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();
    if (parts.length < 2) return null;
    var value = parts[1].trim();
    if (value.isEmpty) return null;
    switch (parts[0].toLowerCase()) {
      case 'live':
        return ShareLinkTarget(ShareLinkKind.live, value);
      case 'room':
        return ShareLinkTarget(ShareLinkKind.room, value);
      case 'reel':
      case 'video':
        return ShareLinkTarget(ShareLinkKind.reel, value);
      case 'u':
      case 'profile':
        value = value.replaceFirst('@', '');
        return value.isEmpty ? null : ShareLinkTarget(ShareLinkKind.profile, value);
    }
    return null;
  }
}

/// Links the phone hands to the app (on start or while it runs), kept until the main
/// screen is showing and can open them.
class DeepLinks {
  DeepLinks._();

  static final ValueNotifier<ShareLinkTarget?> pending = ValueNotifier(null);
  static StreamSubscription<Uri>? _sub;

  /// Starts listening once, for the whole app run. Includes the link that opened the app.
  static void start() {
    if (_sub != null) return;
    try {
      _sub = AppLinks().uriLinkStream.listen(
        receive,
        onError: (_) {},
      );
    } catch (_) {}
  }

  static void receive(Uri uri) {
    final target = ShareLinks.parse(uri);
    if (target != null) pending.value = target;
  }

  /// The waiting link, cleared so it opens only once.
  static ShareLinkTarget? take() {
    final target = pending.value;
    pending.value = null;
    return target;
  }
}
