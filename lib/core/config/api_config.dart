import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Backend configuration with Primary Hostinger VPS and Secondary Render failover.
///
/// Always prefers [primaryBackendUrl] (`http://72.62.66.99` unless overridden via
/// `--dart-define=TIVOO_API_URL=...`) and falls back to [secondaryBackendUrl]
/// (`https://tivoo-backend.onrender.com`) only when the VPS fails or is unreachable.
/// Periodically probes Primary so traffic automatically returns to the VPS once it recovers.
class ApiConfig {
  ApiConfig._();

  static const String _envPrimaryUrl = String.fromEnvironment('TIVOO_API_URL');
  static const String _envSecondaryUrl =
      String.fromEnvironment('TIVOO_SECONDARY_API_URL');

  /// Primary production backend hosted on Hostinger VPS.
  static const String primaryVpsUrl = 'http://72.62.66.99';

  /// Secondary failover backend hosted on Render.
  static const String secondaryRenderUrl = 'https://tivoo-backend.onrender.com';

  static String get primaryBackendUrl =>
      _normalizeBase(_envPrimaryUrl.isNotEmpty ? _envPrimaryUrl : primaryVpsUrl);

  static String get secondaryBackendUrl => _normalizeBase(
    _envSecondaryUrl.isNotEmpty ? _envSecondaryUrl : secondaryRenderUrl,
  );

  /// Kept for compatibility with existing callers/docs.
  static String get renderBackendUrl => secondaryBackendUrl;

  static String _activeBaseUrl = primaryBackendUrl;
  static DateTime? _lastFailoverAt;
  static DateTime? _lastRecoveryProbeAt;
  static Future<String>? _probeInFlight;

  /// How often to check whether a failed Primary VPS has recovered while on Render.
  static const Duration primaryRecoveryInterval = Duration(seconds: 60);

  /// Currently selected backend URL (defaults to Primary Hostinger VPS).
  static String get baseUrl => _activeBaseUrl;

  /// True when the app is temporarily failing over to Render.
  static bool get isUsingFailover => _activeBaseUrl != primaryBackendUrl;

  static bool get hasBackend => true;

  /// Resets the active backend to the Primary Hostinger VPS.
  static void resetToPrimary() {
    _activeBaseUrl = primaryBackendUrl;
    _lastFailoverAt = null;
    _lastRecoveryProbeAt = null;
  }

  /// Switches active requests to the Secondary Render server.
  static void failoverToSecondary() {
    if (_activeBaseUrl != secondaryBackendUrl) {
      debugPrint(
        '[ApiConfig] Primary VPS unavailable ($primaryBackendUrl); failing over to $secondaryBackendUrl',
      );
    }
    _activeBaseUrl = secondaryBackendUrl;
    _lastFailoverAt = DateTime.now();
  }

  /// True when we have been on Render long enough to check if the VPS is back online.
  static bool get shouldProbePrimaryRecovery {
    if (!isUsingFailover) return false;
    final refTime = _lastRecoveryProbeAt ?? _lastFailoverAt;
    if (refTime == null) return true;
    return DateTime.now().difference(refTime) >= primaryRecoveryInterval;
  }

  /// Probes Primary VPS `/api/health` and keeps it as main when reachable.
  /// If Primary fails, switches cleanly to Secondary Render.
  static Future<String> selectHealthyBaseUrl({
    http.Client? client,
    bool forceRecheck = false,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    if (_probeInFlight != null && !forceRecheck) {
      return _probeInFlight!;
    }

    final future = _runHealthProbe(client: client, timeout: timeout);
    _probeInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_probeInFlight, future)) {
        _probeInFlight = null;
      }
    }
  }

  static Future<String> _runHealthProbe({
    http.Client? client,
    required Duration timeout,
  }) async {
    final ownClient = client == null;
    final effectiveClient = client ?? http.Client();
    _lastRecoveryProbeAt = DateTime.now();
    try {
      final primaryUri = Uri.parse('$primaryBackendUrl/api/health');
      final res = await effectiveClient.get(primaryUri).timeout(timeout);
      if (res.statusCode < 500) {
        if (isUsingFailover) {
          debugPrint('[ApiConfig] Primary VPS recovered ($primaryBackendUrl)');
        }
        resetToPrimary();
        return _activeBaseUrl;
      }
    } catch (e) {
      debugPrint('[ApiConfig] Primary VPS health check failed: $e');
    } finally {
      if (ownClient) {
        effectiveClient.close();
      }
    }

    failoverToSecondary();
    return _activeBaseUrl;
  }

  /// Rewrites [uri] from Primary <-> Secondary when its origin matches one of our backends.
  static Uri rewriteUriOrigin(Uri uri, String targetBaseUrl) {
    final primaryUri = Uri.parse(primaryBackendUrl);
    final secondaryUri = Uri.parse(secondaryBackendUrl);
    final isKnownBackend = _sameOrigin(uri, primaryUri) || _sameOrigin(uri, secondaryUri);
    if (!isKnownBackend) return uri;

    final target = Uri.parse(_normalizeBase(targetBaseUrl));
    final targetPrefix = target.path.endsWith('/')
        ? target.path.substring(0, target.path.length - 1)
        : target.path;
    final nextPath = targetPrefix.isEmpty || uri.path.startsWith(targetPrefix)
        ? uri.path
        : '$targetPrefix${uri.path}';

    return uri.replace(
      scheme: target.scheme,
      host: target.host,
      port: target.hasPort ? target.port : (target.scheme == 'https' ? 443 : 80),
      path: nextPath,
    );
  }

  static bool isPrimaryUri(Uri uri) =>
      _sameOrigin(uri, Uri.parse(primaryBackendUrl));

  static bool _sameOrigin(Uri a, Uri b) {
    final portA = a.hasPort ? a.port : (a.scheme == 'https' ? 443 : 80);
    final portB = b.hasPort ? b.port : (b.scheme == 'https' ? 443 : 80);
    return a.scheme.toLowerCase() == b.scheme.toLowerCase() &&
        a.host.toLowerCase() == b.host.toLowerCase() &&
        portA == portB;
  }

  static String _normalizeBase(String url) {
    final trimmed = url.trim();
    if (trimmed.endsWith('/')) {
      return trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  /// Resolves a backend media URL (which may be a relative `/media/...` path) to an absolute URL.
  static String resolveMediaUrl(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('assets/') ||
        trimmed.startsWith('blob:') ||
        trimmed.startsWith('file://')) {
      return trimmed;
    }
    if (trimmed.startsWith('/')) {
      return '$baseUrl$trimmed';
    }
    return '$baseUrl/$trimmed';
  }

  /// WebSocket base URL corresponding to the current HTTP baseUrl.
  static String get wsBaseUrl {
    final base = baseUrl;
    if (base.startsWith('https://')) {
      return base.replaceFirst('https://', 'wss://');
    } else if (base.startsWith('http://')) {
      return base.replaceFirst('http://', 'ws://');
    }
    return 'wss://$base';
  }

  /// Largest original video that can be picked. Large files are compressed before upload.
  static const int maxUploadBytes = 2 * 1024 * 1024 * 1024;

  /// Largest file the server accepts after compression (backend `MAX_VIDEO_UPLOAD_MB`).
  static const int maxServerVideoBytes = 500 * 1024 * 1024;
}
