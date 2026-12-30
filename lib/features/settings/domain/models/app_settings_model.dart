import '../../../../core/config/api_config.dart';

class BlockedUserModel {
  final String id;
  final String name;
  final String username;
  final String avatarUrl;

  const BlockedUserModel({
    required this.id,
    required this.name,
    required this.username,
    required this.avatarUrl,
  });

  /// Reads one item of GET /api/follows/blocked.
  factory BlockedUserModel.fromJson(Map<String, dynamic> json) {
    final username = json['userName']?.toString() ?? '';
    final name = json['userFullName']?.toString() ?? '';
    return BlockedUserModel(
      id: json['userId']?.toString() ?? '',
      name: name.isEmpty ? username : name,
      username: '@$username',
      avatarUrl: ApiConfig.resolveMediaUrl(json['userAvatar']?.toString() ?? ''),
    );
  }
}

class PrivacySettings {
  final bool showActivityStatus;

  /// Others may save my reels. Off by default; the server enforces it.
  final bool allowReelDownloads;
  final List<BlockedUserModel> blockedUsers;

  const PrivacySettings({
    this.showActivityStatus = true,
    this.allowReelDownloads = false,
    this.blockedUsers = const [],
  });

  PrivacySettings copyWith({
    bool? showActivityStatus,
    bool? allowReelDownloads,
    List<BlockedUserModel>? blockedUsers,
  }) {
    return PrivacySettings(
      showActivityStatus: showActivityStatus ?? this.showActivityStatus,
      allowReelDownloads: allowReelDownloads ?? this.allowReelDownloads,
      blockedUsers: blockedUsers ?? this.blockedUsers,
    );
  }
}

class NotificationSettings {
  final bool muteAll;
  final bool likes;
  final bool comments;
  final bool followers;
  final bool directMessages;
  final bool liveAlerts;
  final bool giftsReceived;

  const NotificationSettings({
    this.muteAll = false,
    this.likes = true,
    this.comments = true,
    this.followers = true,
    this.directMessages = true,
    this.liveAlerts = true,
    this.giftsReceived = true,
  });

  NotificationSettings copyWith({
    bool? muteAll,
    bool? likes,
    bool? comments,
    bool? followers,
    bool? directMessages,
    bool? liveAlerts,
    bool? giftsReceived,
  }) {
    return NotificationSettings(
      muteAll: muteAll ?? this.muteAll,
      likes: likes ?? this.likes,
      comments: comments ?? this.comments,
      followers: followers ?? this.followers,
      directMessages: directMessages ?? this.directMessages,
      liveAlerts: liveAlerts ?? this.liveAlerts,
      giftsReceived: giftsReceived ?? this.giftsReceived,
    );
  }
}

class LiveContentSettings {
  final bool allowComments;
  final bool allowLiveInvitations;
  final bool acceptVirtualGifts;
  final bool filterMatureContent;
  final String contentLanguage;
  final bool autoplayWifiOnly;

  const LiveContentSettings({
    this.allowComments = true,
    this.allowLiveInvitations = true,
    this.acceptVirtualGifts = true,
    this.filterMatureContent = true,
    this.contentLanguage = 'English',
    this.autoplayWifiOnly = false,
  });

  LiveContentSettings copyWith({
    bool? allowComments,
    bool? allowLiveInvitations,
    bool? acceptVirtualGifts,
    bool? filterMatureContent,
    String? contentLanguage,
    bool? autoplayWifiOnly,
  }) {
    return LiveContentSettings(
      allowComments: allowComments ?? this.allowComments,
      allowLiveInvitations: allowLiveInvitations ?? this.allowLiveInvitations,
      acceptVirtualGifts: acceptVirtualGifts ?? this.acceptVirtualGifts,
      filterMatureContent: filterMatureContent ?? this.filterMatureContent,
      contentLanguage: contentLanguage ?? this.contentLanguage,
      autoplayWifiOnly: autoplayWifiOnly ?? this.autoplayWifiOnly,
    );
  }
}

class StorageLanguageSettings {
  final String appLanguage;
  final bool isDataSaver;
  final String videoQuality;
  final double cacheSizeMB;

  const StorageLanguageSettings({
    this.appLanguage = 'English',
    this.isDataSaver = false,
    this.videoQuality = 'Auto (1080p Recommended)',
    this.cacheSizeMB = 148.6,
  });

  StorageLanguageSettings copyWith({
    String? appLanguage,
    bool? isDataSaver,
    String? videoQuality,
    double? cacheSizeMB,
  }) {
    return StorageLanguageSettings(
      appLanguage: appLanguage ?? this.appLanguage,
      isDataSaver: isDataSaver ?? this.isDataSaver,
      videoQuality: videoQuality ?? this.videoQuality,
      cacheSizeMB: cacheSizeMB ?? this.cacheSizeMB,
    );
  }
}

class AppSettingsState {
  final PrivacySettings privacy;
  final NotificationSettings notifications;
  final LiveContentSettings liveContent;
  final StorageLanguageSettings storageLanguage;

  /// Why the last save failed. The switches are already back to the saved values.
  final String? saveError;

  const AppSettingsState({
    this.privacy = const PrivacySettings(),
    this.notifications = const NotificationSettings(),
    this.liveContent = const LiveContentSettings(),
    this.storageLanguage = const StorageLanguageSettings(),
    this.saveError,
  });

  AppSettingsState copyWith({
    PrivacySettings? privacy,
    NotificationSettings? notifications,
    LiveContentSettings? liveContent,
    StorageLanguageSettings? storageLanguage,
    String? saveError,
  }) {
    return AppSettingsState(
      privacy: privacy ?? this.privacy,
      notifications: notifications ?? this.notifications,
      liveContent: liveContent ?? this.liveContent,
      storageLanguage: storageLanguage ?? this.storageLanguage,
      saveError: saveError,
    );
  }

  /// Applies the fields of GET/PATCH /api/settings/me that are present in [json].
  AppSettingsState withPreferences(Map<String, dynamic> json) {
    bool? flag(String key) => json[key] as bool?;
    return copyWith(
      privacy: privacy.copyWith(
        showActivityStatus: flag('showActivityStatus'),
        allowReelDownloads: flag('allowReelDownloads'),
      ),
      notifications: notifications.copyWith(
        muteAll: flag('notifyMuteAll'),
        likes: flag('notifyLikes'),
        comments: flag('notifyComments'),
        followers: flag('notifyFollowers'),
        directMessages: flag('notifyMessages'),
        liveAlerts: flag('notifyLive'),
        giftsReceived: flag('notifyGifts'),
      ),
      liveContent: liveContent.copyWith(
        allowComments: flag('liveAllowComments'),
        allowLiveInvitations: flag('liveAllowInvitations'),
        acceptVirtualGifts: flag('acceptGifts'),
        filterMatureContent: flag('filterMatureContent'),
        contentLanguage: json['contentLanguage'] as String?,
      ),
    );
  }
}
