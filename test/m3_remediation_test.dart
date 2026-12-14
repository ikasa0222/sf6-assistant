import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'package:sf6_tracker/core/constants/characters.dart';
import 'package:sf6_tracker/core/constants/ranks.dart';
import 'package:sf6_tracker/core/network/next_data_parser.dart';
import 'package:sf6_tracker/core/storage/database_helper.dart';
import 'package:sf6_tracker/core/storage/secure_storage.dart';
import 'package:sf6_tracker/core/theme/app_theme.dart';
import 'package:sf6_tracker/core/utils/app_logger.dart';
import 'package:sf6_tracker/models/account_profile.dart';
import 'package:sf6_tracker/models/app_settings.dart';
import 'package:sf6_tracker/models/battle_record.dart';
import 'package:sf6_tracker/models/club_model.dart';
import 'package:sf6_tracker/models/friend_model.dart';
import 'package:sf6_tracker/models/home_card_config.dart';
import 'package:sf6_tracker/models/player_note.dart';
import 'package:sf6_tracker/models/user_profile.dart';
import 'package:sf6_tracker/services/auth_service.dart';
import 'package:sf6_tracker/services/backup_service.dart';
import 'package:sf6_tracker/services/battle_log_service.dart';
import 'package:sf6_tracker/services/notes_service.dart';
import 'package:sf6_tracker/services/social_service.dart';
import 'package:sf6_tracker/services/stats_service.dart';
import 'package:sf6_tracker/services/update_service.dart';
import 'package:sf6_tracker/ui/screens/analytics/analytics_screen.dart';
import 'package:sf6_tracker/ui/screens/auth/login_webview_screen.dart';
import 'package:sf6_tracker/ui/screens/battle_log/battle_log_screen.dart';
import 'package:sf6_tracker/ui/screens/home/home_screen.dart';
import 'package:sf6_tracker/ui/screens/settings/home_cards_management_screen.dart';
import 'package:sf6_tracker/ui/screens/settings/settings_screen.dart';
import 'package:sf6_tracker/ui/screens/social/club_detail_screen.dart';
import 'package:sf6_tracker/ui/screens/social/player_profile_screen.dart';
import 'package:sf6_tracker/ui/screens/social/player_search_screen.dart';
import 'package:sf6_tracker/ui/screens/social/social_screen.dart';
import 'package:sf6_tracker/ui/widgets/battle_card_item.dart';
import 'package:sf6_tracker/ui/widgets/character_avatar.dart';
import 'package:sf6_tracker/ui/widgets/quick_sync_dialog.dart';
import 'package:sf6_tracker/ui/widgets/share_battle_card.dart';
import 'package:sf6_tracker/ui/widgets/share_battle_dialog.dart';
import 'package:sf6_tracker/ui/widgets/win_rate_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  databaseFactory = databaseFactorySqflitePlugin;

  const sqfliteChannel = MethodChannel('com.tekartik.sqflite');
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  late Directory tempDir;
  final List<String> deletedTables = [];
  final Map<String, Map<String, Object?>> storedNotes = {};
  final List<Map<String, Object?>> storedBattleRecords = [];
  final List<Map<String, Object?>> storedMatchupRows = [];

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('sf6_m3_remediation_');
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    deletedTables.clear();
    storedNotes.clear();
    storedBattleRecords.clear();
    storedMatchupRows.clear();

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
          final sql = (args['sql'] ?? '').toString().toLowerCase();
          final arguments = args['arguments'] as List<Object?>? ?? const [];
          if (sql.contains('into player_notes') && arguments.length >= 7) {
            final row = <String, Object?>{
              'id': arguments[0],
              'targetKey': arguments[1],
              'isCharacterNote': arguments[2],
              'title': arguments[3],
              'content': arguments[4],
              'tags': arguments[5],
              'updatedAt': arguments[6],
            };
            storedNotes[arguments[0].toString()] = row;
          }
          return 1;
        case 'update':
        case 'delete':
          final sql = (args['sql'] ?? '').toString().toLowerCase();
          final arguments = args['arguments'] as List<Object?>? ?? const [];
          if (sql.contains('delete from battle_records')) {
            deletedTables.add('battle_records');
            final count = storedBattleRecords.length;
            storedBattleRecords.clear();
            return count;
          }
          if (sql.contains('delete from official_rival_matchups')) {
            deletedTables.add('official_rival_matchups');
            final count = storedMatchupRows.length;
            storedMatchupRows.clear();
            return count;
          }
          if (sql.contains('delete from player_notes') && arguments.isNotEmpty) {
            deletedTables.add('player_notes');
            return storedNotes.remove(arguments.first.toString()) != null ? 1 : 0;
          }
          return 1;
        case 'batch':
          final ops = args['operations'] as List? ?? const [];
          for (final op in ops) {
            if (op is Map) {
              final opSql = (op['sql'] ?? '').toString().toLowerCase();
              final opArgs = op['arguments'] as List<Object?>? ?? const [];
              if (opSql.contains('into battle_records') && opArgs.length >= 19) {
                storedBattleRecords.add({
                  'id': opArgs[0],
                  'shortId': opArgs[1],
                  'platform': opArgs[2],
                  'playedAt': opArgs[3],
                  'battleType': opArgs[4],
                  'playerCharacterId': opArgs[5],
                  'playerScore': opArgs[6],
                  'playerLpChange': opArgs[7],
                  'playerMrChange': opArgs[8],
                  'playerCurrentLp': opArgs[9],
                  'playerCurrentMr': opArgs[10],
                  'playerControlType': opArgs[11],
                  'opponentFighterId': opArgs[12],
                  'opponentShortId': opArgs[13],
                  'opponentPlatform': opArgs[14],
                  'opponentCharacterId': opArgs[15],
                  'opponentScore': opArgs[16],
                  'opponentRankTier': opArgs[17],
                  'opponentControlType': opArgs[18],
                  'opponentLp': opArgs.length > 19 ? opArgs[19] : null,
                  'opponentMr': opArgs.length > 20 ? opArgs[20] : null,
                  'isWin': opArgs.length > 21 ? opArgs[21] : 0,
                  'replayCode': opArgs.length > 22 ? opArgs[22] : '',
                  'roundsJson': opArgs.length > 23 ? opArgs[23] : '[]',
                });
              } else if (opSql.contains('into official_rival_matchups') && opArgs.length >= 8) {
                storedMatchupRows.add({
                  'shortId': opArgs[0],
                  'platform': opArgs[1],
                  'myCharacterId': opArgs[2],
                  'rivalCharacterId': opArgs[3],
                  'totalMatches': opArgs[4],
                  'wins': opArgs[5],
                  'losses': opArgs[6],
                  'winRate': opArgs[7],
                });
              }
            }
          }
          return List<Object?>.filled(ops.length, null);
        case 'query':
          final sql = (args['sql'] ?? '').toString().toLowerCase();
          final sqlArgs = args['arguments'] as List<Object?>?;
          if (sql.trim().startsWith('pragma user_version')) {
            return <Map<String, Object?>>[
              <String, Object?>{'user_version': 3},
            ];
          }
          if (sql.contains('from player_notes')) {
            final rows = storedNotes.values.toList()
              ..sort((a, b) => (b['updatedAt'] ?? '').toString().compareTo((a['updatedAt'] ?? '').toString()));
            if (sql.contains('where targetkey') && sqlArgs != null && sqlArgs.isNotEmpty) {
              final target = sqlArgs.first.toString();
              return rows.where((r) => r['targetKey'] == target).toList();
            }
            return rows;
          }
          if (sql.contains('from battle_records')) {
            if (sql.contains('count(*) as match_count')) {
              final counts = <String, int>{};
              for (final r in storedBattleRecords) {
                final ch = (r['playerCharacterId'] ?? 'ryu').toString();
                counts[ch] = (counts[ch] ?? 0) + 1;
              }
              return counts.entries
                  .map((e) => <String, Object?>{
                        'playerCharacterId': e.key,
                        'match_count': e.value,
                      })
                  .toList();
            }
            return List<Map<String, Object?>>.from(storedBattleRecords);
          }
          if (sql.contains('from official_rival_matchups')) {
            return List<Map<String, Object?>>.from(storedMatchupRows);
          }
          return <Map<String, Object?>>[];
        default:
          return null;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(sqfliteChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('M3-1: Sf6Characters, CharacterAvatar & Sf6Rank', () {
    test('Sf6Characters.getById resolves Chinese names and isolates sentinels/punctuation to unknown', () {
      expect(Sf6Characters.getById('阿俊').id, equals('arjun'));
      expect(Sf6Characters.getById('隆').id, equals('ryu'));
      expect(Sf6Characters.getById('沙加特').id, equals('sagat'));
      expect(Sf6Characters.getById('亚斯敏').id, equals('yasmine'));
      expect(Sf6Characters.getById('随机').id, equals('random'));

      for (final invalid in ['', '   ', '?', '---', '!@#', '0', 'cha', 'character', 'all', 'total', 'summary', 'unknown']) {
        expect(
          Sf6Characters.getById(invalid).id,
          equals('unknown'),
          reason: 'Input "$invalid" must resolve to unknown',
        );
      }
    });

    test('Sf6Characters.fromCapcomId maps roster accurately and sends sentinels/unknowns to unknown', () {
      expect(Sf6Characters.fromCapcomId(34).id, equals('arjun'));
      expect(Sf6Characters.fromCapcomId(35).id, equals('arjun'));
      expect(Sf6Characters.fromCapcomId(23).id, equals('sagat'));
      expect(Sf6Characters.fromCapcomId(25).id, equals('sagat'));
      expect(Sf6Characters.fromCapcomId(24).id, equals('bison'));
      expect(Sf6Characters.fromCapcomId(26).id, equals('bison'));
      expect(Sf6Characters.fromCapcomId(254).id, equals('random'));
      expect(Sf6Characters.fromCapcomId(255).id, equals('random'));

      for (final sentinel in [null, 0, '0', 'cha', 'character', 'all', 'total', 'summary', 'unknown', '', 999]) {
        expect(Sf6Characters.fromCapcomId(sentinel).id, equals('unknown'));
      }
      expect(Sf6Characters.all.length, equals(33));
      expect(Sf6Characters.all.any((c) => c.id == 'unknown'), isFalse);
    });

    testWidgets('CharacterAvatar renders safe fallback icons for random/unknown and Image.asset for official roster', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                CharacterAvatar(characterId: 'random', size: 40),
                CharacterAvatar(characterId: 'unknown', size: 40),
                CharacterAvatar(characterId: 'arjun', size: 40),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byIcon(Icons.help_outline_rounded), findsOneWidget);
      expect(find.byIcon(Icons.person_outline), findsOneWidget);

      final imageFinder = find.byType(Image);
      expect(imageFinder, findsOneWidget);
      final imageWidget = tester.widget<Image>(imageFinder);
      expect(imageWidget.image, isA<AssetImage>());
      expect((imageWidget.image as AssetImage).assetName, equals('assets/images/characters/arjun.png'));
      expect(tester.takeException(), isNull);
    });

    test('Sf6Rank accurately resolves Rookie (0..999), Iron 1-5 (1000..2999), and Bronze 1-5 (3000..4999)', () {
      expect(Sf6Rank.fromLpOrMr(0).nameEn, equals('Rookie'));
      expect(Sf6Rank.fromLpOrMr(999).nameEn, equals('Rookie'));
      expect(Sf6Rank.fromLpOrMr(999).star, equals(0));

      expect(Sf6Rank.fromLpOrMr(1000).nameEn, equals('Iron 1'));
      expect(Sf6Rank.fromLpOrMr(1400).nameEn, equals('Iron 2'));
      expect(Sf6Rank.fromLpOrMr(1800).nameEn, equals('Iron 3'));
      expect(Sf6Rank.fromLpOrMr(2200).nameEn, equals('Iron 4'));
      expect(Sf6Rank.fromLpOrMr(2600).nameEn, equals('Iron 5'));
      expect(Sf6Rank.fromLpOrMr(2999).nameEn, equals('Iron 5'));

      expect(Sf6Rank.fromLpOrMr(3000).nameEn, equals('Bronze 1'));
      expect(Sf6Rank.fromLpOrMr(3400).nameEn, equals('Bronze 2'));
      expect(Sf6Rank.fromLpOrMr(3800).nameEn, equals('Bronze 3'));
      expect(Sf6Rank.fromLpOrMr(4200).nameEn, equals('Bronze 4'));
      expect(Sf6Rank.fromLpOrMr(4600).nameEn, equals('Bronze 5'));
      expect(Sf6Rank.fromLpOrMr(4999).nameEn, equals('Bronze 5'));
    });
  });

  group('M3-2: Honest RadarStats & UI Formatting', () {
    test('RadarStats.empty, defaultStats, fromJson, and NextDataParser.parseRadarStats avoid fabricated values', () {
      const empty = RadarStats.empty();
      expect(empty.hasData, isFalse);
      expect(empty.isEmpty, isTrue);
      expect(empty.offense, equals(0.0));

      final def = RadarStats.defaultStats();
      expect(def.hasData, isFalse);
      expect(def.isEmpty, isTrue);

      final fromEmptyJson = RadarStats.fromJson({});
      expect(fromEmptyJson.hasData, isFalse);
      expect(fromEmptyJson.defense, equals(0.0));

      expect(NextDataParser.parseRadarStats({}).isEmpty, isTrue);
      expect(
        NextDataParser.parseRadarStats({
          'drive_impact': 0,
          'drive_parry': 0,
          'punish_counter': 0,
          'received_punish_counter': 0,
          'received_throw_count': 0,
          'received_stun': 0,
        }).isEmpty,
        isTrue,
      );
    });

    testWidgets('AnalyticsScreen renders both W and L recent form badges accurately', (tester) async {
      final auth = AuthService();
      await auth.addAccountFromLogin(
        capcomId: '111',
        displayName: 'TestPlayer',
        cookieSession: 'session=ok',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '111',
            fighterId: 'TestPlayer',
            currentLp: 20000,
            mainCharId: 'ryu',
          ),
        ],
      );

      storedBattleRecords.addAll([
        BattleRecord(
          id: 'r1',
          shortId: '111',
          platform: 'steam',
          playedAt: DateTime(2026, 5, 1, 12, 0),
          battleType: BattleType.ranked,
          playerCharacterId: 'ryu',
          playerScore: 2,
          opponentFighterId: 'OppA',
          opponentShortId: '222',
          opponentPlatform: 'steam',
          opponentCharacterId: 'ken',
          opponentScore: 0,
          isWin: true,
          replayCode: 'RP1',
        ).toMap(),
        BattleRecord(
          id: 'r2',
          shortId: '111',
          platform: 'steam',
          playedAt: DateTime(2026, 5, 1, 12, 5),
          battleType: BattleType.ranked,
          playerCharacterId: 'ryu',
          playerScore: 0,
          opponentFighterId: 'OppB',
          opponentShortId: '333',
          opponentPlatform: 'steam',
          opponentCharacterId: 'ken',
          opponentScore: 2,
          isWin: false,
          replayCode: 'RP2',
        ).toMap(),
      ]);

      final statsService = StatsService();
      await statsService.loadStats(shortId: '111', platform: 'steam');
      await statsService.selectBattleType(
        BattleType.ranked,
        shortId: '111',
        platform: 'steam',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
          home: AnalyticsScreen(
            authService: auth,
            statsService: statsService,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('W'), findsWidgets);
      expect(find.text('L'), findsWidgets);
    });

    testWidgets('ShareBattleCard displays 积分未记录 when playerCurrentMr is 0 and playerCurrentLp is null', (tester) async {
      final rec = BattleRecord(
        id: 'share_1',
        shortId: '111',
        platform: 'steam',
        playedAt: DateTime(2026, 5, 2, 10, 0),
        battleType: BattleType.casual,
        playerCharacterId: 'ryu',
        playerScore: 2,
        playerCurrentMr: 0,
        playerCurrentLp: null,
        opponentFighterId: 'Opp',
        opponentShortId: '222',
        opponentPlatform: 'steam',
        opponentCharacterId: 'sagat',
        opponentScore: 1,
        isWin: true,
        replayCode: 'SHARE123',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.esportsDark),
          home: Scaffold(body: ShareBattleCard(record: rec)),
        ),
      );
      await tester.pump();

      expect(find.text('积分未记录'), findsOneWidget);
      expect(find.text('0 MR'), findsNothing);
      expect(find.text('null LP'), findsNothing);
    });
  });

  group('M3-3: BackupService, UpdateService, NotesService & Cache Clearing', () {
    test('BackupService strips cookieSession on export, preserves existing cookies & follows on import, and counts skipped malformed items', () async {
      final storage = StorageService.instance;
      await storage.saveAccounts([
        CapcomAccount(
          id: 'acc_1',
          capcomId: '111',
          displayName: 'ExistingPlayer',
          cookieSession: 'secret_live_cookie=xyz',
          lastLoginAt: DateTime(2026, 5, 1),
          linkedPlatforms: [
            PlatformProfile(
              platformType: PlatformType.steam,
              shortId: '111',
              fighterId: 'ExistingPlayer',
              currentLp: 18000,
              mainCharId: 'ryu',
            ),
          ],
        ),
      ]);
      await storage.setActiveAccountId('acc_1');
      await storage.toggleFollowPlayer(
        FriendModel(
          shortId: '9001',
          fighterId: 'KeepFriend',
          platform: 'steam',
          isOnline: true,
          statusText: '在线',
          mainCharacterId: 'ken',
          lp: 15000,
          lastSeen: DateTime(2026, 5, 1),
        ),
        ownerShortId: '111',
      );

      final exportRes = await BackupService.instance.exportBackup(
        shortId: '111',
        invokeShare: false,
      );
      expect(exportRes.success, isTrue);
      final exportedContent = await File(exportRes.filePath).readAsString();
      expect(exportedContent.contains('secret_live_cookie'), isFalse);
      final exportedMap = jsonDecode(exportedContent) as Map<String, dynamic>;
      final exportedAccounts = exportedMap['accounts'] as List;
      expect(exportedAccounts.length, equals(1));
      expect((exportedAccounts.first as Map)['cookieSession'], equals(''));

      // Import backup containing a maliciously injected cookie, a new followed player, and malformed entries
      final importPayload = jsonEncode({
        'shortId': '111',
        'accounts': [
          CapcomAccount(
            id: 'acc_1',
            capcomId: '111',
            displayName: 'ExistingPlayer',
            cookieSession: 'injected_cookie',
            lastLoginAt: DateTime(2026, 5, 2),
            linkedPlatforms: [
              PlatformProfile(
                platformType: PlatformType.steam,
                shortId: '111',
                fighterId: 'ExistingPlayer',
                currentLp: 19000,
                mainCharId: 'ryu',
              ),
            ],
          ).toJson(),
          'not_an_account_map',
        ],
        'followedPlayers': [
          FriendModel(
            shortId: '9002',
            fighterId: 'RestoredFriend',
            platform: 'psn',
            isOnline: false,
            statusText: '离线',
            mainCharacterId: 'sagat',
            lp: 16000,
            lastSeen: DateTime(2026, 5, 2),
          ).toJson(),
        ],
        'records': [
          'malformed_record_string',
        ],
        'notes': [
          12345,
        ],
      });

      final importRes = await BackupService.instance.importBackupJson(importPayload);
      expect(importRes.success, isTrue);
      expect(importRes.skippedCount, equals(3));
      expect(importRes.message.contains('跳过 3 条'), isTrue);

      final accountsAfter = await storage.getAccounts();
      expect(accountsAfter.single.cookieSession, equals('secret_live_cookie=xyz'));

      final followedAfter = await storage.getFollowedPlayers(ownerShortId: '111');
      expect(followedAfter.map((f) => f.shortId), containsAll(['9001', '9002']));
    });

    test('UpdateService compares +build and -prerelease versions accurately and sanitizes checkForUpdates errorMessage', () async {
      final updater = UpdateService.instance;
      expect(updater.compareVersionStrings('v1.2.8+2800', 'v1.2.8'), equals(0));
      expect(updater.compareVersionStrings('v1.2.9', 'v1.2.9-beta.1'), greaterThan(0));
      expect(updater.compareVersionStrings('v1.2.9-beta.1', 'v1.2.8+2800'), greaterThan(0));

      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = _FailingHttpOverrides(
        'Cookie: session=abc123token; SocketException: network unreachable',
      );
      try {
        final release = await updater.checkForUpdates(isManual: true);
        expect(release, isNull);
        expect(updater.errorMessage, isNotEmpty);
        expect(updater.errorMessage.contains('abc123token'), isFalse);
      } finally {
        HttpOverrides.global = prevOverrides;
      }
    });

    test('NotesService one-time seeding keeps deleted notes deleted across reloads and matches targets cleanly', () async {
      final notesService = NotesService();
      await notesService.loadNotes();
      final initialCount = notesService.notes.length;
      expect(initialCount, greaterThan(0));

      // Delete all notes one by one; none should reappear on reload
      for (final n in List<PlayerNote>.from(notesService.notes)) {
        await notesService.deleteNote(n.id);
      }
      expect(notesService.notes, isEmpty);

      await notesService.loadNotes();
      expect(notesService.notes, isEmpty);

      final playerNote = PlayerNote(
        id: 'p_note_1',
        targetKey: '8888777766',
        isCharacterNote: false,
        title: 'Player Note',
        content: 'Likes throw tech',
        tags: const ['实战'],
        updatedAt: DateTime(2026, 5, 1),
      );
      final charNote = PlayerNote(
        id: 'c_note_1',
        targetKey: 'sagat',
        isCharacterNote: true,
        title: 'Sagat Note',
        content: 'Jump tiger shot carefully',
        tags: const ['对策'],
        updatedAt: DateTime(2026, 5, 2),
      );
      await notesService.addOrUpdateNote(playerNote);
      await notesService.addOrUpdateNote(charNote);

      final matched = notesService.getNotesMatching(
        shortId: '8888777766',
        fighterId: 'SomeFighter',
        characterId: 'sagat',
      );
      expect(matched.map((n) => n.id), containsAll(['p_note_1', 'c_note_1']));
    });

    test('clearCachedBattleData & clearCachedApiPrefs clear caches while preserving accounts and player_notes', () async {
      final storage = StorageService.instance;
      await storage.saveAccounts([
        CapcomAccount(
          id: 'acc_keep',
          capcomId: '111',
          displayName: 'KeepMe',
          cookieSession: 'session=keep',
          lastLoginAt: DateTime(2026, 5, 1),
          linkedPlatforms: const [],
        ),
      ]);
      await storage.saveRadarStatsJson('111', {'offense': 80});
      await storage.savePlayTimeJson('111', {'totalSeconds': 100});

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('sf6_friends_111', '[]');

      final note = PlayerNote(
        id: 'keep_note',
        targetKey: 'ryu',
        isCharacterNote: true,
        title: 'Keep Note',
        content: 'Preserved across cache clear',
        tags: const [],
        updatedAt: DateTime(2026, 5, 1),
      );
      await DatabaseHelper.instance.saveNote(note);
      await DatabaseHelper.instance.batchInsertBattleRecords([
        BattleRecord(
          id: 'b_del_1',
          shortId: '111',
          platform: 'steam',
          playedAt: DateTime(2026, 5, 1),
          battleType: BattleType.ranked,
          playerCharacterId: 'ryu',
          playerScore: 2,
          opponentFighterId: 'Opp',
          opponentShortId: '222',
          opponentPlatform: 'steam',
          opponentCharacterId: 'ken',
          opponentScore: 0,
          isWin: true,
          replayCode: 'BDEL1',
        ),
      ]);

      final dbClear = await DatabaseHelper.instance.clearCachedBattleData();
      final prefsCleared = await storage.clearCachedApiPrefs();

      expect(dbClear.battleRecords, equals(1));
      expect(prefsCleared, greaterThanOrEqualTo(3));
      expect(deletedTables, containsAll(['battle_records', 'official_rival_matchups']));
      expect(deletedTables, isNot(contains('player_notes')));
      expect((await DatabaseHelper.instance.getAllNotes()).map((n) => n.id), contains('keep_note'));
      expect((await storage.getAccounts()).map((a) => a.id), contains('acc_keep'));
    });

    testWidgets('BattleLogScreen MatchupNotesSheet supports opening, adding, and deleting notes', (tester) async {
      final auth = AuthService();
      final battleLog = BattleLogService();
      final notesService = NotesService();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
          home: BattleLogScreen(
            authService: auth,
            battleLogService: battleLog,
            notesService: notesService,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byTooltip('对战笔记管理'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('对战笔记管理'), findsOneWidget);
      expect(find.text('新建'), findsOneWidget);

      await tester.tap(find.text('新建'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('添加对策心得笔记'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, '笔记标题'), '测试新笔记');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(notesService.notes.any((n) => n.title == '测试新笔记'), isTrue);
      expect(find.text('测试新笔记'), findsOneWidget);

      await tester.tap(find.byTooltip('删除笔记').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();

      expect(notesService.notes.any((n) => n.title == '测试新笔记'), isFalse);
    });

    testWidgets('HomeScreen reloads HomeCardConfig when cardConfigVersion increments', (tester) async {
      final auth = AuthService();
      await auth.addAccountFromLogin(
        capcomId: '111',
        displayName: 'HomeUser',
        cookieSession: 's=home',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '111',
            fighterId: 'HomeUser',
            currentLp: 20000,
            mainCharId: 'ryu',
          ),
        ],
      );
      final battleLog = BattleLogService();
      await battleLog.loadRecords(
        shortId: '111',
        platform: 'steam',
        fighterId: 'HomeUser',
        lp: 20000,
        mainCharId: 'ryu',
      );
      final storage = StorageService.instance;

      await storage.saveHomeCardConfigs([
        const HomeCardConfig(key: HomeCardConfig.keyHero, isVisible: true),
        const HomeCardConfig(key: HomeCardConfig.keyRadar, isVisible: true),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
          home: HomeScreen(
            authService: auth,
            battleLogService: battleLog,
            cardConfigVersion: 0,
            onNavigateToBattleLog: () {},
            onNavigateToAnalytics: () {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('战斗五维能力评估'), findsOneWidget);

      await storage.saveHomeCardConfigs([
        const HomeCardConfig(key: HomeCardConfig.keyHero, isVisible: true),
        const HomeCardConfig(key: HomeCardConfig.keyRadar, isVisible: false),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
          home: HomeScreen(
            authService: auth,
            battleLogService: battleLog,
            cardConfigVersion: 1,
            onNavigateToBattleLog: () {},
            onNavigateToAnalytics: () {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('战斗五维能力评估'), findsNothing);
    });

    testWidgets('SocialScreen, ClubDetailScreen, and PlayerProfileScreen guard post-await ownerSid & wire notesService', (tester) async {
      final storage = StorageService.instance;
      final auth = AuthService();
      await auth.addAccountFromLogin(
        capcomId: '111',
        displayName: 'UserA',
        cookieSession: 's=a',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '111',
            fighterId: 'UserA',
            currentLp: 15000,
            mainCharId: 'ryu',
          ),
        ],
      );
      await auth.addAccountFromLogin(
        capcomId: '222',
        displayName: 'UserB',
        cookieSession: 's=b',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '222',
            fighterId: 'UserB',
            currentLp: 16000,
            mainCharId: 'ken',
          ),
        ],
      );
      await auth.switchAccount(auth.accounts.first.id);

      await storage.toggleFollowPlayer(
        FriendModel(
          shortId: '5001',
          fighterId: 'TargetFriend',
          platform: 'steam',
          isOnline: true,
          statusText: '在线',
          mainCharacterId: 'sagat',
          lp: 17000,
          lastSeen: DateTime(2026, 5, 1),
        ),
        ownerShortId: '111',
      );

      final notesService = NotesService();
      await notesService.addOrUpdateNote(
        PlayerNote(
          id: 'prof_note_1',
          targetKey: '5001',
          isCharacterNote: false,
          title: '5001 专项笔记',
          content: '小心下段确反',
          tags: const ['实战'],
          updatedAt: DateTime(2026, 5, 1),
        ),
      );

      final socialService = SocialService();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
          home: SocialScreen(
            socialService: socialService,
            authService: auth,
            notesService: notesService,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('TargetFriend'), findsOneWidget);

      // Switch to UserB and verify stale UserA follows are cleared cleanly
      await auth.switchAccount(auth.accounts[1].id);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('TargetFriend'), findsNothing);

      // ClubDetailScreen empty ownerSid guard
      await auth.logoutAccount(auth.accounts[1].id);
      await auth.logoutAccount(auth.accounts[0].id);
      final club = ClubModel(
        clubId: 'c1',
        clubName: 'TestClub',
        tag: 'TC',
        memberCount: 1,
        members: [
          ClubMember(
            shortId: '5001',
            fighterId: 'TargetFriend',
            mainCharacterId: 'sagat',
            lp: 17000,
            platform: 'steam',
            role: '成员',
            isOnline: true,
            statusText: '在线',
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
          home: ClubDetailScreen(
            club: club,
            authService: auth,
            notesService: notesService,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('TargetFriend'), findsOneWidget);

      // PlayerProfileScreen renders matching notes via widget.notesService
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = _FailingHttpOverrides('offline test');
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
            home: PlayerProfileScreen(
              shortId: '5001',
              fighterId: 'TargetFriend',
              mainCharacterId: 'sagat',
              lp: 17000,
              platform: 'steam',
              authService: auth,
              notesService: notesService,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('玩家与角色对策笔记 (1)'), findsOneWidget);
        expect(find.text('5001 专项笔记'), findsOneWidget);
      } finally {
        HttpOverrides.global = prevOverrides;
      }
    });
  });

  group('M3 Iteration 2 Regression Tests (Fixes 1-8)', () {
    double relativeLuminance(Color c) {
      double channel(double v) =>
          v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
      final r = channel(c.r);
      final g = channel(c.g);
      final b = channel(c.b);
      return 0.2126 * r + 0.7152 * g + 0.0722 * b;
    }

    double contrastRatio(Color a, Color b) {
      final l1 = relativeLuminance(a);
      final l2 = relativeLuminance(b);
      final lighter = math.max(l1, l2);
      final darker = math.min(l1, l2);
      return (lighter + 0.05) / (darker + 0.05);
    }

    testWidgets('Fix 1: ShareBattleCard and ShareBattleDialog fit 320px and 800px with long opponentFighterId', (tester) async {
      final rec = BattleRecord(
        id: 'share_long_1',
        shortId: '111',
        platform: 'steam',
        playedAt: DateTime(2026, 5, 2, 10, 0),
        battleType: BattleType.ranked,
        playerCharacterId: 'ryu',
        playerScore: 2,
        playerCurrentMr: 0,
        playerCurrentLp: null,
        opponentFighterId: 'SUPER_LONG_OPPONENT_FIGHTER_NAME_1234567890',
        opponentShortId: '2223334445',
        opponentPlatform: 'playstation',
        opponentCharacterId: 'cviper',
        opponentScore: 1,
        isWin: true,
        replayCode: 'SHARE_LONG_REPLAY_1234567890',
      );

      for (final size in [const Size(320, 700), const Size(800, 600)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(AppThemeMode.esportsDark),
            home: Scaffold(body: Center(child: ShareBattleCard(record: rec))),
          ),
        );
        await tester.pump();
        expect(find.text('积分未记录'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
            home: Scaffold(body: ShareBattleDialog(record: rec)),
          ),
        );
        await tester.pump();
        expect(find.text('分享海报图片'), findsOneWidget);
        expect(find.text('复制文本'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Fix 2: HomeScreen renders hero rank-up progress without overflow at 412px and 320px', (tester) async {
      final auth = AuthService();
      await auth.addAccountFromLogin(
        capcomId: '111',
        displayName: 'HomeLongPlayerName_12345',
        cookieSession: 's=home',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '111',
            fighterId: 'HomeLongPlayerName_12345',
            currentLp: 12000,
            clubName: 'SUPER_LONG_CLUB_NAME_123456',
            mainCharId: 'unknown',
          ),
        ],
      );
      await StorageService.instance.saveClubName('SUPER_LONG_CLUB_NAME_123456', '111');
      final battleLog = BattleLogService();
      await battleLog.loadRecords(
        shortId: '111',
        platform: 'steam',
        fighterId: 'HomeLongPlayerName_12345',
        lp: 12000,
        mainCharId: 'unknown',
        clubName: 'SUPER_LONG_CLUB_NAME_123456',
      );

      for (final size in [const Size(412, 915), const Size(320, 700)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
            home: HomeScreen(
              authService: auth,
              battleLogService: battleLog,
              onNavigateToBattleLog: () {},
              onNavigateToAnalytics: () {},
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.textContaining('还差'), findsOneWidget);
        expect(find.textContaining('SUPER_LONG_CLUB_NAME_123456'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Fix 3: SettingsScreen, EditProfileDialog, AddAccountMenu, and HomeCardsManagementScreen throw zero ListTile assertions', (tester) async {
      final auth = AuthService();
      final battleLog = BattleLogService();
      final statsService = StatsService();
      final socialService = SocialService();

      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // Empty accounts in ClaudeWarm
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
          home: SettingsScreen(
            authService: auth,
            battleLogService: battleLog,
            statsService: statsService,
            socialService: socialService,
            settings: const AppSettings(themeMode: AppThemeMode.claudeWarm),
            onUpdateSettings: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Populated account with unknown mainCharId in EsportsDark
      await auth.addAccountFromLogin(
        capcomId: '1112223334',
        displayName: 'SettingsPlayer',
        cookieSession: 's=set',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '1112223334',
            fighterId: 'SettingsPlayer',
            currentLp: 14000,
            mainCharId: 'unknown',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.esportsDark),
          home: SettingsScreen(
            authService: auth,
            battleLogService: battleLog,
            statsService: statsService,
            socialService: socialService,
            settings: const AppSettings(themeMode: AppThemeMode.esportsDark),
            onUpdateSettings: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Open _showAddAccountMenu
      await tester.tap(find.text('添加账号'));
      await tester.pumpAndSettle();
      expect(find.text('添加玩家账号'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Open _SettingsEditProfileDialog
      await tester.tap(find.text('修改当前玩家资料 (昵称/积分/平台)'));
      await tester.pumpAndSettle();
      expect(find.text('修改玩家资料与主用角色'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Pump HomeCardsManagementScreen
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
          home: const HomeCardsManagementScreen(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('首页卡片管理'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('Fix 4: AppLogger.sanitizeMessage redacts multi-cookie headers and colon/equals tokens without mangling normal logs', () {
      final multiCookie = AppLogger.sanitizeMessage(
        'Cookie: sid=AAA111; buckler_auth=BBB222; cf_clearance=CCC333',
      );
      expect(multiCookie, isNot(contains('AAA111')));
      expect(multiCookie, isNot(contains('BBB222')));
      expect(multiCookie, isNot(contains('CCC333')));

      final setCookie = AppLogger.sanitizeMessage(
        'Set-Cookie: session=SEC111; Path=/; HttpOnly',
      );
      expect(setCookie, isNot(contains('SEC111')));

      final authHeader = AppLogger.sanitizeMessage(
        'Authorization: Bearer TOKEN_ABC_123',
      );
      expect(authHeader, isNot(contains('TOKEN_ABC_123')));

      final colonToken = AppLogger.sanitizeMessage(
        'Error: token: SECRET_COLON_VALUE_999',
      );
      expect(colonToken, isNot(contains('SECRET_COLON_VALUE_999')));

      final mixedSecrets = AppLogger.sanitizeMessage(
        'session: S1; secret: S2; password: P3; access_token=T4; csrf_token: C5',
      );
      for (final secret in ['S1', 'S2', 'P3', 'T4', 'C5']) {
        expect(mixedSecrets, isNot(contains(secret)));
      }

      final urlWithToken = AppLogger.sanitizeMessage(
        'https://example.com/session/123?page=1&token=xyz',
      );
      expect(urlWithToken, contains('https://example.com/session/123?page=1'));
      expect(urlWithToken, isNot(contains('xyz')));

      const normalLog = '已同步战绩: 10 场 (登录会话正常)';
      expect(AppLogger.sanitizeMessage(normalLog), equals(normalLog));
    });

    testWidgets('Fix 5: AnalyticsScreen W/L badges achieve >= 4.5:1 contrast in both themes and fit 320px width', (tester) async {
      final auth = AuthService();
      await auth.addAccountFromLogin(
        capcomId: '111',
        displayName: 'AnalyticsPlayer',
        cookieSession: 's=ana',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '111',
            fighterId: 'AnalyticsPlayer',
            currentLp: 20000,
            mainCharId: 'ryu',
          ),
        ],
      );

      for (int i = 0; i < 6; i++) {
        storedBattleRecords.add(
          BattleRecord(
            id: 'ana_$i',
            shortId: '111',
            platform: 'steam',
            playedAt: DateTime(2026, 5, 1, 12, i),
            battleType: BattleType.ranked,
            playerCharacterId: 'ryu',
            playerScore: i.isEven ? 2 : 0,
            opponentFighterId: 'Opp_$i',
            opponentShortId: '222$i',
            opponentPlatform: 'steam',
            opponentCharacterId: 'kimberly',
            opponentScore: i.isEven ? 0 : 2,
            isWin: i.isEven,
            replayCode: 'ANA$i',
          ).toMap(),
        );
      }

      final statsService = StatsService();
      await statsService.loadStats(shortId: '111', platform: 'steam');
      await statsService.selectBattleType(
        BattleType.ranked,
        shortId: '111',
        platform: 'steam',
      );

      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      for (final mode in [AppThemeMode.esportsDark, AppThemeMode.claudeWarm]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(mode),
            home: AnalyticsScreen(
              authService: auth,
              statsService: statsService,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        for (final label in ['W', 'L']) {
          final textFinder = find.text(label).first;
          final textWidget = tester.widget<Text>(textFinder);
          final containerFinder = find.ancestor(
            of: textFinder,
            matching: find.byType(Container),
          ).first;
          final containerWidget = tester.widget<Container>(containerFinder);
          final bgColor = (containerWidget.decoration! as BoxDecoration).color!;
          final fgColor = textWidget.style!.color!;
          expect(
            contrastRatio(fgColor, bgColor),
            greaterThanOrEqualTo(4.5),
            reason: 'Badge "$label" in $mode failed WCAG AA 4.5:1 contrast',
          );
        }
        expect(tester.takeException(), isNull);
      }
    });

    test('Fix 6: BackupService.importBackupJson counts malformed entries in accountCaches, settings, and homeCardConfigs', () async {
      final res1 = await BackupService.instance.importBackupJson(
        '{"accountCaches":{"100":{"followedPlayers":["bad"],"characterUsages":["bad"]}}}',
      );
      expect(res1.success, isTrue);
      expect(res1.skippedCount, equals(2));

      final res2 = await BackupService.instance.importBackupJson(
        jsonEncode({
          'settings': 'not_a_map',
          'homeCardConfigs': ['not_a_map', {'key': ''}],
          'accountCaches': {
            '': {'clubName': 'Ignored'},
            '200': {
              'radarStats': 'bad',
              'playTime': 123,
              'followedShortIds': ['', null, '9998887776'],
            },
          },
        }),
      );
      expect(res2.success, isTrue);
      expect(res2.skippedCount, equals(8));
    });

    testWidgets('Fix 7: BattleCardItem, BattleLogScreen, SocialScreen, and PlayerProfileScreen render at 320px without overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final auth = AuthService();
      await auth.addAccountFromLogin(
        capcomId: '111',
        displayName: 'NarrowTester',
        cookieSession: 's=narrow',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '111',
            fighterId: 'NarrowTester',
            currentLp: 18000,
            mainCharId: 'ryu',
          ),
        ],
      );
      final notesService = NotesService();
      await notesService.addOrUpdateNote(
        PlayerNote(
          id: 'narrow_note_1',
          targetKey: '9998887776',
          isCharacterNote: false,
          title: 'Very Long Note Title For 320px Width Testing',
          content: 'Block low pokes',
          tags: const ['实战'],
          updatedAt: DateTime(2026, 5, 1, 12, 0),
        ),
      );

      final rec = BattleRecord(
        id: 'narrow_b1',
        shortId: '111',
        platform: 'steam',
        playedAt: DateTime(2026, 5, 2, 15, 30),
        battleType: BattleType.customRoom,
        playerCharacterId: 'ryu',
        playerScore: 2,
        playerMrChange: 12,
        opponentFighterId: 'VERY_LONG_OPPONENT_FIGHTER_ID_123456',
        opponentShortId: '9998887776',
        opponentPlatform: 'playstation',
        opponentCharacterId: 'kimberly',
        opponentScore: 1,
        opponentMr: 1850,
        isWin: true,
        replayCode: 'NARROW_REPLAY_123456',
        rounds: [
          RoundDetail(roundNum: 1, isPlayerWin: true, finishType: RoundFinishType.ko),
        ],
      );

      // 1. BattleCardItem standalone & expanded at 320px
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  BattleCardItem(
                    record: rec,
                    authService: auth,
                    notesService: notesService,
                  ),
                  BattleCardItem(
                    record: rec,
                    isEmbedded: true,
                    authService: auth,
                    notesService: notesService,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('VERY_LONG_OPPONENT_FIGHTER_ID_123456').first);
      await tester.pump();
      expect(find.text('查看对方资料'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 2. BattleLogScreen + MatchupNotesSheet at 320px
      final battleLog = BattleLogService();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
          home: BattleLogScreen(
            authService: auth,
            battleLogService: battleLog,
            notesService: notesService,
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('对战笔记管理'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('新建'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 3. SocialScreen at 320px with long friend statusText and club card
      await StorageService.instance.toggleFollowPlayer(
        FriendModel(
          shortId: '9998887776',
          fighterId: 'LONG_SOCIAL_FRIEND_NAME_12345',
          platform: 'playstation',
          isOnline: true,
          statusText: '格斗中心大厅房间_BattleHub_Server_001_激战中',
          mainCharacterId: 'kimberly',
          lp: 25000,
          mr: 1750,
          lastSeen: DateTime(2026, 5, 2),
        ),
        ownerShortId: '111',
      );
      final socialService = SocialService();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
          home: SocialScreen(
            socialService: socialService,
            authService: auth,
            notesService: notesService,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('LONG_SOCIAL_FRIEND_NAME_12345'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 4. PlayerProfileScreen at 320px
      await StorageService.instance.savePlayTimeJson(
        '9998887776',
        {
          'total_seconds': 36000,
          'items': [
            {'name': '排位赛', 'seconds': 24000, 'color_hex': '#00E5FF'},
            {'name': '格斗中心', 'seconds': 12000, 'color_hex': '#FF2A85'},
          ],
        },
      );
      await StorageService.instance.saveCharacterUsagesJson('9998887776', [
        CharacterUsage(
          characterId: 'kimberly',
          matches: 50,
          wins: 28,
          winRate: 56.0,
          lp: 25000,
          mr: 1750,
        ).toJson(),
      ]);

      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = _FailingHttpOverrides('offline 320px test');
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
            home: PlayerProfileScreen(
              shortId: '9998887776',
              fighterId: 'LONG_PROFILE_FIGHTER_123456',
              mainCharacterId: 'kimberly',
              lp: 25000,
              mr: 1750,
              platform: 'playstation',
              clubName: 'SUPER_LONG_CLUB_NAME_123456',
              clubRole: '副会长',
              isOnline: true,
              statusText: '格斗中心大厅房间_BattleHub_Online_001',
              battleHubServer: 'Asia_Server_1234',
              authService: auth,
              notesService: notesService,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('LONG_PROFILE_FIGHTER_123456'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        HttpOverrides.global = prevOverrides;
      }
    });

    testWidgets('Fix 8: LoginWebViewScreen manual bind dialog validates Short ID, uses hintText 0, and disposes controllers cleanly', (tester) async {
      final auth = AuthService();
      bool? dialogResult;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.esportsDark),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  dialogResult = await LoginWebViewScreen.showManualInputDialog(ctx, auth);
                },
                child: const Text('OpenManualBind'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenManualBind'));
      await tester.pumpAndSettle();

      expect(find.text('手动绑定玩家资料'), findsOneWidget);
      final lpField = tester.widget<TextField>(
        find.widgetWithText(TextField, 'LP 积分'),
      );
      expect(lpField.decoration?.hintText, equals('0'));

      // Invalid Short ID should be rejected without adding account
      await tester.enterText(
        find.widgetWithText(TextField, 'Short ID 或个人主页网址'),
        'abc',
      );
      await tester.tap(find.text('确认绑定'));
      await tester.pumpAndSettle();
      expect(auth.accounts, isEmpty);
      expect(find.text('手动绑定玩家资料'), findsOneWidget);

      // Valid 10-digit Short ID should bind account and close dialog cleanly
      await tester.enterText(
        find.widgetWithText(TextField, 'Short ID 或个人主页网址'),
        '1234567890',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'LP 积分'),
        '15000',
      );
      await tester.tap(find.text('确认绑定'));
      await tester.pumpAndSettle();

      expect(dialogResult, isTrue);
      expect(auth.accounts.length, equals(1));
      expect(auth.accounts.single.activePlatform?.shortId, equals('1234567890'));
      expect(auth.accounts.single.activePlatform?.currentLp, equals(15000));
      expect(tester.takeException(), isNull);
    });
  });

  group('M3 Iteration 3 Regression Tests (320x700 Narrow-Width Overflows)', () {
    testWidgets('HomeScreen with characterUsages, battleLog, globalRank: 100 and _HomeEditProfileDialog fit 320x700 in both themes', (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final usages = [
        CharacterUsage(characterId: 'ryu', matches: 120, wins: 72, winRate: 60.0, lp: 26000, mr: 1920),
        CharacterUsage(characterId: 'cviper', matches: 45, wins: 25, winRate: 55.6, lp: 21000, mr: 0),
        CharacterUsage(characterId: 'arjun', matches: 30, wins: 18, winRate: 60.0, lp: 19500, mr: 0),
        CharacterUsage(characterId: 'sagat', matches: 20, wins: 12, winRate: 60.0, lp: 18000, mr: 0),
      ];

      final auth = AuthService();
      await auth.addAccountFromLogin(
        capcomId: '111',
        displayName: 'LadderHeroPlayer_12345',
        cookieSession: 's=ladder',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '111',
            fighterId: 'LadderHeroPlayer_12345',
            currentLp: 26000,
            currentMr: 1920,
            clubName: 'LONG_CLUB_HERO_2026',
            mainCharId: 'ryu',
            characterUsages: usages,
          ),
        ],
      );

      for (int i = 0; i < 6; i++) {
        storedBattleRecords.add(
          BattleRecord(
            id: 'home_b_$i',
            shortId: '111',
            platform: 'steam',
            playedAt: DateTime(2026, 5, 3, 18, i),
            battleType: BattleType.ranked,
            playerCharacterId: 'ryu',
            playerScore: i.isEven ? 2 : 1,
            playerLpChange: 0,
            playerMrChange: i.isEven ? 12 : -9,
            playerCurrentLp: 26000,
            playerCurrentMr: 1920,
            opponentFighterId: 'OppHome_$i',
            opponentShortId: '777$i',
            opponentPlatform: 'playstation',
            opponentCharacterId: 'kimberly',
            opponentScore: i.isEven ? 1 : 2,
            isWin: i.isEven,
            replayCode: 'HOMEREP$i',
          ).toMap(),
        );
      }

      final battleLog = _GlobalRankBattleLogService(globalRank: 100);
      await battleLog.loadRecords(
        shortId: '111',
        platform: 'steam',
        fighterId: 'LadderHeroPlayer_12345',
        lp: 26000,
        mr: 1920,
        mainCharId: 'ryu',
        clubName: 'LONG_CLUB_HERO_2026',
        characterUsages: usages,
      );

      for (final mode in [AppThemeMode.claudeWarm, AppThemeMode.esportsDark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(mode),
            home: HomeScreen(
              authService: auth,
              battleLogService: battleLog,
              onNavigateToBattleLog: () {},
              onNavigateToAnalytics: () {},
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('#100'), findsOneWidget);
        expect(find.text('各角色独立段位与积分榜'), findsOneWidget);
        expect(find.text('共 4 位已排位角色'), findsOneWidget);
        expect(find.text('总 6 场'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      // Open _HomeEditProfileDialog at 320x700
      await tester.tap(find.byTooltip('修改玩家资料'));
      await tester.pumpAndSettle();
      expect(find.text('修改玩家资料与主用角色'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('QuickSyncDialog and WinRateBar fit 320x700 without overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: WinRateBar(
                winRate: 62.5,
                wins: 125,
                total: 200,
                height: 10,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('62.5%'), findsOneWidget);
      expect(find.text('(125 W - 75 L)'), findsOneWidget);
      expect(find.text('总 200 场'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final auth = AuthService();
      final battleLog = BattleLogService();
      final stats = StatsService();
      final social = SocialService();

      for (final mode in [AppThemeMode.claudeWarm, AppThemeMode.esportsDark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(mode),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => QuickSyncDialog.show(
                    ctx,
                    authService: auth,
                    battleLogService: battleLog,
                    statsService: stats,
                    socialService: social,
                  ),
                  child: const Text('OpenSync'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('OpenSync'));
        await tester.pump();
        expect(find.text('一键官方数据同步'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pump();
        expect(find.text('需要重新登录'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('AnalyticsScreen data-source toggle and WinRateBar fit 320x700 in EsportsDark and ClaudeWarm', (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final auth = AuthService();
      await auth.addAccountFromLogin(
        capcomId: '111',
        displayName: 'Analytics320User',
        cookieSession: 's=ana320',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '111',
            fighterId: 'Analytics320User',
            currentLp: 24000,
            mainCharId: 'ryu',
          ),
        ],
      );

      for (int i = 0; i < 4; i++) {
        storedBattleRecords.add(
          BattleRecord(
            id: 'ana320_$i',
            shortId: '111',
            platform: 'steam',
            playedAt: DateTime(2026, 5, 3, 12, i),
            battleType: BattleType.ranked,
            playerCharacterId: 'ryu',
            playerScore: i.isEven ? 2 : 0,
            opponentFighterId: 'OppAna_$i',
            opponentShortId: '333$i',
            opponentPlatform: 'steam',
            opponentCharacterId: 'akuma',
            opponentScore: i.isEven ? 0 : 2,
            isWin: i.isEven,
            replayCode: 'ANA320_$i',
          ).toMap(),
        );
      }

      final statsService = StatsService();
      await statsService.loadStats(shortId: '111', platform: 'steam');

      for (final mode in [AppThemeMode.esportsDark, AppThemeMode.claudeWarm]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(mode),
            home: AnalyticsScreen(
              authService: auth,
              statsService: statsService,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('全部对局 (全生涯)'), findsOneWidget);
        expect(find.text('近100场对局'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('BattleCardItem(isEmbedded: false) with MR/LP change, BattleLogScreen, and PlayerProfileScreen fit 320x700', (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final auth = AuthService();
      await auth.addAccountFromLogin(
        capcomId: '111',
        displayName: 'Card320Tester',
        cookieSession: 's=card320',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '111',
            fighterId: 'Card320Tester',
            currentLp: 25000,
            currentMr: 1850,
            mainCharId: 'ryu',
          ),
        ],
      );
      final notesService = NotesService();

      final mrRec = BattleRecord(
        id: 'mr_change_1',
        shortId: '111',
        platform: 'steam',
        playedAt: DateTime(2026, 5, 3, 20, 15),
        battleType: BattleType.ranked,
        playerCharacterId: 'ryu',
        playerScore: 2,
        playerMrChange: 12,
        opponentFighterId: 'LONG_OPPONENT_FIGHTER_MR_12345',
        opponentShortId: '8887776661',
        opponentPlatform: 'playstation',
        opponentCharacterId: 'cviper',
        opponentScore: 1,
        opponentMr: 1890,
        isWin: true,
        replayCode: 'MRREP123456',
      );
      final lpRec = BattleRecord(
        id: 'lp_change_2',
        shortId: '111',
        platform: 'steam',
        playedAt: DateTime(2026, 5, 3, 19, 45),
        battleType: BattleType.ranked,
        playerCharacterId: 'ryu',
        playerScore: 1,
        playerLpChange: 120,
        opponentFighterId: 'LONG_OPPONENT_FIGHTER_LP_12345',
        opponentShortId: '8887776662',
        opponentPlatform: 'xbox',
        opponentCharacterId: 'arjun',
        opponentScore: 2,
        isWin: false,
        replayCode: 'LPREP123456',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  BattleCardItem(
                    record: mrRec,
                    isEmbedded: false,
                    authService: auth,
                    notesService: notesService,
                  ),
                  BattleCardItem(
                    record: lpRec,
                    isEmbedded: false,
                    authService: auth,
                    notesService: notesService,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('+12 MR'), findsOneWidget);
      expect(find.text('+120 LP'), findsOneWidget);
      expect(tester.takeException(), isNull);

      storedBattleRecords.addAll([mrRec.toMap(), lpRec.toMap()]);
      final battleLog = BattleLogService();
      await battleLog.loadRecords(shortId: '111', platform: 'steam');

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.getTheme(AppThemeMode.esportsDark),
          home: BattleLogScreen(
            authService: auth,
            battleLogService: battleLog,
            notesService: notesService,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('+12 MR'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = _FailingHttpOverrides('offline profile 320px');
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(AppThemeMode.claudeWarm),
            home: PlayerProfileScreen(
              shortId: '8887776661',
              fighterId: 'LONG_OPPONENT_FIGHTER_MR_12345',
              mainCharacterId: 'cviper',
              lp: 25000,
              mr: 1890,
              platform: 'playstation',
              authService: auth,
              notesService: notesService,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('LONG_OPPONENT_FIGHTER_MR_12345'), findsAtLeastNWidgets(1));
        expect(tester.takeException(), isNull);
      } finally {
        HttpOverrides.global = prevOverrides;
      }
    });

    testWidgets('ClubDetailScreen renders long ClubMember names, roles, and statuses at 320x700 without overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final auth = AuthService();
      await auth.addAccountFromLogin(
        capcomId: '111',
        displayName: 'ClubViewer',
        cookieSession: 's=club320',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '111',
            fighterId: 'ClubViewer',
            currentLp: 20000,
          ),
        ],
      );

      final club = ClubModel(
        clubId: 'club_320',
        clubName: 'SUPER_LONG_CLUB_CHAMPIONSHIP_2026',
        tag: 'SF6',
        memberCount: 2,
        leaderShortId: '9001',
        isMainClub: true,
        members: [
          ClubMember(
            shortId: '9001',
            fighterId: 'SUPER_LONG_CLUB_LEADER_NAME_123456',
            role: '创始人兼首席副会长',
            mainCharacterId: 'cviper',
            lp: 32000,
            mr: 2150,
            isOnline: true,
            statusText: '格斗中心大厅房间_BattleHub_Asia_Server_001_激战中',
            platform: 'steam',
          ),
          ClubMember(
            shortId: '9002',
            fighterId: 'RegularClubMember_123',
            role: '成员',
            mainCharacterId: 'arjun',
            lp: 16500,
            mr: 0,
            isOnline: false,
            statusText: '离线',
            platform: 'playstation',
          ),
        ],
      );

      await StorageService.instance.toggleFollowPlayer(
        FriendModel(
          shortId: '9001',
          fighterId: 'SUPER_LONG_CLUB_LEADER_NAME_123456',
          platform: 'steam',
          isOnline: true,
          statusText: '在线',
          mainCharacterId: 'cviper',
          lp: 32000,
          mr: 2150,
          lastSeen: DateTime(2026, 5, 3),
        ),
        ownerShortId: '111',
      );

      for (final mode in [AppThemeMode.claudeWarm, AppThemeMode.esportsDark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(mode),
            home: ClubDetailScreen(
              club: club,
              authService: auth,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('SUPER_LONG_CLUB_LEADER_NAME_123456'), findsOneWidget);
        expect(find.text('2150 MR'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('PlayerSearchScreen mode selector and result cards fit 320x700 in both themes without overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final auth = AuthService();
      await auth.addAccountFromLogin(
        capcomId: '111',
        displayName: 'Searcher320',
        cookieSession: 's=search320',
        platforms: [
          PlatformProfile(
            platformType: PlatformType.steam,
            shortId: '111',
            fighterId: 'Searcher320',
            currentLp: 18000,
          ),
        ],
      );

      await StorageService.instance.toggleFollowPlayer(
        FriendModel(
          shortId: '4455667788',
          fighterId: 'LONG_SEARCH_PLAYER_RESULT_123456',
          platform: 'playstation',
          mainCharacterId: 'sagat',
          lp: 28000,
          mr: 1950,
          isOnline: true,
          statusText: '排位赛匹配中',
          lastSeen: DateTime(2026, 5, 3),
        ),
        ownerShortId: '111',
      );

      final social = SocialService();
      social.setFriends([
        FriendModel(
          shortId: '4455667788',
          fighterId: 'LONG_SEARCH_PLAYER_RESULT_123456',
          platform: 'playstation',
          mainCharacterId: 'sagat',
          lp: 28000,
          mr: 1950,
          isOnline: true,
          statusText: '排位赛匹配中',
          lastSeen: DateTime(2026, 5, 3),
        ),
      ]);
      social.setClubsList([
        ClubModel(
          clubId: 'c_search',
          clubName: 'SUPER_LONG_SEARCH_CLUB_NAME_2026',
          tag: 'SRCH',
          memberCount: 1,
          members: [
            ClubMember(
              shortId: '5566778899',
              fighterId: 'LONG_CLUB_SEARCH_MEMBER_987654',
              role: '成员',
              platform: 'xbox',
              mainCharacterId: 'arjun',
              lp: 22000,
              mr: 1780,
              isOnline: false,
            ),
          ],
        ),
      ]);
      final notes = NotesService();

      for (final mode in [AppThemeMode.claudeWarm, AppThemeMode.esportsDark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.getTheme(mode),
            home: PlayerSearchScreen(
              socialService: social,
              authService: auth,
              notesService: notes,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('搜索模式: '), findsOneWidget);
        expect(find.text('Fighter ID 昵称'), findsOneWidget);
        expect(find.text('10 位 Short ID'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.enterText(find.byType(TextField), 'LONG_');
        await tester.pumpAndSettle();
        expect(find.text('LONG_SEARCH_PLAYER_RESULT_123456'), findsOneWidget);
        expect(find.text('LONG_CLUB_SEARCH_MEMBER_987654'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('10 位 Short ID'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  });
}

class _GlobalRankBattleLogService extends BattleLogService {
  final int globalRank;
  _GlobalRankBattleLogService({required this.globalRank});

  @override
  UserProfile? get userProfile {
    final base = super.userProfile;
    if (base == null) return null;
    return UserProfile(
      fighterId: base.fighterId,
      shortId: base.shortId,
      avatarUrl: base.avatarUrl,
      platform: base.platform,
      mainCharacterId: base.mainCharacterId,
      lp: base.lp,
      mr: base.mr,
      globalRank: globalRank,
      clubName: base.clubName,
      title: base.title,
      totalMatches: base.totalMatches,
      totalWins: base.totalWins,
      winRate: base.winRate,
      currentStreak: base.currentStreak,
      maxStreak: base.maxStreak,
      radarStats: base.radarStats,
      characterUsages: base.characterUsages,
      updatedAt: base.updatedAt,
    );
  }
}

class _FailingHttpOverrides extends HttpOverrides {
  final String message;
  _FailingHttpOverrides(this.message);

  @override
  HttpClient createHttpClient(SecurityContext? context) => _FailingHttpClient(message);
}

class _FailingHttpClient implements HttpClient {
  final String message;
  _FailingHttpClient(this.message);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => Future.error(SocketException(message));

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
