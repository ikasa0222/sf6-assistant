import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sf6_tracker/core/utils/app_logger.dart';
import 'package:sf6_tracker/models/app_settings.dart';
import 'package:sf6_tracker/ui/widgets/announcement_dialog.dart';
import 'support/version_consistency_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v1.2.7.4 REQ-VER-001: Version and Build Metadata Synchronization', () {
    test('AppLogger, pubspec.yaml, local.properties, and diagnostic summary match dynamically', () {
      expectDynamicVersionConsistency(minBuildNumber: 2704);
    });
  });

  group('v1.2.7.4 REQ-NAV-001: Bottom Navigation & Removal of Tools Tab', () {
    test('lib/app.dart strictly removes ToolsScreen import and Tools navigation item', () {
      final appFile = File('lib/app.dart');
      expect(appFile.existsSync(), isTrue);
      final content = appFile.readAsStringSync();

      // Verify tools screen is not imported or listed in nav
      expect(content.contains('tools_screen.dart'), isFalse, reason: 'Tools screen import must be removed');
      expect(content.contains("label: '工具'"), isFalse, reason: 'Tools tab must be removed from navigation');

      // Verify the 4 essential tabs are present
      expect(content.contains("label: '首页'"), isTrue);
      expect(content.contains("label: '战绩'"), isTrue);
      expect(content.contains("label: '设置'"), isTrue);
    });

    test('lib/ui/screens/settings/settings_screen.dart removes frame data and hitbox toggles', () {
      final settingsFile = File('lib/ui/screens/settings/settings_screen.dart');
      expect(settingsFile.existsSync(), isTrue);
      final content = settingsFile.readAsStringSync();

      expect(content.contains('官方全角色帧数表'), isFalse);
      expect(content.contains('碰撞框动图沙盒缓存'), isFalse);
    });
  });

  group('v1.2.7.4 REQ-THM-001: Strict Two Theme System', () {
    test('AppThemeMode strictly consists of exactly 2 fixed themes: 暖纸美学 & 电竞朋克', () {
      expect(AppThemeMode.values.length, equals(2));
      expect(AppThemeMode.claudeWarm.displayName, equals('暖纸美学'));
      expect(AppThemeMode.esportsDark.displayName, equals('电竞朋克'));
    });

    test('AppThemeMode.fromString resolves correctly', () {
      expect(AppThemeMode.fromString('claudeWarm'), equals(AppThemeMode.claudeWarm));
      expect(AppThemeMode.fromString('暖纸美学'), equals(AppThemeMode.claudeWarm));
      expect(AppThemeMode.fromString('esportsDark'), equals(AppThemeMode.esportsDark));
      expect(AppThemeMode.fromString('电竞朋克'), equals(AppThemeMode.esportsDark));
      expect(AppThemeMode.fromString('other'), equals(AppThemeMode.esportsDark));
    });
  });

  group('v1.2.7.4 REQ-ANN-001: Announcement Dialog Validation', () {
    testWidgets('AnnouncementDialog displays v1.2.7.4 and updated copy', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AnnouncementDialog(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text(AppLogger.currentAppVersion), findsOneWidget);
      expect(find.text('已完成多账号与多平台无感切换、防抖自动同步及平台级缓存隔离升级；修正 32 位角色映射与头像对应，强化本地数据诚实度与免卸载覆盖安装兼容。'), findsOneWidget);
      expect(find.text('我知道了'), findsOneWidget);
    });
  });
}
