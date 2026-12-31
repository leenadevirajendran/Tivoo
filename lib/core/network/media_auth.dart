import 'dart:io';

import '../config/api_config.dart';

/// Sends the signed-in user's login with requests for reel files (`/media/videos/...`) on our
/// server. Private reels ("Only Me", "Followers only", private accounts) are only sent to
/// people allowed to watch them, so their files need the login like any other request.
///
/// The video player gets [headersFor]; pictures (thumbnails) get it through
/// [MediaAuthHttpOverrides], which every image download in the app goes through.
class MediaAuth {
  MediaAuth._();

  static String? _token;

  /// Kept in step by [SessionStorage] when the user signs in, refreshes or signs out.
  static void setToken(String? token) => _token = (token == null || token.isEmpty) ? null : token;

  /// True for reel files on our own server (nothing else gets the login).
  static bool isReelFile(Uri uri) {
    final base = Uri.tryParse(ApiConfig.baseUrl);
    if (base == null) return false;
    return uri.scheme == base.scheme &&
        uri.host == base.host &&
        uri.port == base.port &&
        uri.path.startsWith('/media/videos/');
  }

  /// Headers for the video player for [url]; empty unless it is one of our reel files.
  static Map<String, String> headersFor(String url) {
    final token = _token;
    if (token == null) return const {};
    final uri = Uri.tryParse(url);
    if (uri == null || !isReelFile(uri)) return const {};
    return {'Authorization': 'Bearer $token'};
  }
}

/// Adds the login to image and file downloads of reel files (see [MediaAuth]).
class MediaAuthHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _MediaAuthClient(super.createHttpClient(context));
}

class _MediaAuthClient implements HttpClient {
  _MediaAuthClient(this._inner);

  final HttpClient _inner;

  Future<HttpClientRequest> _withLogin(Future<HttpClientRequest> pending) async {
    final request = await pending;
    final headers = MediaAuth.headersFor(request.uri.toString());
    if (headers.isNotEmpty && request.headers.value(HttpHeaders.authorizationHeader) == null) {
      headers.forEach(request.headers.set);
    }
    return request;
  }

  @override
  Future<HttpClientRequest> open(String method, String host, int port, String path) =>
      _withLogin(_inner.open(method, host, port, path));
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => _withLogin(_inner.openUrl(method, url));
  @override
  Future<HttpClientRequest> get(String host, int port, String path) => _withLogin(_inner.get(host, port, path));
  @override
  Future<HttpClientRequest> getUrl(Uri url) => _withLogin(_inner.getUrl(url));
  @override
  Future<HttpClientRequest> head(String host, int port, String path) => _withLogin(_inner.head(host, port, path));
  @override
  Future<HttpClientRequest> headUrl(Uri url) => _withLogin(_inner.headUrl(url));
  @override
  Future<HttpClientRequest> post(String host, int port, String path) => _inner.post(host, port, path);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => _inner.postUrl(url);
  @override
  Future<HttpClientRequest> put(String host, int port, String path) => _inner.put(host, port, path);
  @override
  Future<HttpClientRequest> putUrl(Uri url) => _inner.putUrl(url);
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) => _inner.delete(host, port, path);
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => _inner.deleteUrl(url);
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) => _inner.patch(host, port, path);
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => _inner.patchUrl(url);

  @override
  bool get autoUncompress => _inner.autoUncompress;
  @override
  set autoUncompress(bool value) => _inner.autoUncompress = value;
  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;
  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;
  @override
  Duration get idleTimeout => _inner.idleTimeout;
  @override
  set idleTimeout(Duration value) => _inner.idleTimeout = value;
  @override
  int? get maxConnectionsPerHost => _inner.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? value) => _inner.maxConnectionsPerHost = value;
  @override
  String? get userAgent => _inner.userAgent;
  @override
  set userAgent(String? value) => _inner.userAgent = value;

  @override
  void addCredentials(Uri url, String realm, HttpClientCredentials credentials) =>
      _inner.addCredentials(url, realm, credentials);
  @override
  void addProxyCredentials(String host, int port, String realm, HttpClientCredentials credentials) =>
      _inner.addProxyCredentials(host, port, realm, credentials);
  @override
  set authenticate(Future<bool> Function(Uri url, String scheme, String? realm)? f) => _inner.authenticate = f;
  @override
  set authenticateProxy(Future<bool> Function(String host, int port, String scheme, String? realm)? f) =>
      _inner.authenticateProxy = f;
  @override
  set badCertificateCallback(bool Function(X509Certificate cert, String host, int port)? callback) =>
      _inner.badCertificateCallback = callback;
  @override
  set connectionFactory(Future<ConnectionTask<Socket>> Function(Uri url, String? proxyHost, int? proxyPort)? f) =>
      _inner.connectionFactory = f;
  @override
  set findProxy(String Function(Uri url)? f) => _inner.findProxy = f;
  @override
  set keyLog(Function(String line)? callback) => _inner.keyLog = callback;
  @override
  void close({bool force = false}) => _inner.close(force: force);
}
