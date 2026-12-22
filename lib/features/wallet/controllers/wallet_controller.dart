import 'dart:convert';
import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../auth/presentation/controllers/auth_controller.dart';
import '../../gift/gift_options.dart';
import '../models/wallet_models.dart';
import '../../../core/utils/server_time.dart';

String _generateUuidV4() {
  final rng = Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

class SendGiftResult {
  final bool success;
  final String? errorMessage;
  final int remainingCoins;
  final int? pkHostAScore;
  final int? pkHostBScore;

  const SendGiftResult({
    required this.success,
    this.errorMessage,
    this.remainingCoins = 0,
    this.pkHostAScore,
    this.pkHostBScore,
  });
}

class WalletController extends StateNotifier<WalletState> {
  final Ref? _ref;

  WalletController([this._ref])
      : super(
          const WalletState(
            starBalance: 0,
            tCoinBalance: 0,
            bankAccounts: [
              BankAccount(
                id: 'bank-1',
                bankName: 'HDFC Bank',
                accountNumber: '5010048214821',
                ifscCode: 'HDFC0001234',
                accountHolder: 'Primary Account',
              ),
            ],
            selectedBankIndex: 0,
            transactions: [],
            packages: defaultPackages,
          ),
        ) {
    fetchWallet();
    fetchPackages();
    fetchGifts();
  }

  static const List<StarPackage> defaultPackages = [
    StarPackage(id: 'pkg-1', starsCount: 100, priceInr: 20),
    StarPackage(id: 'pkg-2', starsCount: 300, priceInr: 60, isPopular: true),
    StarPackage(id: 'pkg-3', starsCount: 500, priceInr: 100),
    StarPackage(id: 'pkg-4', starsCount: 1000, priceInr: 200),
    StarPackage(id: 'pkg-5', starsCount: 2000, priceInr: 400),
    StarPackage(id: 'pkg-6', starsCount: 3000, priceInr: 600),
    StarPackage(id: 'pkg-7', starsCount: 4000, priceInr: 800),
    StarPackage(id: 'pkg-8', starsCount: 5000, priceInr: 1000),
  ];

  static List<StarPackage> get packages => defaultPackages;

  Future<String?> _getToken() async {
    String? token = _ref?.read(authControllerProvider).accessToken;
    if (token == null || token.isEmpty) {
      token = await SessionStorage.getAccessToken();
    }
    return token;
  }

  /// Fetches real wallet balance and ledger history from MySQL via FastAPI.
  Future<void> fetchWallet() async {
    final token = await _getToken();
    if (token == null || token.isEmpty) return;

    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      // 1. Fetch Summary
      final summaryUrl = Uri.parse('${ApiConfig.baseUrl}/api/wallet/me');
      final summaryRes = await TivooHttpClient.instance.get(
        summaryUrl,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 15));

      int newStarBalance = state.starBalance;
      int newTCoinBalance = state.tCoinBalance;

      if (summaryRes.statusCode == 200) {
        final summaryData = jsonDecode(summaryRes.body) as Map<String, dynamic>;
        newStarBalance = (summaryData['coinsBalance'] as num?)?.toInt() ?? 0;
        newTCoinBalance = (summaryData['diamondsBalance'] as num?)?.toInt() ?? 0;
      }

      // 2. Fetch Ledger
      final ledgerUrl = Uri.parse('${ApiConfig.baseUrl}/api/wallet/ledger?page=1&page_size=50');
      final ledgerRes = await TivooHttpClient.instance.get(
        ledgerUrl,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 15));

      List<WalletTransaction> transactionsList = state.transactions;

      if (ledgerRes.statusCode == 200) {
        final ledgerData = jsonDecode(ledgerRes.body);
        if (ledgerData is Map<String, dynamic> && ledgerData['entries'] is List) {
          transactionsList = (ledgerData['entries'] as List).map((item) {
            final entryType = item['entryType']?.toString() ?? '';
            final currency = item['currency']?.toString() ?? 'coins';
            final delta = (item['deltaAmount'] as num?)?.toInt() ?? 0;
            final absAmount = delta.abs();
            final desc = item['description']?.toString() ?? '';
            final rawDate = item['createdAt']?.toString();
            String dateText = 'Recent';
            if (rawDate != null) {
              final parsedDate = parseServerTime(rawDate);
              if (parsedDate != null) {
                dateText = DateFormat('dd MMM yyyy, hh:mm a').format(parsedDate);
              }
            }

            TransactionType type = TransactionType.starPurchase;
            int? starDelta;
            int? tCoinDelta;
            double? inrAmount;

            if (entryType == 'topup') {
              type = TransactionType.starPurchase;
              starDelta = delta;
            } else if (entryType == 'gift_sent') {
              type = TransactionType.starPurchase;
              starDelta = delta;
            } else if (entryType == 'gift_received') {
              type = TransactionType.starToTCoin;
              tCoinDelta = delta;
            } else if (entryType == 'diamond_convert_debit' ||
                entryType == 'coin_convert_credit' ||
                entryType == 'conversion') {
              type = TransactionType.tCoinToStar;
              if (currency == 'coins') {
                starDelta = delta;
              } else {
                tCoinDelta = delta;
              }
            } else if (entryType == 'withdrawal_request' ||
                entryType == 'withdrawal_refund' ||
                entryType == 'payout_escrow' ||
                entryType == 'payout_settled') {
              type = TransactionType.withdrawTCoin;
              tCoinDelta = delta;
              inrAmount = absAmount * 0.50;
            }

            return WalletTransaction(
              id: item['id']?.toString() ?? '',
              title: desc.isNotEmpty ? desc : (entryType.replaceAll('_', ' ').toUpperCase()),
              subtitle: '$absAmount ${currency == 'coins' ? 'Stars' : 'T Coins'}',
              dateText: dateText,
              type: type,
              starDelta: starDelta,
              tCoinDelta: tCoinDelta,
              inrAmount: inrAmount,
              isPending: entryType == 'withdrawal_request' || entryType == 'payout_escrow',
            );
          }).toList();
        }
      }

      state = state.copyWith(
        starBalance: newStarBalance,
        tCoinBalance: newTCoinBalance,
        transactions: transactionsList,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
    }
  }

  /// Fetches real CoinPackages configured on the backend.
  Future<void> fetchPackages() async {
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/wallet/packages');
      final res = await TivooHttpClient.instance.get(url).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic> && data['packages'] is List) {
          final pkgs = (data['packages'] as List).map((p) {
            final coins = (p['totalCoins'] as num?)?.toInt() ??
                (p['coinsAmount'] as num?)?.toInt() ??
                100;
            final priceCents = (p['priceCents'] as num?)?.toInt() ?? 2000;
            final priceInr = (priceCents / 100).round();
            return StarPackage(
              id: p['id']?.toString() ?? '',
              starsCount: coins,
              priceInr: priceInr > 0 ? priceInr : 20,
              isPopular: p['isPopular'] == true,
            );
          }).toList();

          if (pkgs.isNotEmpty) {
            state = state.copyWith(packages: pkgs);
          }
        }
      }
    } catch (_) {}
  }

  /// Fetches real virtual gift catalog from GET /api/gifts.
  /// Never falls back to fake local gifts on error.
  Future<void> fetchGifts() async {
    state = state.copyWith(isLoadingGifts: true, clearGiftsError: true);
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/gifts');
      final res = await TivooHttpClient.instance.get(url).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic> && data['gifts'] is List) {
          final serverGifts = (data['gifts'] as List)
              .whereType<Map<String, dynamic>>()
              .map(GiftCatalog.fromServerJson)
              .toList();
          state = state.copyWith(
            gifts: serverGifts,
            isLoadingGifts: false,
            clearGiftsError: true,
          );
          return;
        }
        state = state.copyWith(
          isLoadingGifts: false,
          giftsError: 'Invalid gift catalog response from server.',
        );
        return;
      }
      state = state.copyWith(
        isLoadingGifts: false,
        giftsError: 'Failed to load gifts (HTTP ${res.statusCode}).',
      );
    } catch (e) {
      state = state.copyWith(
        isLoadingGifts: false,
        giftsError: 'Unable to reach server. Please try again.',
      );
    }
  }

  void selectBank(int index) {
    if (index >= 0 && index < state.bankAccounts.length) {
      state = state.copyWith(selectedBankIndex: index);
    }
  }

  void addBankAccount(BankAccount account) {
    final updated = List<BankAccount>.from(state.bankAccounts)..add(account);
    state = state.copyWith(
      bankAccounts: updated,
      selectedBankIndex: updated.length - 1,
    );
  }

  /// Dispatches a real ACID gift send transaction to MySQL via POST /api/gifts/send.
  Future<SendGiftResult> sendGift({
    required String recipientId,
    required String giftId,
    int quantity = 1,
    String? liveRoomId,
    String? pkBattleId,
  }) async {
    final token = await _getToken();
    if (token == null || token.isEmpty) {
      return const SendGiftResult(success: false, errorMessage: 'Please log in to send gifts.');
    }

    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/gifts/send');
      final payload = {
        'receiverId': recipientId,
        'giftId': giftId,
        'quantity': quantity,
        'idempotencyKey': _generateUuidV4(),
        if (liveRoomId != null && liveRoomId.isNotEmpty) 'liveRoomId': liveRoomId,
        if (pkBattleId != null && pkBattleId.isNotEmpty) 'pkBattleId': pkBattleId,
      };

      final res = await TivooHttpClient.instance.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 200 || res.statusCode == 201) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final remaining = (data['senderCoinsBalance'] as num?)?.toInt() ?? state.starBalance;
        final pkHostAScore = (data['pkHostAScore'] as num?)?.toInt();
        final pkHostBScore = (data['pkHostBScore'] as num?)?.toInt();

        // Atomically sync remaining balance
        state = state.copyWith(starBalance: remaining);
        // Refresh full ledger in background
        fetchWallet();

        return SendGiftResult(
          success: true,
          remainingCoins: remaining,
          pkHostAScore: pkHostAScore,
          pkHostBScore: pkHostBScore,
        );
      } else {
        String msg = 'Failed to send gift';
        try {
          final err = jsonDecode(res.body);
          if (err is Map && err['detail'] != null) {
            msg = err['detail'].toString();
          }
        } catch (_) {}
        return SendGiftResult(success: false, errorMessage: msg);
      }
    } catch (e) {
      return SendGiftResult(success: false, errorMessage: 'Network error: $e');
    }
  }

  /// Purchase Stars Flow: syncs wallet from backend without adding coins locally.
  WalletTransaction buyStars({
    required StarPackage package,
    required String paymentMethod,
  }) {
    final txId = 'TXN${DateTime.now().millisecondsSinceEpoch.toString().substring(4)}';
    final now = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());

    final tx = WalletTransaction(
      id: txId,
      title: 'Purchase Star',
      subtitle: '${package.formattedStars} Star',
      dateText: now,
      type: TransactionType.starPurchase,
      starDelta: package.starsCount,
      inrAmount: package.priceInr.toDouble(),
      isPending: true,
    );

    // Never credit coins locally — refresh authoritative balance from server
    fetchWallet();
    return tx;
  }

  /// Convert T Coins to Stars using real backend atomic conversion POST /api/wallet/convert-diamonds.
  WalletTransaction? convertTCoinToStar(int tCoinsToConvert) {
    if (tCoinsToConvert <= 0 || state.tCoinBalance < tCoinsToConvert) return null;

    final starsReceived = tCoinsToConvert;
    final txId = 'TXN${DateTime.now().millisecondsSinceEpoch.toString().substring(4)}';
    final now = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());

    final tx = WalletTransaction(
      id: txId,
      title: 'Converted to Star',
      subtitle: '$tCoinsToConvert T Coin → $starsReceived Star',
      dateText: now,
      type: TransactionType.tCoinToStar,
      tCoinDelta: -tCoinsToConvert,
      starDelta: starsReceived,
      isPending: true,
    );

    // Let backend update authoritative balances
    _executeConvertDiamonds(tCoinsToConvert);

    return tx;
  }

  Future<void> _executeConvertDiamonds(int tCoins) async {
    final token = await _getToken();
    if (token == null || token.isEmpty) return;
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/wallet/convert-diamonds');
      await TivooHttpClient.instance.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'diamondsAmount': tCoins}),
      ).timeout(const Duration(seconds: 15));
      fetchWallet();
    } catch (_) {}
  }

  /// Reverse conversion is not supported server-side; sync authoritative balance without local mutation.
  WalletTransaction? convertStarToTCoin(int starsToConvert) {
    fetchWallet();
    return null;
  }

  /// Withdraw T Coins to Bank Account using backend POST /api/wallet/payouts.
  WalletTransaction? withdrawTCoin({
    required int tCoinsToWithdraw,
    required BankAccount bank,
  }) {
    if (tCoinsToWithdraw <= 0 || state.tCoinBalance < tCoinsToWithdraw) return null;

    final grossAmount = tCoinsToWithdraw * 0.50;
    const fee = 2.00;
    final netPayout = grossAmount - fee;
    final reqId = 'WD${DateTime.now().millisecondsSinceEpoch.toString().substring(4)}';
    final now = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());

    final tx = WalletTransaction(
      id: reqId,
      title: 'T Coin Withdrawn',
      subtitle: '$tCoinsToWithdraw T Coin',
      dateText: now,
      type: TransactionType.withdrawTCoin,
      tCoinDelta: -tCoinsToWithdraw,
      inrAmount: netPayout,
      isPending: true,
    );

    // Call backend payouts API and refresh authoritative balance
    _executePayout(tCoinsToWithdraw, bank);

    return tx;
  }

  Future<void> _executePayout(int tCoins, BankAccount bank) async {
    final token = await _getToken();
    if (token == null || token.isEmpty) return;
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/wallet/payouts');
      final payload = {
        'diamondsAmount': tCoins,
        'payoutMethod': 'bank_transfer',
        'accountDetails': {
          'bankName': bank.bankName,
          'accountNumber': bank.accountNumber,
          'ifscCode': bank.ifscCode,
          'accountHolder': bank.accountHolder,
        },
      };
      await TivooHttpClient.instance.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 15));
      fetchWallet();
    } catch (_) {}
  }
}

final walletProvider = StateNotifierProvider<WalletController, WalletState>((ref) {
  return WalletController(ref);
});
