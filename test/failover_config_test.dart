import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tivoo/core/config/api_config.dart';
import 'package:tivoo/core/network/tivoo_http_client.dart';

void main() {
  setUp(() {
    ApiConfig.resetToPrimary();
  });

  tearDown(() {
    ApiConfig.resetToPrimary();
  });

  test('Primary backend defaults to Hostinger VPS 72.62.66.99', () {
    expect(ApiConfig.primaryBackendUrl, 'http://72.62.66.99');
    expect(ApiConfig.secondaryBackendUrl, 'https://tivoo-backend.onrender.com');
    expect(ApiConfig.baseUrl, 'http://72.62.66.99');
    expect(ApiConfig.wsBaseUrl, 'ws://72.62.66.99');
    expect(ApiConfig.isUsingFailover, isFalse);
  });

  test('selectHealthyBaseUrl keeps Primary VPS when healthy, fails over to Render on failure, and recovers back to VPS', () async {
    bool primaryHealthy = true;

    final client = MockClient((req) async {
      if (req.url.host == '72.62.66.99' && req.url.path == '/api/health') {
        if (primaryHealthy) {
          return http.Response(jsonEncode({'status': 'ok'}), 200);
        }
        throw const SocketException('Connection refused');
      }
      return http.Response(jsonEncode({'status': 'ok'}), 200);
    });

    // 1. Primary healthy -> stays on Hostinger VPS
    final initial = await ApiConfig.selectHealthyBaseUrl(client: client, forceRecheck: true);
    expect(initial, 'http://72.62.66.99');
    expect(ApiConfig.isUsingFailover, isFalse);

    // 2. Primary fails -> switches to Render secondary
    primaryHealthy = false;
    final failover = await ApiConfig.selectHealthyBaseUrl(client: client, forceRecheck: true);
    expect(failover, 'https://tivoo-backend.onrender.com');
    expect(ApiConfig.baseUrl, 'https://tivoo-backend.onrender.com');
    expect(ApiConfig.wsBaseUrl, 'wss://tivoo-backend.onrender.com');
    expect(ApiConfig.isUsingFailover, isTrue);

    // 3. Primary recovers -> switches back to Hostinger VPS as main server
    primaryHealthy = true;
    final recovered = await ApiConfig.selectHealthyBaseUrl(client: client, forceRecheck: true);
    expect(recovered, 'http://72.62.66.99');
    expect(ApiConfig.isUsingFailover, isFalse);
  });

  test('TivooHttpClient automatically retries failed Primary VPS request against Secondary Render', () async {
    final requestedHosts = <String>[];

    final inner = MockClient((req) async {
      requestedHosts.add(req.url.host);
      if (req.url.host == '72.62.66.99') {
        throw const SocketException('VPS unreachable');
      }
      return http.Response(jsonEncode({'ok': true}), 200);
    });

    final failoverClient = TivooHttpClient(inner: inner);
    final res = await failoverClient.get(
      Uri.parse('${ApiConfig.baseUrl}/api/live/rooms'),
    );

    expect(res.statusCode, 200);
    expect(requestedHosts, ['72.62.66.99', 'tivoo-backend.onrender.com']);
    expect(ApiConfig.baseUrl, 'https://tivoo-backend.onrender.com');
    expect(ApiConfig.isUsingFailover, isTrue);
  });

  test('TivooHttpClient fails over on 503 Bad Gateway from Primary VPS', () async {
    final requestedHosts = <String>[];

    final inner = MockClient((req) async {
      requestedHosts.add(req.url.host);
      if (req.url.host == '72.62.66.99') {
        return http.Response('Service Unavailable', 503);
      }
      return http.Response(jsonEncode({'ok': true}), 200);
    });

    final failoverClient = TivooHttpClient(inner: inner);
    final res = await failoverClient.post(
      Uri.parse('${ApiConfig.baseUrl}/api/auth/login'),
      body: jsonEncode({'email': 'a@b.com'}),
    );

    expect(res.statusCode, 200);
    expect(requestedHosts, ['72.62.66.99', 'tivoo-backend.onrender.com']);
    expect(ApiConfig.isUsingFailover, isTrue);
  });
}
