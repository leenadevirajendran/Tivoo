import 'package:flutter/widgets.dart';

/// Tracks which full-screen page is on top of the root navigator.
///
/// Native Android video surfaces (used on Android 9 and older) can keep drawing over a page that
/// was opened on top of them. Video widgets use [isCovered] to remove themselves as soon as
/// another page opens. Bottom sheets and dialogs don't count, so a reel keeps playing under
/// its comments.
class PageRouteTracker extends NavigatorObserver {
  PageRouteTracker._();
  static final PageRouteTracker instance = PageRouteTracker._();

  final List<Route<dynamic>> _pages = [];

  /// The top full-screen page; changes whenever a page is pushed or popped.
  final ValueNotifier<Route<dynamic>?> topPage = ValueNotifier<Route<dynamic>?>(null);

  /// True when [route] is a page with another page opened above it.
  bool isCovered(Route<dynamic>? route) {
    final top = topPage.value;
    if (route == null || top == null || route is! PageRoute) return false;
    return _pages.contains(route) && !identical(route, top);
  }

  void _sync() => topPage.value = _pages.isEmpty ? null : _pages.last;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) {
      _pages.add(route);
      _sync();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_pages.remove(route)) _sync();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_pages.remove(route)) _sync();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _pages.indexOf(oldRoute);
    if (index >= 0) _pages.removeAt(index);
    if (newRoute is PageRoute) {
      _pages.insert(index >= 0 ? index : _pages.length, newRoute);
    }
    _sync();
  }
}
