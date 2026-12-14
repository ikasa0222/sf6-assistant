import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sf6_tracker/core/utils/app_logger.dart';
import 'package:sf6_tracker/models/account_profile.dart';
import 'package:sf6_tracker/models/app_settings.dart';
import 'package:sf6_tracker/models/friend_model.dart';
import 'package:sf6_tracker/models/home_card_config.dart';

class StorageService {
  static final StorageService instance = StorageService._init();
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  
  static const String _keyAccounts = 'sf6_saved_accounts';
  static const String _keyActiveAccountId = 'sf6_active_account_id';
  static const String _keySettings = 'sf6_app_settings';

  StorageService._init();

  Future<List<CapcomAccount>> getAccounts() async {
    try {
      final jsonStr = await _secureStorage.read(key: _keyAccounts);
      if (jsonStr == null || jsonStr.isEmpty) return [];
      final list = jsonDecode(jsonStr) as List;
      final parsed = list.map((e) => CapcomAccount.fromJson(e as Map<String, dynamic>)).toList();
      final seenIds = <String>{};
      final uniqueAccounts = <CapcomAccount>[];
      for (final acc in parsed) {
        if (acc.id.isNotEmpty && !seenIds.contains(acc.id)) {
          seenIds.add(acc.id);
          uniqueAccounts.add(acc);
        }
      }
      return uniqueAccounts;
    } catch (e) {
      AppLogger.instance.warn('StorageService', 'Error reading accounts from secure storage: $e');
      return [];
    }
  }

  Future<void> saveAccounts(List<CapcomAccount> accounts) async {
    final seenIds = <String>{};
    final uniqueAccounts = <CapcomAccount>[];
    for (final acc in accounts) {
      if (acc.id.isNotEmpty && !seenIds.contains(acc.id)) {
        seenIds.add(acc.id);
        uniqueAccounts.add(acc);
      }
    }
    final list = uniqueAccounts.map((a) => a.toJson()).toList();
    await _secureStorage.write(key: _keyAccounts, value: jsonEncode(list));
  }

  static bool accountsMatch(CapcomAccount a, CapcomAccount b) {
    if (a.id.isNotEmpty && a.id == b.id) return true;
    final aCid = a.capcomId.trim();
    final bCid = b.capcomId.trim();
    if (aCid.isNotEmpty && bCid.isNotEmpty && aCid == bCid) return true;

    final aSids = <String>{
      if (aCid.isNotEmpty) aCid,
      for (final p in a.linkedPlatforms)
        if (p.shortId.trim().isNotEmpty) p.shortId.trim(),
    };
    final bSids = <String>{
      if (bCid.isNotEmpty) bCid,
      for (final p in b.linkedPlatforms)
        if (p.shortId.trim().isNotEmpty) p.shortId.trim(),
    };
    return aSids.any(bSids.contains);
  }

  static CapcomAccount mergeAccountPair(CapcomAccount existing, CapcomAccount incoming) {
    final mergedPlatforms = List<PlatformProfile>.from(existing.linkedPlatforms);
    int activeIdx = existing.activePlatformIndex;

    for (final inc in incoming.linkedPlatforms) {
      final idx = mergedPlatforms.indexWhere((p) => p.platformType == inc.platformType);
      if (idx >= 0) {
        final exPlat = mergedPlatforms[idx];
        mergedPlatforms[idx] = PlatformProfile(
          platformType: inc.platformType,
          shortId: inc.shortId.trim().isNotEmpty ? inc.shortId.trim() : exPlat.shortId,
          fighterId: inc.fighterId.trim().isNotEmpty ? inc.fighterId.trim() : exPlat.fighterId,
          avatarUrl: inc.avatarUrl.trim().isNotEmpty ? inc.avatarUrl : exPlat.avatarUrl,
          currentLp: (inc.currentLp != null && (inc.currentLp! > 0 || exPlat.currentLp == null))
              ? inc.currentLp
              : exPlat.currentLp,
          currentMr: (inc.currentMr != null && (inc.currentMr! > 0 || exPlat.currentMr == null))
              ? inc.currentMr
              : exPlat.currentMr,
          clubName: inc.clubName.trim().isNotEmpty ? inc.clubName : exPlat.clubName,
          mainCharId: inc.mainCharId.trim().isNotEmpty ? inc.mainCharId : exPlat.mainCharId,
          characterUsages: inc.characterUsages.isNotEmpty ? inc.characterUsages : exPlat.characterUsages,
          cookieSession: inc.cookieSession.trim().isNotEmpty
              ? inc.cookieSession.trim()
              : exPlat.cookieSession,
        );
        activeIdx = idx;
      } else {
        mergedPlatforms.add(inc);
        activeIdx = mergedPlatforms.length - 1;
      }
    }

    if (mergedPlatforms.isEmpty) {
      activeIdx = 0;
    } else if (activeIdx < 0 || activeIdx >= mergedPlatforms.length) {
      activeIdx = 0;
    }

    final resolvedCapcomId = incoming.capcomId.trim().isNotEmpty
        ? incoming.capcomId.trim()
        : existing.capcomId.trim();
    final resolvedId = existing.id.isNotEmpty
        ? existing.id
        : (incoming.id.isNotEmpty
            ? incoming.id
            : (resolvedCapcomId.isNotEmpty ? 'acc_$resolvedCapcomId' : 'acc_${DateTime.now().millisecondsSinceEpoch}'));

    return CapcomAccount(
      id: resolvedId,
      capcomId: resolvedCapcomId,
      displayName: incoming.displayName.trim().isNotEmpty ? incoming.displayName.trim() : existing.displayName,
      email: incoming.email.trim().isNotEmpty ? incoming.email.trim() : existing.email,
      cookieSession: incoming.cookieSession.trim().isNotEmpty ? incoming.cookieSession : existing.cookieSession,
      linkedPlatforms: mergedPlatforms,
      activePlatformIndex: activeIdx,
      lastLoginAt: incoming.lastLoginAt,
    );
  }

  Future<void> addOrUpdateAccount(CapcomAccount account) async {
    final accounts = await getAccounts();
    final matchedIndices = <int>[];
    for (var i = 0; i < accounts.length; i++) {
      if (accountsMatch(accounts[i], account)) {
        matchedIndices.add(i);
      }
    }

    CapcomAccount toSave = account;
    if (matchedIndices.isEmpty) {
      accounts.add(account);
    } else if (matchedIndices.length == 1 && accounts[matchedIndices.first].id == account.id) {
      accounts[matchedIndices.first] = account;
    } else {
      CapcomAccount merged = accounts[matchedIndices.first];
      for (var i = 1; i < matchedIndices.length; i++) {
        merged = mergeAccountPair(merged, accounts[matchedIndices[i]]);
      }
      merged = mergeAccountPair(merged, account);
      toSave = merged;
      final firstIdx = matchedIndices.first;
      for (var i = matchedIndices.length - 1; i >= 0; i--) {
        accounts.removeAt(matchedIndices[i]);
      }
      accounts.insert(firstIdx, toSave);
    }

    await saveAccounts(accounts);
    await setActiveAccountId(toSave.id);
  }

  Future<void> deleteAccount(String accountId) async {
    final accounts = await getAccounts();
    accounts.removeWhere((a) => a.id == accountId);
    await saveAccounts(accounts);
    
    final currentActive = await getActiveAccountId();
    if (currentActive == accountId) {
      if (accounts.isNotEmpty) {
        await setActiveAccountId(accounts.first.id);
      } else {
        await _secureStorage.delete(key: _keyActiveAccountId);
      }
    }
  }

  Future<String?> getActiveAccountId() async {
    return await _secureStorage.read(key: _keyActiveAccountId);
  }

  Future<void> setActiveAccountId(String accountId) async {
    await _secureStorage.write(key: _keyActiveAccountId, value: accountId);
  }

  Future<void> clearActiveAccountId() async {
    await _secureStorage.delete(key: _keyActiveAccountId);
  }

  Future<CapcomAccount?> getActiveAccount() async {
    final accounts = await getAccounts();
    if (accounts.isEmpty) return null;
    final activeId = await getActiveAccountId();
    if (activeId == null) return accounts.first;
    return accounts.firstWhere((a) => a.id == activeId, orElse: () => accounts.first);
  }

  static const String _keyClub = 'sf6_club_name';

  String _normalizePlatformSegment(String? platform) =>
      platform?.trim().toLowerCase() ?? '';

  String _scopedCacheKey(String prefix, String shortId, [String? platform]) {
    final sid = shortId.trim();
    final plat = _normalizePlatformSegment(platform);
    return plat.isNotEmpty ? '${prefix}_${sid}_$plat' : '${prefix}_$sid';
  }

  String? _readScopedWithLegacyFallback(
    SharedPreferences prefs,
    String prefix,
    String shortId, [
    String? platform,
  ]) {
    final sid = shortId.trim();
    if (sid.isEmpty) return null;
    final plat = _normalizePlatformSegment(platform);
    if (plat.isNotEmpty) {
      final platVal = prefs.getString('${prefix}_${sid}_$plat');
      if (platVal != null) return platVal;
    }
    return prefs.getString('${prefix}_$sid');
  }

  Future<String> getClubName([String? shortId, String? platform]) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final sid = shortId?.trim() ?? '';
      final plat = _normalizePlatformSegment(platform);
      if (sid.isNotEmpty) {
        if (plat.isNotEmpty) {
          final platScoped = prefs.getString('${_keyClub}_${sid}_$plat');
          if (platScoped != null) return platScoped;
        }
        final scoped = prefs.getString('${_keyClub}_$sid');
        if (scoped != null) return scoped;
        final hasAnyScoped = prefs.getKeys().any((k) => k.startsWith('${_keyClub}_'));
        if (!hasAnyScoped) {
          return prefs.getString(_keyClub) ?? '';
        }
        return '';
      }
      return prefs.getString(_keyClub) ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<void> saveClubName(String clubName, [String? shortId, String? platform]) async {
    final prefs = await SharedPreferences.getInstance();
    final sid = shortId?.trim() ?? '';
    final plat = _normalizePlatformSegment(platform);
    if (sid.isNotEmpty && plat.isNotEmpty) {
      await prefs.setString('${_keyClub}_${sid}_$plat', clubName);
    } else if (sid.isNotEmpty) {
      await prefs.setString('${_keyClub}_$sid', clubName);
    } else {
      await prefs.setString(_keyClub, clubName);
    }
  }

  Future<AppSettings> getSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_keySettings);
      if (jsonStr == null || jsonStr.isEmpty) return const AppSettings();
      return AppSettings.fromJson(jsonDecode(jsonStr) as Map<String, dynamic>);
    } catch (e) {
      return const AppSettings();
    }
  }

  Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keySettings, jsonEncode(settings.toJson()));
  }

  Future<void> saveSocialData(
    String shortId, {
    String? platform,
    List<Map<String, dynamic>>? friends,
    List<Map<String, dynamic>>? clubs,
  }) async {
    final sid = shortId.trim();
    if (sid.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    if (friends != null) {
      await prefs.setString(_scopedCacheKey('sf6_friends', sid, platform), jsonEncode(friends));
    }
    if (clubs != null) {
      await prefs.setString(_scopedCacheKey('sf6_clubs', sid, platform), jsonEncode(clubs));
    }
  }

  Future<List<Map<String, dynamic>>> getFriendsJson(String shortId, {String? platform}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = _readScopedWithLegacyFallback(prefs, 'sf6_friends', shortId, platform);
      if (str == null || str.isEmpty) return [];
      final list = jsonDecode(str) as List;
      return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> getClubsJson(String shortId, {String? platform}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = _readScopedWithLegacyFallback(prefs, 'sf6_clubs', shortId, platform);
      if (str == null || str.isEmpty) return [];
      final list = jsonDecode(str) as List;
      return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveRadarStatsJson(String shortId, Map<String, dynamic> stats, {String? platform}) async {
    final sid = shortId.trim();
    if (sid.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_scopedCacheKey('sf6_radar', sid, platform), jsonEncode(stats));
  }

  Future<Map<String, dynamic>?> getRadarStatsJson(String shortId, {String? platform}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = _readScopedWithLegacyFallback(prefs, 'sf6_radar', shortId, platform);
      if (str == null || str.isEmpty) return null;
      return Map<String, dynamic>.from(jsonDecode(str) as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCharacterUsagesJson(String shortId, List<Map<String, dynamic>> usages, {String? platform}) async {
    final sid = shortId.trim();
    if (sid.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_scopedCacheKey('sf6_usages', sid, platform), jsonEncode(usages));
  }

  Future<List<Map<String, dynamic>>> getCharacterUsagesJson(String shortId, {String? platform}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = _readScopedWithLegacyFallback(prefs, 'sf6_usages', shortId, platform);
      if (str == null || str.isEmpty) return [];
      final list = jsonDecode(str) as List;
      return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> savePlayTimeJson(String shortId, Map<String, dynamic> playTime, {String? platform}) async {
    final sid = shortId.trim();
    if (sid.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_scopedCacheKey('sf6_playtime', sid, platform), jsonEncode(playTime));
  }

  Future<Map<String, dynamic>?> getPlayTimeJson(String shortId, {String? platform}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = _readScopedWithLegacyFallback(prefs, 'sf6_playtime', shortId, platform);
      if (str == null || str.isEmpty) return null;
      return Map<String, dynamic>.from(jsonDecode(str) as Map);
    } catch (_) {
      return null;
    }
  }

  Future<String?> getLastUpdateCheckDate() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('sf6_last_update_check_date');
    } catch (_) {
      return null;
    }
  }

  Future<void> setLastUpdateCheckDate(String dateStr) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('sf6_last_update_check_date', dateStr);
    } catch (_) {}
  }

  static const String _followedPlayersPrefKey = 'sf6_followed_short_ids';
  static const String _followedPlayersDataKey = 'sf6_followed_players_data';

  String _scopedFollowedKey(String base, String? ownerShortId) {
    final sid = ownerShortId?.trim() ?? '';
    return sid.isNotEmpty ? '${base}_$sid' : base;
  }

  bool _hasAnyScopedFollowedKeys(SharedPreferences prefs) {
    return prefs.getKeys().any(
          (k) => k.startsWith('${_followedPlayersPrefKey}_') || k.startsWith('${_followedPlayersDataKey}_'),
        );
  }

  Future<List<FriendModel>> getFollowedPlayers({String? ownerShortId}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final sid = ownerShortId?.trim() ?? '';
      String? str;
      if (sid.isNotEmpty) {
        str = prefs.getString(_scopedFollowedKey(_followedPlayersDataKey, sid));
        if (str == null && !_hasAnyScopedFollowedKeys(prefs)) {
          str = prefs.getString(_followedPlayersDataKey);
        }
      } else {
        str = prefs.getString(_followedPlayersDataKey);
      }
      if (str == null || str.isEmpty) return [];
      final list = jsonDecode(str) as List;
      return list.map((e) => FriendModel.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveFollowedPlayers(List<FriendModel> players, {String? ownerShortId}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final dataKey = _scopedFollowedKey(_followedPlayersDataKey, ownerShortId);
      final prefKey = _scopedFollowedKey(_followedPlayersPrefKey, ownerShortId);
      final jsonList = players.map((p) => p.toJson()).toList();
      await prefs.setString(dataKey, jsonEncode(jsonList));
      final ids = players.map((p) => p.shortId.trim()).where((id) => id.isNotEmpty).toSet().toList();
      await prefs.setString(prefKey, jsonEncode(ids));
    } catch (_) {}
  }

  Future<List<String>> getFollowedShortIds({String? ownerShortId}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final sid = ownerShortId?.trim() ?? '';
      String? str;
      if (sid.isNotEmpty) {
        str = prefs.getString(_scopedFollowedKey(_followedPlayersPrefKey, sid));
        if (str == null && !_hasAnyScopedFollowedKeys(prefs)) {
          str = prefs.getString(_followedPlayersPrefKey);
        }
      } else {
        str = prefs.getString(_followedPlayersPrefKey);
      }
      if (str == null || str.isEmpty) return [];
      final list = jsonDecode(str) as List;
      return list.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toSet().toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveFollowedShortIds(List<String> ids, {String? ownerShortId}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cleanIds = ids.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList();
      final prefKey = _scopedFollowedKey(_followedPlayersPrefKey, ownerShortId);
      final dataKey = _scopedFollowedKey(_followedPlayersDataKey, ownerShortId);
      await prefs.setString(prefKey, jsonEncode(cleanIds));

      final existingPlayers = await getFollowedPlayers(ownerShortId: ownerShortId);
      final cleanSet = cleanIds.toSet();
      final syncedPlayers = <FriendModel>[];
      final presentSids = <String>{};
      for (final p in existingPlayers) {
        final pSid = p.shortId.trim();
        if (pSid.isNotEmpty && cleanSet.contains(pSid) && !presentSids.contains(pSid)) {
          presentSids.add(pSid);
          syncedPlayers.add(p);
        }
      }
      for (final id in cleanIds) {
        if (!presentSids.contains(id)) {
          presentSids.add(id);
          syncedPlayers.add(FriendModel(
            shortId: id,
            fighterId: id,
            mainCharacterId: 'luke',
            lp: 0,
            mr: 0,
            platform: 'steam',
            isOnline: false,
            statusText: '离线',
            lastSeen: DateTime.now(),
          ));
        }
      }
      await prefs.setString(dataKey, jsonEncode(syncedPlayers.map((p) => p.toJson()).toList()));
    } catch (_) {}
  }

  Future<bool> isFollowing(String shortId, [String? fighterId, String? ownerShortId]) async {
    final sId = shortId.trim();
    final fId = (fighterId ?? '').trim().toLowerCase();
    if (sId.isEmpty && fId.isEmpty) return false;

    final players = await getFollowedPlayers(ownerShortId: ownerShortId);
    for (final p in players) {
      if (sId.isNotEmpty && p.shortId.trim() == sId) return true;
      if (fId.isNotEmpty && p.fighterId.trim().toLowerCase() == fId) return true;
    }

    if (sId.isNotEmpty) {
      final list = await getFollowedShortIds(ownerShortId: ownerShortId);
      if (list.contains(sId)) return true;
    }
    return false;
  }

  Future<bool> toggleFollowPlayer(FriendModel player, {String? ownerShortId}) async {
    final sId = player.shortId.trim();
    final fId = player.fighterId.trim().toLowerCase();
    final players = await getFollowedPlayers(ownerShortId: ownerShortId);
    final ids = await getFollowedShortIds(ownerShortId: ownerShortId);

    final existingIdx = players.indexWhere((p) {
      if (sId.isNotEmpty && p.shortId.trim() == sId) return true;
      if (fId.isNotEmpty && p.fighterId.trim().toLowerCase() == fId) return true;
      return false;
    });

    final isCurrentlyFollowed = existingIdx != -1 || (sId.isNotEmpty && ids.contains(sId));

    if (isCurrentlyFollowed) {
      if (existingIdx != -1) {
        players.removeAt(existingIdx);
      }
      if (sId.isNotEmpty) {
        ids.removeWhere((id) => id == sId);
      }
      try {
        final prefs = await SharedPreferences.getInstance();
        final dataKey = _scopedFollowedKey(_followedPlayersDataKey, ownerShortId);
        final prefKey = _scopedFollowedKey(_followedPlayersPrefKey, ownerShortId);
        final mergedIds = <String>{
          ...ids.map((id) => id.trim()).where((id) => id.isNotEmpty && id != sId),
          ...players.map((p) => p.shortId.trim()).where((id) => id.isNotEmpty && id != sId),
        }.toList();
        await prefs.setString(dataKey, jsonEncode(players.map((p) => p.toJson()).toList()));
        await prefs.setString(prefKey, jsonEncode(mergedIds));
      } catch (_) {}
      return false;
    } else {
      players.insert(0, player);
      await saveFollowedPlayers(players, ownerShortId: ownerShortId);
      return true;
    }
  }

  Future<bool> toggleFollow(String shortId, [FriendModel? fallbackPlayer, String? ownerShortId]) async {
    final sId = shortId.trim();
    if (sId.isEmpty && fallbackPlayer == null) return false;
    if (fallbackPlayer != null) {
      return await toggleFollowPlayer(fallbackPlayer, ownerShortId: ownerShortId);
    }
    final list = await getFollowedShortIds(ownerShortId: ownerShortId);
    final players = await getFollowedPlayers(ownerShortId: ownerShortId);
    final isCurrentlyFollowed = list.contains(sId) || players.any((p) => p.shortId.trim() == sId);
    bool nowFollowed;
    if (isCurrentlyFollowed) {
      list.removeWhere((id) => id == sId);
      players.removeWhere((p) => p.shortId.trim() == sId);
      nowFollowed = false;
    } else {
      list.insert(0, sId);
      if (!players.any((p) => p.shortId.trim() == sId)) {
        players.insert(0, FriendModel(
          shortId: sId,
          fighterId: sId,
          mainCharacterId: 'luke',
          lp: 0,
          mr: 0,
          platform: 'steam',
          isOnline: false,
          statusText: '离线',
          lastSeen: DateTime.now(),
        ));
      }
      nowFollowed = true;
    }
    await saveFollowedPlayers(players, ownerShortId: ownerShortId);
    return nowFollowed;
  }

  static const String _keyLastAnnouncementVersion = 'sf6_last_announcement_version';

  Future<String?> getLastSeenAnnouncementVersion() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyLastAnnouncementVersion);
  }

  Future<void> setLastSeenAnnouncementVersion(String version) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLastAnnouncementVersion, version);
  }

  static const String _keyHomeCardConfigs = 'sf6_home_card_configs';

  Future<List<HomeCardConfig>> getHomeCardConfigs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_keyHomeCardConfigs);
      if (jsonStr == null || jsonStr.isEmpty) {
        return HomeCardConfig.defaults;
      }
      final list = jsonDecode(jsonStr) as List;
      final savedConfigs = list
          .map((e) => HomeCardConfig.fromJson(e as Map<String, dynamic>))
          .toList();

      final existingKeys = savedConfigs.map((c) => c.key).toSet();
      final result = List<HomeCardConfig>.from(savedConfigs);
      for (final def in HomeCardConfig.defaults) {
        if (!existingKeys.contains(def.key)) {
          result.add(def);
        }
      }
      return result;
    } catch (e) {
      return HomeCardConfig.defaults;
    }
  }

  Future<void> saveHomeCardConfigs(List<HomeCardConfig> configs) async {
    final prefs = await SharedPreferences.getInstance();
    final list = configs.map((c) => c.toJson()).toList();
    await prefs.setString(_keyHomeCardConfigs, jsonEncode(list));
  }

  Future<int> clearCachedApiPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    const prefixes = [
      'sf6_friends_',
      'sf6_clubs_',
      'sf6_radar_',
      'sf6_usages_',
      'sf6_playtime_',
      'sf6_club_name_',
    ];
    final keysToRemove = prefs
        .getKeys()
        .where((k) => k == _keyClub || prefixes.any((prefix) => k.startsWith(prefix)))
        .toList();
    for (final key in keysToRemove) {
      await prefs.remove(key);
    }
    return keysToRemove.length;
  }

  Future<int> mergeBackupAccounts(List<CapcomAccount> importedAccounts) async {
    if (importedAccounts.isEmpty) return 0;
    final accounts = await getAccounts();
    int mergedCount = 0;

    for (final raw in importedAccounts) {
      final incoming = raw.copyWith(
        cookieSession: '',
        linkedPlatforms: raw.linkedPlatforms
            .map((p) => p.copyWith(cookieSession: ''))
            .toList(),
      );
      if (incoming.id.trim().isEmpty &&
          incoming.capcomId.trim().isEmpty &&
          incoming.linkedPlatforms.isEmpty) {
        continue;
      }

      final matchedIndices = <int>[];
      for (var i = 0; i < accounts.length; i++) {
        if (accountsMatch(accounts[i], incoming)) {
          matchedIndices.add(i);
        }
      }

      if (matchedIndices.isEmpty) {
        accounts.add(incoming);
      } else {
        CapcomAccount merged = accounts[matchedIndices.first];
        for (var i = 1; i < matchedIndices.length; i++) {
          merged = mergeAccountPair(merged, accounts[matchedIndices[i]]);
        }
        merged = mergeAccountPair(merged, incoming);
        final firstIdx = matchedIndices.first;
        for (var i = matchedIndices.length - 1; i >= 0; i--) {
          accounts.removeAt(matchedIndices[i]);
        }
        accounts.insert(firstIdx, merged);
      }
      mergedCount++;
    }

    if (mergedCount > 0) {
      await saveAccounts(accounts);
    }
    return mergedCount;
  }

  Future<void> mergeFollowedPlayers(List<FriendModel> incomingPlayers, {String? ownerShortId}) async {
    if (incomingPlayers.isEmpty) return;
    final existing = await getFollowedPlayers(ownerShortId: ownerShortId);
    final merged = List<FriendModel>.from(existing);

    for (final p in incomingPlayers) {
      final pSid = p.shortId.trim();
      final pFid = p.fighterId.trim().toLowerCase();
      final idx = merged.indexWhere((e) {
        if (pSid.isNotEmpty && e.shortId.trim() == pSid) return true;
        if (pFid.isNotEmpty && e.fighterId.trim().toLowerCase() == pFid) return true;
        return false;
      });
      if (idx >= 0) {
        merged[idx] = p;
      } else {
        merged.add(p);
      }
    }
    await saveFollowedPlayers(merged, ownerShortId: ownerShortId);
  }

  Future<void> mergeFollowedShortIds(List<String> incomingIds, {String? ownerShortId}) async {
    final cleanIncoming = incomingIds.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (cleanIncoming.isEmpty) return;
    final existing = await getFollowedShortIds(ownerShortId: ownerShortId);
    final merged = <String>{...existing, ...cleanIncoming}.toList();
    await saveFollowedShortIds(merged, ownerShortId: ownerShortId);
  }
}
