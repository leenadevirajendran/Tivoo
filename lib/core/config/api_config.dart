/// Backend configuration. Everything (API, media and WebSockets) lives on one server.
///
/// Uses [vpsUrl] unless overridden at build time with `--dart-define=TIVOO_API_URL=...`
/// (for example a local backend during development).
class ApiConfig {
  ApiConfig._();

  static const String _envUrl = String.fromEnvironment('TIVOO_API_URL');

  /// Production backend and database on the Hostinger VPS, over HTTPS (wss:// for sockets).
  static const String vpsUrl = 'https://api.tivoo.in';

  /// Sign in with Google: the Web client ID (google-services.json, client_type 3). Google
  /// puts it in the sign-in proof so the server knows the proof was made for Tivoo.
  /// Public, not a secret; the server's GOOGLE_WEB_CLIENT_ID must match it.
  static const String googleWebClientId =
      '215021358568-r56oesll8hbssa2457vjo3d34lf74qm0.apps.googleusercontent.com';

  /// Old plain-HTTP addresses of the same server. Links that still use them are moved to HTTPS.
  static const List<String> _legacyHttpBases = ['http://72.62.66.99', 'http://api.tivoo.in'];

  /// Moves an old `http://` link to this server onto the HTTPS address; other links are unchanged.
  static String upgradeLegacyUrl(String url) {
    if (!baseUrl.startsWith('https://')) return url;
    for (final old in _legacyHttpBases) {
      if (url == old || url.startsWith('$old/')) return '$baseUrl${url.substring(old.length)}';
    }
    return url;
  }

  static final String baseUrl = _normalizeBase(_envUrl.isNotEmpty ? _envUrl : vpsUrl);

  static bool get hasBackend => true;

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
    if (trimmed.startsWith('http://')) return upgradeLegacyUrl(trimmed);
    if (trimmed.startsWith('https://') ||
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
