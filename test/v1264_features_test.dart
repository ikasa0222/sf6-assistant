import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sf6_tracker/services/battle_log_service.dart';
import 'package:sf6_tracker/ui/widgets/ranked_score_chart_card.dart';
import 'support/version_consistency_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ===========================================================================
  // 1. REQ-VER-001: Application Version and Build Number Specifications (v1.2.6.4 / 2604)
  // ===========================================================================
  group('REQ-VER-001: Version and Build Metadata (v1.2.6.4 / 2604 or newer)', () {
    test('AppLogger, pubspec.yaml, local.properties, and diagnostic summary match dynamically', () {
      expectDynamicVersionConsistency(minBuildNumber: 2604);
    });
  });

  // ===========================================================================
  // 2. REQ-CHT-003 & REQ-CHT-004: Ranked Score Trend Chart Card Refinements
  // ===========================================================================
  group('REQ-CHT-003 & REQ-CHT-004: Ranked Score Trend Chart Card Refinements', () {
    testWidgets('REQ-CHT-003: RankedScoreChartCard header title must be pure Chinese "排位分数走势" without English/parentheses', (tester) async {
      final battleLogService = BattleLogService();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RankedScoreChartCard(battleLogService: battleLogService),
          ),
        ),
      );
      await tester.pump();

      // Must find Chinese-only title
      final titleFinder = find.text('排位分数走势');
      expect(
        titleFinder,
        findsOneWidget,
        reason: 'REQ-CHT-003: Title must strictly be pure Chinese "排位分数走势"',
      );

      // Must NOT find '(Ranked Trend)' or any English title
      final englishTitleFinder = find.textContaining('(Ranked Trend)');
      expect(
        englishTitleFinder,
        findsNothing,
        reason: 'REQ-CHT-003: Redundant English "(Ranked Trend)" must be removed',
      );
    });

    testWidgets('REQ-CHT-003: Horizon selector must use PopupMenuButton instead of horizontal chips', (tester) async {
      final battleLogService = BattleLogService();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RankedScoreChartCard(battleLogService: battleLogService),
          ),
        ),
      );
      await tester.pump();

      // Must find PopupMenuButton
      final popupFinder = find.byType(PopupMenuButton<int>);
      expect(
        popupFinder,
        findsOneWidget,
        reason: 'REQ-CHT-003: Horizon switch must use PopupMenuButton to avoid overflow on narrow screens',
      );
    });

    testWidgets('REQ-CHT-004: Empty state displays graceful placeholder with "暂无排位赛记录" when matches < 2', (tester) async {
      final battleLogService = BattleLogService();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RankedScoreChartCard(battleLogService: battleLogService),
          ),
        ),
      );
      await tester.pump();

      // Must display friendly placeholder text containing '暂无排位赛记录'
      final emptyTextFinder = find.textContaining('暂无排位赛记录');
      expect(
        emptyTextFinder,
        findsOneWidget,
        reason: 'REQ-CHT-004: When matches < 2, card must gracefully display "暂无排位赛记录" placeholder',
      );
    });

    test('REQ-CHT-003: Source code of RankedScoreChartCard applies dynamic rank colors on Y-axis titles', () {
      final chartSource = File('lib/ui/widgets/ranked_score_chart_card.dart').readAsStringSync();

      expect(
        chartSource.contains('fromLpOrMr') || chartSource.contains('rank.color'),
        isTrue,
        reason: 'REQ-CHT-003: Y-axis title text style must dynamically bind color via Sf6Rank.fromLpOrMr',
      );
    });
  });

  // ===========================================================================
  // 4. REQ-HOM-001: Home Cards Customization & Reorderable Management
  // ===========================================================================
  group('REQ-HOM-001: Home Cards Customization & Reorderable Management', () {
    test('HomeCardConfig model file must exist in lib/models/home_card_config.dart', () {
      final configFile = File('lib/models/home_card_config.dart');
      expect(
        configFile.existsSync(),
        isTrue,
        reason: 'REQ-HOM-001: lib/models/home_card_config.dart must exist for dashboard customization',
      );

      final content = configFile.readAsStringSync();
      expect(content.contains('class HomeCardConfig'), isTrue, reason: 'HomeCardConfig class must be declared');
      expect(content.contains('final String key;'), isTrue, reason: 'HomeCardConfig must contain key field');
      expect(content.contains('final bool isVisible;'), isTrue, reason: 'HomeCardConfig must contain isVisible field');
    });

    test('StorageService in lib/core/storage/secure_storage.dart must support getHomeCardConfigs and saveHomeCardConfigs', () {
      final storageFile = File('lib/core/storage/secure_storage.dart');
      expect(storageFile.existsSync(), isTrue);
      final content = storageFile.readAsStringSync();

      expect(
        content.contains('getHomeCardConfigs'),
        isTrue,
        reason: 'REQ-HOM-001: StorageService must implement getHomeCardConfigs()',
      );
      expect(
        content.contains('saveHomeCardConfigs'),
        isTrue,
        reason: 'REQ-HOM-001: StorageService must implement saveHomeCardConfigs()',
      );
    });

    test('HomeCardsManagementScreen must exist in lib/ui/screens/settings/home_cards_management_screen.dart', () {
      final screenFile = File('lib/ui/screens/settings/home_cards_management_screen.dart');
      expect(
        screenFile.existsSync(),
        isTrue,
        reason: 'REQ-HOM-001: lib/ui/screens/settings/home_cards_management_screen.dart must exist',
      );

      final content = screenFile.readAsStringSync();
      expect(
        content.contains('class HomeCardsManagementScreen'),
        isTrue,
        reason: 'HomeCardsManagementScreen class must be declared',
      );
      expect(
        content.contains('ReorderableListView'),
        isTrue,
        reason: 'REQ-HOM-001: HomeCardsManagementScreen must use ReorderableListView for drag-and-drop',
      );
      expect(
        content.contains('Switch'),
        isTrue,
        reason: 'REQ-HOM-001: HomeCardsManagementScreen must use Switch for toggling visibility',
      );
      expect(
        content.contains('hero') && content.contains('不可隐藏'),
        isTrue,
        reason: 'REQ-HOM-001: hero (玩家资料) card must be permanently locked and cannot be hidden',
      );
    });

    test('SettingsScreen must integrate navigation entrance to HomeCardsManagementScreen', () {
      final settingsFile = File('lib/ui/screens/settings/settings_screen.dart');
      expect(settingsFile.existsSync(), isTrue);
      final content = settingsFile.readAsStringSync();

      expect(
        content.contains('HomeCardsManagementScreen') || content.contains('首页卡片管理'),
        isTrue,
        reason: 'REQ-HOM-001: SettingsScreen must contain navigation tile to HomeCardsManagementScreen',
      );
    });

    test('HomeScreen must dynamically render cards based on HomeCardConfig order and visibility', () {
      final homeFile = File('lib/ui/screens/home/home_screen.dart');
      expect(homeFile.existsSync(), isTrue);
      final content = homeFile.readAsStringSync();

      expect(
        content.contains('HomeCardConfig') || content.contains('getHomeCardConfigs'),
        isTrue,
        reason: 'REQ-HOM-001: HomeScreen must load and respect HomeCardConfig ordering and visibility',
      );
    });
  });
}
