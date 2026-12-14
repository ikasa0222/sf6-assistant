import 'package:flutter_test/flutter_test.dart';
import 'package:sf6_tracker/core/constants/characters.dart';
import 'package:sf6_tracker/services/notes_service.dart';
import 'support/version_consistency_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ===========================================================================
  // 1. REQ-VER-001: Application Version and Build Number Specifications (v1.2.7.0 / 2700)
  // ===========================================================================
  group('REQ-VER-001: Version and Build Metadata (v1.2.7.0 / 2700 or newer)', () {
    test('AppLogger, pubspec.yaml, local.properties, and diagnostic summary match dynamically', () {
      expectDynamicVersionConsistency(minBuildNumber: 2700);
    });
  });

  // ===========================================================================
  // 2. REQ-ARJ-001: Arjun Global Constants and Metadata Registration
  // ===========================================================================
  group('REQ-ARJ-001: Arjun Global Constants and Metadata Registration', () {
    test('Sf6Characters.all total character count must be 33 (with random) or 32 (without random)', () {
      final nonRandomCount = Sf6Characters.all.where((c) => c.id != 'random').length;
      expect(
        nonRandomCount,
        equals(32),
        reason: 'REQ-ARJ-001: Roster must include 32 official fighters after Arjun onboarding',
      );
      expect(
        Sf6Characters.all.length,
        anyOf(equals(32), equals(33)),
        reason: 'REQ-ARJ-001: Sf6Characters.all total length must be 33 (with random) or 32',
      );
    });

    test('Sf6Characters.getById retrieves Arjun by id and chinese name with correct archetype', () {
      final byId = Sf6Characters.getById('arjun');
      expect(byId.id, equals('arjun'), reason: 'getById("arjun") must return arjun');
      expect(byId.nameZh, equals('阿俊'), reason: 'nameZh must be 阿俊');
      expect(
        byId.archetype.contains('灰血'),
        isTrue,
        reason: 'REQ-ARJ-001: Archetype must indicate grey-health suppression',
      );

      final byZh = Sf6Characters.getById('阿俊');
      expect(byZh.id, equals('arjun'), reason: 'getById("阿俊") must resolve to arjun');
    });

    test('Sf6Characters.fromCapcomId(35) resolves accurately to Arjun', () {
      final char35 = Sf6Characters.fromCapcomId(35);
      expect(
        char35.id,
        equals('arjun'),
        reason: 'REQ-ARJ-001: Capcom ID 35 must map to Arjun',
      );
      expect(
        char35.nameZh,
        equals('阿俊'),
        reason: 'REQ-ARJ-001: Capcom ID 35 must have nameZh 阿俊',
      );
    });
  });

  // ===========================================================================
  // 3. NotesService Default Strategy Notes (Excludes fictional note_arjun)
  // ===========================================================================
  group('NotesService Strategy Notes Integrity', () {
    test('NotesService.defaultStrategyNotes excludes fictional note_arjun and preserves real roster notes', () {
      final notes = NotesService.defaultStrategyNotes;
      expect(notes.any((n) => n.id == 'note_arjun' || n.targetKey.toLowerCase() == 'arjun'), isFalse);
      expect(notes.any((n) => n.targetKey.toLowerCase() == 'ryu'), isTrue);
    });
  });
}
