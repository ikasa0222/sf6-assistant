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
import 'package:sf6_tracker/core/storage/secure_storage.dart';
import 'package:sf6_tracker/core/theme/app_theme.dart';
import 'package:sf6_tracker/core/utils/app_logger.dart';
import 'package:sf6_tracker/models/account_profile.dart';
import 'package:sf6_tracker/models/app_settings.dart';
import 'package:sf6_tracker/models/battle_record.dart';
import 'package:sf6_tracker/models/club_model.dart';
import 'package:sf6_tracker/models/friend_model.dart';
import 'package:sf6_tracker/models/play_time_model.dart';
import 'package:sf6_tracker/models/user_profile.dart';
import 'package:sf6_tracker/services/auth_service.dart';
import 'package:sf6_tracker/services/backup_service.dart';
import 'package:sf6_tracker/services/battle_log_service.dart';
import 'package:sf6_tracker/services/social_service.dart';
import 'package:sf6_tracker/services/stats_service.dart';
import 'package:sf6_tracker/ui/screens/home/home_screen.dart';
import 'package:sf6_tracker/ui/screens/settings/settings_screen.dart';
import 'package:sf6_tracker/ui/screens/social/player_search_screen.dart';
import 'package:sf6_tracker/ui/widgets/quick_sync_dialog.dart';

String _todayStr() {
  final now = DateTime.now();
  return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
}

String _wrapNextData(Map<String, dynamic> pageProps) {
  final jsonStr = jsonEncode({
    'props': {
      'pageProps': pageProps,
    },
  });
  return '<html><head></head><body><script id="__NEXT_DATA__" type="application/json">$jsonStr</script></body></html>';
}

String _buildProfileHtml({
  required String shortId,
  required String fighterId,
  int lp = 22000,
  int mr = 1600,
  String clubName = 'SF6Club',
}) {
  return _wrapNextData({
    'fighter_banner_info': {
      'personal_info': {
        'short_id': shortId,
        'fighter_id': fighterId,
      },
      'favorite_character_league_info': {
        'league_point': lp,
        'master_rating': mr,
      },
      'main_circle': {
        'circle_name': clubName,
      },
    },
  });
}

String _buildBattlelogHtml({
  required String replayId,
  required String oppShortId,
  required String oppFighterId,
  int lp = 22000,
  int mr = 1600,
}) {
  return _wrapNextData({
    'replay_list': [
      {
        'replay_id': replayId,
        'uploaded_at': 1770000000,
        'battle_type': 1,
        'player1_info': {
          'player': {
            'short_id': oppShortId == '999' ? '111' : '222',
            'fighter_id': 'SelfFighter',
            'platform_name': 'steam',
          },
          'character_id': 1,
          'round_results': [1, 1],
          'league_point': lp,
          'master_rating': mr,
        },
        'player2_info': {
          'player': {
            'short_id': oppShortId,
            'fighter_id': oppFighterId,
            'platform_name': 'steam',
          },
          'character_id': 2,
          'round_results': [0, 0],
          'league_point': 19000,
          'master_rating': 1500,
        },
      },
    ],
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  databaseFactory = databaseFactorySqflitePlugin;

  const sqfliteChannel = MethodChannel('com.tekartik.sqflite');
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  late Directory tempDir;
  late List<Map<String, Object?>> storedBattleRecords;
  late List<Map<String, Object?>> storedMatchupRows;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('sf6_m4_test_');
    SharedPreferences.setMockInitialValues({
      'sf6_last_announcement_version': AppLogger.currentAppVersion,
      'sf6_last_update_check_date': _todayStr(),
    });
    FlutterSecureStorage.setMockInitialValues({});
    storedBattleRecords = [];
    storedMatchupRows = [];
    CapcomSyncEngine.releaseExternalSync();

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (MethodCall call) async {
      return tempDir.path;
    });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(sqfliteChannel, (MethodCall call) async {
      final args = call.arguments is Map
          ? Map<String, dynamic>.from(call.arguments as Map)
          : <String, dynamic>{};
      switch (call.method) {
        case 'getDatabasesPath':
          return tempDir.path;
        case 'openDatabase':
          return <String, Object?>{'id': 1, 'recovered': false};
        case 'execute':
          return null;
        case 'insert':
          final sql = (args['sql'] ?? '').toString();
          final lowerSql = sql.toLowerCase();
          final arguments = args['arguments'] as List<Object?>? ?? const [];
          final colMatch = RegExp(r'\(([^)]+)\)\s*VALUES', caseSensitive: false).firstMatch(sql);
          if (colMatch != null) {
            final cols = colMatch.group(1)!.split(',').map((c) => c.trim()).toList();
            final row = <String, Object?>{};
            for (int i = 0; i < cols.length && i < arguments.length; i++) {
              row[cols[i]] = arguments[i];
            }
            if (lowerSql.contains('into battle_records')) {
              storedBattleRecords.removeWhere((r) => r['id'] == row['id']);
              storedBattleRecords.add(row);
            } else if (lowerSql.contains('into official_rival_matchups')) {
              storedMatchupRows.add(row);
            }
          }
          return 1;
        case 'batch':
          final ops = args['operations'] as List? ?? const [];
          for (final op in ops) {
            if (op is! Map) continue;
            final sql = (op['sql'] ?? '').toString();
            final lowerSql = sql.toLowerCase();
            final arguments = op['arguments'] as List<Object?>? ?? const [];
            final colMatch = RegExp(r'\(([^)]+)\)\s*VALUES', caseSensitive: false).firstMatch(sql);
            if (colMatch != null) {
              final cols = colMatch.group(1)!.split(',').map((c) => c.trim()).toList();
              final row = <String, Object?>{};
              for (int i = 0; i < cols.length && i < arguments.length; i++) {
                row[cols[i]] = arguments[i];
              }
              if (lowerSql.contains('into battle_records')) {
                storedBattleRecords.removeWhere((r) => r['id'] == row['id']);
                storedBattleRecords.add(row);
              } else if (lowerSql.contains('into official_rival_matchups')) {
                storedMatchupRows.add(row);
              }
            }
          }
          return List.filled(ops.length, 1);
        case 'query':
          final sql = (args['sql'] ?? '').toString();
          final sqlArgs = (args['arguments'] as List<Object?>? ?? const []);
          String? sidFilter;
          String? platFilter;
          if (sqlArgs.isNotEmpty) sidFilter = sqlArgs.first?.toString();
          if (sqlArgs.length > 1 && sql.contains('platform = ?')) {
            platFilter = sqlArgs[1]?.toString();
          }
          final filtered = storedBattleRecords.where((r) {
            if (sidFilter != null && sql.contains('shortId = ?') && r['shortId'] != sidFilter) {
              return false;
            }
            if (platFilter != null && r['platform'] != platFilter) {
              return false;
            }
            return true;
          }).toList();

          if (sql.contains('SELECT id, replayCode')) {
            return filtered
                .map((r) => <String, Object?>{'id': r['id'], 'replayCode': r['replayCode']})
                .toList();
          }
          if (sql.contains('FROM official_rival_matchups')) {
            return storedMatchupRows.where((r) {
              if (sidFilter != null && sql.contains('shortId = ?') && r['shortId'] != sidFilter) {
                return false;
              }
              if (platFilter != null && r['platform'] != platFilter) {
                return false;
              }
              return true;
            }).toList();
          }
          if (sql.contains('GROUP BY playerCharacterId')) {
            final Map<String, int> counts = {};
            for (final r in filtered) {
              final cid = r['playerCharacterId'].toString();
              counts[cid] = (counts[cid] ?? 0) + 1;
            }
            return counts.entries
                .map((e) => <String, Object?>{'playerCharacterId': e.key, 'match_count': e.value})
                .toList();
          }
          if (sql.contains('GROUP BY opponentCharacterId')) {
            final Map<String, ({int total, int wins})> map = {};
            for (final r in filtered) {
              final oc = r['opponentCharacterId'].toString();
              final prev = map[oc] ?? (total: 0, wins: 0);
              final win = (r['isWin'] as int? ?? 0) == 1 ? 1 : 0;
              map[oc] = (total: prev.total + 1, wins: prev.wins + win);
            }
            return map.entries
                .map((e) => <String, Object?>{
                      'opponentCharacterId': e.key,
                      'totalMatches': e.value.total,
                      'wins': e.value.wins,
                      'losses': e.value.total - e.value.wins,
                    })
                .toList();
          }
          if (sql.contains('SELECT isWin FROM battle_records')) {
            return filtered.map((r) => <String, Object?>{'isWin': r['isWin']}).toList();
          }
          if (sql.contains('SELECT playedAt, playerCurrentMr')) {
            return <Map<String, Object?>>[];
          }
          if (sql.contains('FROM battle_records')) {
            return filtered;
          }
          if (sql.contains('FROM player_notes')) {
            return <Map<String, Object?>>[];
          }
          return <Map<String, Object?>>[];
        case 'delete':
          return 0;
        default:
          return null;
      }
    });
  });

  tearDown(() async {
    for (int i = 0; i < 20 && CapcomSyncEngine.isSyncing; i++) {
      await Future.delayed(const Duration(milliseconds: 20));
    }
    CapcomSyncEngine.releaseExternalSync();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(sqfliteChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<void> drainAppSync(WidgetTester tester, BattleLogService logService) async {
    for (int i = 0; i < 80 && (CapcomSyncEngine.isSyncing || logService.isBackgroundSyncing); i++) {
      await tester.pump(const Duration(milliseconds: 10));
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
    }
    await tester.pump();
  }

  group('Req A: Debounced Automatic Silent Sync on Switch (Sf6App)', () {
    testWidgets('switching account renders local cache immediately then auto-syncs latest data', (tester) async {
      final storage = StorageService.instance;
      await storage.saveAccounts([
        CapcomAccount(
          id: 'acc_A',
          capcomId: '111',
          displayName: 'PlayerA',
          cookieSession: 'session=AAA',
          linkedPlatforms: [
            PlatformProfile(
              platformType: PlatformType.steam,
              shortId: '111',
              fighterId: 'PlayerA',
              currentLp: 15000,
              mainCharId: 'ryu',
            ),
          ],
          lastLoginAt: DateTime(2026, 6, 1),
        ),
        CapcomAccount(
          id: 'acc_B',
          capcomId: '222',
          displayName: 'PlayerB',
          cookieSession: 'session=BBB',
          linkedPlatforms: [
            PlatformProfile(
              platformType: PlatformType.steam,
              shortId: '222',
              fighterId: 'PlayerB',
              currentLp: 21000,
              mainCharId: 'ken',
            ),
          ],
          lastLoginAt: DateTime(2026, 6, 1),
        ),
      ]);
      await storage.setActiveAccountId('acc_A');

      // Seed local cached battle record for B so immediate cache load is observable
      storedBattleRecords.add(
        BattleRecord(
          id: 'RPL_B_CACHED',
          shortId: '222',
          platform: 'steam',
          playedAt: DateTime(2026, 6, 1, 10),
          battleType: BattleType.ranked,
          playerCharacterId: 'ken',
          playerScore: 2,
          opponentFighterId: 'CachedOpp',
          opponentShortId: '888',
          opponentPlatform: 'steam',
          opponentCharacterId: 'luke',
          opponentScore: 0,
          isWin: true,
          replayCode: 'RPL_B_CACHED',
        ).toMap(),
      );

      final List<Uri> requestedUris = [];
      final overrides = _CapturingHttpOverrides(
        onRequest: (uri, _) async {
          requestedUris.add(uri);
          if (uri.path.endsWith('/profile/222')) {
            return _buildProfileHtml(shortId: '222', fighterId: 'PlayerB_Fresh', lp: 24500, mr: 1680);
          }
          if (uri.path.contains('/profile/222/battlelog') && !uri.queryParameters.containsKey('page')) {
            return _buildBattlelogHtml(replayId: 'RPL_B_FRESH', oppShortId: '999', oppFighterId: 'FreshOpp');
          }
          return _wrapNextData({});
        },
      );

      final oldOnError = FlutterError.onError;
      FlutterError.onError = (details) {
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
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
            await tester.pump();
          }
          expect(find.byType(HomeScreen), findsOneWidget);

          final home = tester.widget<HomeScreen>(find.byType(HomeScreen));
          final appAuth = home.authService;
          final appLog = home.battleLogService;

          requestedUris.clear();
          await appAuth.switchAccount('acc_B');

          // Local cache is loaded before network finishes
          for (int i = 0; i < 30 && appLog.records.isEmpty; i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          expect(appLog.records.map((r) => r.replayCode), contains('RPL_B_CACHED'));

          // Auto silent sync completes in background and appends fresh match + updates profile
          await drainAppSync(tester, appLog);
          for (int i = 0; i < 30 && !appLog.records.any((r) => r.replayCode == 'RPL_B_FRESH'); i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          expect(requestedUris.any((u) => u.path.endsWith('/profile/222')), isTrue);
          expect(appLog.records.map((r) => r.replayCode), containsAll(['RPL_B_CACHED', 'RPL_B_FRESH']));
          expect(appAuth.activePlatform?.fighterId, equals('PlayerB_Fresh'));

          await drainAppSync(tester, appLog);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        } finally {
          FlutterError.onError = oldOnError;
        }
      }, overrides);
    });

    testWidgets('per-identityKey 15s cooldown throttles rapid back-and-forth while allowing third identity', (tester) async {
      final storage = StorageService.instance;
      await storage.saveAccounts([
        CapcomAccount(
          id: 'acc_A',
          capcomId: '111',
          displayName: 'PlayerA',
          cookieSession: 'session=A',
          linkedPlatforms: [
            PlatformProfile(platformType: PlatformType.steam, shortId: '111', fighterId: 'PlayerA'),
          ],
          lastLoginAt: DateTime(2026, 6, 1),
        ),
        CapcomAccount(
          id: 'acc_B',
          capcomId: '222',
          displayName: 'PlayerB',
          cookieSession: 'session=B',
          linkedPlatforms: [
            PlatformProfile(platformType: PlatformType.steam, shortId: '222', fighterId: 'PlayerB'),
          ],
          lastLoginAt: DateTime(2026, 6, 1),
        ),
        CapcomAccount(
          id: 'acc_C',
          capcomId: '333',
          displayName: 'PlayerC',
          cookieSession: 'session=C',
          linkedPlatforms: [
            PlatformProfile(platformType: PlatformType.playstation, shortId: '333', fighterId: 'PlayerC'),
          ],
          lastLoginAt: DateTime(2026, 6, 1),
        ),
      ]);
      await storage.setActiveAccountId('acc_A');

      DateTime fakeNow = DateTime(2026, 6, 1, 12, 0, 0);
      final Map<String, int> profileHits = {'111': 0, '222': 0, '333': 0};

      final overrides = _CapturingHttpOverrides(
        onRequest: (uri, _) async {
          for (final sid in profileHits.keys) {
            if (uri.path.endsWith('/profile/$sid')) {
              profileHits[sid] = profileHits[sid]! + 1;
              return _buildProfileHtml(shortId: sid, fighterId: 'Player_$sid');
            }
          }
          return _wrapNextData({});
        },
      );

      final oldOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('ListTile') ||
            details.exceptionAsString().contains('RenderFlex')) {
          return;
        }
        oldOnError?.call(details);
      };

      await HttpOverrides.runWithHttpOverrides(() async {
        try {
          await tester.pumpWidget(Sf6App(
            switchSyncCooldown: const Duration(seconds: 15),
            clock: () => fakeNow,
          ));
          for (int i = 0; i < 40 && find.byType(HomeScreen).evaluate().isEmpty; i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          final home = tester.widget<HomeScreen>(find.byType(HomeScreen));
          final appAuth = home.authService;
          final appLog = home.battleLogService;

          // 1. Switch A -> B at t=0s => B syncs once
          await appAuth.switchAccount('acc_B');
          for (int i = 0; i < 40 && profileHits['222']! < 1; i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          await drainAppSync(tester, appLog);
          expect(profileHits['222'], equals(1));

          // 2. Switch B -> A at t=2s => A syncs once
          fakeNow = fakeNow.add(const Duration(seconds: 2));
          await appAuth.switchAccount('acc_A');
          for (int i = 0; i < 40 && profileHits['111']! < 1; i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          await drainAppSync(tester, appLog);
          expect(profileHits['111'], equals(1));

          // 3. Switch A -> B at t=5s (< 15s cooldown) => B MUST be throttled!
          fakeNow = fakeNow.add(const Duration(seconds: 3));
          await appAuth.switchAccount('acc_B');
          await tester.pump(const Duration(milliseconds: 30));
          await drainAppSync(tester, appLog);
          expect(profileHits['222'], equals(1));

          // 4. Switch B -> C at t=5s => C has distinct identityKey, MUST sync immediately!
          await appAuth.switchAccount('acc_C');
          for (int i = 0; i < 40 && profileHits['333']! < 1; i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          await drainAppSync(tester, appLog);
          expect(profileHits['333'], equals(1));

          // 5. Advance past 15s cooldown and switch C -> B => B syncs again
          fakeNow = fakeNow.add(const Duration(seconds: 16));
          await appAuth.switchAccount('acc_B');
          for (int i = 0; i < 40 && profileHits['222']! < 2; i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          await drainAppSync(tester, appLog);
          expect(profileHits['222'], equals(2));

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        } finally {
          FlutterError.onError = oldOnError;
        }
      }, overrides);
    });

    testWidgets('empty-cookie account skips sync silently; expired cookie shows non-blocking SnackBar', (tester) async {
      final storage = StorageService.instance;
      await storage.saveAccounts([
        CapcomAccount(
          id: 'acc_logged',
          capcomId: '111',
          displayName: 'LoggedUser',
          cookieSession: 'session=expired',
          linkedPlatforms: [
            PlatformProfile(platformType: PlatformType.steam, shortId: '111', fighterId: 'LoggedUser'),
          ],
          lastLoginAt: DateTime(2026, 6, 1),
        ),
        CapcomAccount(
          id: 'acc_shortid',
          capcomId: '444',
          displayName: 'ShortIdOnly',
          cookieSession: '',
          linkedPlatforms: [
            PlatformProfile(platformType: PlatformType.steam, shortId: '444', fighterId: 'ShortIdOnly'),
          ],
          lastLoginAt: DateTime(2026, 6, 1),
        ),
        CapcomAccount(
          id: 'acc_expired',
          capcomId: '555',
          displayName: 'ExpiredUser',
          cookieSession: 'session=stale',
          linkedPlatforms: [
            PlatformProfile(platformType: PlatformType.steam, shortId: '555', fighterId: 'ExpiredUser'),
          ],
          lastLoginAt: DateTime(2026, 6, 1),
        ),
      ]);
      await storage.setActiveAccountId('acc_logged');

      storedBattleRecords.add(
        BattleRecord(
          id: 'RPL_555_KEEP',
          shortId: '555',
          platform: 'steam',
          playedAt: DateTime(2026, 6, 1),
          battleType: BattleType.ranked,
          playerCharacterId: 'ryu',
          playerScore: 2,
          opponentFighterId: 'KeepOpp',
          opponentShortId: '888',
          opponentPlatform: 'steam',
          opponentCharacterId: 'ken',
          opponentScore: 1,
          isWin: true,
          replayCode: 'RPL_555_KEEP',
        ).toMap(),
      );

      final List<Uri> requested = [];
      final overrides = _CapturingHttpOverrides(
        onRequest: (uri, _) async {
          requested.add(uri);
          // Return HTML without __NEXT_DATA__ -> needLogin: true
          return '<html><body>Login Required</body></html>';
        },
      );

      final oldOnError = FlutterError.onError;
      FlutterError.onError = (details) {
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
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          final home = tester.widget<HomeScreen>(find.byType(HomeScreen));
          final appAuth = home.authService;
          final appLog = home.battleLogService;

          // 1. Switch to Short-ID-only account: 0 HTTP requests, 0 SnackBars
          requested.clear();
          await appAuth.switchAccount('acc_shortid');
          await tester.pump(const Duration(milliseconds: 30));
          await drainAppSync(tester, appLog);
          expect(requested, isEmpty);
          expect(find.byType(SnackBar), findsNothing);

          // 2. Switch to expired-cookie account: gentle non-blocking SnackBar + cached record preserved
          await appAuth.switchAccount('acc_expired');
          for (int i = 0; i < 60 && find.byType(SnackBar).evaluate().isEmpty; i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          await drainAppSync(tester, appLog);
          expect(find.textContaining('官方会话已过期'), findsOneWidget);
          expect(find.text('去登录'), findsOneWidget);
          expect(appLog.records.map((r) => r.replayCode), contains('RPL_555_KEEP'));

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        } finally {
          FlutterError.onError = oldOnError;
        }
      }, overrides);
    });

    testWidgets('mid-sync switch discards stale writes and queues newly active identity sync', (tester) async {
      final storage = StorageService.instance;
      await storage.saveAccounts([
        CapcomAccount(
          id: 'acc_A',
          capcomId: '111',
          displayName: 'PlayerA',
          cookieSession: 'session=A',
          linkedPlatforms: [
            PlatformProfile(platformType: PlatformType.steam, shortId: '111', fighterId: 'PlayerA'),
          ],
          lastLoginAt: DateTime(2026, 6, 1),
        ),
        CapcomAccount(
          id: 'acc_B',
          capcomId: '222',
          displayName: 'PlayerB',
          cookieSession: 'session=B',
          linkedPlatforms: [
            PlatformProfile(platformType: PlatformType.steam, shortId: '222', fighterId: 'PlayerB'),
          ],
          lastLoginAt: DateTime(2026, 6, 1),
        ),
      ]);
      await storage.setActiveAccountId('acc_A');

      final Completer<void> allowAComplete = Completer<void>();
      final Completer<void> aProfileStarted = Completer<void>();
      bool bProfileFetched = false;

      final overrides = _CapturingHttpOverrides(
        onRequest: (uri, _) async {
          if (uri.path.endsWith('/profile/111')) {
            if (!aProfileStarted.isCompleted) aProfileStarted.complete();
            await allowAComplete.future;
            return _buildProfileHtml(shortId: '111', fighterId: 'PlayerA_Stale');
          }
          if (uri.path.endsWith('/profile/222')) {
            bProfileFetched = true;
            return _buildProfileHtml(shortId: '222', fighterId: 'PlayerB_AutoAfterHandoff', lp: 26000);
          }
          return _wrapNextData({});
        },
      );

      final oldOnError = FlutterError.onError;
      FlutterError.onError = (details) {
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
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          final home = tester.widget<HomeScreen>(find.byType(HomeScreen));
          final appAuth = home.authService;
          final appLog = home.battleLogService;

          // Trigger A's sync (from startup timer) and wait until A's HTTP call is in-flight
          await tester.pump(const Duration(seconds: 4));
          for (int i = 0; i < 40 && !aProfileStarted.isCompleted; i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          expect(aProfileStarted.isCompleted, isTrue);
          expect(CapcomSyncEngine.isSyncing, isTrue);

          // Switch to B while A is still in flight
          await appAuth.switchAccount('acc_B');
          await tester.pump(const Duration(milliseconds: 10));

          // Now let A finish; A's write MUST be aborted and B MUST auto-sync right after!
          allowAComplete.complete();
          for (int i = 0; i < 80 && !bProfileFetched; i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          await drainAppSync(tester, appLog);

          expect(bProfileFetched, isTrue);
          expect(appAuth.activeAccount?.id, equals('acc_B'));
          expect(appAuth.activePlatform?.fighterId, equals('PlayerB_AutoAfterHandoff'));

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        } finally {
          if (!allowAComplete.isCompleted) allowAComplete.complete();
          FlutterError.onError = oldOnError;
        }
      }, overrides);
    });

    testWidgets('markPlatformJustSynced suppresses redundant immediate auto-sync on switch', (tester) async {
      final storage = StorageService.instance;
      await storage.saveAccounts([
        CapcomAccount(
          id: 'acc_A',
          capcomId: '111',
          displayName: 'PlayerA',
          cookieSession: 'session=A',
          linkedPlatforms: [
            PlatformProfile(platformType: PlatformType.steam, shortId: '111', fighterId: 'PlayerA'),
          ],
          lastLoginAt: DateTime(2026, 6, 1),
        ),
        CapcomAccount(
          id: 'acc_B',
          capcomId: '222',
          displayName: 'PlayerB',
          cookieSession: 'session=B',
          linkedPlatforms: [
            PlatformProfile(platformType: PlatformType.playstation, shortId: '222', fighterId: 'PlayerB'),
          ],
          lastLoginAt: DateTime(2026, 6, 1),
        ),
      ]);
      await storage.setActiveAccountId('acc_A');

      final DateTime fixedNow = DateTime(2026, 6, 1, 12, 0, 0);
      final List<Uri> hits = [];
      final overrides = _CapturingHttpOverrides(
        onRequest: (uri, _) async {
          hits.add(uri);
          return _wrapNextData({});
        },
      );

      final oldOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('ListTile') ||
            details.exceptionAsString().contains('RenderFlex')) {
          return;
        }
        oldOnError?.call(details);
      };

      await HttpOverrides.runWithHttpOverrides(() async {
        try {
          await tester.pumpWidget(Sf6App(
            switchSyncCooldown: const Duration(seconds: 15),
            clock: () => fixedNow,
          ));
          for (int i = 0; i < 40 && find.byType(HomeScreen).evaluate().isEmpty; i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          final home = tester.widget<HomeScreen>(find.byType(HomeScreen));
          final appAuth = home.authService;
          final appLog = home.battleLogService;

          appAuth.markPlatformJustSynced('psn', '222', at: fixedNow);
          hits.clear();
          await appAuth.switchAccount('acc_B');
          await tester.pump(const Duration(milliseconds: 30));
          await drainAppSync(tester, appLog);

          expect(hits.where((u) => u.path.contains('/profile/222')), isEmpty);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        } finally {
          FlutterError.onError = oldOnError;
        }
      }, overrides);
    });

    testWidgets('markPlatformJustSynced refreshes stale cooldown from earlier auto-sync', (tester) async {
      final storage = StorageService.instance;
      await storage.saveAccounts([
        CapcomAccount(
          id: 'acc_A',
          capcomId: '111',
          displayName: 'PlayerA',
          cookieSession: 'session=A',
          linkedPlatforms: [
            PlatformProfile(platformType: PlatformType.steam, shortId: '111', fighterId: 'PlayerA'),
          ],
          lastLoginAt: DateTime(2026, 6, 1),
        ),
        CapcomAccount(
          id: 'acc_B',
          capcomId: '222',
          displayName: 'PlayerB',
          cookieSession: 'session=B',
          linkedPlatforms: [
            PlatformProfile(platformType: PlatformType.steam, shortId: '222', fighterId: 'PlayerB'),
          ],
          lastLoginAt: DateTime(2026, 6, 1),
        ),
      ]);
      await storage.setActiveAccountId('acc_A');

      DateTime fakeNow = DateTime(2026, 6, 1, 12, 0, 0);
      int bProfileHits = 0;
      final overrides = _CapturingHttpOverrides(
        onRequest: (uri, _) async {
          if (uri.path.endsWith('/profile/222')) {
            bProfileHits++;
            return _buildProfileHtml(shortId: '222', fighterId: 'PlayerB');
          }
          if (uri.path.endsWith('/profile/111')) {
            return _buildProfileHtml(shortId: '111', fighterId: 'PlayerA');
          }
          return _wrapNextData({});
        },
      );

      final oldOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('ListTile') ||
            details.exceptionAsString().contains('RenderFlex')) {
          return;
        }
        oldOnError?.call(details);
      };

      await HttpOverrides.runWithHttpOverrides(() async {
        try {
          await tester.pumpWidget(Sf6App(
            switchSyncCooldown: const Duration(seconds: 15),
            clock: () => fakeNow,
          ));
          for (int i = 0; i < 40 && find.byType(HomeScreen).evaluate().isEmpty; i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          final home = tester.widget<HomeScreen>(find.byType(HomeScreen));
          final appAuth = home.authService;
          final appLog = home.battleLogService;

          // 1. Switch A -> B at t=0s => B auto-syncs once, recording t=0s in _lastAutoSyncAttemptAt
          await appAuth.switchAccount('acc_B');
          for (int i = 0; i < 40 && bProfileHits < 1; i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          await drainAppSync(tester, appLog);
          expect(bProfileHits, equals(1));

          // 2. Advance past 15s cooldown (t=20s) and switch B -> A
          fakeNow = fakeNow.add(const Duration(seconds: 20));
          await appAuth.switchAccount('acc_A');
          await tester.pump(const Duration(milliseconds: 30));
          await drainAppSync(tester, appLog);

          // 3. At t=25s, manual sync marks B as just synced, then switch A -> B
          fakeNow = fakeNow.add(const Duration(seconds: 5));
          appAuth.markPlatformJustSynced('steam', '222', at: fakeNow);
          await appAuth.switchAccount('acc_B');
          await tester.pump(const Duration(milliseconds: 30));
          await drainAppSync(tester, appLog);

          // Must remain 1 (stale t=0s cooldown must be refreshed by manualAt=25s)
          expect(bProfileHits, equals(1));

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        } finally {
          FlutterError.onError = oldOnError;
        }
      }, overrides);
    });
  });

  group('Req B: StorageService shortId_platform Isolation & Legacy Fallback', () {
    test('all 6 personal cache families isolate by platform on the same shortId', () async {
      final storage = StorageService.instance;
      const sid = '555666777';

      await storage.saveRadarStatsJson(sid, {'offense': 91.0, 'defense': 82.0}, platform: 'steam');
      await storage.saveRadarStatsJson(sid, {'offense': 45.0, 'defense': 55.0}, platform: 'psn');

      await storage.saveCharacterUsagesJson(sid, [
        CharacterUsage(characterId: 'ryu', matches: 10, wins: 7, winRate: 70, lp: 25000, mr: 1700).toJson(),
      ], platform: 'steam');
      await storage.saveCharacterUsagesJson(sid, [
        CharacterUsage(characterId: 'chunli', matches: 4, wins: 2, winRate: 50, lp: 12000, mr: 0).toJson(),
      ], platform: 'psn');

      await storage.savePlayTimeJson(sid, const PlayTimeModel(totalSeconds: 7200).toJson(), platform: 'steam');
      await storage.savePlayTimeJson(sid, const PlayTimeModel(totalSeconds: 1800).toJson(), platform: 'psn');

      await storage.saveSocialData(
        sid,
        platform: 'steam',
        friends: [
          FriendModel(
            shortId: 'f_steam',
            fighterId: 'SteamFriend',
            mainCharacterId: 'ryu',
            lp: 20000,
            mr: 0,
            platform: 'steam',
            isOnline: true,
            statusText: '在线',
            lastSeen: DateTime(2026, 6, 1),
          ).toJson(),
        ],
        clubs: [ClubModel(clubId: 'c_steam', clubName: 'SteamClub', tag: 'STM', memberCount: 5).toJson()],
      );
      await storage.saveSocialData(
        sid,
        platform: 'psn',
        friends: [
          FriendModel(
            shortId: 'f_psn',
            fighterId: 'PsnFriend',
            mainCharacterId: 'ken',
            lp: 15000,
            mr: 0,
            platform: 'psn',
            isOnline: false,
            statusText: '离线',
            lastSeen: DateTime(2026, 6, 1),
          ).toJson(),
        ],
        clubs: [ClubModel(clubId: 'c_psn', clubName: 'PsnClub', tag: 'PSN', memberCount: 3).toJson()],
      );

      await storage.saveClubName('SteamClub', sid, 'steam');
      await storage.saveClubName('PsnClub', sid, 'psn');

      expect((await storage.getRadarStatsJson(sid, platform: 'steam'))?['offense'], equals(91.0));
      expect((await storage.getRadarStatsJson(sid, platform: 'psn'))?['offense'], equals(45.0));

      expect((await storage.getCharacterUsagesJson(sid, platform: 'steam')).single['characterId'], equals('ryu'));
      expect((await storage.getCharacterUsagesJson(sid, platform: 'psn')).single['characterId'], equals('chunli'));

      expect((await storage.getPlayTimeJson(sid, platform: 'steam'))?['total_seconds'], equals(7200));
      expect((await storage.getPlayTimeJson(sid, platform: 'psn'))?['total_seconds'], equals(1800));

      expect((await storage.getFriendsJson(sid, platform: 'steam')).single['fighterId'], equals('SteamFriend'));
      expect((await storage.getFriendsJson(sid, platform: 'psn')).single['fighterId'], equals('PsnFriend'));

      expect((await storage.getClubsJson(sid, platform: 'steam')).single['clubName'], equals('SteamClub'));
      expect((await storage.getClubsJson(sid, platform: 'psn')).single['clubName'], equals('PsnClub'));

      expect(await storage.getClubName(sid, 'steam'), equals('SteamClub'));
      expect(await storage.getClubName(sid, 'psn'), equals('PsnClub'));
    });

    test('read-only legacy single-shortId fallback preserves legacy keys on platform-scoped writes', () async {
      final prefs = await SharedPreferences.getInstance();
      const sid = '777888999';
      await prefs.setString('sf6_radar_$sid', jsonEncode({'offense': 75.0}));
      await prefs.setString('sf6_usages_$sid', jsonEncode([
        CharacterUsage(characterId: 'guile', matches: 8, wins: 5, winRate: 62.5, lp: 19000, mr: 0).toJson(),
      ]));
      await prefs.setString('sf6_playtime_$sid', jsonEncode({'total_seconds': 3600}));
      await prefs.setString('sf6_friends_$sid', jsonEncode([{'shortId': 'f_leg', 'fighterId': 'LegacyFriend'}]));
      await prefs.setString('sf6_clubs_$sid', jsonEncode([{'clubId': 'c_leg', 'clubName': 'LegacyClub', 'tag': 'LEG'}]));
      await prefs.setString('sf6_club_name_$sid', 'LegacyClub');

      final storage = StorageService.instance;

      // 1. Reading with platform falls back read-only to legacy key
      expect((await storage.getRadarStatsJson(sid, platform: 'steam'))?['offense'], equals(75.0));
      expect((await storage.getCharacterUsagesJson(sid, platform: 'steam')).single['characterId'], equals('guile'));
      expect((await storage.getPlayTimeJson(sid, platform: 'steam'))?['total_seconds'], equals(3600));
      expect((await storage.getFriendsJson(sid, platform: 'steam')).single['fighterId'], equals('LegacyFriend'));
      expect((await storage.getClubsJson(sid, platform: 'steam')).single['clubName'], equals('LegacyClub'));
      expect(await storage.getClubName(sid, 'steam'), equals('LegacyClub'));

      // 2. Writing to steam writes ONLY ${sid}_steam and leaves legacy ${sid} byte-for-byte untouched
      await storage.saveRadarStatsJson(sid, {'offense': 99.0}, platform: 'steam');
      await storage.saveCharacterUsagesJson(sid, [
        CharacterUsage(characterId: 'akuma', matches: 12, wins: 9, winRate: 75, lp: 26000, mr: 1750).toJson(),
      ], platform: 'steam');
      await storage.savePlayTimeJson(sid, {'total_seconds': 5400}, platform: 'steam');
      await storage.saveSocialData(sid, platform: 'steam', friends: [{'shortId': 'f_new', 'fighterId': 'SteamNew'}], clubs: []);
      await storage.saveClubName('SteamNewClub', sid, 'steam');

      // Steam returns newly written values (including empty clubs list without falling back!)
      expect((await storage.getRadarStatsJson(sid, platform: 'steam'))?['offense'], equals(99.0));
      expect((await storage.getCharacterUsagesJson(sid, platform: 'steam')).single['characterId'], equals('akuma'));
      expect((await storage.getPlayTimeJson(sid, platform: 'steam'))?['total_seconds'], equals(5400));
      expect((await storage.getFriendsJson(sid, platform: 'steam')).single['fighterId'], equals('SteamNew'));
      expect(await storage.getClubsJson(sid, platform: 'steam'), isEmpty);
      expect(await storage.getClubName(sid, 'steam'), equals('SteamNewClub'));

      // Legacy keys remain completely intact
      expect(jsonDecode(prefs.getString('sf6_radar_$sid')!)['offense'], equals(75.0));
      expect(jsonDecode(prefs.getString('sf6_playtime_$sid')!)['total_seconds'], equals(3600));
      expect(prefs.getString('sf6_club_name_$sid'), equals('LegacyClub'));
    });

    test('clearCachedApiPrefs clears both platform-scoped and legacy keys including sf6_club_name', () async {
      final storage = StorageService.instance;
      await storage.saveClubName('GlobalClub');
      await storage.saveClubName('SteamClub', '111', 'steam');
      await storage.saveRadarStatsJson('111', {'offense': 80.0}, platform: 'steam');
      await storage.savePlayTimeJson('111', {'totalSeconds': 100}, platform: 'psn');
      await storage.saveSocialData('111', platform: 'steam', friends: const [], clubs: const []);

      final cleared = await storage.clearCachedApiPrefs();
      expect(cleared, greaterThanOrEqualTo(6));
      expect(await storage.getClubName(), isEmpty);
      expect(await storage.getClubName('111', 'steam'), isEmpty);
      expect(await storage.getRadarStatsJson('111', platform: 'steam'), isNull);
      expect(await storage.getPlayTimeJson('111', platform: 'psn'), isNull);
    });

    testWidgets('HomeScreen refreshes PlayTime when switching platforms sharing the same shortId', (tester) async {
      final storage = StorageService.instance;
      const sid = '12345678';
      await storage.savePlayTimeJson(
        sid,
        const PlayTimeModel(
          totalSeconds: 3600,
          items: [PlayTimeItem(contentType: 1, name: '排位赛', seconds: 3600, percentage: 100)],
        ).toJson(),
        platform: 'steam',
      );
      await storage.savePlayTimeJson(
        sid,
        const PlayTimeModel(
          totalSeconds: 10800,
          items: [PlayTimeItem(contentType: 2, name: '休闲赛', seconds: 10800, percentage: 100)],
        ).toJson(),
        platform: 'psn',
      );

      final auth = AuthService(clearWebViewCookies: () async {});
      await auth.addAccountFromLogin(
        capcomId: sid,
        displayName: 'DualPlatSameSid',
        cookieSession: 'cookie=1',
        platforms: [
          PlatformProfile(platformType: PlatformType.steam, shortId: sid, fighterId: 'SteamUser', currentLp: 18000),
          PlatformProfile(platformType: PlatformType.playstation, shortId: sid, fighterId: 'PsnUser', currentLp: 22000),
        ],
      );
      await auth.switchPlatform(0);

      final logService = BattleLogService();
      await logService.loadRecords(shortId: sid, platform: 'steam', fighterId: 'SteamUser');

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
          home: HomeScreen(
            authService: auth,
            battleLogService: logService,
            onNavigateToBattleLog: () {},
            onNavigateToAnalytics: () {},
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await tester.pump();

      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('总时长: 1小时'), 300, scrollable: scrollable);
      expect(find.text('总时长: 1小时'), findsOneWidget);

      await auth.switchPlatform(1);
      await tester.pump();
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await tester.pump();

      expect(find.text('总时长: 3小时'), findsOneWidget);
    });

    test('BackupService exports platform-scoped accountCaches and imports both scoped and legacy backups', () async {
      final storage = StorageService.instance;
      await storage.saveAccounts([
        CapcomAccount(
          id: 'acc_multi',
          capcomId: '9001',
          displayName: 'MultiPlat',
          cookieSession: 'secret_account_cookie',
          linkedPlatforms: [
            PlatformProfile(
              platformType: PlatformType.steam,
              shortId: '9001',
              fighterId: 'MultiSteam',
              cookieSession: 'secret_steam_cookie',
            ),
            PlatformProfile(
              platformType: PlatformType.playstation,
              shortId: '9001',
              fighterId: 'MultiPsn',
              cookieSession: 'secret_psn_cookie',
            ),
          ],
          lastLoginAt: DateTime(2026, 6, 1),
        ),
      ]);
      await storage.saveRadarStatsJson('9001', {'offense': 88.0}, platform: 'steam');
      await storage.saveRadarStatsJson('9001', {'offense': 55.0}, platform: 'psn');
      await storage.saveClubName('SteamClub', '9001', 'steam');
      await storage.saveClubName('PsnClub', '9001', 'psn');

      final exportRes = await BackupService.instance.exportBackup(
        shortId: '9001',
        platform: 'steam',
        invokeShare: false,
      );
      expect(exportRes.success, isTrue);

      final exportedJson = jsonDecode(File(exportRes.filePath).readAsStringSync()) as Map<String, dynamic>;
      final caches = exportedJson['accountCaches'] as Map<String, dynamic>;
      expect(caches.containsKey('9001_steam'), isTrue);
      expect(caches.containsKey('9001_psn'), isTrue);

      // Verify dual-layer cookie stripping on export (Req C)
      final exportedAcc = (exportedJson['accounts'] as List).single as Map<String, dynamic>;
      expect(exportedAcc['cookieSession'], equals(''));
      for (final p in exportedAcc['linkedPlatforms'] as List) {
        expect((p as Map<String, dynamic>)['cookieSession'], equals(''));
      }

      // Clear API caches and round-trip import -> both platform caches restored
      await storage.clearCachedApiPrefs();
      final roundTripRes = await BackupService.instance.importBackupJson(jsonEncode(exportedJson));
      expect(roundTripRes.success, isTrue);
      expect(roundTripRes.skippedCount, equals(0));
      expect((await storage.getRadarStatsJson('9001', platform: 'steam'))?['offense'], equals(88.0));
      expect((await storage.getRadarStatsJson('9001', platform: 'psn'))?['offense'], equals(55.0));
      expect(await storage.getClubName('9001', 'steam'), equals('SteamClub'));
      expect(await storage.getClubName('9001', 'psn'), equals('PsnClub'));

      // Verify existing local account & platform cookies were NOT wiped by backup merge!
      final localAfter = await storage.getAccounts();
      expect(localAfter.single.cookieSession, equals('secret_account_cookie'));
      expect(localAfter.single.linkedPlatforms[0].cookieSession, equals('secret_steam_cookie'));
      expect(localAfter.single.linkedPlatforms[1].cookieSession, equals('secret_psn_cookie'));

      // Legacy single-shortId backup JSON import backward compatibility
      final legacyBackup = jsonEncode({
        'accountCaches': {
          '32109876': {
            'radarStats': {'offense': 73.0, 'defense': 64.0},
            'playTime': {'total_seconds': 4200},
            'characterUsages': [
              {'characterId': 'luke', 'matches': 5, 'wins': 3, 'winRate': 60.0, 'lp': 16000, 'mr': 0},
            ],
            'clubName': 'LegacyImportedClub',
          },
        },
      });
      final legacyRes = await BackupService.instance.importBackupJson(legacyBackup);
      expect(legacyRes.success, isTrue);
      expect(legacyRes.skippedCount, equals(0));
      expect((await storage.getRadarStatsJson('32109876'))?['offense'], equals(73.0));
      expect((await storage.getPlayTimeJson('32109876'))?['total_seconds'], equals(4200));
      expect(await storage.getClubName('32109876'), equals('LegacyImportedClub'));
    });
  });

  group('Req C: PlatformProfile.cookieSession, Auth, Backup & 320x700 Binding UI', () {
    test('PlatformProfile cookieSession serializes and defaults cleanly when omitted', () {
      final full = PlatformProfile(
        platformType: PlatformType.playstation,
        shortId: '12345',
        fighterId: 'PSN_Fighter',
        cookieSession: 'plat_cookie=xyz',
      );
      final roundTrip = PlatformProfile.fromJson(full.toJson());
      expect(roundTrip.cookieSession, equals('plat_cookie=xyz'));
      expect(roundTrip.copyWith(fighterId: 'NewName').cookieSession, equals('plat_cookie=xyz'));

      final legacy = PlatformProfile.fromJson({
        'platformType': 'steam',
        'shortId': '999',
        'fighterId': 'OldPlat',
      });
      expect(legacy.cookieSession, equals(''));
    });

    test('CapcomSyncEngine prioritizes activePlatform.cookieSession and falls back to activeAccount.cookieSession', () async {
      final auth = AuthService(clearWebViewCookies: () async {});
      await auth.addAccountFromLogin(
        capcomId: '111',
        displayName: 'MultiCookie',
        cookieSession: 'account_fallback_cookie=ACC',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '111',
            fighterId: 'SteamP',
            cookieSession: 'platform_specific_cookie=STEAM',
          ),
          PlatformProfile(
            platformType: PlatformType.playstation,
            shortId: '222',
            fighterId: 'PsnP',
            cookieSession: '',
          ),
        ],
      );

      final List<String> sentCookies = [];
      final overrides = _CapturingHttpOverrides(
        onRequest: (uri, headers) async {
          if (uri.path.contains('/profile/')) {
            sentCookies.add(headers['cookie'] ?? '');
          }
          return _buildProfileHtml(shortId: auth.activePlatform!.shortId, fighterId: 'Test');
        },
      );

      await HttpOverrides.runWithHttpOverrides(() async {
        await auth.switchPlatform(0);
        expect(auth.activeAccount?.effectiveCookieSession, equals('platform_specific_cookie=STEAM'));
        await CapcomSyncEngine.performFullSync(authService: auth, battleLogService: BattleLogService());
        expect(sentCookies.first, equals('platform_specific_cookie=STEAM'));

        sentCookies.clear();
        await auth.switchPlatform(1);
        expect(auth.activeAccount?.effectiveCookieSession, equals('account_fallback_cookie=ACC'));
        await CapcomSyncEngine.performFullSync(authService: auth, battleLogService: BattleLogService());
        expect(sentCookies.first, equals('account_fallback_cookie=ACC'));
      }, overrides);
    });

    test('AuthService.linkPlatformToActiveAccount and switchPlatform preserve platform cookies while distinct Short IDs stay independent', () async {
      final auth = AuthService(clearWebViewCookies: () async {});
      await auth.addAccountFromLogin(
        capcomId: '11111111',
        displayName: 'MainPlayer',
        cookieSession: 'acc_cookie=MAIN',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '11111111',
            fighterId: 'MainSteam',
            cookieSession: 'steam_cookie=S1',
          ),
        ],
      );

      await auth.linkPlatformToActiveAccount(
        targetAccountId: auth.activeAccount!.id,
        platformType: PlatformType.nintendoSwitch2,
        shortId: '22222222',
        fighterId: 'MainNS2',
        cookieSession: 'ns2_cookie=N2',
        switchToPlatform: true,
      );

      expect(auth.activeAccount?.linkedPlatforms.length, equals(2));
      expect(auth.activePlatform?.platformType, equals(PlatformType.nintendoSwitch2));
      expect(auth.activePlatform?.cookieSession, equals('ns2_cookie=N2'));

      await auth.switchPlatform(0);
      expect(auth.activePlatform?.cookieSession, equals('steam_cookie=S1'));

      // Adding an unrelated Short ID creates a separate switchable account
      await auth.addAccountFromShortId(
        shortId: '33333333',
        fighterId: 'IndependentAlt',
        platformType: PlatformType.xbox,
      );
      expect(auth.accounts.length, equals(2));
      expect(auth.activeAccount?.capcomId, equals('33333333'));
    });

    for (final mode in [AppThemeMode.claudeWarm, AppThemeMode.esportsDark]) {
      testWidgets('SettingsScreen bind platform flow works cleanly at 320x700 in ${mode.name}', (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final auth = AuthService(clearWebViewCookies: () async {});
        await auth.addAccountFromLogin(
          capcomId: '11112222',
          displayName: 'WarmFighter',
          cookieSession: 'session=reuse_me',
          platforms: [
            PlatformProfile(
              platformType: PlatformType.steam,
              shortId: '11112222',
              fighterId: 'WarmFighter',
              currentLp: 18500,
              cookieSession: 'session=reuse_me',
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(mode),
            home: SettingsScreen(
              authService: auth,
              settings: AppSettings(themeMode: mode),
              onUpdateSettings: (_) {},
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        final bindChip = find.text('+ 绑定/关联其他平台档案');
        await tester.ensureVisible(bindChip);
        await tester.tap(bindChip);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('绑定/关联其他平台档案'), findsOneWidget);

        await tester.tap(find.text('PlayStation (PS5/PS4)'));
        await tester.pump();

        final textFields = find.byType(TextField);
        await tester.enterText(textFields.at(0), 'https://www.streetfighter.com/6/buckler/profile/99887766');
        await tester.enterText(textFields.at(1), 'PSN_Linked_Fighter');
        await tester.pump();

        await tester.tap(find.text('保存平台档案'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(auth.activeAccount?.linkedPlatforms.length, equals(2));
        expect(auth.activePlatform?.platformType, equals(PlatformType.playstation));
        expect(auth.activePlatform?.shortId, equals('99887766'));
        expect(auth.activePlatform?.fighterId, equals('PSN_Linked_Fighter'));
        expect(auth.activePlatform?.cookieSession, equals('session=reuse_me'));
      });

      testWidgets('SettingsScreen editing already-bound platform preserves distinct cookieSession at 320x700 in ${mode.name}', (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final auth = AuthService(clearWebViewCookies: () async {});
        await auth.addAccountFromLogin(
          capcomId: '11112222',
          displayName: 'DualCookieUser',
          cookieSession: 'steam_cookie=STEAM',
          platforms: [
            PlatformProfile(
              platformType: PlatformType.steam,
              shortId: '11112222',
              fighterId: 'SteamUser',
              currentLp: 18500,
              cookieSession: 'steam_cookie=STEAM',
            ),
            PlatformProfile(
              platformType: PlatformType.playstation,
              shortId: '33334444',
              fighterId: 'PsnUserOld',
              currentLp: 20500,
              cookieSession: 'psn_distinct_cookie=PSN_KEEP',
            ),
          ],
        );
        await auth.switchPlatform(0);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(mode),
            home: SettingsScreen(
              authService: auth,
              settings: AppSettings(themeMode: mode),
              onUpdateSettings: (_) {},
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        final bindChip = find.text('+ 绑定/关联其他平台档案');
        await tester.ensureVisible(bindChip);
        await tester.tap(bindChip);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        await tester.tap(find.text('PlayStation (PS5/PS4) (已绑定)'));
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.text('使用当前账号会话覆盖现有会话'), findsOneWidget);
        final overwriteSwitch = tester.widget<Switch>(find.byType(Switch).last);
        expect(overwriteSwitch.value, isFalse);

        final textFields = find.byType(TextField);
        await tester.enterText(textFields.at(1), 'PsnUserRenamed');
        await tester.pump();

        await tester.tap(find.text('保存平台档案'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final psnPlat = auth.activeAccount!.linkedPlatforms
            .firstWhere((p) => p.platformType == PlatformType.playstation);
        expect(psnPlat.shortId, equals('33334444'));
        expect(psnPlat.fighterId, equals('PsnUserRenamed'));
        expect(psnPlat.cookieSession, equals('psn_distinct_cookie=PSN_KEEP'));
      });

      testWidgets('QuickSyncDialog & PlayerSearchScreen render without overflow at 320x700 in ${mode.name}', (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final auth = AuthService(clearWebViewCookies: () async {});
        await auth.addAccountFromShortId(
          shortId: '12345678',
          fighterId: 'NarrowTester',
          platformType: PlatformType.steam,
        );

        // 1. QuickSyncDialog smoke check
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(mode),
            home: Scaffold(
              body: QuickSyncDialog(
                authService: auth,
                battleLogService: BattleLogService(),
                statsService: StatsService(),
                socialService: SocialService(),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        // 2. PlayerSearchScreen offline fallback button with long query smoke check
        final overrides = _CapturingHttpOverrides(
          onRequest: (_, __) async => '<html><body>Blocked</body></html>',
        );
        await HttpOverrides.runWithHttpOverrides(() async {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.getTheme(mode),
              home: PlayerSearchScreen(
                authService: auth,
                socialService: SocialService(),
              ),
            ),
          );
          await tester.pump();

          await tester.enterText(
            find.byType(TextField),
            'VeryLongFighterQueryNameForNarrowViewportEllipsisCheck_12345678',
          );
          await tester.tap(find.text('全网搜索'));
          for (int i = 0; i < 30 && find.byIcon(Icons.open_in_browser).evaluate().isEmpty; i++) {
            await tester.pump(const Duration(milliseconds: 10));
            await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          }
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byIcon(Icons.open_in_browser), findsOneWidget);
        }, overrides);
      });
    }
  });

  group('M4-4 Cleanup Verification: AppLogger.sanitizeMessage', () {
    test('redacts double and single-quoted JSON keys while preserving Chinese logs and /session/123 paths', () {
      const jsonPayload =
          '{"token": "SEC1", "access_token":"AT2", "session": "S3", "session_id": "SID4", '
          '"secret": "SEC5", "password": "PW 6", "authorization": "Bearer B7", '
          '"cookie": "c=8; a=9", "cookieSession": "cs=10", \'token\': \'SQ11\'}';
      final cleaned = AppLogger.sanitizeMessage(jsonPayload);

      for (final leaked in ['SEC1', 'AT2', 'S3', 'SID4', 'SEC5', 'PW 6', 'Bearer B7', 'c=8', 'cs=10', 'SQ11']) {
        expect(cleaned, isNot(contains(leaked)));
      }
      expect(cleaned, contains('[REDACTED]'));

      final urlLog = AppLogger.sanitizeMessage('GET https://example.com/session/123?page=1&token=xyz');
      expect(urlLog, contains('/session/123'));
      expect(urlLog, isNot(contains('xyz')));

      const zhLog = '已同步战绩: 10 场 (登录会话正常)';
      expect(AppLogger.sanitizeMessage(zhLog), equals(zhLog));
    });
  });
}

class _CapturingHttpOverrides extends HttpOverrides {
  final Future<String> Function(Uri uri, Map<String, String> headers) onRequest;
  int created = 0;
  int opened = 0;
  int closed = 0;
  _CapturingHttpOverrides({required this.onRequest});

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    created++;
    return _CapturingHttpClient(onRequest, this);
  }
}

class _CapturingHttpClient implements HttpClient {
  final Future<String> Function(Uri uri, Map<String, String> headers) onRequest;
  final _CapturingHttpOverrides parent;
  _CapturingHttpClient(this.onRequest, this.parent);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    parent.opened++;
    return _CapturingHttpClientRequest(url, onRequest, parent);
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _CapturingHttpClientRequest implements HttpClientRequest {
  final Uri url;
  final Future<String> Function(Uri uri, Map<String, String> headers) onRequest;
  final _CapturingHttpOverrides parent;
  final _CapturingHttpHeaders _headers = _CapturingHttpHeaders();

  _CapturingHttpClientRequest(this.url, this.onRequest, this.parent);

  @override
  HttpHeaders get headers => _headers;

  @override
  Future<HttpClientResponse> close() async {
    parent.closed++;
    final body = await onRequest(url, _headers.flat());
    return _CapturingHttpClientResponse(body);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _CapturingHttpHeaders implements HttpHeaders {
  final Map<String, List<String>> _values = {};

  Map<String, String> flat() =>
      _values.map((k, v) => MapEntry(k.toLowerCase(), v.join('; ')));

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _values.putIfAbsent(name.toLowerCase(), () => []).add(value.toString());
  }

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = [value.toString()];
  }

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _values.forEach(action);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _CapturingHttpClientResponse extends Stream<List<int>> implements HttpClientResponse {
  final List<int> _bytes;
  _CapturingHttpClientResponse(String body) : _bytes = utf8.encode(body);

  @override
  int get statusCode => 200;

  @override
  int get contentLength => _bytes.length;

  @override
  final HttpHeaders headers = _CapturingHttpHeaders();

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  String get reasonPhrase => 'OK';

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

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
