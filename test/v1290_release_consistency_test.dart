import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'package:sf6_tracker/core/storage/database_helper.dart';
import 'package:sf6_tracker/core/storage/secure_storage.dart';
import 'package:sf6_tracker/core/theme/app_theme.dart';
import 'package:sf6_tracker/core/utils/app_logger.dart';
import 'package:sf6_tracker/models/account_profile.dart';
import 'package:sf6_tracker/models/app_settings.dart';
import 'package:sf6_tracker/ui/widgets/announcement_dialog.dart';
import 'support/version_consistency_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  databaseFactory = databaseFactorySqflitePlugin;

  const sqfliteChannel = MethodChannel('com.tekartik.sqflite');
  const expectedAnnouncementText =
      '已完成多账号与多平台无感切换、防抖自动同步及平台级缓存隔离升级；修正 32 位角色映射与头像对应，强化本地数据诚实度与免卸载覆盖安装兼容。';

  group('v1.2.9 REQ-VER-001: Release Version and CRLF Consistency', () {
    test('AppLogger, pubspec.yaml, local.properties, and diagnostic summary match >= 2900', () {
      expectDynamicVersionConsistency(minBuildNumber: 2900);
      expect(AppLogger.currentAppVersion, equals('v1.2.9'));
      expect(AppLogger.currentBuildNumber, equals('2900'));
    });

    test('version_consistency_helper normalizes CRLF in android/local.properties', () {
      final helperSource = File('test/support/version_consistency_helper.dart').readAsStringSync();
      expect(helperSource, contains("replaceAll('\\r\\n', '\\n')"));
    });
  });

  group('v1.2.9 REQ-ANN-001: AnnouncementDialog 320x700 Layout in Both Themes', () {
    for (final mode in [AppThemeMode.claudeWarm, AppThemeMode.esportsDark]) {
      testWidgets('AnnouncementDialog renders cleanly at 320x700 in ${mode.name} without overflow', (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final capturedErrors = <FlutterErrorDetails>[];
        final previousOnError = FlutterError.onError;
        FlutterError.onError = (details) {
          capturedErrors.add(details);
          previousOnError?.call(details);
        };

        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.getTheme(mode),
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () => AnnouncementDialog.show(context),
                      child: const Text('打开公告'),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('打开公告'));
          await tester.pumpAndSettle();

          expect(capturedErrors, isEmpty, reason: 'Must have zero RenderFlex overflow at 320x700');
          expect(find.text('版本更新公告'), findsOneWidget);
          expect(find.text('v1.2.9'), findsOneWidget);
          expect(find.text(expectedAnnouncementText), findsOneWidget);
          expect(find.text('我知道了'), findsOneWidget);

          await tester.tap(find.text('我知道了'));
          await tester.pumpAndSettle();
          expect(find.byType(AnnouncementDialog), findsNothing);
        } finally {
          FlutterError.onError = previousOnError;
        }
      });
    }
  });

  group('v1.2.9 REQ-UPG-001: In-Place Upgrade DB v3 & Legacy Cache Compatibility', () {
    final List<String> executedSqls = [];
    final List<String> deletedTables = [];

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      executedSqls.clear();
      deletedTables.clear();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(sqfliteChannel, (MethodCall call) async {
        final args = call.arguments is Map
            ? Map<String, dynamic>.from(call.arguments as Map)
            : <String, dynamic>{};

        switch (call.method) {
          case 'getDatabasesPath':
            return '.';
          case 'openDatabase':
            return <String, Object?>{'id': 1, 'recovered': false};
          case 'execute':
            final sql = (args['sql'] ?? '').toString();
            executedSqls.add(sql);
            return null;
          case 'delete':
            deletedTables.add((args['table'] ?? '').toString());
            return 0;
          case 'query':
            final sql = (args['sql'] ?? '').toString().trim().toUpperCase();
            if (sql.startsWith('PRAGMA USER_VERSION')) {
              return <Map<String, Object?>>[
                <String, Object?>{'user_version': 1},
              ];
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
    });

    test('DatabaseHelper v3 upgrade from v1 is purely additive and non-destructive', () async {
      final db = await DatabaseHelper.instance.database;
      expect(db, isNotNull);

      final joined = executedSqls.join('\n').toUpperCase();
      expect(joined, contains('ALTER TABLE BATTLE_RECORDS ADD COLUMN PLAYERCONTROLTYPE'));
      expect(joined, contains('ALTER TABLE BATTLE_RECORDS ADD COLUMN OPPONENTCONTROLTYPE'));
      expect(joined, contains('CREATE TABLE IF NOT EXISTS OFFICIAL_RIVAL_MATCHUPS'));
      expect(joined, isNot(contains('DROP TABLE')));
      expect(joined, isNot(contains('DELETE FROM')));
      expect(joined, isNot(contains("SET PLAYERCHARACTERID = 'ARJUN'")));
      expect(joined, isNot(contains("SET OPPONENTCHARACTERID = 'ARJUN'")));
      expect(deletedTables, isEmpty);
    });

    test('StorageService reads legacy single-shortId caches as fallback and writes platform-scoped keys', () async {
      SharedPreferences.setMockInitialValues({
        'sf6_club_name_9988776655': 'LegacyClub',
        'sf6_friends_9988776655': jsonEncode([
          {'shortId': '1112223334', 'fighterId': 'OldFriend'}
        ]),
        'sf6_clubs_9988776655': jsonEncode([
          {'clubId': 'c1', 'name': 'LegacyClub'}
        ]),
        'sf6_radar_9988776655': jsonEncode({'offense': 82.0}),
        'sf6_usages_9988776655': jsonEncode([
          {'characterId': 'ryu', 'matches': 120}
        ]),
        'sf6_playtime_9988776655': jsonEncode({'totalSeconds': 3600}),
      });

      final storage = StorageService.instance;

      // 1. Legacy read-only fallback when platform-scoped key is absent
      expect(await storage.getClubName('9988776655', 'steam'), equals('LegacyClub'));
      expect((await storage.getFriendsJson('9988776655', platform: 'steam')).first['fighterId'], equals('OldFriend'));
      expect((await storage.getClubsJson('9988776655', platform: 'steam')).first['name'], equals('LegacyClub'));
      expect((await storage.getRadarStatsJson('9988776655', platform: 'steam'))?['offense'], equals(82.0));
      expect((await storage.getCharacterUsagesJson('9988776655', platform: 'steam')).first['characterId'], equals('ryu'));
      expect((await storage.getPlayTimeJson('9988776655', platform: 'steam'))?['totalSeconds'], equals(3600));

      // 2. Writing platform-scoped values isolates Steam from PS5 without erasing legacy fallback for PS5
      await storage.saveClubName('SteamClub', '9988776655', 'steam');
      await storage.saveSocialData(
        '9988776655',
        platform: 'steam',
        friends: [{'shortId': '555', 'fighterId': 'SteamFriend'}],
        clubs: [{'clubId': 'c2', 'name': 'SteamClub'}],
      );
      await storage.saveRadarStatsJson('9988776655', {'offense': 91.0}, platform: 'steam');
      await storage.saveCharacterUsagesJson('9988776655', [{'characterId': 'ken', 'matches': 42}], platform: 'steam');
      await storage.savePlayTimeJson('9988776655', {'totalSeconds': 7200}, platform: 'steam');

      expect(await storage.getClubName('9988776655', 'steam'), equals('SteamClub'));
      expect(await storage.getClubName('9988776655', 'ps5'), equals('LegacyClub'));
      expect((await storage.getFriendsJson('9988776655', platform: 'steam')).first['fighterId'], equals('SteamFriend'));
      expect((await storage.getFriendsJson('9988776655', platform: 'ps5')).first['fighterId'], equals('OldFriend'));
      expect((await storage.getRadarStatsJson('9988776655', platform: 'steam'))?['offense'], equals(91.0));
      expect((await storage.getRadarStatsJson('9988776655', platform: 'ps5'))?['offense'], equals(82.0));
    });

    test('PlatformProfile.fromJson backward-compatibly defaults missing cookieSession and falls back to account session', () {
      final legacyPlatJson = {
        'platformType': 'steam',
        'shortId': '1234567890',
        'fighterId': 'RyuMain',
        'mainCharId': 'ryu',
        'currentLp': 25000,
        'currentMr': 1650,
      };
      final plat = PlatformProfile.fromJson(legacyPlatJson);
      expect(plat.cookieSession, equals(''));
      expect(plat.currentLp, equals(25000));
      expect(plat.currentMr, equals(1650));

      final account = CapcomAccount(
        id: 'acc_legacy',
        capcomId: 'capcom_1',
        displayName: 'RyuMain',
        cookieSession: 'account_cookie=v128_token',
        activePlatformIndex: 0,
        linkedPlatforms: [plat],
        lastLoginAt: DateTime(2026, 12, 14),
      );
      expect(account.effectiveCookieSession, equals('account_cookie=v128_token'));

      final platWithCookie = plat.copyWith(cookieSession: 'plat_cookie=v129_token');
      final accountWithPlatCookie = account.copyWith(linkedPlatforms: [platWithCookie]);
      expect(accountWithPlatCookie.effectiveCookieSession, equals('plat_cookie=v129_token'));
    });
  });
}
