import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

import '../network/media_auth.dart';

/// Centralized local session persistence service.
/// Stores and restores JWT tokens and user profile securely across app restarts.
class SessionStorage {
  static const String _keyAccessToken = 'tivoo_access_token';
  static const String _keyRefreshToken = 'tivoo_refresh_token';
  static const String _keyUserData = 'tivoo_user_data';

  /// Persists full user login credentials and session tokens to disk.
  static Future<void> saveSession({
    required String accessToken,
    required String refreshToken,
    required Map<String, dynamic> userJson,
  }) async {
    MediaAuth.setToken(accessToken);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAccessToken, accessToken);
    await prefs.setString(_keyRefreshToken, refreshToken);
    await prefs.setString(_keyUserData, jsonEncode(userJson));
  }

  /// Updates tokens upon token refresh without losing user data.
  static Future<void> updateTokens({
    required String accessToken,
    String? refreshToken,
  }) async {
    MediaAuth.setToken(accessToken);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAccessToken, accessToken);
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await prefs.setString(_keyRefreshToken, refreshToken);
    }
  }

  /// Updates cached user profile in local storage.
  static Future<void> updateUserData(Map<String, dynamic> userJson) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUserData, jsonEncode(userJson));
  }

  /// Retrieves cached access token.
  static Future<String?> getAccessToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString(_keyAccessToken);
      MediaAuth.setToken(token);
      return token;
    } catch (_) {
      return null;
    }
  }

  /// Retrieves cached refresh token.
  static Future<String?> getRefreshToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_keyRefreshToken);
    } catch (_) {
      return null;
    }
  }

  /// Retrieves cached user profile.
  static Future<Map<String, dynamic>?> getUserData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_keyUserData);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
      }
    } catch (_) {}
    return null;
  }

  /// Clears stored credentials when user explicitly logs out.
  static Future<void> clearSession() async {
    MediaAuth.setToken(null);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyAccessToken);
    await prefs.remove(_keyRefreshToken);
    await prefs.remove(_keyUserData);
  }
}
