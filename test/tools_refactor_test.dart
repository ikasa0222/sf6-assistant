import 'package:flutter_test/flutter_test.dart';
import 'package:sf6_tracker/services/notes_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NotesService Competitive Strategy Tests', () {
    test('Default strategy notes contain authentic match-up strategies and character-specific advice', () {
      final notes = NotesService.defaultStrategyNotes;
      expect(notes.length, greaterThanOrEqualTo(10));

      final akumaNotes = notes.where((n) => n.targetKey.toLowerCase() == 'akuma').toList();
      expect(akumaNotes.isNotEmpty, isTrue);
      expect(akumaNotes.any((n) => n.content.contains('9000') || n.content.contains('血量') || n.tags.contains('确反')), isTrue);

      final kenNotes = notes.where((n) => n.targetKey.toLowerCase() == 'ken').toList();
      expect(kenNotes.isNotEmpty, isTrue);
      expect(kenNotes.any((n) => n.content.contains('龙卷') || n.content.contains('迅雷') || n.content.contains('龙尾')), isTrue);

      final zangiefNotes = notes.where((n) => n.targetKey.toLowerCase() == 'zangief').toList();
      expect(zangiefNotes.isNotEmpty, isTrue);
      expect(zangiefNotes.any((n) => n.content.contains('SPD') || n.content.contains('头锤')), isTrue);
    });
  });
}
