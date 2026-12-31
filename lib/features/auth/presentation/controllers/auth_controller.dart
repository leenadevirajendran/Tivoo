import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/push_notifications.dart';
import '../../../../core/services/session_storage.dart';
import '../../../profile/domain/models/user_profile_model.dart';
import '../../../profile/presentation/controllers/profile_controller.dart';

class AuthState {
  final bool isLoading;
  final bool isPasswordVisible;
  final String? errorMessage;
  final bool isAuthenticated;
  final UserProfileModel? currentUser;
  final String? accessToken;
  final String? refreshToken;

  const AuthState({
    this.isLoading = false,
    this.isPasswordVisible = false,
    this.errorMessage,
    this.isAuthenticated = false,
    this.currentUser,
    this.accessToken,
    this.refreshToken,
  });

  AuthState copyWith({
    bool? isLoading,
    bool? isPasswordVisible,
    String? errorMessage,
    bool? isAuthenticated,
    UserProfileModel? currentUser,
    String? accessToken,
    String? refreshToken,
  }) {
    return AuthState(
      isLoading: isLoading ?? this.isLoading,
      isPasswordVisible: isPasswordVisible ?? this.isPasswordVisible,
      errorMessage: errorMessage,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      currentUser: currentUser ?? this.currentUser,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
    );
  }
}

class AuthController extends StateNotifier<AuthState> {
  static const Duration _requestTimeout = Duration(seconds: 15);

  final Ref _ref;
  final http.Client _httpClient;
  Future<bool>? _restoreFuture;
  Future<bool>? _refreshFuture;
  bool _lastRefreshRejectedByServer = false;

  AuthController(
    this._ref, {
    http.Client? httpClient,
    bool autoRestore = true,
  })  : _httpClient = httpClient ?? TivooHttpClient.instance,
        super(const AuthState()) {
    if (autoRestore) {
      restoreSession();
    }
  }

  void togglePasswordVisibility() {
    state = state.copyWith(isPasswordVisible: !state.isPasswordVisible);
  }

  /// Keeps cached auth user synced after profile/avatar edits or deletions.
  Future<void> updateCachedUser(UserProfileModel user) async {
    state = state.copyWith(currentUser: user);
    await SessionStorage.updateUserData(user.toJson());
  }

  /// Automatically restores saved login session from device storage on launch.
  Future<bool> restoreSession() {
    return _restoreFuture ??= _performRestoreSession().whenComplete(() {
      _restoreFuture = null;
    });
  }

  Future<bool> _performRestoreSession() async {
    try {
      final token = await SessionStorage.getAccessToken();
      final refreshToken = await SessionStorage.getRefreshToken();
      final userData = await SessionStorage.getUserData();

      UserProfileModel? user;
      if (userData != null) {
        user = UserProfileModel.fromJson(userData);
        _ref.read(profileControllerProvider.notifier).setProfile(user);
      }

      if (token == null || token.isEmpty) {
        if (refreshToken != null && refreshToken.isNotEmpty) {
          if (user != null) {
            state = state.copyWith(
              isAuthenticated: true,
              refreshToken: refreshToken,
              currentUser: user,
            );
          }
          return await refreshAccessToken(refreshToken);
        }
        return false;
      }

      state = state.copyWith(
        isAuthenticated: true,
        accessToken: token,
        refreshToken: refreshToken,
        currentUser: user,
      );

      // If the cached JWT is expired (or within 30s of expiry), refresh now so
      // subsequent API calls use a valid access token after restart.
      if (_isJwtExpiredOrExpiring(token) &&
          refreshToken != null &&
          refreshToken.isNotEmpty) {
        final refreshed = await refreshAccessToken(refreshToken);
        if (!refreshed && _lastRefreshRejectedByServer) {
          return false;
        }
        return true;
      }

      // Verify and refresh profile in background without blocking app startup.
      _verifySessionInBackground(token, refreshToken);
      return true;
    } catch (_) {
      return state.isAuthenticated;
    }
  }

  bool _isJwtExpiredOrExpiring(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return false;
      final normalized = base64Url.normalize(parts[1]);
      final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      if (payload is! Map<String, dynamic>) return false;
      final exp = payload['exp'];
      if (exp is! num) return false;
      final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      return exp.toInt() <= nowSec + 30;
    } catch (_) {
      return false;
    }
  }

  Future<void> _verifySessionInBackground(String token, String? refreshToken) async {
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/profiles/me');
      final res = await _httpClient.get(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 12));

      if (res.statusCode == 200) {
        final data = _decodeJsonMap(res.body);
        if (data != null) {
          final user = UserProfileModel.fromJson(data);
          _ref.read(profileControllerProvider.notifier).setProfile(user);
          await SessionStorage.updateUserData(data);
          state = state.copyWith(currentUser: user);
        }
      } else if (res.statusCode == 401 &&
          refreshToken != null &&
          refreshToken.isNotEmpty) {
        // Access token expired -> automatically refresh without logging out!
        await refreshAccessToken(refreshToken);
      }
    } catch (_) {
      // Offline / network hiccup: preserve active cached session!
    }
  }

  /// Rotates tokens via POST /api/auth/refresh to keep the user logged in.
  Future<bool> refreshAccessToken([String? customRefreshToken]) {
    return _refreshFuture ??=
        _performRefreshAccessToken(customRefreshToken).whenComplete(() {
      _refreshFuture = null;
    });
  }

  Future<bool> _performRefreshAccessToken([String? customRefreshToken]) async {
    _lastRefreshRejectedByServer = false;
    final rToken = customRefreshToken ??
        state.refreshToken ??
        await SessionStorage.getRefreshToken();
    if (rToken == null || rToken.isEmpty) return false;

    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/auth/refresh');
      final res = await _httpClient
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refreshToken': rToken}),
          )
          .timeout(_requestTimeout);

      final data = _decodeJsonMap(res.body);
      if (res.statusCode == 200 && data != null) {
        final newAccess = data['accessToken']?.toString() ?? '';
        final newRefresh = data['refreshToken']?.toString() ?? rToken;
        if (newAccess.isEmpty) return false;

        final userData = data['user'] as Map<String, dynamic>?;
        await SessionStorage.updateTokens(
          accessToken: newAccess,
          refreshToken: newRefresh,
        );
        if (userData != null) {
          final user = UserProfileModel.fromJson(userData);
          _ref.read(profileControllerProvider.notifier).setProfile(user);
          await SessionStorage.updateUserData(userData);
          state = state.copyWith(
            isAuthenticated: true,
            accessToken: newAccess,
            refreshToken: newRefresh,
            currentUser: user,
          );
        } else {
          state = state.copyWith(
            isAuthenticated: true,
            accessToken: newAccess,
            refreshToken: newRefresh,
          );
        }
        return true;
      }

      if (res.statusCode == 401 || res.statusCode == 403) {
        _lastRefreshRejectedByServer = true;
        await SessionStorage.clearSession();
        state = const AuthState(isAuthenticated: false);
      }
    } catch (_) {}
    return false;
  }

  Future<bool> login(String identifier, String password) async {
    final cleanIdentifier = identifier.trim();
    if (cleanIdentifier.isEmpty) {
      state = state.copyWith(
        errorMessage: 'Please enter your email or username',
      );
      return false;
    }
    if (password.isEmpty) {
      state = state.copyWith(errorMessage: 'Please enter your password');
      return false;
    }

    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/auth/login');
      final res = await _httpClient
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'identifier': cleanIdentifier,
              'password': password,
              'deviceInfo': 'flutter-app',
            }),
          )
          .timeout(_requestTimeout);

      final data = _decodeJsonMap(res.body);
      if (res.statusCode == 200 && data != null) {
        await _applyAuthSession(data);
        return true;
      }

      final errorMsg = _extractErrorMessage(
        res,
        'Unable to log in. Please check your credentials.',
      );
      state = state.copyWith(isLoading: false, errorMessage: errorMsg);
      return false;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _formatNetworkError(e),
      );
      return false;
    }
  }

  Future<bool> register({
    required String name,
    required String username,
    required String email,
    String? phoneNumber,
    required String password,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/auth/register');
      final res = await _httpClient
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'name': name.trim(),
              'username': username.trim(),
              'email': email.trim(),
              if (phoneNumber != null && phoneNumber.trim().isNotEmpty)
                'phoneNumber': phoneNumber.trim(),
              'password': password,
              'deviceInfo': 'flutter-app',
            }),
          )
          .timeout(_requestTimeout);

      final data = _decodeJsonMap(res.body);
      if ((res.statusCode == 200 || res.statusCode == 201) && data != null) {
        await _applyAuthSession(data);
        return true;
      }

      final errorMsg = _extractErrorMessage(
        res,
        'Could not create account. Please try again.',
      );
      state = state.copyWith(isLoading: false, errorMessage: errorMsg);
      return false;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _formatNetworkError(e),
      );
      return false;
    }
  }

  Future<void> _applyAuthSession(Map<String, dynamic> data) async {
    final userData = data['user'] as Map<String, dynamic>?;
    UserProfileModel? user;
    if (userData != null) {
      user = UserProfileModel.fromJson(userData);
      _ref.read(profileControllerProvider.notifier).setProfile(user);
    }

    final accessToken = data['accessToken']?.toString();
    final refreshToken = data['refreshToken']?.toString();

    if (userData != null && accessToken != null && accessToken.isNotEmpty) {
      await SessionStorage.saveSession(
        accessToken: accessToken,
        refreshToken: refreshToken ?? '',
        userJson: userData,
      );
    }

    state = state.copyWith(
      isLoading: false,
      isAuthenticated: true,
      currentUser: user,
      accessToken: accessToken,
      refreshToken: refreshToken,
      errorMessage: null,
    );
  }

  Map<String, dynamic>? _decodeJsonMap(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return null;
  }

  String _extractErrorMessage(http.Response res, String defaultMsg) {
    final data = _decodeJsonMap(res.body);
    if (data != null) {
      for (final key in const ['error', 'message']) {
        final raw = data[key]?.toString().trim() ?? '';
        if (raw.isNotEmpty && raw.toLowerCase() != 'null') {
          return raw;
        }
      }
      final detail = data['detail'];
      if (detail is String) {
        final trimmed = detail.trim();
        if (trimmed.isNotEmpty && trimmed.toLowerCase() != 'null') {
          return trimmed;
        }
      }
      if (detail is List && detail.isNotEmpty) {
        final first = detail.first;
        if (first is Map) {
          final formatted = _formatValidationError(first);
          if (formatted != null) return formatted;
        }
        final str = first?.toString().trim() ?? '';
        if (str.isNotEmpty && str.toLowerCase() != 'null') {
          return str;
        }
      }
    }
    if (res.statusCode == 404) {
      return 'Account not found.';
    }
    if (res.statusCode >= 500) {
      return 'Server is temporarily unavailable. Please try again in a moment.';
    }
    return '$defaultMsg (Error ${res.statusCode}).';
  }

  String? _formatValidationError(Map first) {
    final msg = first['msg']?.toString().trim() ?? '';
    if (msg.isEmpty || msg.toLowerCase() == 'null') return null;

    final locList = first['loc'] is List
        ? (first['loc'] as List).map((e) => e.toString().toLowerCase()).toList()
        : const <String>[];
    final lowerMsg = msg.toLowerCase();

    if (locList.contains('newpassword') || locList.contains('password')) {
      if (lowerMsg.contains('at least 8')) {
        return 'Password must be at least 8 characters long.';
      }
      if (lowerMsg.contains('at most 72')) {
        return 'Password must be 72 characters or fewer.';
      }
    }
    if (locList.contains('username')) {
      if (lowerMsg.contains('at least 3')) {
        return 'Username must be at least 3 characters long.';
      }
      if (lowerMsg.contains('pattern') || lowerMsg.contains('match')) {
        return 'Username can only contain letters, numbers, dots (.), and underscores (_).';
      }
    }
    if (locList.contains('email') || locList.contains('target')) {
      if (lowerMsg.contains('valid email') || lowerMsg.contains('email')) {
        return 'Please enter a valid email address.';
      }
    }
    if (locList.contains('otp') && lowerMsg.contains('at least')) {
      return 'Please enter the 6-digit verification code.';
    }
    if (locList.contains('name') && lowerMsg.contains('at least 2')) {
      return 'Full name must be at least 2 characters long.';
    }
    return msg;
  }

  /// Sends a request as the signed-in user, refreshing an expired token once.
  Future<http.Response> sendAuthorized(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    Future<http.Response> send(String? token) async {
      final request = http.Request(method, Uri.parse('${ApiConfig.baseUrl}$path'));
      request.headers['Content-Type'] = 'application/json';
      if (token != null && token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $token';
      }
      if (body != null) request.body = jsonEncode(body);
      return http.Response.fromStream(await _httpClient.send(request));
    }

    final token = state.accessToken ?? await SessionStorage.getAccessToken();
    final res = await send(token).timeout(_requestTimeout);
    if (res.statusCode == 401 && await refreshAccessToken()) {
      return send(state.accessToken).timeout(_requestTimeout);
    }
    return res;
  }

  /// Runs an account action. Returns null on success, or the message to show.
  Future<String?> _accountAction(
    String path, {
    Map<String, dynamic>? body,
    required String fallback,
    required Future<void> Function(Map<String, dynamic> data) onSuccess,
  }) async {
    try {
      final res = await sendAuthorized('POST', path, body: body);
      final data = _decodeJsonMap(res.body);
      if (res.statusCode != 200 || data == null) {
        return _extractErrorMessage(res, fallback);
      }
      await onSuccess(data);
      return null;
    } catch (e) {
      return _formatNetworkError(e);
    }
  }

  /// Changes the password. Other devices are signed out; this one gets a new session.
  Future<String?> changePassword(String currentPassword, String newPassword) => _accountAction(
        '/api/auth/change-password',
        body: {
          'currentPassword': currentPassword,
          'newPassword': newPassword,
          'deviceInfo': 'flutter-app',
        },
        fallback: 'Could not change password',
        onSuccess: _applyAuthSession,
      );

  Future<String?> logoutOtherDevices() => _accountAction(
        '/api/auth/logout-others',
        fallback: 'Could not sign out other devices',
        onSuccess: _applyAuthSession,
      );

  Future<String?> deactivateAccount() => _accountAction(
        '/api/auth/deactivate',
        fallback: 'Could not deactivate account',
        onSuccess: (_) => _clearLocalSession(),
      );

  Future<String?> deleteAccount(String password) => _accountAction(
        '/api/auth/delete-account',
        body: {'password': password},
        fallback: 'Could not delete account',
        onSuccess: (_) => _clearLocalSession(),
      );

  Future<void> _clearLocalSession() async {
    await SessionStorage.clearSession();
    state = const AuthState(isAuthenticated: false);
  }

  /// Explicit user logout: revokes tokens and purges stored credentials.
  Future<void> logout() async {
    final rToken = state.refreshToken ?? await SessionStorage.getRefreshToken();
    final aToken = state.accessToken ?? await SessionStorage.getAccessToken();

    await _clearLocalSession();
    // Stop this account's phone alerts on this phone.
    unawaited(PushNotifications.unregister(aToken));
    // Next Google sign-in shows the account picker again instead of reusing this account.
    if (_googleInit != null) unawaited(GoogleSignIn.instance.signOut().catchError((_) {}));

    if (rToken != null && rToken.isNotEmpty) {
      try {
        final headers = <String, String>{'Content-Type': 'application/json'};
        if (aToken != null && aToken.isNotEmpty) {
          headers['Authorization'] = 'Bearer $aToken';
        }
        await _httpClient
            .post(
              Uri.parse('${ApiConfig.baseUrl}/api/auth/logout'),
              headers: headers,
              body: jsonEncode({'refreshToken': rToken}),
            )
            .timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
  }

  Future<bool> sendEmailOtp(String email, {String purpose = 'login'}) async {
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty) {
      state = state.copyWith(errorMessage: 'Please enter your email address');
      return false;
    }
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/auth/email/send-otp');
      final res = await _httpClient
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': cleanEmail,
              'purpose': purpose,
            }),
          )
          .timeout(_requestTimeout);
      if (res.statusCode == 200 || res.statusCode == 201) {
        state = state.copyWith(isLoading: false, errorMessage: null);
        return true;
      }
      final err = _extractErrorMessage(res, 'Could not send verification code');
      state = state.copyWith(isLoading: false, errorMessage: err);
      return false;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _formatNetworkError(e),
      );
      return false;
    }
  }

  Future<bool> verifyEmailOtp(
    String email,
    String otp, {
    String purpose = 'login',
    String? name,
  }) async {
    final cleanOtp = otp.trim();
    if (cleanOtp.isEmpty) {
      state = state.copyWith(errorMessage: 'Please enter the verification code');
      return false;
    }
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/auth/email/verify-otp');
      final res = await _httpClient
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': email.trim(),
              'otp': cleanOtp,
              'purpose': purpose,
              if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
              'deviceInfo': 'flutter-app',
            }),
          )
          .timeout(_requestTimeout);

      final data = _decodeJsonMap(res.body);
      if (res.statusCode == 200 && data != null) {
        await _applyAuthSession(data);
        return true;
      }
      final err = _extractErrorMessage(res, 'Invalid verification code');
      state = state.copyWith(isLoading: false, errorMessage: err);
      return false;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _formatNetworkError(e),
      );
      return false;
    }
  }

  static Future<void>? _googleInit;

  /// Sign in with Google: the phone's account picker gives a signed proof (ID token) that
  /// the server checks with Google before signing in. Returns false without an error
  /// message when the user closes the picker.
  Future<bool> signInWithGoogle() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    final String? idToken;
    try {
      final google = GoogleSignIn.instance;
      await (_googleInit ??= google.initialize(serverClientId: ApiConfig.googleWebClientId));
      final account = await google.authenticate();
      idToken = account.authentication.idToken;
    } on GoogleSignInException catch (e) {
      final cancelled = e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted;
      state = state.copyWith(
        isLoading: false,
        errorMessage: cancelled ? null : "Couldn't open Google sign-in. Please try again.",
      );
      return false;
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: "Couldn't open Google sign-in. Please try again.",
      );
      return false;
    }
    if (idToken == null || idToken.isEmpty) {
      state = state.copyWith(isLoading: false, errorMessage: 'Google sign-in failed. Please try again.');
      return false;
    }
    try {
      final res = await _httpClient
          .post(
            Uri.parse('${ApiConfig.baseUrl}/api/auth/google'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'idToken': idToken, 'deviceInfo': 'flutter-app'}),
          )
          .timeout(_requestTimeout);
      final data = _decodeJsonMap(res.body);
      if (res.statusCode == 200 && data != null) {
        await _applyAuthSession(data);
        return true;
      }
      state = state.copyWith(
        isLoading: false,
        errorMessage: _extractErrorMessage(res, 'Google sign-in failed. Please try again.'),
      );
      return false;
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: _formatNetworkError(e));
      return false;
    }
  }

  /// Resets the account password via POST /api/auth/reset-password.
  Future<bool> resetPassword({
    required String email,
    required String otp,
    required String newPassword,
  }) async {
    final cleanEmail = email.trim();
    final cleanOtp = otp.trim();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      state = state.copyWith(errorMessage: 'Please enter a valid email address');
      return false;
    }
    if (cleanOtp.length < 6) {
      state = state.copyWith(
        errorMessage: 'Please enter the 6-digit verification code',
      );
      return false;
    }
    if (newPassword.length < 8) {
      state = state.copyWith(
        errorMessage: 'Password must be at least 8 characters long.',
      );
      return false;
    }

    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/auth/reset-password');
      final res = await _httpClient
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'channel': 'email',
              'target': cleanEmail,
              'otp': cleanOtp,
              'newPassword': newPassword,
            }),
          )
          .timeout(_requestTimeout);

      if (res.statusCode == 200 || res.statusCode == 201) {
        state = state.copyWith(isLoading: false, errorMessage: null);
        return true;
      }
      final err = _extractErrorMessage(res, 'Could not reset password');
      state = state.copyWith(isLoading: false, errorMessage: err);
      return false;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _formatNetworkError(e),
      );
      return false;
    }
  }

  String _formatNetworkError(Object error) {
    final str = error.toString().toLowerCase();
    if (str.contains('failed host lookup') ||
        str.contains('no address associated') ||
        str.contains('network is unreachable') ||
        str.contains('socketexception') ||
        str.contains('connection refused') ||
        str.contains('connection reset')) {
      return 'No internet connection. Please check your phone Wi-Fi or mobile data.';
    }
    if (str.contains('timeout') || str.contains('timed out')) {
      return 'Request timed out. The server may be waking up, please retry in a moment.';
    }
    if (str.contains('clientexception')) {
      return 'Unable to reach the server. Please check your internet connection and try again.';
    }
    if (str.contains('formatexception')) {
      return 'Received an unexpected response from the server. Please try again.';
    }
    return 'Something went wrong while connecting. Please try again.';
  }
}

final authControllerProvider =
    StateNotifierProvider<AuthController, AuthState>((ref) {
  return AuthController(ref);
});
