import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../profile/presentation/controllers/follow_controller.dart';
import '../../domain/models/app_settings_model.dart';

/// Settings of the signed-in account, saved on the server.
///
/// A switch moves immediately. Saves run one at a time, and once they are all done the state is
/// what the server last confirmed, so a failed save puts the switch back.
class SettingsController extends StateNotifier<AppSettingsState> {
  SettingsController(this._ref) : super(const AppSettingsState()) {
    _loadDevicePreferences();
  }

  static const _autoplayKey = 'tivoo_autoplay_wifi_only';

  final Ref _ref;
  Map<String, dynamic> _confirmed = const {};
  Future<void> _queue = Future.value();
  int _pendingSaves = 0;

  AuthController get _api => _ref.read(authControllerProvider.notifier);

  /// Loads the saved switches and the blocked list.
  Future<void> load() => Future.wait([_enqueue(_loadPreferences), loadBlockedUsers()]);

  Future<void> _enqueue(Future<void> Function() job) => _queue = _queue.then((_) => job());

  Future<void> _loadPreferences() async {
    try {
      final res = await _api.sendAuthorized('GET', '/api/settings/me');
      if (!mounted || res.statusCode != 200) return;
      _confirmed = jsonDecode(res.body) as Map<String, dynamic>;
      if (_pendingSaves == 0) state = state.withPreferences(_confirmed);
    } catch (_) {
      // Offline: keep what is on screen.
    }
  }

  Future<void> loadBlockedUsers() async {
    try {
      final res = await _api.sendAuthorized('GET', '/api/follows/blocked');
      if (!mounted || res.statusCode != 200) return;
      final items = (jsonDecode(res.body) as Map<String, dynamic>)['items'] as List<dynamic>;
      state = state.copyWith(
        privacy: state.privacy.copyWith(
          blockedUsers: [
            for (final item in items) BlockedUserModel.fromJson(item as Map<String, dynamic>),
          ],
        ),
      );
    } catch (_) {
      // Offline: keep what is on screen.
    }
  }

  Future<void> _save(Map<String, dynamic> change) {
    // Remember the values shown before the first change, in case nothing was loaded yet.
    final before = state;
    state = state.withPreferences(change);
    _pendingSaves++;
    return _enqueue(() async {
      String? error;
      try {
        final res = await _api.sendAuthorized('PATCH', '/api/settings/me', body: change);
        if (res.statusCode == 200) {
          _confirmed = jsonDecode(res.body) as Map<String, dynamic>;
        } else {
          error = 'Could not save this setting. Please try again.';
        }
      } catch (_) {
        error = 'Could not save this setting. Please check your internet connection.';
      }
      _pendingSaves--;
      if (!mounted) return;
      final settled = _confirmed.isEmpty && error != null
          ? state.copyWith(
              privacy: before.privacy.copyWith(blockedUsers: state.privacy.blockedUsers),
              notifications: before.notifications,
              liveContent: before.liveContent,
            )
          : _pendingSaves == 0
              ? state.withPreferences(_confirmed)
              : state;
      state = settled.copyWith(saveError: error);
    });
  }

  Future<bool> unblockUser(String userId) async {
    final ok = await _ref.read(followControllerProvider.notifier).unblockUser(userId);
    if (ok && mounted) {
      state = state.copyWith(
        privacy: state.privacy.copyWith(
          blockedUsers: [
            for (final u in state.privacy.blockedUsers)
              if (u.id != userId) u,
          ],
        ),
      );
    }
    return ok;
  }

  // Privacy
  void toggleActivityStatus(bool value) => _save({'showActivityStatus': value});
  void toggleReelDownloads(bool value) => _save({'allowReelDownloads': value});

  // Notifications
  void toggleMuteAll(bool value) => _save({'notifyMuteAll': value});
  void toggleNotificationLikes(bool value) => _save({'notifyLikes': value});
  void toggleNotificationComments(bool value) => _save({'notifyComments': value});
  void toggleNotificationFollowers(bool value) => _save({'notifyFollowers': value});
  void toggleNotificationMessages(bool value) => _save({'notifyMessages': value});
  void toggleNotificationLiveAlerts(bool value) => _save({'notifyLive': value});
  void toggleNotificationGifts(bool value) => _save({'notifyGifts': value});

  // Live & Content
  void toggleAllowComments(bool value) => _save({'liveAllowComments': value});
  void toggleAllowLiveInvitations(bool value) => _save({'liveAllowInvitations': value});
  void toggleAcceptVirtualGifts(bool value) => _save({'acceptGifts': value});
  void toggleFilterMatureContent(bool value) => _save({'filterMatureContent': value});
  void setContentLanguage(String language) => _save({'contentLanguage': language});

  /// Kept on this phone only, because it depends on the phone's connection.
  Future<void> toggleAutoplayWifiOnly(bool value) async {
    state = state.copyWith(liveContent: state.liveContent.copyWith(autoplayWifiOnly: value));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoplayKey, value);
  }

  Future<void> _loadDevicePreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      state = state.copyWith(
        liveContent: state.liveContent.copyWith(autoplayWifiOnly: prefs.getBool(_autoplayKey)),
      );
    } catch (_) {}
  }

  // Storage & Language
  void setAppLanguage(String language) {
    state = state.copyWith(
      storageLanguage: state.storageLanguage.copyWith(appLanguage: language),
    );
  }

  void toggleDataSaver(bool value) {
    state = state.copyWith(
      storageLanguage: state.storageLanguage.copyWith(isDataSaver: value),
    );
  }

  void setVideoQuality(String quality) {
    state = state.copyWith(
      storageLanguage: state.storageLanguage.copyWith(videoQuality: quality),
    );
  }

  void clearCache() {
    state = state.copyWith(
      storageLanguage: state.storageLanguage.copyWith(cacheSizeMB: 0.0),
    );
  }
}

/// Rebuilt when another account signs in, so settings never carry over between accounts.
final settingsControllerProvider =
    StateNotifierProvider<SettingsController, AppSettingsState>((ref) {
  final userId = ref.watch(authControllerProvider.select((s) => s.currentUser?.id));
  final controller = SettingsController(ref);
  if (userId != null && userId.isNotEmpty) controller.load();
  return controller;
});
