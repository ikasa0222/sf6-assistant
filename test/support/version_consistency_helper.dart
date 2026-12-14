import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sf6_tracker/core/utils/app_logger.dart';

void expectDynamicVersionConsistency({int minBuildNumber = 2603}) {
  final pubspecFile = File('pubspec.yaml');
  expect(pubspecFile.existsSync(), isTrue, reason: 'pubspec.yaml must exist');
  final pubspecContent = pubspecFile.readAsStringSync();
  final pubMatch = RegExp(
    r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+(?:\.[0-9]+)?)\+([0-9]+)\s*$',
    multiLine: true,
  ).firstMatch(pubspecContent);
  expect(pubMatch, isNotNull, reason: 'pubspec.yaml must declare SemVer+build');

  final pubVerName = pubMatch!.group(1)!;
  final pubBuildStr = pubMatch.group(2)!;
  final pubBuildNum = int.parse(pubBuildStr);

  expect(pubBuildNum, greaterThanOrEqualTo(minBuildNumber));
  expect(AppLogger.currentAppVersion, equals('v$pubVerName'));
  expect(AppLogger.currentBuildNumber, equals(pubBuildStr));

  final localPropsFile = File('android/local.properties');
  if (localPropsFile.existsSync()) {
    final props = localPropsFile.readAsStringSync().replaceAll('\r\n', '\n');
    final nameMatch =
        RegExp(r'^flutter\.versionName=(.+)$', multiLine: true).firstMatch(props);
    final codeMatch =
        RegExp(r'^flutter\.versionCode=(\d+)$', multiLine: true).firstMatch(props);
    if (nameMatch != null) {
      expect(nameMatch.group(1)!.trim(), equals(pubVerName));
    }
    if (codeMatch != null) {
      expect(codeMatch.group(1)!.trim(), equals(pubBuildStr));
    }
  }

  final report = AppLogger.instance.buildConciseDiagnosticSummary();
  expect(report, contains(AppLogger.currentAppVersion));
  expect(report, contains(AppLogger.currentBuildNumber));
}
