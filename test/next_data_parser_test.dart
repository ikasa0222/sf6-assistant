import 'package:flutter_test/flutter_test.dart';
import 'package:sf6_tracker/core/network/next_data_parser.dart';
import 'package:sf6_tracker/core/constants/ranks.dart';
import 'package:sf6_tracker/models/play_time_model.dart';

void main() {
  group('NextDataParser Tests', () {
    test('extractNextData extracts JSON from script tag', () {
      const mockHtml = '''
      <!DOCTYPE html>
      <html>
        <head>
          <script id="__NEXT_DATA__" type="application/json">
            {"props":{"pageProps":{"fighter_id":"Daigo_TheBeast","league_point":38500,"master_rating":1885}}}
          </script>
        </head>
        <body><div>SF6 Buckler</div></body>
      </html>
      ''';

      final json = NextDataParser.extractNextData(mockHtml);
      expect(json, isNotNull);
      expect(json!['props']['pageProps']['fighter_id'], equals('Daigo_TheBeast'));
      expect(json['props']['pageProps']['master_rating'], equals(1885));
    });

    test('parseUserProfile converts Next.js pageProps correctly', () {
      final mockData = {
        'props': {
          'pageProps': {
            'fighter_id': 'Tokido_Flame',
            'short_id': '192837465',
            'title_name': 'Murderous Intent',
            'club_name': 'ROHTO',
            'league_point': 39200,
            'master_rating': 1890,
            'favorite_character_id': 'ken',
            'total_matches': 1200,
            'total_wins': 780,
          }
        }
      };

      final profile = NextDataParser.parseUserProfile(mockData, platform: 'steam');
      expect(profile, isNotNull);
      expect(profile!.fighterId, equals('Tokido_Flame'));
      expect(profile.mr, equals(1890));
      expect(profile.mainCharacterId, equals('ken'));
      expect(profile.winRate, closeTo(65.0, 0.1));
    });

    test('Sf6Rank correctly assigns Master and Legend tiers', () {
      final masterRank = Sf6Rank.fromLpOrMr(28000, mr: 1750);
      expect(masterRank.tier, equals(RankTier.master));

      final legendRank = Sf6Rank.fromLpOrMr(45000, mr: 2150, rankPosition: 42);
      expect(legendRank.tier, equals(RankTier.legend));

      final diamondRank = Sf6Rank.fromLpOrMr(22000);
      expect(diamondRank.tier, equals(RankTier.diamond));
    });

    test('parseBattleLog parses Capcom buckler replay list accurately', () {
      final mockBattleData = {
        'props': {
          'pageProps': {
            'replay_list': [
              {
                'replay_id': 'RPL_998877',
                'uploaded_at': 1788091493,
                'battle_type': 1,
                'winner_side': 1,
                'player1_info': {
                  'short_id': 2332899051,
                  'fighter_id': 'Nerv的绫波丽本人',
                  'character_id': 29,
                  'league_point': 11869,
                  'round_results': [8, 1, 0],
                },
                'player2_info': {
                  'short_id': 1092834711,
                  'fighter_id': 'Opponent_Ryu',
                  'character_id': 1,
                  'league_point': 12000,
                  'round_results': [0, 0, 1],
                },
              }
            ]
          }
        }
      };

      final records = NextDataParser.parseBattleLog(
        mockBattleData,
        userShortId: '2332899051',
        platform: 'nintendoSwitch2',
      );

      expect(records.length, equals(1));
      final rec = records.first;
      expect(rec.id, equals('RPL_998877'));
      expect(rec.isWin, isTrue);
      expect(rec.playerCharacterId, equals('elena'));
      expect(rec.opponentCharacterId, equals('ryu'));
      expect(rec.playerScore, equals(2));
      expect(rec.opponentScore, equals(1));
      expect(rec.opponentFighterId, equals('Opponent_Ryu'));
    });

    test('parseClub correctly parses /club/[clubid] page with members and online status', () {
      final mockClubData = {
        'props': {
          'pageProps': {
            'circle_base_info': {
              'circle_id': 'e6aec2ca7b6c446ba35e8f3f92df36d3',
              'name': 'Rooookies',
              'total_member_count': 87,
            },
            'circle_member_list': [
              {
                'fighter_banner_info': {
                  'personal_info': {
                    'short_id': '3272837153',
                    'fighter_id': 'ByTsuya',
                    'platform_name': 'CrossPlatform',
                  },
                  'favorite_character_id': 22,
                  'favorite_character_league_info': {
                    'league_point': 3215,
                    'master_rating': 0,
                  },
                  'online_status_info': {
                    'online_status': 11,
                    'online_status_data': {
                      'online_status_name': '排位赛',
                    }
                  }
                },
                'position': 3,
              },
              {
                'fighter_banner_info': {
                  'personal_info': {
                    'short_id': '3567337749',
                    'fighter_id': '积跬步至千里',
                    'platform_name': 'CrossPlatform',
                  },
                  'favorite_character_id': 1,
                  'favorite_character_league_info': {
                    'league_point': -1,
                    'master_rating': 0,
                  },
                  'online_status_info': {
                    'online_status': 8,
                    'online_status_data': {
                      'online_status_name': '练习',
                    }
                  }
                },
                'position': 3,
              },
              {
                'fighter_banner_info': {
                  'personal_info': {
                    'short_id': '2332899051',
                    'fighter_id': 'Nerv的绫波丽本人',
                    'platform_name': 'NintendoSwitch',
                  },
                  'favorite_character_id': 29,
                  'favorite_character_league_info': {
                    'league_point': 11869,
                    'master_rating': 0,
                  },
                  'online_status_info': {
                    'online_status': 1,
                    'online_status_data': {
                      'online_status_name': '离线状态',
                    }
                  }
                },
                'position': 3,
              }
            ]
          }
        },
        'query': {
          'clubid': 'e6aec2ca7b6c446ba35e8f3f92df36d3'
        }
      };

      final club = NextDataParser.parseClub(mockClubData);
      expect(club, isNotNull);
      expect(club!.clubId, equals('e6aec2ca7b6c446ba35e8f3f92df36d3'));
      expect(club.clubName, equals('Rooookies'));
      expect(club.members.length, equals(3));
      // ByTsuya is online and in ranked
      expect(club.members.first.isOnline, isTrue);
      expect(club.members.first.statusText, equals('排位赛中'));
      // 积跬步至千里 is online and in training
      expect(club.members[1].isOnline, isTrue);
      expect(club.members[1].statusText, equals('训练模式'));
      // Nerv的绫波丽本人 is offline
      expect(club.members[2].isOnline, isFalse);
      expect(club.members[2].statusText, equals('离线'));
    });

    test('parseClubsList correctly parses multi-club data from /club/list and /profile/[sid]/club', () {
      final mockMultiClubData = {
        'props': {
          'pageProps': {
            'main_circle_id': 'circle_rooo_01',
            'joined_circle_list': [
              {
                'main_circle_flg': true,
                'online_member_count': 6,
                'circle_base_info': {
                  'circle_id': 'circle_rooo_01',
                  'name': 'Rooookies',
                  'circle_tag': 'ROOO',
                  'total_member_count': 88,
                  'recently_point': 1250,
                  'circle_setting': {
                    'max_circle_member_number': 100,
                    'comment': 'Rooookies 新人交流切磋战队！',
                    'tag1': {'tag_name': '新手歓迎', 'tag_option_name': ''},
                    'tag2': {'tag_name': '格斗中心活跃', 'tag_option_name': ''},
                  },
                  'leader': {
                    'personal_info': {
                      'short_id': '11002233',
                      'fighter_id': 'RookieLeader',
                      'platform_name': 'Steam',
                    }
                  }
                }
              },
              {
                'main_circle_flg': false,
                'online_member_count': 14,
                'circle_base_info': {
                  'circle_id': 'circle_sfcn_02',
                  'name': 'StreetFightersCN',
                  'circle_tag': 'SFCN',
                  'total_member_count': 96,
                  'recently_point': 4800,
                  'circle_setting': {
                    'max_circle_member_number': 100,
                    'comment': '国内街霸老将切磋互助战队！',
                    'tag1': {'tag_name': '排位高手', 'tag_option_name': ''},
                  },
                  'leader': {
                    'personal_info': {
                      'short_id': '99887766',
                      'fighter_id': 'DaigoFan',
                      'platform_name': 'PlayStation5',
                    }
                  }
                }
              }
            ]
          }
        }
      };

      final clubs = NextDataParser.parseClubsList(mockMultiClubData);
      expect(clubs.length, equals(2));

      // Club 1 (Main Club)
      final club1 = clubs[0];
      expect(club1.clubId, equals('circle_rooo_01'));
      expect(club1.clubName, equals('Rooookies'));
      expect(club1.tag, equals('ROOO'));
      expect(club1.isMainClub, isTrue);
      expect(club1.memberCount, equals(88));
      expect(club1.maxMemberCount, equals(100));
      expect(club1.onlineMemberCount, equals(6));
      expect(club1.totalMonthlyPoints, equals(1250));
      expect(club1.notice, equals('Rooookies 新人交流切磋战队！'));
      expect(club1.leaderFighterId, equals('RookieLeader'));
      expect(club1.tags, contains('新手歓迎'));

      // Club 2 (Secondary Club)
      final club2 = clubs[1];
      expect(club2.clubId, equals('circle_sfcn_02'));
      expect(club2.clubName, equals('StreetFightersCN'));
      expect(club2.tag, equals('SFCN'));
      expect(club2.isMainClub, isFalse);
      expect(club2.memberCount, equals(96));
      expect(club2.maxMemberCount, equals(100));
      expect(club2.onlineMemberCount, equals(14));
      expect(club2.totalMonthlyPoints, equals(4800));
      expect(club2.notice, equals('国内街霸老将切磋互助战队！'));
      expect(club2.leaderFighterId, equals('DaigoFan'));
      expect(club2.tags, contains('排位高手'));
    });

    test('PlayTimeModel parses durations correctly', () {
      // 1. From seconds
      final pt = PlayTimeModel.fromJson({
        'play_time_ranked': 7200,
        'custom_room_play_time': 1800,
        'battle_hub_play_time': 3600,
        'casual_play_time': 900,
        'total_play_time': 13500,
      });
      expect(pt.hasData, isTrue);
      expect(pt.ranked, equals('2小时'));
      expect(pt.customRoom, equals('30分钟'));
      expect(pt.battleHub, equals('1小时'));
      expect(pt.casual, equals('15分钟'));
      expect(pt.total, equals('3小时45分'));
      expect(pt.isEstimated, isFalse);
    });

    test('NextDataParser.parsePlayTime extracts official Capcom Buckler playtime and stats', () {
      final officialBucklerData = {
        'props': {
          'pageProps': {
            'play': {
              'base_info': {
                'content_play_time_list': [
                  {'content_type': 1, 'content_type_name': '排位赛', 'play_time': 360000},
                  {'content_type': 5, 'content_type_name': '练习模式', 'play_time': 72000},
                  {'content_type': 4, 'content_type_name': '格斗中心', 'play_time': 36000},
                  {'content_type': 2, 'content_type_name': '休闲赛', 'play_time': 18000},
                ],
              },
              'battle_stats': {
                'rank_match_play_count': 1250,
                'casual_match_play_count': 120,
                'custom_room_match_play_count': 85,
                'battle_hub_match_play_count': 340,
                'total_all_character_play_point': 258000,
              },
            },
          },
        },
      };
      final pt = NextDataParser.parsePlayTime(officialBucklerData);
      expect(pt.hasData, isTrue);
      expect(pt.items.length, equals(4));
      expect(pt.items[0].name, equals('排位赛'));
      expect(pt.items[0].seconds, equals(360000));
      expect(pt.items[0].percentage, equals(74));
      expect(pt.topModes.length, equals(3));
      expect(pt.totalSeconds, equals(486000));
      expect(pt.rankedMatches, equals(1250));
      expect(pt.casualMatches, equals(120));
      expect(pt.customRoomMatches, equals(85));
      expect(pt.battleHubMatches, equals(340));
    });

    test('parseCharacterUsagesFromPlay skips all sentinel IDs and merges win_rates/characters', () {
      final mockPlayData = {
        'props': {
          'pageProps': {
            'play': {
              'character_league_infos': [
                {'character_id': '0', 'league_point': 99999, 'play_count': 500},
                {'character_id': 'cha', 'league_point': 88888, 'play_count': 400},
                {'character_id': 'character', 'league_point': 77777, 'play_count': 300},
                {'character_id': 'all', 'league_point': 66666, 'play_count': 200},
                {'character_id': 'total', 'league_point': 55555, 'play_count': 100},
                {'character_id': 'summary', 'league_point': 44444, 'play_count': 90},
                {'character_id': 253, 'league_point': 33333, 'play_count': 80},
                {'character_id': 254, 'league_point': 22222, 'play_count': 70},
                {'character_id': 255, 'league_point': 11111, 'play_count': 60},
                {'character_id': 'random', 'league_point': 10000, 'play_count': 50},
                {'character_id': 'rand', 'league_point': 9000, 'play_count': 40},
                {'character_id': 'unknown', 'league_point': 8000, 'play_count': 30},
                {'character_id': '', 'league_point': 7000, 'play_count': 20},
                {
                  'character_id': 1,
                  'league_info': {'league_point': 19500, 'master_rating': 0},
                },
              ],
              'character_win_rates': [
                {'character_id': 254, 'play_count': 99, 'win_count': 50},
                {'character_id': 'unknown', 'play_count': 88, 'win_count': 40},
                {'character_id': 1, 'play_count': 100, 'win_count': 60, 'win_rate': 60.0},
              ],
            },
          },
        },
      };

      final usages = NextDataParser.parseCharacterUsagesFromPlay(mockPlayData);
      expect(usages.length, equals(1));
      expect(usages.first.characterId, equals('ryu'));
      expect(usages.first.lp, equals(19500));
      expect(usages.first.matches, equals(100));
      expect(usages.first.wins, equals(60));
      expect(usages.first.winRate, equals(60.0));

      // Also supports 'characters' fallback key when character_win_rates is absent
      final fallbackData = {
        'props': {
          'pageProps': {
            'play': {
              'characters': [
                {'character_id': 254, 'play_count': 10, 'win_count': 5},
                {'character_id': 10, 'play_count': 25, 'win_count': 15},
              ],
            },
          },
        },
      };
      final fallbackUsages = NextDataParser.parseCharacterUsagesFromPlay(fallbackData);
      expect(fallbackUsages.length, equals(1));
      expect(fallbackUsages.first.characterId, equals('ken'));
      expect(fallbackUsages.first.matches, equals(25));
    });

    test('parseOfficialRivalMatchups maps 253/all to all and excludes sentinel rival/player IDs', () {
      final mockMatchups = {
        'props': {
          'pageProps': {
            'play': {
              'character_win_rates_by_rival_character': [
                {
                  'character_id': 253,
                  'rival_character_win_rates': [
                    {'rival_character_id': 254, 'battle_count': 10, 'win_count': 5},
                    {'rival_character_id': 255, 'battle_count': 10, 'win_count': 5},
                    {'rival_character_id': 'random', 'battle_count': 10, 'win_count': 5},
                    {'rival_character_id': '0', 'battle_count': 10, 'win_count': 5},
                    {'rival_character_id': 'cha', 'battle_count': 10, 'win_count': 5},
                    {'rival_character_id': 'unknown', 'battle_count': 10, 'win_count': 5},
                    {'rival_character_id': 10, 'battle_count': 20, 'win_count': 12},
                  ],
                },
                {
                  'character_id': 254,
                  'rival_character_win_rates': [
                    {'rival_character_id': 1, 'battle_count': 10, 'win_count': 5},
                  ],
                },
                {
                  'character_id': 'unknown',
                  'rival_character_win_rates': [
                    {'rival_character_id': 1, 'battle_count': 10, 'win_count': 5},
                  ],
                },
              ],
            },
          },
        },
      };

      final parsed = NextDataParser.parseOfficialRivalMatchups(mockMatchups);
      expect(parsed.keys.toList(), equals(['all']));
      expect(parsed['all']!.length, equals(1));
      expect(parsed['all']!.first.characterId, equals('ken'));
      expect(parsed['all']!.first.totalMatches, equals(20));
      expect(parsed['all']!.first.wins, equals(12));
    });

    test('resolveReplayDedupKey is index-independent and matches parseBattleLog fallback id', () {
      final itemNoReplayId = <String, dynamic>{
        'uploaded_at': 1700000123,
        'battle_type': 1,
        'winner_side': 1,
        'player1_info': {
          'short_id': '1111111111',
          'fighter_id': 'P1',
          'character_id': 1,
          'round_results': [1, 1],
        },
        'player2_info': {
          'short_id': '2222222222',
          'fighter_id': 'P2',
          'character_id': 10,
          'round_results': [0, 0],
        },
      };
      final itemWithReplayId = <String, dynamic>{
        'replay_id': 'RPL_ABC_99',
        'uploaded_at': 1700000200,
        'battle_type': 1,
        'winner_side': 1,
        'player1_info': {
          'short_id': '1111111111',
          'fighter_id': 'P1',
          'character_id': 1,
          'round_results': [1, 1],
        },
        'player2_info': {
          'short_id': '3333333333',
          'fighter_id': 'P3',
          'character_id': 2,
          'round_results': [0, 0],
        },
      };

      final keyAtZero = NextDataParser.resolveReplayDedupKey(itemNoReplayId);
      expect(keyAtZero, equals('match_1700000123000_1111111111_2222222222'));

      final recordsFirst = NextDataParser.parseBattleLog(
        {
          'props': {
            'pageProps': {
              'replay_list': [itemNoReplayId],
            },
          },
        },
        userShortId: '1111111111',
        platform: 'steam',
      );
      final recordsSecond = NextDataParser.parseBattleLog(
        {
          'props': {
            'pageProps': {
              'replay_list': [itemWithReplayId, itemNoReplayId],
            },
          },
        },
        userShortId: '1111111111',
        platform: 'steam',
      );

      expect(recordsFirst.single.id, equals(keyAtZero));
      expect(recordsSecond[0].id, equals('RPL_ABC_99'));
      expect(recordsSecond[1].id, equals(keyAtZero));
    });

    test('resolveReplayDedupKey is deterministic without timestamps across repeated calls and parseBattleLog', () async {
      final itemNoTime = <String, dynamic>{
        'battle_type': 1,
        'winner_side': 1,
        'player1_info': {
          'short_id': '1111111111',
          'fighter_id': 'P1',
          'character_id': 1,
          'round_results': [1, 1],
        },
        'player2_info': {
          'short_id': '2222222222',
          'fighter_id': 'P2',
          'character_id': 10,
          'round_results': [0, 1, 0],
        },
      };

      final keyFirst = NextDataParser.resolveReplayDedupKey(itemNoTime);
      await Future.delayed(const Duration(milliseconds: 15));
      final keySecond = NextDataParser.resolveReplayDedupKey(itemNoTime);

      expect(keyFirst, equals('match_0_1111111111_2222222222_1_10_2_1'));
      expect(keySecond, equals(keyFirst));

      final records = NextDataParser.parseBattleLog(
        {
          'props': {
            'pageProps': {
              'replay_list': [itemNoTime],
            },
          },
        },
        userShortId: '1111111111',
        platform: 'steam',
      );
      expect(records.single.id, equals(keyFirst));

      // Changing character or score yields a distinct deterministic key
      final itemDiffScore = <String, dynamic>{
        ...itemNoTime,
        'player2_info': {
          'short_id': '2222222222',
          'fighter_id': 'P2',
          'character_id': 10,
          'round_results': [0, 0],
        },
      };
      expect(
        NextDataParser.resolveReplayDedupKey(itemDiffScore),
        equals('match_0_1111111111_2222222222_1_10_2_0'),
      );
    });

    test('extractNextDataFromHtml, extractBattleStatsMap, toInt, and toDouble behave safely', () {
      const html = '<html><script id="__NEXT_DATA__" type="application/json">{"props":{"pageProps":{"play":{"battle_stats":{"drive_impact":0.5}}}}}</script></html>';
      final extracted = NextDataParser.extractNextDataFromHtml(html);
      expect(extracted, isNotNull);
      final stats = NextDataParser.extractBattleStatsMap(extracted!);
      expect(stats['drive_impact'], equals(0.5));
      expect(NextDataParser.toInt('42'), equals(42));
      expect(NextDataParser.toInt(null, 7), equals(7));
      expect(NextDataParser.toDouble('12.5'), equals(12.5));
      expect(NextDataParser.toDouble('bad', 1.5), equals(1.5));
    });
  });
}
