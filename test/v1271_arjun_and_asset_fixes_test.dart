import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sf6_tracker/core/constants/characters.dart';
import 'support/version_consistency_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ===========================================================================
  // 1. REQ-VER-001: Application Version and Build Metadata Specifications (v1.2.7.1 / 2701)
  // ===========================================================================
  group('REQ-VER-001: Application Version and Build Number Specifications (v1.2.7.1 / 2701 or newer)', () {
    test('AppLogger, pubspec.yaml, local.properties, and diagnostic summary match dynamically', () {
      expectDynamicVersionConsistency(minBuildNumber: 2701);
    });
  });

  // ===========================================================================
  // 2. REQ-ICO-001: Arjun & Full 32-Character Avatar Static Asset Specifications
  // ===========================================================================
  group('REQ-ICO-001: Arjun & Full Roster Avatar Static Asset Specifications', () {
    test('Arjun character avatar asset must exist in assets/images/characters/arjun.png', () {
      final avatarFile = File('assets/images/characters/arjun.png');
      expect(
        avatarFile.existsSync(),
        isTrue,
        reason: 'REQ-ICO-001: assets/images/characters/arjun.png must exist',
      );
    });

    test('Arjun character avatar asset size must be greater than 10KB and not empty', () {
      final avatarFile = File('assets/images/characters/arjun.png');
      expect(avatarFile.existsSync(), isTrue, reason: 'arjun.png must exist');
      final size = avatarFile.lengthSync();
      expect(
        size,
        greaterThan(10 * 1024),
        reason: 'REQ-ICO-001: arjun.png must be a valid PNG image (> 10KB), actual size: $size bytes',
      );
    });

    test('All 32 official non-random characters have valid PNG assets', () {
      final officialCharacters = Sf6Characters.all.where((c) => c.id != 'random').toList();
      expect(officialCharacters.length, equals(32));
      for (final char in officialCharacters) {
        final asset = File('assets/images/characters/${char.id}.png');
        expect(asset.existsSync(), isTrue, reason: 'Missing character asset for ${char.id}');
      }
    });
  });
}
