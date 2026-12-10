import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';

/// Shared HTTP client that prefers Primary Hostinger VPS (`72.62.66.99`)
/// and transparently fails over to Secondary Render when the VPS fails.
class TivooHttpClient extends http.BaseClient {
  static final TivooHttpClient instance = TivooHttpClient();

  final http.Client _inner;

  TivooHttpClient({http.Client? inner}) : _inner = inner ?? http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    // Periodically check if Primary VPS recovered when running on Secondary.
    if (ApiConfig.shouldProbePrimaryRecovery &&
        !request.url.path.endsWith('/api/health')) {
      unawaited(ApiConfig.selectHealthyBaseUrl(client: _inner));
    }

    // If a caller constructed a URI using Primary before failover happened,
    // point this attempt straight to the active backend.
    final activeBase = ApiConfig.baseUrl;
    final firstUri = ApiConfig.rewriteUriOrigin(request.url, activeBase);
    final sendingToPrimary = ApiConfig.isPrimaryUri(firstUri);

    if (firstUri != request.url && request is http.Request) {
      final rewritten = _cloneRequest(request, firstUri);
      return _sendWithFailover(rewritten, sendingToPrimary: sendingToPrimary);
    }

    return _sendWithFailover(request, sendingToPrimary: sendingToPrimary);
  }

  Future<http.StreamedResponse> _sendWithFailover(
    http.BaseRequest request, {
    required bool sendingToPrimary,
  }) async {
    try {
      final response = await _inner.send(request);
      if (sendingToPrimary && _isServerDownStatus(response.statusCode)) {
        ApiConfig.failoverToSecondary();
        if (request is http.Request) {
          await response.stream.drain<void>();
          final secondaryUri = ApiConfig.rewriteUriOrigin(
            request.url,
            ApiConfig.secondaryBackendUrl,
          );
          return await _inner.send(_cloneRequest(request, secondaryUri));
        }
      }
      return response;
    } on Exception catch (e) {
      if (sendingToPrimary && _isConnectionFailure(e)) {
        debugPrint('[TivooHttpClient] Primary VPS request failed: $e');
        ApiConfig.failoverToSecondary();
        if (request is http.Request) {
          final secondaryUri = ApiConfig.rewriteUriOrigin(
            request.url,
            ApiConfig.secondaryBackendUrl,
          );
          return await _inner.send(_cloneRequest(request, secondaryUri));
        }
      }
      rethrow;
    }
  }

  static bool _isServerDownStatus(int statusCode) =>
      statusCode == 502 || statusCode == 503 || statusCode == 504;

  static bool _isConnectionFailure(Object error) {
    return error is SocketException ||
        error is TimeoutException ||
        error is HandshakeException ||
        error is HttpException ||
        error is http.ClientException;
  }

  static http.Request _cloneRequest(http.Request original, Uri nextUri) {
    final clone = http.Request(original.method, nextUri);
    clone.headers.addAll(original.headers);
    clone.followRedirects = original.followRedirects;
    clone.maxRedirects = original.maxRedirects;
    clone.persistentConnection = original.persistentConnection;
    clone.bodyBytes = original.bodyBytes;
    return clone;
  }

  /// Sends a pre-built [http.MultipartRequest] (used for image/video uploads).
  /// If currently targeting Primary VPS and a quick pre-check shows VPS is unreachable,
  /// fails over before streaming the multipart body so uploads go straight to Render.
  Future<http.StreamedResponse> sendMultipart(
    http.MultipartRequest Function(String baseUrl) buildRequest,
  ) async {
    final base = await ApiConfig.selectHealthyBaseUrl(client: _inner);
    return _inner.send(buildRequest(base));
  }
}
