import 'package:dio/dio.dart';
import 'package:sf6_tracker/core/network/next_data_parser.dart';
import 'package:sf6_tracker/core/storage/database_helper.dart';
import 'package:sf6_tracker/core/storage/secure_storage.dart';
import 'package:sf6_tracker/core/utils/app_logger.dart';
import 'package:sf6_tracker/models/account_profile.dart';
import 'package:sf6_tracker/models/club_model.dart';
import 'package:sf6_tracker/models/matchup_stat.dart';
import 'package:sf6_tracker/models/play_time_model.dart';
import 'package:sf6_tracker/models/user_profile.dart';
import 'package:sf6_tracker/services/auth_service.dart';
import 'package:sf6_tracker/services/battle_log_service.dart';
import 'package:sf6_tracker/services/social_service.dart';
import 'package:sf6_tracker/services/stats_service.dart';

class SyncResult {
  final bool success;
  final bool needLogin;
  final String message;
  final int recordsUpdated;
  final int friendsUpdated;
  final int clubsUpdated;

  const SyncResult({
    required this.success,
    this.needLogin = false,
    required this.message,
    this.recordsUpdated = 0,
    this.friendsUpdated = 0,
    this.clubsUpdated = 0,
  });
}

class CapcomSyncEngine {
  static bool _isSyncing = false;
  static bool get isSyncing => _isSyncing;

  static bool tryAcquireExternalSync() {
    if (_isSyncing) return false;
    _isSyncing = true;
    return true;
  }

  static void releaseExternalSync() {
    _isSyncing = false;
  }

  static Future<List<ClubModel>> fetchClubsWithDetails({
    required Dio dio,
    required String shortId,
    Map<String, dynamic>? circleInfo,
    String circleName = '',
  }) async {
    List<ClubModel> parsedClubs = [];

    try {
      final listRes = await dio.get('https://www.streetfighter.com/6/buckler/zh-hans/club/list');
      final cData = NextDataParser.extractNextDataFromHtml(listRes.data.toString());
      if (cData != null) {
        parsedClubs = NextDataParser.parseClubsList(cData);
      }
    } catch (_) {}

    if (parsedClubs.isEmpty && shortId.isNotEmpty) {
      try {
        final profRes = await dio.get('https://www.streetfighter.com/6/buckler/zh-hans/profile/$shortId/club');
        final cData = NextDataParser.extractNextDataFromHtml(profRes.data.toString());
        if (cData != null) {
          parsedClubs = NextDataParser.parseClubsList(cData);
        }
      } catch (_) {}
    }

    if (parsedClubs.isEmpty && circleName.isNotEmpty) {
      final fallbackTag = circleInfo?['circle_tag']?.toString() ??
          (circleName.length > 4 ? circleName.substring(0, 4).toUpperCase() : circleName.toUpperCase());
      parsedClubs.add(ClubModel(
        clubId: circleInfo?['circle_id']?.toString() ?? 'club_${circleName.hashCode.abs()}',
        clubName: circleName,
        tag: fallbackTag,
        isMainClub: true,
        memberCount: 0,
        members: [],
      ));
    }

    final detailedClubs = <ClubModel>[];
    final realMainClubId = parsedClubs.any((c) => c.isMainClub)
        ? parsedClubs.firstWhere((c) => c.isMainClub).clubId
        : (parsedClubs.isNotEmpty ? parsedClubs.first.clubId : '');

    for (int i = 0; i < parsedClubs.length; i++) {
      final cur = parsedClubs[i];
      final bool isThisMain = cur.clubId == realMainClubId || (realMainClubId.isEmpty && i == 0);

      if (cur.clubId.isNotEmpty && !cur.clubId.startsWith('club_')) {
        try {
          final detailRes = await dio.get('https://www.streetfighter.com/6/buckler/zh-hans/club/${cur.clubId}');
          final dData = NextDataParser.extractNextDataFromHtml(detailRes.data.toString());
          if (dData != null) {
            final detailed = NextDataParser.parseClub(dData);
            if (detailed != null) {
              detailedClubs.add(NextDataParser.mergeClubDetail(cur, detailed, isMainClub: isThisMain));
              continue;
            }
          }
        } catch (_) {}
      }
      detailedClubs.add(cur.copyWith(isMainClub: isThisMain));
    }

    return detailedClubs;
  }

  static Future<SyncResult> performFullSync({
    required AuthService authService,
    required BattleLogService battleLogService,
    StatsService? statsService,
    SocialService? socialService,
    void Function(double progress, String status)? onProgress,
  }) async {
    if (_isSyncing) {
      return const SyncResult(
        success: false,
        message: '正在自动更新数据中，请稍候...',
      );
    }

    _isSyncing = true;
    battleLogService.setSyncing(true);

    final startingAccountId = authService.activeAccount?.id;
    final activePlat = authService.activePlatform;
    String shortId = activePlat?.shortId ?? '';
    final startingShortId = shortId;
    final startingPlatformCode = activePlat?.platformType.code ?? 'switch2';

    bool hasAccountSwitched() {
      if (authService.activeAccount?.id != startingAccountId) {
        return true;
      }
      final curPlat = authService.activePlatform;
      if (activePlat != null) {
        if (curPlat == null || curPlat.platformType.code != startingPlatformCode) {
          return true;
        }
        if (startingShortId.isNotEmpty && curPlat.shortId != startingShortId) {
          return true;
        }
      } else if (curPlat != null) {
        return true;
      }
      return false;
    }

    try {
      AppLogger.instance.sync('SyncEngine', '[REFRESH_INIT] 开始全量数据同步, shortId: $shortId, platform: ${activePlat?.platformType.displayName}, accountId: $startingAccountId');
      onProgress?.call(0.15, '正在获取官方登录会话与 Cookie...');

      final String platCookie = (activePlat?.cookieSession ?? '').trim();
      final String cookieHeader = platCookie.isNotEmpty
          ? platCookie
          : (authService.activeAccount?.cookieSession ?? '').trim();

      if (cookieHeader.isEmpty) {
        AppLogger.instance.warn('SyncEngine', '[REFRESH_COOKIE] 未检测到当前账号的有效 Cookie 会话，提示重新登录');
        return const SyncResult(
          success: false,
          needLogin: true,
          message: '未检测到有效的官方登录会话，请先登录授权。',
        );
      }

      final dio = Dio(BaseOptions(
        headers: {
          'Cookie': cookieHeader,
          'User-Agent': 'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36',
          'Referer': 'https://www.streetfighter.com/6/buckler/zh-hans/',
          'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
        },
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
      ));

      // Auto-discover Short ID if not set
      if (shortId.isEmpty) {
        try {
          final discRes = await dio.get('https://www.streetfighter.com/6/buckler/zh-hans/fighterslist/friend');
          final fData = NextDataParser.extractNextDataFromHtml(discRes.data.toString());
          if (fData != null) {
            final fProps = fData['props']?['pageProps'] as Map<String, dynamic>? ?? {};
            final bInfo = fProps['fighter_banner_info'] as Map<String, dynamic>? ?? {};
            final pInfo = bInfo['personal_info'] as Map<String, dynamic>? ?? {};
            shortId = (pInfo['short_id'] ?? bInfo['short_id'] ?? '').toString();
          }
        } catch (_) {}
      }

      if (shortId.isEmpty) {
        return const SyncResult(
          success: false,
          needLogin: true,
          message: '未检测到已绑定的 Short ID，请先在登录页面完成同步。',
        );
      }

      final profileUrl = 'https://www.streetfighter.com/6/buckler/zh-hans/profile/$shortId';
      onProgress?.call(0.3, '正在拉取官方个人主页档案...');

      final profileRes = await dio.get(profileUrl);
      if (hasAccountSwitched()) {
        AppLogger.instance.warn(
          'SyncEngine',
          '账号或平台在拉取个人主页后发生切换，已安全终止本次同步写入。',
        );
        return const SyncResult(
          success: false,
          message: '检测到当前账号已切换，已安全终止本次同步写入。',
        );
      }
      final nextData = NextDataParser.extractNextDataFromHtml(profileRes.data.toString());

      if (nextData == null) {
        return const SyncResult(
          success: false,
          needLogin: true,
          message: '官方登录会话已过期，请重新登录。',
        );
      }

      final pageProps = nextData['props']?['pageProps'] as Map<String, dynamic>? ?? {};
      final bannerInfo = pageProps['fighter_banner_info'] as Map<String, dynamic>? ?? {};
      final personalInfo = bannerInfo['personal_info'] as Map<String, dynamic>? ?? {};
      final leagueInfo = bannerInfo['favorite_character_league_info'] as Map<String, dynamic>? ?? {};
      final circleInfo = bannerInfo['main_circle'] as Map<String, dynamic>? ?? {};

      final fighterName = (personalInfo['fighter_id'] ?? bannerInfo['fighter_id'] ?? activePlat?.fighterId ?? '玩家_$shortId').toString();
      final rawBannerLp = leagueInfo['league_point'] ?? activePlat?.currentLp ?? 0;
      final rawBannerMr = leagueInfo['master_rating'] ?? activePlat?.currentMr ?? 0;
      final lp = NextDataParser.toInt(rawBannerLp);
      final mr = NextDataParser.toInt(rawBannerMr);
      final circleName = (circleInfo['circle_name'] ?? activePlat?.clubName ?? '').toString();

      PlayTimeModel? ptProfile;
      try {
        final parsed = NextDataParser.parsePlayTime(nextData);
        if (parsed.hasData) ptProfile = parsed;
      } catch (_) {}
      final profileBattleStats = NextDataParser.extractBattleStatsMap(nextData);

      onProgress?.call(0.45, '正在并发拉取历史对局、全角色积分、好友与战队...');

      List<dynamic> rawReplays = [];
      List<dynamic> rawFriends = [];
      List<dynamic> rawClubMembers = [];
      List<CharacterUsage> characterUsages = [];
      Map<String, List<MatchupStat>> officialMatchups = {};
      PlayTimeModel? ptPlay;
      Map<String, dynamic> playBattleStats = {};

      // 1. Fetch /play
      final playFuture = dio.get('https://www.streetfighter.com/6/buckler/zh-hans/profile/$shortId/play').then((res) {
        final playData = NextDataParser.extractNextDataFromHtml(res.data.toString());
        if (playData == null) return;

        characterUsages = NextDataParser.parseCharacterUsagesFromPlay(playData);
        playBattleStats = NextDataParser.extractBattleStatsMap(playData);

        try {
          officialMatchups = NextDataParser.parseOfficialRivalMatchups(playData);
        } catch (e) {
          AppLogger.instance.warn('SyncEngine', '解析官方对手克制表异常: $e');
        }

        try {
          final parsed = NextDataParser.parsePlayTime(playData);
          if (parsed.hasData) ptPlay = parsed;
        } catch (e) {
          AppLogger.instance.warn('SyncEngine', '解析 /play 模式时长异常: $e');
        }
      }).catchError((e) {
        AppLogger.instance.warn('SyncEngine', '同步 /play 异常: $e');
      });

      // 2. Fetch /friend
      final friendFuture = dio.get('https://www.streetfighter.com/6/buckler/zh-hans/fighterslist/friend').then((res) {
        final fData = NextDataParser.extractNextDataFromHtml(res.data.toString());
        if (fData != null) {
          final fFriends = NextDataParser.parseFriends(fData);
          if (fFriends.isNotEmpty) {
            rawFriends = fFriends.map((f) => f.toJson()).toList();
          }
        }
      }).catchError((e) {
        AppLogger.instance.warn('SyncEngine', '同步 /friend 异常: $e');
      });

      // 3. Fetch clubs
      final clubFuture = Future(() async {
        final detailedClubs = await fetchClubsWithDetails(
          dio: dio,
          shortId: shortId,
          circleInfo: circleInfo,
          circleName: circleName,
        );
        rawClubMembers = detailedClubs.map((c) => c.toJson()).toList();
      }).catchError((e) {
        AppLogger.instance.warn('SyncEngine', '同步战队模块异常: $e');
      });

      // 4. Batch & incremental fetch of battlelog (up to 10 pages, 100 replays)
      final existingCodes = await DatabaseHelper.instance.getExistingReplayCodes(
        shortId: shortId,
        platform: startingPlatformCode,
      );
      bool shouldStopEarly = false;

      Future<({List<dynamic> items, bool ok})> fetchBattlelogPage(int p) async {
        try {
          final url = 'https://www.streetfighter.com/6/buckler/zh-hans/profile/$shortId/battlelog${p > 1 ? "?page=$p" : ""}';
          final res = await dio.get(url);
          final bData = NextDataParser.extractNextDataFromHtml(res.data.toString());
          if (bData != null) {
            final bProps = bData['props']?['pageProps'];
            final rList = bProps?['replay_list'] ?? bProps?['battle_list'] ?? bProps?['battlelog'] ?? bProps?['replays'] ?? bProps?['play']?['replay_list'];
            if (rList is List) {
              return (items: rList, ok: true);
            }
          }
        } catch (e) {
          AppLogger.instance.warn('SyncEngine', '同步 battlelog 第 $p 页异常: $e');
        }
        return (items: const <dynamic>[], ok: false);
      }

      final seenReplayKeys = <String>{};

      // Step 4a: Fetch page 1 first
      final page1Res = await fetchBattlelogPage(1);
      int page1NewCount = 0;
      for (final item in page1Res.items) {
        if (item is! Map) continue;
        final itemMap = item is Map<String, dynamic> ? item : Map<String, dynamic>.from(item);
        final rId = NextDataParser.resolveReplayDedupKey(itemMap);
        if (!existingCodes.contains(rId.toLowerCase())) {
          page1NewCount++;
        }
        if (seenReplayKeys.add(rId)) {
          rawReplays.add(itemMap);
        }
      }

      // If page 1 parsed cleanly and is empty or has zero new replays when DB has cache, skip older pages
      if (page1Res.ok && (page1Res.items.isEmpty || (existingCodes.isNotEmpty && page1NewCount == 0))) {
        shouldStopEarly = true;
        AppLogger.instance.sync('SyncEngine', '[REFRESH_SHORT_CIRCUIT] 第 1 页无新对局或已到底部，跳过后续页拉取');
      }

      // Step 4b: If not stopped early, fetch in small batches of 2
      if (!shouldStopEarly) {
        for (int batchStart = 2; batchStart <= 10; batchStart += 2) {
          if (hasAccountSwitched()) {
            AppLogger.instance.warn('SyncEngine', '检测到当前账号已切换，停止后续 battlelog 分页拉取。');
            break;
          }
          final pagesToFetch = [batchStart, if (batchStart + 1 <= 10) batchStart + 1];
          final batchResults = await Future.wait(pagesToFetch.map(fetchBattlelogPage));

          bool allBatchExisted = true;
          bool hasAnyValidNonEmptyPage = false;
          bool anyPageSucceeded = false;
          bool allPagesSucceededAndEmpty = true;

          for (final res in batchResults) {
            if (!res.ok) {
              allBatchExisted = false;
              allPagesSucceededAndEmpty = false;
              continue;
            }
            anyPageSucceeded = true;
            if (res.items.isEmpty) continue;
            allPagesSucceededAndEmpty = false;
            hasAnyValidNonEmptyPage = true;
            for (final item in res.items) {
              if (item is! Map) continue;
              final itemMap = item is Map<String, dynamic> ? item : Map<String, dynamic>.from(item);
              final rId = NextDataParser.resolveReplayDedupKey(itemMap);
              final isNew = !existingCodes.contains(rId.toLowerCase());
              if (isNew) {
                allBatchExisted = false;
              }
              if (seenReplayKeys.add(rId)) {
                rawReplays.add(itemMap);
              }
            }
          }

          if ((anyPageSucceeded && allPagesSucceededAndEmpty) ||
              (existingCodes.isNotEmpty && hasAnyValidNonEmptyPage && allBatchExisted)) {
            AppLogger.instance.sync('SyncEngine', '[REFRESH_BATCH_STOP] 批次 [$pagesToFetch] 全部为已存历史对局或已达末页，停止向下翻页');
            break;
          }
        }
      }

      await Future.wait([playFuture, friendFuture, clubFuture]);
      AppLogger.instance.sync('SyncEngine', '[REFRESH_NET_DISPATCH] 所有并发网络请求完成, replays=${rawReplays.length}, usages=${characterUsages.length}, friends=${rawFriends.length}, clubs=${rawClubMembers.length}');

      // Guard BEFORE writing ANY data to SQLite or StorageService
      if (hasAccountSwitched()) {
        AppLogger.instance.warn(
          'SyncEngine',
          '账号或平台在同步过程中发生切换 (发起时: $startingAccountId/$startingShortId/$startingPlatformCode, 当前: ${authService.activeAccount?.id}/${authService.activePlatform?.shortId}/${authService.activePlatform?.platformType.code})，丢弃旧账号拉取结果以防串号与状态覆盖',
        );
        return const SyncResult(
          success: false,
          message: '检测到当前账号已切换，已安全终止本次同步写入。',
        );
      }

      onProgress?.call(0.85, '正在写入 SQLite 本地数据库并刷新所有页面...');
      AppLogger.instance.sync('SyncEngine', '[REFRESH_DB_STAGE] 开始写入 SQLite 与本地缓存');

      // 1. Save replays to SQLite
      if (rawReplays.isNotEmpty) {
        final records = NextDataParser.parseBattleLog(
          {'props': {'pageProps': {'replay_list': rawReplays}}},
          userShortId: shortId,
          platform: startingPlatformCode,
        );
        if (records.isNotEmpty) {
          await DatabaseHelper.instance.batchInsertBattleRecords(records);
        }
      }

      // 2. Save official rival matchups
      if (officialMatchups.isNotEmpty) {
        await DatabaseHelper.instance.insertOfficialMatchupStats(
          shortId: shortId,
          platform: startingPlatformCode,
          statsMap: officialMatchups,
        );
        AppLogger.instance.sql('SyncEngine', '同步官方全生涯对手克制表: ${officialMatchups.length} 个角色对策');
      }

      // 3. Save play time (awaited)
      final effectivePt = (ptPlay != null && ptPlay!.hasData) ? ptPlay : ptProfile;
      if (effectivePt != null && effectivePt.hasData && shortId.isNotEmpty) {
        await StorageService.instance.savePlayTimeJson(
          shortId,
          effectivePt.toJson(),
          platform: startingPlatformCode,
        );
        AppLogger.instance.net('SyncEngine', '成功持久化官方模式时长: ${effectivePt.items.length} 个模式, 累计 ${effectivePt.formattedTotalDuration}');
      }

      // 4. Parse & persist RadarStats
      final rawBattleStats = playBattleStats.isNotEmpty ? playBattleStats : profileBattleStats;
      if (rawBattleStats.isNotEmpty) {
        final radarStats = NextDataParser.parseRadarStats(rawBattleStats);
        if (radarStats.hasData) {
          await StorageService.instance.saveRadarStatsJson(
            shortId,
            radarStats.toJson(),
            platform: startingPlatformCode,
          );
        }
      }

      // 5. Save social data
      if (rawFriends.isNotEmpty || rawClubMembers.isNotEmpty) {
        await StorageService.instance.saveSocialData(
          shortId,
          platform: startingPlatformCode,
          friends: rawFriends.map((f) => f is Map ? Map<String, dynamic>.from(f) : <String, dynamic>{}).toList(),
          clubs: rawClubMembers.map((c) => c is Map ? Map<String, dynamic>.from(c) : <String, dynamic>{}).toList(),
        );
      }
      if (circleName.isNotEmpty && shortId.isNotEmpty) {
        await StorageService.instance.saveClubName(circleName, shortId, startingPlatformCode);
      }

      // 6. Resolve main character
      String mainChar = activePlat?.mainCharId.isNotEmpty == true ? activePlat!.mainCharId : 'luke';
      if (characterUsages.isNotEmpty) {
        final sorted = List<CharacterUsage>.from(characterUsages)..sort((a, b) => b.matches.compareTo(a.matches));
        mainChar = sorted.first.characterId;
      }

      int finalDirectLp = lp;
      int finalDirectMr = mr;
      final rankedUsages = characterUsages.where((u) => u.lp > 0 || u.mr > 0).toList();
      if (finalDirectLp <= 0 && finalDirectMr <= 0 && rankedUsages.isNotEmpty) {
        CharacterUsage? mainU;
        for (final u in rankedUsages) {
          if (u.characterId.toLowerCase() == mainChar.toLowerCase()) {
            mainU = u;
            break;
          }
        }
        mainU ??= rankedUsages.first;
        finalDirectLp = mainU.lp;
        finalDirectMr = mainU.mr;
      }

      // Re-check account/platform switch before AuthService & UI service reloads
      if (hasAccountSwitched()) {
        AppLogger.instance.warn(
          'SyncEngine',
          '账号或平台在落库后发生切换，跳过 AuthService 与服务刷新。',
        );
        return const SyncResult(
          success: false,
          message: '检测到当前账号已切换，已安全终止本次同步写入。',
        );
      }

      // 7. Update AuthService
      AppLogger.instance.sync('SyncEngine', '[REFRESH_STATE_TRANSITION] 写入更新至 AuthService & BattleLogService');
      await authService.updateActiveProfile(
        targetAccountId: startingAccountId,
        fighterId: fighterName,
        shortId: shortId,
        platformType: activePlat?.platformType ?? PlatformType.nintendoSwitch2,
        lp: finalDirectLp,
        mr: finalDirectMr,
        mainCharId: mainChar,
        clubName: circleName,
        characterUsages: characterUsages,
      );

      if (hasAccountSwitched()) {
        return const SyncResult(
          success: false,
          message: '检测到当前账号已切换，已安全终止本次同步写入。',
        );
      }

      // 8. Refresh Services
      await battleLogService.loadRecords(
        shortId: shortId,
        platform: startingPlatformCode,
        fighterId: fighterName,
        lp: finalDirectLp,
        mr: finalDirectMr,
        mainCharId: mainChar,
        clubName: circleName,
        characterUsages: characterUsages,
        forceSync: true,
      );

      if (statsService != null && !hasAccountSwitched()) {
        await statsService.loadStats(
          shortId: shortId,
          platform: startingPlatformCode,
        );
      }

      if (socialService != null && !hasAccountSwitched()) {
        await socialService.loadSocialData(
          shortId: shortId,
          platform: startingPlatformCode,
          clubName: circleName,
        );
      }

      AppLogger.instance.sync(
        'CapcomSyncEngine',
        '[REFRESH_DONE] 全量数据同步完成: 对局 ${rawReplays.length} 局, 角色 ${characterUsages.length} 个, 好友 ${rawFriends.length} 个, 战队 ${rawClubMembers.length} 个',
      );

      onProgress?.call(1.0, '同步成功！已更新 ${rawReplays.length} 局对战、全角色积分、${rawFriends.length} 位好友与战队。');

      return SyncResult(
        success: true,
        message: '已成功同步官方最新战绩 (更新 ${rawReplays.length} 局对战)',
        recordsUpdated: rawReplays.length,
        friendsUpdated: rawFriends.length,
        clubsUpdated: rawClubMembers.length,
      );
    } catch (e, stack) {
      if (hasAccountSwitched()) {
        AppLogger.instance.warn(
          'CapcomSyncEngine',
          '账号或平台在同步异常时已切换，忽略旧身份错误: ${AppLogger.sanitizeMessage(e.toString())}',
        );
        return const SyncResult(
          success: false,
          message: '检测到当前账号已切换，已安全终止本次同步写入。',
        );
      }
      AppLogger.instance.error('CapcomSyncEngine', '同步异常: $e\n$stack');
      final bool isAuthError = e is DioException && (e.response?.statusCode == 401 || e.response?.statusCode == 403);
      final cleanMsg = AppLogger.sanitizeMessage(e.toString());
      return SyncResult(
        success: false,
        needLogin: isAuthError,
        message: cleanMsg,
      );
    } finally {
      _isSyncing = false;
      battleLogService.setSyncing(false);
    }
  }
}
