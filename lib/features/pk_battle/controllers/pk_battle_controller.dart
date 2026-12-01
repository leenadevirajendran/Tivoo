import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../../../../core/config/api_config.dart';
import '../../../../core/services/session_storage.dart';
import '../../../../core/services/tivoo_websocket_service.dart';
import '../../auth/presentation/controllers/auth_controller.dart';
import '../core/pk_models.dart';

class PkBattleState {
  final List<PkMatch> activeBattles;
  final PkMatch? currentBattle;
  final bool isInQueue;
  final bool isLoading;
  final String? errorMessage;

  const PkBattleState({
    this.activeBattles = const [],
    this.currentBattle,
    this.isInQueue = false,
    this.isLoading = false,
    this.errorMessage,
  });

  PkBattleState copyWith({
    List<PkMatch>? activeBattles,
    PkMatch? currentBattle,
    bool? isInQueue,
    bool? isLoading,
    String? errorMessage,
    bool clearBattle = false,
  }) {
    return PkBattleState(
      activeBattles: activeBattles ?? this.activeBattles,
      currentBattle: clearBattle ? null : (currentBattle ?? this.currentBattle),
      isInQueue: isInQueue ?? this.isInQueue,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

class PkBattleController extends StateNotifier<PkBattleState> {
  final Ref? _ref;
  TivooWebSocketClient? _pkWsClient;

  PkBattleController([this._ref]) : super(const PkBattleState()) {
    fetchActiveBattles();
  }

  Future<String?> _getToken() async {
    String? token = _ref?.read(authControllerProvider).accessToken;
    if (token == null || token.isEmpty) {
      token = await SessionStorage.getAccessToken();
    }
    return token;
  }

  /// Fetches active PK battles from MySQL via GET /api/pk/battles.
  Future<void> fetchActiveBattles() async {
    state = state.copyWith(isLoading: true);
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/pk/battles?status_filter=active');
      final res = await http.get(url).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic> && data['battles'] is List) {
          final serverBattles = (data['battles'] as List)
              .map((b) => PkMatch.fromBackend(b as Map<String, dynamic>, baseUrl: ApiConfig.baseUrl))
              .toList();

          state = state.copyWith(
            activeBattles: serverBattles.isNotEmpty ? serverBattles : [PkDemoData.featured],
            isLoading: false,
          );
          return;
        }
      }
    } catch (_) {}
    state = state.copyWith(isLoading: false);
  }

  /// Connects to real-time WebSocket /ws/pk/{battle_id} for score bar sync.
  void connectBattleWebSocket(String battleId) {
    _pkWsClient?.dispose();
    _pkWsClient = TivooWebSocketClient(
      path: '/ws/pk/$battleId',
      onEvent: (event, data) {
        if (!mounted) return;
        if ((event == 'pk.score' || event == 'pk.update') && data is Map<String, dynamic>) {
          final leftScore = (data['hostAScore'] as num?)?.toInt();
          final rightScore = (data['hostBScore'] as num?)?.toInt();
          final secLeft = (data['secondsLeft'] as num?)?.toInt();

          if (state.currentBattle != null) {
            state = state.copyWith(
              currentBattle: state.currentBattle!.copyWith(
                leftScore: leftScore,
                rightScore: rightScore,
                secondsLeft: secLeft,
              ),
            );
          }
        }
      },
    );
  }

  /// Submits real points / gift scores to a host in MySQL and broadcasts over WS.
  Future<void> sendPkScore({
    required String battleId,
    required String targetHostId,
    required int points,
    String? giftId,
  }) async {
    final token = await _getToken();
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/pk/battles/$battleId/score');
      await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'targetHostId': targetHostId,
          'points': points,
          'giftId': ?giftId,
        }),
      ).timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  /// Enters atomic PK matchmaking queue.
  Future<bool> joinQueue({required String hostRoomId}) async {
    final token = await _getToken();
    if (token == null || token.isEmpty) return false;

    state = state.copyWith(isLoading: true);
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/pk/queue/join');
      final res = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'hostLiveRoomId': hostRoomId,
          'category': 'General',
          'minDiamonds': 0,
        }),
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 200 || res.statusCode == 201) {
        final data = jsonDecode(res.body);
        final isMatched = data['matched'] == true;
        PkMatch? matchedBattle;
        if (data['battle'] != null) {
          matchedBattle = PkMatch.fromBackend(data['battle'] as Map<String, dynamic>, baseUrl: ApiConfig.baseUrl);
        }

        state = state.copyWith(
          isInQueue: !isMatched,
          currentBattle: matchedBattle,
          isLoading: false,
        );
        return true;
      }
    } catch (_) {}

    state = state.copyWith(isLoading: false);
    return false;
  }

  /// Leaves matchmaking queue.
  Future<void> leaveQueue() async {
    final token = await _getToken();
    if (token == null) return;
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/pk/queue/leave');
      await http.delete(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 10));
    } catch (_) {}
    state = state.copyWith(isInQueue: false);
  }

  /// Settles a battle and calculates victory/defeat in MySQL.
  Future<void> endBattle(String battleId) async {
    final token = await _getToken();
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/pk/battles/$battleId/end');
      await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  @override
  void dispose() {
    _pkWsClient?.dispose();
    super.dispose();
  }
}

final pkBattleControllerProvider =
    StateNotifierProvider<PkBattleController, PkBattleState>((ref) {
  return PkBattleController(ref);
});
