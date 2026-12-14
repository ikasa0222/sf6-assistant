import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sf6_tracker/app.dart';
import 'package:sf6_tracker/core/network/capcom_sync_engine.dart';
import 'package:sf6_tracker/core/storage/database_helper.dart';
import 'package:sf6_tracker/core/storage/secure_storage.dart';
import 'package:sf6_tracker/core/utils/app_logger.dart';
import 'package:sf6_tracker/models/account_profile.dart';
import 'package:sf6_tracker/models/battle_record.dart';
import 'package:sf6_tracker/models/friend_model.dart';
import 'package:sf6_tracker/models/play_time_model.dart';
import 'package:sf6_tracker/models/user_profile.dart';
import 'package:sf6_tracker/services/auth_service.dart';
import 'package:sf6_tracker/services/battle_log_service.dart';
import 'package:sf6_tracker/services/notes_service.dart';
import 'package:sf6_tracker/services/social_service.dart';
import 'package:sf6_tracker/services/stats_service.dart';
import 'package:sf6_tracker/ui/screens/battle_log/battle_log_screen.dart';
import 'package:sf6_tracker/ui/screens/home/home_screen.dart';
import 'package:sf6_tracker/ui/screens/social/social_screen.dart';

class _SqfliteCall {
  final String method;
  final Map<String, dynamic> args;
  _SqfliteCall(this.method, this.args);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  databaseFactory = databaseFactorySqflitePlugin;

  const sqfliteChannel = MethodChannel('com.tekartik.sqflite');
  final List<_SqfliteCall> sqfliteCalls = [];
  List<Map<String, Object?>> Function(String sql, List<Object?>? args)? queryResponder;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    sqfliteCalls.clear();
    queryResponder = null;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(sqfliteChannel, (MethodCall call) async {
      final args = call.arguments is Map
          ? Map<String, dynamic>.from(call.arguments as Map)
          : <String, dynamic>{};
      sqfliteCalls.add(_SqfliteCall(call.method, args));

      switch (call.method) {
        case 'getDatabasesPath':
          return '.';
        case 'openDatabase':
          return <String, Object?>{'id': 1, 'recovered': false};
        case 'execute':
          return null;
        case 'insert':
        case 'update':
        case 'delete':
          return 1;
        case 'batch':
          final ops = args['operations'] as List? ?? const [];
          return List<Object?>.filled(ops.length, null);
        case 'query':
          final sql = (args['sql'] ?? '').toString();
          final sqlArgs = args['arguments'] as List<Object?>?;
          if (sql.trim().toUpperCase().startsWith('PRAGMA USER_VERSION')) {
            return <Map<String, Object?>>[
              <String, Object?>{'user_version': 3},
            ];
          }
          if (queryResponder != null) {
            return queryResponder!(sql, sqlArgs);
          }
          return <Map<String, Object?>>[];
        default:
          return null;
      }
    });
  });

  tearDown(() async {
    for (int i = 0; i < 20 && CapcomSyncEngine.isSyncing; i++) {
      await Future.delayed(const Duration(milliseconds: 20));
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(sqfliteChannel, null);
    CapcomSyncEngine.releaseExternalSync();
  });

  group('Cookie Isolation & Sync Lock', () {
    test('CapcomSyncEngine returns needLogin: true for Short-ID-only account with empty cookieSession', () async {
      int clearCount = 0;
      final auth = AuthService(clearWebViewCookies: () async {
        clearCount++;
      });
      await auth.addAccountFromShortId(
        shortId: '1111222233',
        fighterId: 'ShortIdUser',
        platformType: PlatformType.steam,
        lp: 15000,
      );
      final logService = BattleLogService();

      final res = await CapcomSyncEngine.performFullSync(
        authService: auth,
        battleLogService: logService,
      );

      expect(res.success, isFalse);
      expect(res.needLogin, isTrue);
      expect(logService.isBackgroundSyncing, isFalse);
      expect(clearCount, equals(0));
    });

    test('CapcomSyncEngine.tryAcquireExternalSync blocks concurrent performFullSync until released', () async {
      final auth = AuthService(clearWebViewCookies: () async {});
      final logService = BattleLogService();

      expect(CapcomSyncEngine.tryAcquireExternalSync(), isTrue);
      expect(CapcomSyncEngine.tryAcquireExternalSync(), isFalse);
      expect(CapcomSyncEngine.isSyncing, isTrue);

      final blockedResult = await CapcomSyncEngine.performFullSync(
        authService: auth,
        battleLogService: logService,
      );
      expect(blockedResult.success, isFalse);
      expect(blockedResult.message, contains('正在自动更新'));

      CapcomSyncEngine.releaseExternalSync();
      expect(CapcomSyncEngine.isSyncing, isFalse);
      expect(CapcomSyncEngine.tryAcquireExternalSync(), isTrue);
    });
  });

  group('Account Deduplication, Switching & Profile Updates', () {
    test('switchAccount & logoutAccount clear cookies, handle empty list & invalid IDs safely', () async {
      int clearCalls = 0;
      final auth = AuthService(clearWebViewCookies: () async {
        clearCalls++;
      });

      // Empty accounts switch should not throw StateError and should clear cookies
      await auth.switchAccount('non_existent');
      expect(auth.activeAccount, isNull);
      expect(clearCalls, equals(1));

      await auth.addAccountFromShortId(
        shortId: '1000000001',
        fighterId: 'PlayerOne',
        platformType: PlatformType.steam,
      );
      await auth.addAccountFromShortId(
        shortId: '2000000002',
        fighterId: 'PlayerTwo',
        platformType: PlatformType.playstation,
      );

      // Switching to non-existent account falls back to first AND persists valid account.id
      await auth.switchAccount('bogus_id');
      expect(auth.activeAccount?.id, equals('acc_1000000001'));
      expect(await StorageService.instance.getActiveAccountId(), equals('acc_1000000001'));
      expect(clearCalls, equals(2));

      await auth.logoutAccount('acc_1000000001');
      expect(auth.accounts.length, equals(1));
      expect(auth.activeAccount?.id, equals('acc_2000000002'));
      expect(clearCalls, equals(3));

      await auth.logoutAccount('acc_2000000002');
      expect(auth.accounts, isEmpty);
      expect(auth.activeAccount, isNull);
      expect(clearCalls, equals(4));
    });

    test('Short ID bind + WebView login deduplicate by shortId/capcomId and preserve cookieSession & platforms', () async {
      final auth = AuthService(clearWebViewCookies: () async {});

      // 1. Bind via Short ID on Steam
      await auth.addAccountFromShortId(
        shortId: '5556667778',
        fighterId: 'RyuMain',
        platformType: PlatformType.steam,
        lp: 18000,
        clubName: 'DojoA',
      );
      expect(auth.accounts.length, equals(1));

      // 2. Log in via WebView for the same Short ID on PSN -> merges into single account with 2 platforms
      await auth.addAccountFromLogin(
        capcomId: '5556667778',
        displayName: 'RyuMainPSN',
        cookieSession: 'session_secret_cookie=abc',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.playstation,
            shortId: '5556667778',
            fighterId: 'RyuMainPSN',
            currentLp: 25000,
            currentMr: 1620,
            mainCharId: 'ryu',
            clubName: 'DojoPSN',
            characterUsages: [
              CharacterUsage(characterId: 'ryu', matches: 40, wins: 25, winRate: 62.5, lp: 25000, mr: 1620),
            ],
          ),
        ],
      );

      expect(auth.accounts.length, equals(1));
      expect(auth.activeAccount?.id, equals('acc_5556667778'));
      expect(auth.activeAccount?.cookieSession, equals('session_secret_cookie=abc'));
      expect(auth.activeAccount?.linkedPlatforms.length, equals(2));

      // 3. Re-bind via Short ID on Steam -> must NOT wipe cookieSession or PSN platform
      await auth.addAccountFromShortId(
        shortId: '5556667778',
        fighterId: 'RyuMainUpdated',
        platformType: PlatformType.steam,
        lp: 19200,
      );

      expect(auth.accounts.length, equals(1));
      expect(auth.activeAccount?.cookieSession, equals('session_secret_cookie=abc'));
      expect(auth.activeAccount?.linkedPlatforms.length, equals(2));
      expect(
        auth.activeAccount?.linkedPlatforms.firstWhere((p) => p.platformType == PlatformType.steam).clubName,
        equals('DojoA'),
      );
    });

    test('updateActiveProfile matches strictly by platformType and aborts when targetAccountId is stale or logged out', () async {
      final auth = AuthService(clearWebViewCookies: () async {});

      await auth.addAccountFromLogin(
        capcomId: '7778889990',
        displayName: 'DualPlatPlayer',
        cookieSession: 'cookie=1',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '7778889990',
            fighterId: 'SteamName',
            currentLp: 14000,
            mainCharId: 'luke',
          ),
          PlatformProfile(
            platformType: PlatformType.nintendoSwitch2,
            shortId: '7778889990',
            fighterId: 'SwitchName',
            currentLp: 26000,
            currentMr: 1700,
            mainCharId: 'elena',
          ),
        ],
      );

      // Update Steam only — Switch2 sharing the exact same shortId must remain intact
      await auth.updateActiveProfile(
        targetAccountId: 'acc_7778889990',
        fighterId: 'SteamUpdated',
        shortId: '7778889990',
        platformType: PlatformType.steam,
        lp: 15000,
        mr: 0,
      );

      expect(auth.activeAccount?.linkedPlatforms.length, equals(2));
      final steamPlat = auth.activeAccount!.linkedPlatforms.firstWhere((p) => p.platformType == PlatformType.steam);
      final ns2Plat = auth.activeAccount!.linkedPlatforms.firstWhere((p) => p.platformType == PlatformType.nintendoSwitch2);
      expect(steamPlat.fighterId, equals('SteamUpdated'));
      expect(steamPlat.currentLp, equals(15000));
      expect(ns2Plat.fighterId, equals('SwitchName'));
      expect(ns2Plat.currentMr, equals(1700));

      // Logout last account, then stale targetAccountId update must NOT resurrect account
      await auth.logoutAccount('acc_7778889990');
      expect(auth.activeAccount, isNull);

      await auth.updateActiveProfile(
        targetAccountId: 'acc_7778889990',
        fighterId: 'Zombie',
        shortId: '7778889990',
        platformType: PlatformType.steam,
        lp: 99999,
        mr: 2000,
      );
      expect(auth.activeAccount, isNull);
      expect(auth.accounts, isEmpty);
    });
  });

  group('Scoped Storage & Bidirectional Sync', () {
    test('clubName is scoped per shortId with upgrade-safe legacy fallback', () async {
      final storage = StorageService.instance;
      // Legacy global value
      await storage.saveClubName('LegacyClub');
      expect(await storage.getClubName('111'), equals('LegacyClub'));

      // Saving a scoped club disables legacy leakage to other accounts
      await storage.saveClubName('ClubOne', '111');
      expect(await storage.getClubName('111'), equals('ClubOne'));
      expect(await storage.getClubName('222'), equals(''));

      await storage.saveClubName('ClubTwo', '222');
      expect(await storage.getClubName('222'), equals('ClubTwo'));
      expect(await storage.getClubName('111'), equals('ClubOne'));
    });

    test('followedShortIds and followedPlayers stay bidirectionally synced and scoped per ownerShortId', () async {
      final storage = StorageService.instance;
      final friendA = FriendModel(
        shortId: '9001',
        fighterId: 'FollowedA',
        platform: 'steam',
        isOnline: true,
        statusText: '在线',
        mainCharacterId: 'ryu',
        lp: 20000,
        lastSeen: DateTime.now(),
      );

      await storage.toggleFollowPlayer(friendA, ownerShortId: 'owner_1');
      expect(await storage.isFollowing('9001', 'FollowedA', 'owner_1'), isTrue);
      expect(await storage.isFollowing('9001', 'FollowedA', 'owner_2'), isFalse);

      // toggleFollow without fallbackPlayer syncs both followedShortIds and followedPlayers
      await storage.toggleFollow('9002', null, 'owner_2');
      expect(await storage.getFollowedShortIds(ownerShortId: 'owner_2'), equals(['9002']));
      final owner2Players = await storage.getFollowedPlayers(ownerShortId: 'owner_2');
      expect(owner2Players.map((p) => p.shortId), equals(['9002']));

      // saveFollowedShortIds prunes removed FriendModel entries
      await storage.saveFollowedShortIds([], ownerShortId: 'owner_2');
      expect(await storage.getFollowedPlayers(ownerShortId: 'owner_2'), isEmpty);
      expect(await storage.getFollowedShortIds(ownerShortId: 'owner_1'), equals(['9001']));
    });
  });

  group('In-Memory Service Clearing & Filter Resets', () {
    test('SocialService clears stale friends/clubs on switch & clear()', () async {
      final storage = StorageService.instance;
      await storage.saveSocialData(
        'acc1',
        friends: [
          FriendModel(
            shortId: 'f1',
            fighterId: 'FriendOne',
            platform: 'steam',
            isOnline: true,
            statusText: '在线',
            mainCharacterId: 'ken',
            lp: 15000,
            lastSeen: DateTime.now(),
          ).toJson(),
        ],
      );

      final social = SocialService();
      await social.loadSocialData(shortId: 'acc1', clubName: 'ClubOne');
      expect(social.friends.length, equals(1));
      expect(social.clubs.length, equals(1));

      // Switch to acc2 which has no saved friends
      await social.loadSocialData(shortId: 'acc2');
      expect(social.friends, isEmpty);
      expect(social.clubs, isEmpty);

      // Populate again then clear()
      await social.loadSocialData(shortId: 'acc1');
      expect(social.friends.length, equals(1));
      social.clear();
      expect(social.friends, isEmpty);
      expect(social.clubs, isEmpty);
      expect(social.selectedClubIndex, equals(0));
    });

    test('StatsService resets _selectedMyCharacterId to all on account/platform switch and clear()', () async {
      final stats = StatsService();
      await stats.loadStats(shortId: '111', platform: 'steam');
      await stats.selectMyCharacter('ken', shortId: '111', platform: 'steam');
      expect(stats.selectedMyCharacterId, equals('ken'));

      // Switching platform resets selectedMyCharacterId back to 'all'
      await stats.loadStats(shortId: '111', platform: 'psn');
      expect(stats.selectedMyCharacterId, equals('all'));

      await stats.selectMyCharacter('ryu', shortId: '111', platform: 'psn');
      expect(stats.selectedMyCharacterId, equals('ryu'));

      // Empty shortId clears cleanly
      await stats.loadStats(shortId: '', platform: 'psn');
      expect(stats.selectedMyCharacterId, equals('all'));
      expect(stats.matchupStats, isEmpty);
    });

    test('BattleLogService.clear() and empty shortId guard wipe cached records & profile', () async {
      final logService = BattleLogService();
      await logService.loadRecords(
        shortId: '111',
        platform: 'steam',
        fighterId: 'TestFighter',
        lp: 18000,
      );
      expect(logService.userProfile, isNotNull);
      expect(logService.userProfile!.fighterId, equals('TestFighter'));

      await logService.loadRecords(shortId: '', platform: 'steam');
      expect(logService.userProfile, isNull);
      expect(logService.records, isEmpty);

      await logService.loadRecords(shortId: '111', platform: 'steam', fighterId: 'TestFighter');
      logService.clear();
      expect(logService.userProfile, isNull);
      expect(logService.records, isEmpty);
    });

    testWidgets('BattleLogScreen resets mode and character filters on AuthService account switch', (tester) async {
      final auth = AuthService(clearWebViewCookies: () async {});
      await auth.addAccountFromShortId(shortId: '111', fighterId: 'AccOne', platformType: PlatformType.steam);
      await auth.addAccountFromShortId(shortId: '222', fighterId: 'AccTwo', platformType: PlatformType.steam);
      await auth.switchAccount('acc_111');

      queryResponder = (sql, args) {
        if (sql.contains('FROM battle_records')) {
          final sid = (args != null && args.isNotEmpty) ? args.first.toString() : '111';
          return <Map<String, Object?>>[
            BattleRecord(
              id: '${sid}_r1',
              shortId: sid,
              platform: 'steam',
              playedAt: DateTime(2026, 3, 3),
              battleType: BattleType.ranked,
              playerCharacterId: 'ryu',
              playerScore: 2,
              opponentFighterId: 'Opp1',
              opponentShortId: '991',
              opponentPlatform: 'steam',
              opponentCharacterId: 'ken',
              opponentScore: 0,
              isWin: true,
              replayCode: 'R1',
              rounds: const [],
            ).toMap(),
            BattleRecord(
              id: '${sid}_r2',
              shortId: sid,
              platform: 'steam',
              playedAt: DateTime(2026, 3, 2),
              battleType: BattleType.casual,
              playerCharacterId: 'ken',
              playerScore: 1,
              opponentFighterId: 'Opp2',
              opponentShortId: '992',
              opponentPlatform: 'steam',
              opponentCharacterId: 'luke',
              opponentScore: 2,
              isWin: false,
              replayCode: 'R2',
              rounds: const [],
            ).toMap(),
          ];
        }
        return <Map<String, Object?>>[];
      };

      final logService = BattleLogService();
      await logService.loadRecords(shortId: '111', platform: 'steam', fighterId: 'AccOne');

      await tester.pumpWidget(
        MaterialApp(
          home: BattleLogScreen(
            authService: auth,
            battleLogService: logService,
            notesService: NotesService(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('已归档 2 局对战'), findsOneWidget);

      // Tap ranked filter chip in BattleLogScreen -> filters to 1 match
      await tester.tap(find.text('排位赛'));
      await tester.pumpAndSettle();
      expect(find.text('已归档 1 局对战'), findsOneWidget);

      // Switch account and load new account's records -> filter resets to all (2 matches)
      await auth.switchAccount('acc_222');
      await logService.loadRecords(shortId: '222', platform: 'steam', fighterId: 'AccTwo');
      await tester.pumpAndSettle();

      expect(find.text('已归档 2 局对战'), findsOneWidget);
      expect(find.text('全部模式'), findsOneWidget);
    });
  });

  group('DatabaseHelper Platform Scoping, Ordering & Non-Destructive Batch Insert', () {
    test('getExistingReplayCodes scopes by shortId and platform', () async {
      queryResponder = (sql, args) => <Map<String, Object?>>[
            <String, Object?>{'replayCode': 'RPL_1', 'id': 'RPL_1'},
          ];

      final codes = await DatabaseHelper.instance.getExistingReplayCodes(
        shortId: '111',
        platform: 'steam',
      );

      expect(codes, contains('rpl_1'));
      final qCall = sqfliteCalls.lastWhere((c) => c.method == 'query');
      expect(qCall.args['sql'].toString(), contains('shortId = ? AND platform = ?'));
      expect(qCall.args['arguments'], equals(['111', 'steam']));
    });

    test('getRatingHistory queries latest limit via ORDER BY playedAt DESC and reverses to chronological order', () async {
      queryResponder = (sql, args) => <Map<String, Object?>>[
            <String, Object?>{'playedAt': '2026-03-03T00:00:00Z', 'playerCurrentMr': 1720},
            <String, Object?>{'playedAt': '2026-03-02T00:00:00Z', 'playerCurrentMr': 1705},
            <String, Object?>{'playedAt': '2026-03-01T00:00:00Z', 'playerCurrentMr': 1690},
          ];

      final history = await DatabaseHelper.instance.getRatingHistory(
        shortId: '111',
        platform: 'steam',
        limit: 3,
      );

      final qCall = sqfliteCalls.lastWhere((c) => c.method == 'query');
      expect(qCall.args['sql'].toString(), contains('ORDER BY playedAt DESC'));
      expect(qCall.args['sql'].toString(), contains('LIMIT ?'));
      expect(qCall.args['arguments'], equals(['111', 'steam', 3]));

      // Returned rows are reversed to chronological ascending order for charts
      expect(history.map((r) => r['playerCurrentMr']).toList(), equals([1690, 1705, 1720]));
    });

    test('batchInsertBattleRecords commits upsert batch without deleting prior records', () async {
      final rec = BattleRecord(
        id: 'RPL_900',
        shortId: '111',
        platform: 'steam',
        playedAt: DateTime(2026, 3, 3),
        battleType: BattleType.ranked,
        playerCharacterId: 'ryu',
        playerScore: 2,
        opponentFighterId: 'Opp',
        opponentShortId: '222',
        opponentPlatform: 'ps5',
        opponentCharacterId: 'ken',
        opponentScore: 1,
        isWin: true,
        replayCode: 'RPL_900',
        rounds: const [],
      );

      await DatabaseHelper.instance.batchInsertBattleRecords([rec]);

      expect(sqfliteCalls.any((c) => c.method == 'delete'), isFalse);
      expect(sqfliteCalls.any((c) => c.method == 'batch'), isTrue);
    });
  });

  group('M2 Iteration 2 Regressions', () {
    test('AuthService.updateActiveProfile aborts when logged out and does not copy cross-platform metadata', () async {
      final auth = AuthService(clearWebViewCookies: () async {});

      // 1. Logged out with targetAccountId == null must abort without creating zombie account
      await auth.updateActiveProfile(
        targetAccountId: null,
        fighterId: 'Zombie',
        shortId: '1234567890',
        platformType: PlatformType.steam,
        lp: 20000,
        mr: 1500,
      );
      expect(auth.activeAccount, isNull);
      expect(auth.accounts, isEmpty);

      // 2. Updating an unlinked platform must NOT copy metadata from another active platform
      await auth.addAccountFromLogin(
        capcomId: '1234567890',
        displayName: 'SteamMain',
        cookieSession: 'cookie=1',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '1234567890',
            fighterId: 'SteamMain',
            avatarUrl: 'https://example.com/steam.png',
            currentLp: 25000,
            currentMr: 1650,
            clubName: 'SteamClub',
            mainCharId: 'ryu',
            characterUsages: [
              CharacterUsage(characterId: 'ryu', matches: 30, wins: 20, winRate: 66.7, lp: 25000, mr: 1650),
            ],
          ),
        ],
      );

      final revBefore = auth.stateRevision;
      await auth.updateActiveProfile(
        targetAccountId: 'acc_1234567890',
        fighterId: 'PsnAlt',
        shortId: '1234567890',
        platformType: PlatformType.playstation,
        lp: 12000,
        mr: 0,
      );

      expect(auth.stateRevision, greaterThan(revBefore));
      final psnPlat = auth.activeAccount!.linkedPlatforms.firstWhere((p) => p.platformType == PlatformType.playstation);
      expect(psnPlat.clubName, isEmpty);
      expect(psnPlat.mainCharId, isEmpty);
      expect(psnPlat.avatarUrl, isEmpty);
      expect(psnPlat.characterUsages, isEmpty);
    });

    test('StatsService.loadStats preserves _selectedBattleType on same-scope reload and resets on scope change', () async {
      final stats = StatsService();
      await stats.loadStats(shortId: '111', platform: 'steam');
      await stats.selectBattleType(BattleType.ranked, shortId: '111', platform: 'steam');
      expect(stats.selectedBattleType, equals(BattleType.ranked));
      expect(stats.useOfficialStats, isFalse);

      // Same-scope reload (e.g. post-sync or Sf6App._loadAllData) preserves _selectedBattleType
      await stats.loadStats(shortId: '111', platform: 'steam');
      expect(stats.selectedBattleType, equals(BattleType.ranked));

      // Explicit selectBattleType(null) clears _selectedBattleType
      await stats.selectBattleType(null, shortId: '111', platform: 'steam');
      expect(stats.selectedBattleType, isNull);

      // Switching platform resets _selectedBattleType back to null
      await stats.selectBattleType(BattleType.casual, shortId: '111', platform: 'steam');
      expect(stats.selectedBattleType, equals(BattleType.casual));
      await stats.loadStats(shortId: '111', platform: 'psn');
      expect(stats.selectedBattleType, isNull);
    });

    test('StorageService.toggleFollowPlayer unfollows ID-only legacy entries cleanly', () async {
      final storage = StorageService.instance;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('sf6_followed_short_ids_owner1', jsonEncode(['9001', '9003']));
      await prefs.setString('sf6_followed_players_data_owner1', jsonEncode([]));

      expect(await storage.isFollowing('9001', 'Player9001', 'owner1'), isTrue);

      final nowFollowed = await storage.toggleFollowPlayer(
        FriendModel(
          shortId: '9001',
          fighterId: 'Player9001',
          platform: 'steam',
          isOnline: false,
          statusText: '离线',
          mainCharacterId: 'luke',
          lp: 0,
          lastSeen: DateTime.now(),
        ),
        ownerShortId: 'owner1',
      );

      expect(nowFollowed, isFalse);
      expect(await storage.isFollowing('9001', 'Player9001', 'owner1'), isFalse);
      expect(await storage.getFollowedShortIds(ownerShortId: 'owner1'), equals(['9003']));
    });

    testWidgets('SocialScreen renders zero legacy followedPlayers when logged out', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'sf6_followed_players_data',
        jsonEncode([
          FriendModel(
            shortId: '9999',
            fighterId: 'LegacyFollowedFriend',
            platform: 'steam',
            isOnline: true,
            statusText: '在线',
            mainCharacterId: 'ryu',
            lp: 20000,
            lastSeen: DateTime.now(),
          ).toJson(),
        ]),
      );
      await prefs.setString('sf6_followed_short_ids', jsonEncode(['9999']));

      final auth = AuthService(clearWebViewCookies: () async {});
      await auth.addAccountFromShortId(
        shortId: '111',
        fighterId: 'AccOne',
        platformType: PlatformType.steam,
      );
      await auth.logoutAccount('acc_111');
      expect(auth.activeAccount, isNull);

      final social = SocialService();
      await tester.pumpWidget(
        MaterialApp(
          home: SocialScreen(
            socialService: social,
            authService: auth,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('LegacyFollowedFriend'), findsNothing);
    });

    test('CapcomSyncEngine aborts mid-sync platform switch even when startingShortId is empty', () async {
      final auth = AuthService(clearWebViewCookies: () async {});
      await auth.addAccountFromLogin(
        capcomId: 'cap_empty_sid',
        displayName: 'MultiPlat',
        cookieSession: 'buckler_cookie=valid',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '',
            fighterId: 'SteamEmptySid',
          ),
          PlatformProfile(
            platformType: PlatformType.playstation,
            shortId: '2222333344',
            fighterId: 'PsnUser',
          ),
        ],
      );
      expect(auth.activePlatform?.platformType, equals(PlatformType.steam));
      expect(auth.activePlatform?.shortId, isEmpty);

      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = _MockBucklerHttpOverrides(
        onRequest: (uri) async {
          if (uri.path.contains('/fighterslist/friend')) {
            return '''
            <html><script id="__NEXT_DATA__" type="application/json">
            {"props":{"pageProps":{"fighter_banner_info":{"personal_info":{"short_id":"5550001111"}}}}}
            </script></html>''';
          }
          if (uri.path.contains('/profile/5550001111')) {
            // Mid-sync switch to PSN while Steam startingShortId was empty
            await auth.switchPlatform(1);
            return '''
            <html><script id="__NEXT_DATA__" type="application/json">
            {"props":{"pageProps":{"fighter_banner_info":{"personal_info":{"short_id":"5550001111","fighter_id":"DiscoveredSteam"},"favorite_character_id":1,"league_point":19000}}}}
            </script></html>''';
          }
          return '<html><script id="__NEXT_DATA__" type="application/json">{"props":{"pageProps":{}}}</script></html>';
        },
      );

      try {
        final logService = BattleLogService();
        final res = await CapcomSyncEngine.performFullSync(
          authService: auth,
          battleLogService: logService,
        );

        expect(res.success, isFalse);
        expect(res.message, contains('已切换'));
        expect(sqfliteCalls.any((c) => c.method == 'batch'), isFalse);
        expect(auth.activePlatform?.platformType, equals(PlatformType.playstation));
        expect(auth.activePlatform?.shortId, equals('2222333344'));
      } finally {
        HttpOverrides.global = prevOverrides;
      }
    });

    testWidgets('HomeScreen refreshes _playTime when same-shortId sync finishes', (tester) async {
      final auth = AuthService(clearWebViewCookies: () async {});
      await auth.addAccountFromShortId(
        shortId: '111222333',
        fighterId: 'PlayTimeUser',
        platformType: PlatformType.steam,
        lp: 18000,
      );
      final logService = BattleLogService();
      await logService.loadRecords(
        shortId: '111222333',
        platform: 'steam',
        fighterId: 'PlayTimeUser',
        lp: 18000,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            authService: auth,
            battleLogService: logService,
            onNavigateToBattleLog: () {},
            onNavigateToAnalytics: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('总时长: 2小时'), findsNothing);

      // Simulate sync writing new play_time JSON for the already-active shortId
      logService.setSyncing(true);
      await StorageService.instance.savePlayTimeJson(
        '111222333',
        const PlayTimeModel(
          items: [PlayTimeItem(contentType: 1, name: '排位赛', seconds: 7200, percentage: 100)],
          totalSeconds: 7200,
        ).toJson(),
      );
      logService.setSyncing(false);
      await tester.pumpAndSettle();

      // Scroll down to ensure playtime card is built inside HomeScreen's ListView
      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('总时长: 2小时'), 300, scrollable: scrollable);
      expect(find.text('总时长: 2小时'), findsOneWidget);
    });

    testWidgets('Sf6App reloads BattleLogService, StatsService, and SocialService on same-identity WebView re-sync', (tester) async {
      final now = DateTime.now();
      final todayStr = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      SharedPreferences.setMockInitialValues({
        'sf6_last_announcement_version': AppLogger.currentAppVersion,
        'sf6_last_update_check_date': todayStr,
      });

      final preAuth = AuthService(clearWebViewCookies: () async {});
      await preAuth.addAccountFromShortId(
        shortId: '111',
        fighterId: 'ReSyncPlayer',
        platformType: PlatformType.steam,
        lp: 18000,
      );

      int battleQueryCount = 0;
      List<Map<String, Object?>> storedRecords = [];
      queryResponder = (sql, args) {
        if (sql.contains('GROUP BY playerCharacterId')) {
          return storedRecords.isEmpty
              ? <Map<String, Object?>>[]
              : <Map<String, Object?>>[
                  <String, Object?>{'playerCharacterId': 'ryu', 'match_count': storedRecords.length},
                ];
        }
        if (sql.contains('GROUP BY opponentCharacterId')) {
          return storedRecords.isEmpty
              ? <Map<String, Object?>>[]
              : <Map<String, Object?>>[
                  <String, Object?>{
                    'opponentCharacterId': 'ken',
                    'totalMatches': storedRecords.length,
                    'wins': storedRecords.length,
                    'losses': 0,
                  },
                ];
        }
        if (sql.contains('SELECT isWin FROM battle_records')) {
          return storedRecords.isEmpty
              ? <Map<String, Object?>>[]
              : <Map<String, Object?>>[
                  <String, Object?>{'isWin': 1},
                ];
        }
        if (sql.contains('SELECT playedAt, playerCurrentMr')) {
          return <Map<String, Object?>>[];
        }
        if (sql.contains('FROM battle_records')) {
          battleQueryCount++;
          return storedRecords;
        }
        return <Map<String, Object?>>[];
      };

      final overrides = _MockBucklerHttpOverrides(
        onRequest: (uri) async => '{}',
      );
      final oldOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        // Ignore pre-existing SettingsScreen layout/Material debug error during headless Sf6App pump
        if (details.exceptionAsString().contains('ListTile') ||
            details.exceptionAsString().contains('RenderFlex')) {
          return;
        }
        oldOnError?.call(details);
      };

      await HttpOverrides.runWithHttpOverrides(() async {
        try {
          await tester.pumpWidget(const Sf6App());
          for (int i = 0; i < 40 && find.byType(HomeScreen).evaluate().isEmpty; i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
          }
          expect(find.byType(HomeScreen), findsOneWidget);

          final homeWidget = tester.widget<HomeScreen>(find.byType(HomeScreen));
          final appAuth = homeWidget.authService;
          final appLog = homeWidget.battleLogService;
          final appStats = homeWidget.statsService!;
          final appSocial = homeWidget.socialService!;

          // Let initial _loadAllData settle
          for (int i = 0; i < 15 && (appLog.isLoading || appStats.isLoading || appSocial.isLoading); i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 10)));
          }

          expect(appAuth.activePlatform?.shortId, equals('111'));
          expect(appLog.records, isEmpty);
          expect(appSocial.friends, isEmpty);
          final queriesBefore = battleQueryCount;

          // Mirror LoginWebViewScreen._showConfirmProfileDialog save sequence on same identity
          expect(CapcomSyncEngine.tryAcquireExternalSync(), isTrue);
          appLog.setSyncing(true);

          storedRecords = [
            BattleRecord(
              id: 'RPL_NEW_1',
              shortId: '111',
              platform: 'steam',
              playedAt: DateTime(2026, 3, 4),
              battleType: BattleType.ranked,
              playerCharacterId: 'ryu',
              playerScore: 2,
              opponentFighterId: 'Opp',
              opponentShortId: '222',
              opponentPlatform: 'steam',
              opponentCharacterId: 'ken',
              opponentScore: 0,
              isWin: true,
              replayCode: 'RPL_NEW_1',
              rounds: const [],
            ).toMap(),
          ];
          await StorageService.instance.saveSocialData(
            '111',
            friends: [
              FriendModel(
                shortId: 'f_new',
                fighterId: 'NewFriend',
                platform: 'steam',
                isOnline: true,
                statusText: '在线',
                mainCharacterId: 'ken',
                lp: 19000,
                lastSeen: DateTime.now(),
              ).toJson(),
            ],
          );

          // Release BattleLogService syncing BEFORE addAccountFromLogin while external lock stays held
          appLog.setSyncing(false);
          expect(CapcomSyncEngine.isSyncing, isTrue);

          await appAuth.addAccountFromLogin(
            capcomId: '111',
            displayName: 'ReSyncPlayer',
            cookieSession: 'session=fresh',
            platforms: [
              PlatformProfile(
                platformType: PlatformType.steam,
                shortId: '111',
                fighterId: 'ReSyncPlayer',
                currentLp: 18000,
                mainCharId: 'ryu',
              ),
            ],
          );
          CapcomSyncEngine.releaseExternalSync();

          for (int i = 0; i < 30 && (appLog.records.isEmpty || appStats.matchupStats.isEmpty || appSocial.friends.isEmpty); i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 10)));
          }

          expect(battleQueryCount, greaterThan(queriesBefore));
          expect(appLog.records.length, equals(1));
          expect(appStats.matchupStats.length, equals(1));
          expect(appSocial.friends.map((f) => f.fighterId), contains('NewFriend'));
          expect(appStats.isLoading, isFalse);

          // Advance past delayed startup timers, drain background sync, and dispose widget tree cleanly
          await tester.pump(const Duration(seconds: 5));
          for (int i = 0; i < 60 && (CapcomSyncEngine.isSyncing || appLog.isBackgroundSyncing); i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          expect(CapcomSyncEngine.isSyncing, isFalse);
          expect(appLog.isBackgroundSyncing, isFalse);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        } finally {
          FlutterError.onError = oldOnError;
        }
      }, overrides);
    });
  });
}

class _MockBucklerHttpOverrides extends HttpOverrides {
  final Future<String> Function(Uri uri) onRequest;
  _MockBucklerHttpOverrides({required this.onRequest});

  @override
  HttpClient createHttpClient(SecurityContext? context) => _MockHttpClient(onRequest);
}

class _MockHttpClient implements HttpClient {
  final Future<String> Function(Uri uri) onRequest;
  _MockHttpClient(this.onRequest);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async => _MockHttpClientRequest(url, onRequest);

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _MockHttpClientRequest implements HttpClientRequest {
  final Uri url;
  final Future<String> Function(Uri uri) onRequest;
  _MockHttpClientRequest(this.url, this.onRequest);

  @override
  final HttpHeaders headers = _MockHttpHeaders();

  @override
  Future<HttpClientResponse> close() async {
    final body = await onRequest(url);
    return _MockHttpClientResponse(body);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _MockHttpHeaders implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  void forEach(void Function(String name, List<String> values) action) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _MockHttpClientResponse extends Stream<List<int>> implements HttpClientResponse {
  final List<int> _bytes;
  _MockHttpClientResponse(String body) : _bytes = utf8.encode(body);

  @override
  int get statusCode => 200;

  @override
  int get contentLength => _bytes.length;

  @override
  final HttpHeaders headers = _MockHttpHeaders();

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  String get reasonPhrase => 'OK';

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  HttpClientResponseCompressionState get compressionState => HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([_bytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
