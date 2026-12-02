/// Backend configuration.
///
/// The app connects to the Tivoo backend via [baseUrl].
/// Default:
/// - Temporary live cloud server hosted on Render: https://tivoo-backend.onrender.com
/// - Custom: `flutter run --dart-define=TIVOO_API_URL=http://<IP_OR_DOMAIN>:8080`
class ApiConfig {
  ApiConfig._();

  static const String _envUrl = String.fromEnvironment('TIVOO_API_URL');

  /// Live temporary server hosted on Render
  static const String renderBackendUrl = 'https://tivoo-backend.onrender.com';

  static String get baseUrl {
    if (_envUrl.isNotEmpty) return _envUrl;
    return renderBackendUrl;
  }

  static bool get hasBackend => true;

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

  /// Largest video accepted for upload (matches the server limit).
  static const int maxUploadBytes = 2 * 1024 * 1024 * 1024;
}
