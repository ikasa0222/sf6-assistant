enum AppThemeMode {
  claudeWarm,
  esportsDark;

  String get displayName {
    switch (this) {
      case AppThemeMode.claudeWarm:
        return '暖纸美学';
      case AppThemeMode.esportsDark:
        return '电竞朋克';
    }
  }

  static AppThemeMode fromString(String val) {
    switch (val) {
      case 'claudeWarm':
      case 'claude':
      case 'parchment':
      case 'warmPaper':
      case '暖纸美学':
        return AppThemeMode.claudeWarm;
      case 'esportsDark':
      case 'cyberpunk':
      case 'streetNeon':
      case 'materialYou':
      case '电竞朋克':
      default:
        return AppThemeMode.esportsDark;
    }
  }
}

class AppSettings {
  final AppThemeMode themeMode;
  final bool showMatchupAnalytics;
  final bool showFriendsClub;
  final bool autoSyncOnLaunch;
  final int backgroundSyncIntervalMinutes;
  final bool notifyFriendOnline;
  final bool notifyClubMilestones;

  const AppSettings({
    this.themeMode = AppThemeMode.claudeWarm,
    this.showMatchupAnalytics = true,
    this.showFriendsClub = true,
    this.autoSyncOnLaunch = true,
    this.backgroundSyncIntervalMinutes = 15,
    this.notifyFriendOnline = true,
    this.notifyClubMilestones = true,
  });

  AppSettings copyWith({
    AppThemeMode? themeMode,
    bool? showMatchupAnalytics,
    bool? showFriendsClub,
    bool? autoSyncOnLaunch,
    int? backgroundSyncIntervalMinutes,
    bool? notifyFriendOnline,
    bool? notifyClubMilestones,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      showMatchupAnalytics: showMatchupAnalytics ?? this.showMatchupAnalytics,
      showFriendsClub: showFriendsClub ?? this.showFriendsClub,
      autoSyncOnLaunch: autoSyncOnLaunch ?? this.autoSyncOnLaunch,
      backgroundSyncIntervalMinutes: backgroundSyncIntervalMinutes ?? this.backgroundSyncIntervalMinutes,
      notifyFriendOnline: notifyFriendOnline ?? this.notifyFriendOnline,
      notifyClubMilestones: notifyClubMilestones ?? this.notifyClubMilestones,
    );
  }

  Map<String, dynamic> toJson() => {
    'themeMode': themeMode.name,
    'showMatchupAnalytics': showMatchupAnalytics,
    'showFriendsClub': showFriendsClub,
    'autoSyncOnLaunch': autoSyncOnLaunch,
    'backgroundSyncIntervalMinutes': backgroundSyncIntervalMinutes,
    'notifyFriendOnline': notifyFriendOnline,
    'notifyClubMilestones': notifyClubMilestones,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
    themeMode: AppThemeMode.fromString(json['themeMode'] ?? 'claudeWarm'),
    showMatchupAnalytics: json['showMatchupAnalytics'] ?? true,
    showFriendsClub: json['showFriendsClub'] ?? true,
    autoSyncOnLaunch: json['autoSyncOnLaunch'] ?? true,
    backgroundSyncIntervalMinutes: json['backgroundSyncIntervalMinutes'] ?? 15,
    notifyFriendOnline: json['notifyFriendOnline'] ?? true,
    notifyClubMilestones: json['notifyClubMilestones'] ?? true,
  );
}
