import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../config/api_config.dart';

/// Centralized WebSocket connection manager for Tivoo Live, PK Battles, and Direct Messages.
/// Handles auto-reconnection, ping heartbeats, authentication, and typed event dispatching.
class TivooWebSocketClient {
  final String path;
  final String? token;
  final void Function(String event, dynamic data)? onEvent;
  final void Function(bool isConnected)? onConnectionChanged;

  WebSocket? _socket;
  Timer? _pingTimer;
  Timer? _reconnectTimer;
  bool _isDisposed = false;
  bool _isConnected = false;
  int _reconnectAttempts = 0;

  TivooWebSocketClient({
    required this.path,
    this.token,
    this.onEvent,
    this.onConnectionChanged,
  }) {
    _connect();
  }

  bool get isConnected => _isConnected;

  Future<void> _connect() async {
    if (_isDisposed) return;

    try {
      final sep = path.contains('?') ? '&' : '?';
      final authQuery = (token != null && token!.isNotEmpty) ? '$sep' 'token=${Uri.encodeComponent(token!)}' : '';
      final fullUrl = '${ApiConfig.wsBaseUrl}$path$authQuery';

      _socket = await WebSocket.connect(
        fullUrl,
        headers: (token != null && token!.isNotEmpty) ? {'Authorization': 'Bearer $token'} : null,
      ).timeout(const Duration(seconds: 10));

      _isConnected = true;
      _reconnectAttempts = 0;
      onConnectionChanged?.call(true);

      _startPing();

      _socket!.listen(
        (message) {
          _handleMessage(message);
        },
        onError: (err) {
          debugPrint('[TivooWS] Error on $path: $err');
          _handleDisconnect();
        },
        onDone: () {
          debugPrint('[TivooWS] Disconnected from $path');
          _handleDisconnect();
        },
        cancelOnError: true,
      );
    } catch (e) {
      debugPrint('[TivooWS] Connect exception for $path: $e');
      if (!ApiConfig.isUsingFailover || ApiConfig.shouldProbePrimaryRecovery) {
        unawaited(ApiConfig.selectHealthyBaseUrl(forceRecheck: true));
      }
      _handleDisconnect();
    }
  }

  void _handleMessage(dynamic message) {
    try {
      final decoded = jsonDecode(message.toString());
      if (decoded is Map<String, dynamic>) {
        final event = decoded['event']?.toString() ?? decoded['type']?.toString() ?? 'message';
        final data = decoded['data'] ?? decoded;
        onEvent?.call(event, data);
      }
    } catch (_) {}
  }

  void _startPing() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (_isConnected && _socket != null && _socket!.readyState == WebSocket.open) {
        try {
          _socket!.add(jsonEncode({'type': 'ping'}));
        } catch (_) {}
      }
    });
  }

  void _handleDisconnect() {
    _isConnected = false;
    _pingTimer?.cancel();
    onConnectionChanged?.call(false);

    if (_isDisposed) return;

    _reconnectTimer?.cancel();
    _reconnectAttempts++;
    final delaySeconds = (_reconnectAttempts <= 5) ? (1 << _reconnectAttempts).clamp(1, 15) : 15;
    _reconnectTimer = Timer(Duration(seconds: delaySeconds), () {
      if (!_isDisposed && !_isConnected) {
        _connect();
      }
    });
  }

  /// Sends a JSON message frame to the active WebSocket channel.
  bool send(Map<String, dynamic> payload) {
    if (_isConnected && _socket != null && _socket!.readyState == WebSocket.open) {
      try {
        _socket!.add(jsonEncode(payload));
        return true;
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  /// Closes the socket and cancels any pending timers.
  void dispose() {
    _isDisposed = true;
    _isConnected = false;
    _pingTimer?.cancel();
    _reconnectTimer?.cancel();
    try {
      _socket?.close();
    } catch (_) {}
    _socket = null;
  }
}
