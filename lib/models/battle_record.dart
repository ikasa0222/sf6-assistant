import 'dart:convert';

enum BattleType {
  ranked,
  casual,
  customRoom,
  battleHub;

  String get code {
    switch (this) {
      case BattleType.ranked:
        return 'ranked';
      case BattleType.casual:
        return 'casual';
      case BattleType.customRoom:
        return 'customRoom';
      case BattleType.battleHub:
        return 'battleHub';
    }
  }

  String get displayName {
    switch (this) {
      case BattleType.ranked:
        return '排位赛';
      case BattleType.casual:
        return '休闲赛';
      case BattleType.customRoom:
        return '比赛间对战';
      case BattleType.battleHub:
        return '格斗中心对战';
    }
  }

  static BattleType fromString(String type) {
    final lower = type.toLowerCase().replaceAll(RegExp(r'[\s_-]'), '');
    if (lower == 'ranked' || lower == 'rank' || lower == '1' || lower.contains('排位')) {
      return BattleType.ranked;
    }
    if (lower == 'casual' || lower == '2' || lower.contains('休闲')) {
      return BattleType.casual;
    }
    if (lower == 'customroom' || lower == 'room' || lower == 'custom' || lower == '4' || lower.contains('比赛间') || lower.contains('自定义')) {
      return BattleType.customRoom;
    }
    if (lower == 'battlehub' || lower == 'hub' || lower == '3' || lower.contains('格斗中心')) {
      return BattleType.battleHub;
    }
    return BattleType.ranked;
  }
}

enum RoundFinishType {
  ko,
  perfect,
  sa1,
  sa2,
  ca,
  timeOut,
  doubleKo;

  String get displayName {
    switch (this) {
      case RoundFinishType.ko:
        return 'K.O.';
      case RoundFinishType.perfect:
        return 'PERFECT';
      case RoundFinishType.sa1:
        return 'S.A.1';
      case RoundFinishType.sa2:
        return 'S.A.2';
      case RoundFinishType.ca:
        return 'C.A. (超必杀)';
      case RoundFinishType.timeOut:
        return 'TIME OUT';
      case RoundFinishType.doubleKo:
        return 'DOUBLE K.O.';
    }
  }

  static RoundFinishType fromString(String type) {
    switch (type.toUpperCase()) {
      case 'PERFECT':
      case 'P':
        return RoundFinishType.perfect;
      case 'SA1':
        return RoundFinishType.sa1;
      case 'SA2':
        return RoundFinishType.sa2;
      case 'CA':
      case 'SA3':
        return RoundFinishType.ca;
      case 'TIME':
      case 'TIMEOUT':
        return RoundFinishType.timeOut;
      case 'DOUBLEKO':
        return RoundFinishType.doubleKo;
      default:
        return RoundFinishType.ko;
    }
  }
}

class RoundDetail {
  final int roundNum;
  final bool isPlayerWin;
  final RoundFinishType finishType;
  final int durationSeconds;

  RoundDetail({
    required this.roundNum,
    required this.isPlayerWin,
    required this.finishType,
    this.durationSeconds = 0,
  });

  Map<String, dynamic> toJson() => {
    'roundNum': roundNum,
    'isPlayerWin': isPlayerWin ? 1 : 0,
    'finishType': finishType.name,
    'durationSeconds': durationSeconds,
  };

  factory RoundDetail.fromJson(Map<String, dynamic> json) => RoundDetail(
    roundNum: json['roundNum'] ?? 1,
    isPlayerWin: json['isPlayerWin'] == 1 || json['isPlayerWin'] == true,
    finishType: RoundFinishType.fromString(json['finishType'] ?? 'ko'),
    durationSeconds: json['durationSeconds'] ?? 0,
  );
}

class BattleRecord {
  final String id; // Replay ID or unique generated hash
  final String shortId; // User who owns this record
  final String platform;
  final DateTime playedAt;
  final BattleType battleType;
  final String playerCharacterId;
  final int playerScore;
  final int playerLpChange;
  final int playerMrChange;
  final int? playerCurrentLp;
  final int? playerCurrentMr;
  final String playerControlType; // 'M' or 'C'

  final String opponentFighterId;
  final String opponentShortId;
  final String opponentPlatform;
  final String opponentCharacterId;
  final int opponentScore;
  final int? opponentLp;
  final int? opponentMr;
  final String opponentRankTier;
  final String opponentControlType; // 'M' or 'C'

  final bool isWin;
  final String replayCode;
  final List<RoundDetail> rounds;

  BattleRecord({
    required this.id,
    required this.shortId,
    required this.platform,
    required this.playedAt,
    required this.battleType,
    required this.playerCharacterId,
    required this.playerScore,
    this.playerLpChange = 0,
    this.playerMrChange = 0,
    this.playerCurrentLp,
    this.playerCurrentMr,
    this.playerControlType = 'C',
    required this.opponentFighterId,
    required this.opponentShortId,
    required this.opponentPlatform,
    required this.opponentCharacterId,
    required this.opponentScore,
    this.opponentLp,
    this.opponentMr,
    this.opponentRankTier = 'master',
    this.opponentControlType = 'C',
    required this.isWin,
    this.replayCode = '',
    this.rounds = const [],
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'shortId': shortId,
    'platform': platform,
    'playedAt': playedAt.toIso8601String(),
    'battleType': battleType.name,
    'playerCharacterId': playerCharacterId,
    'playerScore': playerScore,
    'playerLpChange': playerLpChange,
    'playerMrChange': playerMrChange,
    'playerCurrentLp': playerCurrentLp,
    'playerCurrentMr': playerCurrentMr,
    'playerControlType': playerControlType,
    'opponentFighterId': opponentFighterId,
    'opponentShortId': opponentShortId,
    'opponentPlatform': opponentPlatform,
    'opponentCharacterId': opponentCharacterId,
    'opponentScore': opponentScore,
    'opponentLp': opponentLp,
    'opponentMr': opponentMr,
    'opponentRankTier': opponentRankTier,
    'opponentControlType': opponentControlType,
    'isWin': isWin ? 1 : 0,
    'replayCode': replayCode,
    'roundsJson': jsonEncode(rounds.map((r) => r.toJson()).toList()),
  };

  factory BattleRecord.fromMap(Map<String, dynamic> map, {List<RoundDetail>? rounds}) {
    final rawPlayerChar = map['playerCharacterId']?.toString().trim() ?? '';
    final rawOppChar = map['opponentCharacterId']?.toString().trim() ?? '';
    final pChar = rawPlayerChar.isNotEmpty ? rawPlayerChar : 'luke';
    final oChar = rawOppChar.isNotEmpty ? rawOppChar : 'ryu';

    List<RoundDetail> parsedRounds = rounds ?? [];
    if (rounds == null) {
      final rawRounds = map['roundsJson'];
      if (rawRounds is List) {
        parsedRounds = rawRounds
            .whereType<Map>()
            .map((e) => RoundDetail.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      } else if (rawRounds is String && rawRounds.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(rawRounds);
          if (decoded is List) {
            parsedRounds = decoded
                .whereType<Map>()
                .map((e) => RoundDetail.fromJson(Map<String, dynamic>.from(e)))
                .toList();
          }
        } catch (_) {
          parsedRounds = [];
        }
      }
    }

    return BattleRecord(
      id: map['id'] ?? '',
      shortId: map['shortId'] ?? '',
      platform: map['platform'] ?? 'steam',
      playedAt: DateTime.tryParse(map['playedAt'] ?? '') ?? DateTime.now(),
      battleType: BattleType.fromString(map['battleType'] ?? 'ranked'),
      playerCharacterId: pChar,
      playerScore: map['playerScore'] ?? 0,
      playerLpChange: map['playerLpChange'] ?? 0,
      playerMrChange: map['playerMrChange'] ?? 0,
      playerCurrentLp: map['playerCurrentLp'],
      playerCurrentMr: map['playerCurrentMr'],
      playerControlType: map['playerControlType'] ?? 'C',
      opponentFighterId: map['opponentFighterId'] ?? 'Player 2',
      opponentShortId: map['opponentShortId'] ?? '',
      opponentPlatform: map['opponentPlatform'] ?? 'steam',
      opponentCharacterId: oChar,
      opponentScore: map['opponentScore'] ?? 0,
      opponentLp: map['opponentLp'],
      opponentMr: map['opponentMr'],
      opponentRankTier: map['opponentRankTier'] ?? 'master',
      opponentControlType: map['opponentControlType'] ?? 'C',
      isWin: map['isWin'] == 1 || map['isWin'] == true,
      replayCode: map['replayCode'] ?? '',
      rounds: parsedRounds,
    );
  }
}
