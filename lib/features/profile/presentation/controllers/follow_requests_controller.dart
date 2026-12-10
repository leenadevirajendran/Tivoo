import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../domain/models/follow_relationship.dart';
import 'follow_controller.dart';

class FollowRequestsState {
  final List<FollowRelationship> requests;
  final bool isLoading;
  final String? errorMessage;
  final Set<String> processingIds;

  const FollowRequestsState({
    this.requests = const [],
    this.isLoading = false,
    this.errorMessage,
    this.processingIds = const {},
  });

  FollowRequestsState copyWith({
    List<FollowRelationship>? requests,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    Set<String>? processingIds,
  }) {
    return FollowRequestsState(
      requests: requests ?? this.requests,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      processingIds: processingIds ?? this.processingIds,
    );
  }
}

/// Manages incoming pending follow requests synced with /api/follows/requests.
class FollowRequestsController extends StateNotifier<FollowRequestsState> {
  final Ref _ref;
  final http.Client _httpClient;

  FollowRequestsController(
    this._ref, {
    http.Client? httpClient,
    bool autoFetch = true,
  })  : _httpClient = httpClient ?? TivooHttpClient.instance,
        super(const FollowRequestsState()) {
    if (autoFetch) {
      final token = _ref.read(authControllerProvider).accessToken;
      if (token != null && token.isNotEmpty) {
        fetchRequests(silent: true);
      }
    }
  }

  Future<String?> _getToken() async {
    final stateToken = _ref.read(authControllerProvider).accessToken;
    if (stateToken != null && stateToken.isNotEmpty) return stateToken;
    return SessionStorage.getAccessToken();
  }

  Future<void> fetchRequests({bool silent = false}) async {
    final token = await _getToken();
    if (token == null || token.isEmpty) {
      if (!silent) {
        state = state.copyWith(
          isLoading: false,
          errorMessage: 'Please log in to view follow requests.',
        );
      }
      return;
    }

    if (!silent) {
      state = state.copyWith(isLoading: true, clearError: true);
    }

    try {
      final res = await _httpClient
          .get(
            Uri.parse('${ApiConfig.baseUrl}/api/follows/requests'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final items =
            decoded is Map<String, dynamic> ? decoded['items'] : null;
        if (items is List) {
          final parsed = items
              .whereType<Map<String, dynamic>>()
              .map(FollowRelationship.fromJson)
              .toList();
          state = state.copyWith(
            requests: parsed,
            isLoading: false,
            clearError: true,
          );
          return;
        }
      }

      if (!silent || state.requests.isEmpty) {
        state = state.copyWith(
          isLoading: false,
          errorMessage: _extractError(res, 'Could not load follow requests.'),
        );
      } else {
        state = state.copyWith(isLoading: false);
      }
    } catch (e) {
      if (!silent || state.requests.isEmpty) {
        state = state.copyWith(
          isLoading: false,
          errorMessage: _formatNetworkError(e),
        );
      } else {
        state = state.copyWith(isLoading: false);
      }
    }
  }

  Future<bool> accept(
    String requesterId, {
    void Function(String message)? onMessage,
  }) async {
    state = state.copyWith(
      processingIds: {...state.processingIds, requesterId},
    );
    final ok = await _ref.read(followControllerProvider.notifier).acceptRequest(
          requesterId,
          onStatusNotify: onMessage,
        );
    final nextProcessing = {...state.processingIds}..remove(requesterId);
    if (ok) {
      state = state.copyWith(
        requests: state.requests.where((r) => r.userId != requesterId).toList(),
        processingIds: nextProcessing,
      );
    } else {
      state = state.copyWith(processingIds: nextProcessing);
    }
    return ok;
  }

  Future<bool> decline(
    String requesterId, {
    void Function(String message)? onMessage,
  }) async {
    state = state.copyWith(
      processingIds: {...state.processingIds, requesterId},
    );
    final ok = await _ref.read(followControllerProvider.notifier).declineRequest(
          requesterId,
          onStatusNotify: onMessage,
        );
    final nextProcessing = {...state.processingIds}..remove(requesterId);
    if (ok) {
      state = state.copyWith(
        requests: state.requests.where((r) => r.userId != requesterId).toList(),
        processingIds: nextProcessing,
      );
    } else {
      state = state.copyWith(processingIds: nextProcessing);
    }
    return ok;
  }

  String _extractError(http.Response res, String fallback) {
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) {
        for (final key in const ['error', 'message']) {
          final raw = decoded[key]?.toString().trim() ?? '';
          if (raw.isNotEmpty && raw.toLowerCase() != 'null') return raw;
        }
        final detail = decoded['detail'];
        if (detail is String &&
            detail.trim().isNotEmpty &&
            detail.trim().toLowerCase() != 'null') {
          return detail.trim();
        }
      }
    } catch (_) {}
    if (res.statusCode >= 500) {
      return 'Server is temporarily unavailable. Please try again.';
    }
    return '$fallback (Error ${res.statusCode})';
  }

  String _formatNetworkError(Object error) {
    final str = error.toString().toLowerCase();
    if (str.contains('socketexception') ||
        str.contains('failed host lookup') ||
        str.contains('network is unreachable')) {
      return 'No internet connection. Please check your Wi-Fi or mobile data.';
    }
    if (str.contains('timeout') || str.contains('timed out')) {
      return 'Request timed out. Please try again.';
    }
    return 'Unable to connect to the server. Please try again.';
  }
}

final followRequestsProvider =
    StateNotifierProvider<FollowRequestsController, FollowRequestsState>((ref) {
  return FollowRequestsController(ref);
});

final pendingFollowRequestsCountProvider = Provider<int>((ref) {
  return ref.watch(followRequestsProvider).requests.length;
});
