import 'package:flutter_test/flutter_test.dart';
import 'package:sf6_tracker/core/constants/characters.dart';
import 'package:sf6_tracker/models/battle_record.dart';
import 'support/version_consistency_helper.dart';

void main() {
  group('v1.2.7.2: Arjun Battle Log Capcom ID & Legacy Data Healing Tests', () {
    test('REQ-FIX-001: Capcom ID 34 must strictly map to Arjun (阿俊), not Sagat', () {
      final char34 = Sf6Characters.fromCapcomId(34);
      expect(char34.id, equals('arjun'), reason: 'Capcom ID 34 must resolve to arjun');
      expect(char34.nameZh, equals('阿俊'), reason: 'Capcom ID 34 nameZh must be 阿俊');
      expect(char34.nameEn, equals('Arjun'), reason: 'Capcom ID 34 nameEn must be Arjun');

      final char34Str = Sf6Characters.fromCapcomId('34');
      expect(char34Str.id, equals('arjun'), reason: 'Capcom ID "34" string must resolve to arjun');
    });

    test('REQ-FIX-001: Capcom ID 35 continues to map to Arjun', () {
      final char35 = Sf6Characters.fromCapcomId(35);
      expect(char35.id, equals('arjun'), reason: 'Capcom ID 35 must resolve to arjun');
      expect(char35.nameZh, equals('阿俊'));
    });

    test('REQ-FIX-002: BattleRecord.fromMap preserves sagat and arjun without destructive coercion, fixes BattleType 3/4 & roundsJson roundtrip', () {
      final sagatRecord = BattleRecord.fromMap({
        'id': 'test_replay_001',
        'shortId': '1234567890',
        'platform': 'steam',
        'playedAt': '2026-10-21T18:00:00.000',
        'battleType': '3',
        'playerCharacterId': 'sagat',
        'playerScore': 2,
        'opponentFighterId': 'OpponentPlayer',
        'opponentShortId': '9876543210',
        'opponentPlatform': 'psn',
        'opponentCharacterId': 'arjun',
        'opponentScore': 1,
        'isWin': 1,
      });

      expect(
        sagatRecord.playerCharacterId,
        equals('sagat'),
        reason: 'Sagat must remain sagat without destructive arjun coercion',
      );
      expect(
        sagatRecord.opponentCharacterId,
        equals('arjun'),
        reason: 'Arjun must remain arjun',
      );
      expect(
        sagatRecord.battleType,
        equals(BattleType.battleHub),
        reason: 'Capcom battleType 3 must resolve to battleHub',
      );

      final customRoom = BattleRecord(
        id: 'test_replay_002',
        shortId: '1234567890',
        platform: 'steam',
        playedAt: DateTime(2026, 10, 21, 18, 30),
        battleType: BattleType.fromString('4'),
        playerCharacterId: 'sagat',
        playerScore: 2,
        opponentFighterId: 'Opp2',
        opponentShortId: '9876543211',
        opponentPlatform: 'steam',
        opponentCharacterId: 'ryu',
        opponentScore: 0,
        isWin: true,
        rounds: [
          RoundDetail(roundNum: 1, isPlayerWin: true, finishType: RoundFinishType.perfect, durationSeconds: 28),
          RoundDetail(roundNum: 2, isPlayerWin: true, finishType: RoundFinishType.ca, durationSeconds: 35),
        ],
      );
      expect(customRoom.battleType, equals(BattleType.customRoom));

      final map = customRoom.toMap();
      final restored = BattleRecord.fromMap(map);
      expect(restored.rounds.length, equals(2));
      expect(restored.rounds[0].finishType, equals(RoundFinishType.perfect));
      expect(restored.rounds[0].durationSeconds, equals(28));
      expect(restored.rounds[1].finishType, equals(RoundFinishType.ca));

      // Legacy non-JSON roundsJson string must not throw
      final legacyInvalidRounds = BattleRecord.fromMap({
        ...map,
        'roundsJson': '[{roundNum: 1, isPlayerWin: 1, finishType: ko}]',
      });
      expect(legacyInvalidRounds.rounds, isEmpty);
    });

    test('REQ-FIX-003: Version and build metadata must be synchronized dynamically', () {
      expectDynamicVersionConsistency(minBuildNumber: 2702);
    });
  });
}
