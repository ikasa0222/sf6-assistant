import 'package:sf6_tracker/core/theme/app_theme_colors.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:sf6_tracker/core/constants/characters.dart';
import 'package:sf6_tracker/core/constants/ranks.dart';
import 'package:sf6_tracker/core/network/next_data_parser.dart';
import 'package:sf6_tracker/core/storage/database_helper.dart';
import 'package:sf6_tracker/core/storage/secure_storage.dart';
import 'package:sf6_tracker/core/utils/app_logger.dart';
import 'package:sf6_tracker/models/battle_record.dart';
import 'package:sf6_tracker/models/account_profile.dart';
import 'package:sf6_tracker/models/friend_model.dart';
import 'package:sf6_tracker/models/player_note.dart';
import 'package:sf6_tracker/models/user_profile.dart';
import 'package:sf6_tracker/models/play_time_model.dart';
import 'package:sf6_tracker/services/auth_service.dart';
import 'package:sf6_tracker/services/notes_service.dart';
import 'package:sf6_tracker/ui/widgets/battle_card_item.dart';
import 'package:sf6_tracker/ui/widgets/character_avatar.dart';
import 'package:sf6_tracker/ui/widgets/rank_badge.dart';

class PlayerProfileScreen extends StatefulWidget {
  final String shortId;
  final String fighterId;
  final String mainCharacterId;
  final int lp;
  final int mr;
  final String platform;
  final bool isOnline;
  final String statusText;
  final String battleHubServer;
  final String clubName;
  final String clubRole;
  final AuthService? authService;
  final NotesService? notesService;

  const PlayerProfileScreen({
    super.key,
    required this.shortId,
    required this.fighterId,
    required this.mainCharacterId,
    required this.lp,
    this.mr = 0,
    required this.platform,
    this.isOnline = false,
    this.statusText = '离线',
    this.battleHubServer = '',
    this.clubName = '',
    this.clubRole = '',
    this.authService,
    this.notesService,
  });

  @override
  State<PlayerProfileScreen> createState() => _PlayerProfileScreenState();
}

class _PlayerProfileScreenState extends State<PlayerProfileScreen> {
  bool _isFollowed = false;
  bool _isLoadingHeadToHead = true;
  List<BattleRecord> _headToHeadRecords = [];

  // Public match history tab
  int _selectedTab = 0; // 0: 与我交手, 1: 近期全网对局
  bool _isLoadingPublicReplays = false;
  bool _publicReplaysLoaded = false;
  List<BattleRecord> _publicReplays = [];
  String _publicReplaysError = '';

  // Character Rankings
  List<CharacterUsage> _characterUsages = [];
  PlayTimeModel? _playTime;
  bool _isLoadingCharacterUsages = false;
  bool _characterUsagesLoaded = false;
  String _characterUsagesError = '';
  bool _showAllCharacterUsages = false;

  late final NotesService _notesService;
  bool _notesLoaded = false;

  @override
  void initState() {
    super.initState();
    _notesService = widget.notesService ?? NotesService();
    _checkFollowStatus();
    _loadHeadToHeadRecords();
    _fetchCharacterRankings();
    _loadMatchingNotes();
  }

  Future<void> _loadMatchingNotes() async {
    if (_notesLoaded) return;
    try {
      if (_notesService.notes.isEmpty) {
        await _notesService.loadNotes();
      }
      if (mounted) {
        setState(() => _notesLoaded = true);
      }
    } catch (e) {
      AppLogger.instance.warn('PlayerProfile', '加载玩家对策笔记失败: $e');
    }
  }

  Future<void> _checkFollowStatus() async {
    final ownerSid = (widget.authService?.activePlatform?.shortId ?? '').trim();
    if (widget.authService != null && ownerSid.isEmpty) {
      if (mounted) setState(() => _isFollowed = false);
      return;
    }
    final followed = await StorageService.instance.isFollowing(
      widget.shortId,
      widget.fighterId,
      ownerSid.isNotEmpty ? ownerSid : null,
    );
    final latestOwnerSid = (widget.authService?.activePlatform?.shortId ?? '').trim();
    if (!mounted || latestOwnerSid != ownerSid) return;
    setState(() => _isFollowed = followed);
  }

  Future<void> _toggleFollow() async {
    HapticFeedback.lightImpact();
    final ownerSid = (widget.authService?.activePlatform?.shortId ?? '').trim();
    if (widget.authService != null && ownerSid.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先绑定或选择有效账号后再关注玩家')),
        );
      }
      return;
    }
    final friend = FriendModel(
      shortId: widget.shortId,
      fighterId: widget.fighterId,
      platform: widget.platform,
      isOnline: widget.isOnline,
      statusText: widget.statusText,
      mainCharacterId: widget.mainCharacterId,
      lp: widget.lp,
      mr: widget.mr,
      lastSeen: DateTime.now(),
    );
    final nowFollowed = await StorageService.instance.toggleFollowPlayer(
      friend,
      ownerShortId: ownerSid.isNotEmpty ? ownerSid : null,
    );
    final latestOwnerSid = (widget.authService?.activePlatform?.shortId ?? '').trim();
    if (!mounted || latestOwnerSid != ownerSid) return;
    setState(() => _isFollowed = nowFollowed);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(nowFollowed ? '已添加特别关注，将置顶显示在好友列表中' : '已取消特别关注'),
        backgroundColor: nowFollowed ? context.themeColors.accentTertiary : context.themeColors.bgSecondary,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _loadHeadToHeadRecords() async {
    setState(() => _isLoadingHeadToHead = true);
    final myPlatform = widget.authService?.activePlatform?.platformType.code ?? widget.platform;
    final allRecords = await DatabaseHelper.instance.getBattleRecords(
      shortId: widget.authService?.activePlatform?.shortId ?? '',
      platform: myPlatform,
      limit: 500,
    );

    final filtered = allRecords.where((r) {
      final sId = r.opponentShortId.trim();
      final fId = r.opponentFighterId.trim().toLowerCase();
      return (sId.isNotEmpty && sId == widget.shortId.trim()) ||
          (widget.fighterId.isNotEmpty && fId == widget.fighterId.trim().toLowerCase());
    }).toList();

    if (mounted) {
      setState(() {
        _headToHeadRecords = filtered;
        _isLoadingHeadToHead = false;
      });
    }
  }

  Future<void> _fetchPublicReplays({bool force = false}) async {
    if (_isLoadingPublicReplays) return;
    if (_publicReplaysLoaded && !force) return;
    setState(() {
      _isLoadingPublicReplays = true;
      _publicReplaysError = '';
    });

    try {
      final String cookieHeader = widget.authService?.activeAccount?.effectiveCookieSession ?? '';

      final dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 8),
        headers: {
          if (cookieHeader.isNotEmpty) 'Cookie': cookieHeader,
          'User-Agent': 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
        },
      ));

      final res = await dio.get('https://www.streetfighter.com/6/buckler/zh-hans/profile/${widget.shortId}/battlelog?page=1');
      final data = NextDataParser.extractNextData(res.data.toString());
      if (data != null) {
        final parsed = NextDataParser.parseBattleLog(
          data,
          userShortId: widget.shortId,
          platform: widget.platform,
        );
        if (mounted) {
          setState(() {
            _publicReplays = parsed;
            _publicReplaysLoaded = true;
            _isLoadingPublicReplays = false;
            _publicReplaysError = '';
          });
          return;
        }
      }
      if (mounted) {
        setState(() {
          _publicReplaysLoaded = true;
          _isLoadingPublicReplays = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _publicReplaysError = '获取对局战绩失败，请检查网络或点击重新加载';
          _isLoadingPublicReplays = false;
          _publicReplaysLoaded = false;
        });
      }
    }
  }

  Future<void> _fetchCharacterRankings({bool force = false}) async {
    if (_isLoadingCharacterUsages) return;
    if (_characterUsagesLoaded && !force) return;
    setState(() {
      _isLoadingCharacterUsages = true;
      _characterUsagesError = '';
    });

    try {
      final String cookieHeader = widget.authService?.activeAccount?.effectiveCookieSession ?? '';

      final dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 8),
        headers: {
          if (cookieHeader.isNotEmpty) 'Cookie': cookieHeader,
          'User-Agent': 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
        },
      ));

      final res = await dio.get('https://www.streetfighter.com/6/buckler/zh-hans/profile/${widget.shortId}/play');
      final data = NextDataParser.extractNextData(res.data.toString());
      if (data != null) {
        final parsed = NextDataParser.parseCharacterUsagesFromPlay(data);
        final parsedPlayTime = NextDataParser.parsePlayTime(data);
        if (mounted) {
          setState(() {
            _characterUsages = parsed;
            _playTime = parsedPlayTime;
            _characterUsagesLoaded = true;
            _isLoadingCharacterUsages = false;
            _characterUsagesError = '';
          });
          return;
        }
      }
      if (mounted) {
        setState(() {
          _characterUsagesLoaded = true;
          _isLoadingCharacterUsages = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _characterUsagesError = '获取全角色排位数据失败，该玩家可能未公开或网络受限';
          _isLoadingCharacterUsages = false;
          _characterUsagesLoaded = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {

    final colors = context.themeColors;
    final isClaudeWarm = colors.isClaudeWarm;
    final rank = Sf6Rank.fromLpOrMr(widget.lp, mr: widget.mr);
    final char = Sf6Characters.getById(widget.mainCharacterId);

    return Scaffold(
      backgroundColor: isClaudeWarm ? Colors.transparent : null,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.textPrimary),
        title: Text('格斗家个人资料', style: colors.titleStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        actions: [
          IconButton(
            icon: Icon(
              _isFollowed ? Icons.star : Icons.star_border,
              color: _isFollowed ? colors.accentSecondary : colors.textSecondary,
              size: 24,
            ),
            tooltip: _isFollowed ? '取消特别关注' : '特别关注 (置顶好友列表)',
            onPressed: _toggleFollow,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Hero Card
            _buildHeroCard(rank, char),
            const SizedBox(height: 14),

            // 1.5 Mode Play Times Card
            if (_playTime != null && _playTime!.hasData) ...[
              _buildPlayTimeCard(_playTime!),
              const SizedBox(height: 14),
            ],

            // 2. Character Rankings Card (角色排位积分榜)
            _buildCharacterRankingsCard(),
            const SizedBox(height: 14),

            // 3. Head-to-Head & Match History Module with Segmented Switcher
            _buildMatchHistorySection(),
            const SizedBox(height: 16),

            // 3.5 Player & Character Matchup Notes
            _buildNotesSection(),
            const SizedBox(height: 16),

            // 4. Quick Action Buttons
            _buildQuickActionButtons(),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroCard(Sf6Rank rank, Sf6Character char) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.themeColors.bgCard,
        borderRadius: BorderRadius.circular(14),
        boxShadow: context.themeColors.isClaudeWarm ? const [BoxShadow(color: Color(0x0A402010), blurRadius: 8, offset: Offset(0, 2))] : null,
        border: Border.all(
          color: _isFollowed ? context.themeColors.accentSecondary.withOpacity(0.6) : context.themeColors.borderSubtle,
          width: _isFollowed ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CharacterAvatar(characterId: widget.mainCharacterId, size: 62),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.fighterId.isNotEmpty ? widget.fighterId : '格斗家_${widget.shortId}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.themeColors.textPrimary,
                              fontWeight: FontWeight.w900,
                              fontSize: 18,
                            ),
                          ),
                        ),
                        if (_isFollowed) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: context.themeColors.accentSecondary.withOpacity(0.18),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: context.themeColors.accentSecondary, width: 0.8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.star, color: context.themeColors.accentSecondary, size: 12),
                                SizedBox(width: 3),
                                Text('特别关注', style: TextStyle(color: context.themeColors.accentSecondary, fontSize: 10, fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Short ID: ${widget.shortId}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: context.themeColors.textTertiary, fontSize: 12, fontFamily: 'monospace'),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: widget.shortId));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('已复制 Short ID'), duration: Duration(seconds: 1)),
                            );
                          },
                          child: Icon(Icons.copy, size: 13, color: context.themeColors.accentPrimary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: context.themeColors.bgSecondary,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: context.themeColors.borderSubtle),
                          ),
                          child: Text(
                            PlatformType.formatPlatformBadge(widget.platform),
                            style: TextStyle(color: context.themeColors.accentPrimary, fontSize: 10, fontWeight: FontWeight.bold),
                          ),
                        ),
                        if (widget.clubName.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: context.themeColors.accentPrimary.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: context.themeColors.accentPrimary.withOpacity(0.5)),
                            ),
                            child: Text(
                              '[${widget.clubName}] ${widget.clubRole.isNotEmpty ? widget.clubRole : "成员"}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: context.themeColors.accentPrimary, fontSize: 10, fontWeight: FontWeight.bold),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 22),

          // Online status & Rank row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: widget.isOnline ? context.themeColors.accentTertiary : context.themeColors.textTertiary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        widget.statusText + (widget.battleHubServer.isNotEmpty ? ' (${widget.battleHubServer})' : ''),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: widget.isOnline ? context.themeColors.accentTertiary : context.themeColors.textSecondary,
                          fontSize: 12,
                          fontWeight: widget.isOnline ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              RankBadge(rank: rank, showIconOnly: false),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  '主力角色: ${char.nameZh}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.themeColors.textSecondary, fontSize: 12),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                widget.mr > 0 ? '${widget.mr} MR' : '${widget.lp} LP',
                style: TextStyle(color: context.themeColors.textPrimary, fontSize: 13, fontWeight: FontWeight.w900),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPlayTimeCard(PlayTimeModel pt) {
    final hasItems = pt.items.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.themeColors.bgCard,
        borderRadius: BorderRadius.circular(14),
        boxShadow: context.themeColors.isClaudeWarm ? const [BoxShadow(color: Color(0x0A402010), blurRadius: 8, offset: Offset(0, 2))] : null,
        border: Border.all(color: context.themeColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(Icons.pie_chart_outline, color: context.themeColors.accentPrimary, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '最爱内容 / 游玩时长',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.themeColors.titleStyle(fontSize: 14, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
              if (pt.formattedTotalDuration != '--') ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: context.themeColors.accentSecondary.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: context.themeColors.accentSecondary.withOpacity(0.5)),
                  ),
                  child: Text(
                    '总时长: ${pt.formattedTotalDuration}',
                    style: TextStyle(
                      color: context.themeColors.accentSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (hasItems && pt.totalSeconds > 0) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 8,
                child: Row(
                  children: pt.items.map((item) {
                    final flex = item.seconds > 0 ? item.seconds : 1;
                    return Expanded(
                      flex: flex,
                      child: Container(color: item.color),
                    );
                  }).toList(),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Column(
              children: pt.topModes.asMap().entries.map((entry) {
                final idx = entry.key;
                final item = entry.value;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Container(
                        width: 18,
                        height: 18,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: item.color.withOpacity(0.2),
                          shape: BoxShape.circle,
                          border: Border.all(color: item.color, width: 1.5),
                        ),
                        child: Text(
                          '${idx + 1}',
                          style: TextStyle(
                            color: item.color,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          item.name,
                          style: TextStyle(
                            color: context.themeColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        item.formattedDuration,
                        style: TextStyle(
                          color: context.themeColors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: context.themeColors.bgSecondary,
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: Text(
                          '${item.percentage}%',
                          style: TextStyle(
                            color: context.themeColors.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ] else ...[
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 3,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 2.1,
              children: [
                _buildPlayTimeTile('排位赛', pt.ranked, context.themeColors.accentPrimary),
                _buildPlayTimeTile('比赛间对战', pt.customRoom, context.themeColors.accentSecondary),
                _buildPlayTimeTile('休闲赛', pt.casual, context.themeColors.winGreen),
                _buildPlayTimeTile('格斗中心', pt.battleHub, context.themeColors.accentSecondary),
                _buildPlayTimeTile('练习模式', pt.training, context.themeColors.textSecondary),
                _buildPlayTimeTile('环球游历', pt.worldTour, context.themeColors.textTertiary),
              ],
            ),
          ],
          if (pt.rankedMatches > 0 || pt.customRoomMatches > 0 || pt.casualMatches > 0 || pt.battleHubMatches > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: context.themeColors.bgSecondary,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: context.themeColors.borderSubtle),
              ),
              child: Row(
                children: [
                  _buildMatchCountItem('排位', pt.rankedMatches, context.themeColors.accentPrimary),
                  _buildMatchCountItem('比赛间', pt.customRoomMatches, context.themeColors.accentSecondary),
                  _buildMatchCountItem('休闲', pt.casualMatches, context.themeColors.winGreen),
                  _buildMatchCountItem('中心', pt.battleHubMatches, context.themeColors.accentSecondary),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMatchCountItem(String title, int count, Color color) {
    return Expanded(
      child: Column(
        children: [
          Text(
            title,
            style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 2),
          Text(
            '$count 场',
            style: TextStyle(
              color: context.themeColors.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlayTimeTile(String title, String duration, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: context.themeColors.bgSecondary,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.themeColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 2),
          Text(
            duration,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.themeColors.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCharacterRankingsCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.themeColors.bgCard,
        borderRadius: BorderRadius.circular(14),
        boxShadow: context.themeColors.isClaudeWarm ? const [BoxShadow(color: Color(0x0A402010), blurRadius: 8, offset: Offset(0, 2))] : null,
        border: Border.all(color: context.themeColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(Icons.leaderboard_outlined, size: 18, color: context.themeColors.accentPrimary),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '角色排位积分榜',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.themeColors.titleStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    if (_characterUsages.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: context.themeColors.accentPrimary.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '${_characterUsages.length} 名角色',
                          style: TextStyle(
                            color: context.themeColors.accentPrimary,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!_isLoadingCharacterUsages)
                IconButton(
                  icon: Icon(Icons.refresh, size: 16, color: context.themeColors.textSecondary),
                  tooltip: '重新拉取角色积分榜',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: () => _fetchCharacterRankings(force: true),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_isLoadingCharacterUsages)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Column(
                  children: [
                    SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                    SizedBox(height: 8),
                    Text('正在拉取该玩家全角色段位积分...', style: TextStyle(color: context.themeColors.textTertiary, fontSize: 11)),
                  ],
                ),
              ),
            )
          else if (_characterUsagesError.isNotEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Column(
                  children: [
                    Text(_characterUsagesError, style: TextStyle(color: context.themeColors.textSecondary, fontSize: 11)),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        side: BorderSide(color: context.themeColors.borderSubtle),
                      ),
                      icon: Icon(Icons.refresh, size: 14, color: context.themeColors.accentPrimary),
                      label: Text('重新获取', style: TextStyle(color: context.themeColors.accentPrimary, fontSize: 11)),
                      onPressed: () => _fetchCharacterRankings(force: true),
                    ),
                  ],
                ),
              ),
            )
          else if (_characterUsages.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text('暂无角色排位积分记录', style: TextStyle(color: context.themeColors.textTertiary, fontSize: 11)),
              ),
            )
          else ...[
            ...(_showAllCharacterUsages ? _characterUsages : _characterUsages.take(4)).map((u) {
              final c = Sf6Characters.getById(u.characterId);
              final r = Sf6Rank.fromLpOrMr(u.lp, mr: u.mr);

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: context.themeColors.bgSecondary,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.themeColors.borderSubtle.withOpacity(0.5)),
                ),
                child: Row(
                  children: [
                    CharacterAvatar(characterId: u.characterId, size: 34),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.nameZh,
                            style: TextStyle(
                              color: context.themeColors.textPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            u.matches > 0
                                ? '${u.matches} 场  •  胜率 ${u.winRate.toStringAsFixed(1)}%'
                                : '暂无对局场次记录',
                            style: TextStyle(
                              color: context.themeColors.textSecondary,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        RankBadge(rank: r, showIconOnly: false),
                        const SizedBox(height: 2),
                        Text(
                          u.mr > 0 ? '${u.mr} MR' : '${u.lp} LP',
                          style: TextStyle(
                            color: context.themeColors.textPrimary,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
            if (_characterUsages.length > 4)
              Center(
                child: TextButton.icon(
                  icon: Icon(
                    _showAllCharacterUsages ? Icons.expand_less : Icons.expand_more,
                    size: 16,
                    color: context.themeColors.accentPrimary,
                  ),
                  label: Text(
                    _showAllCharacterUsages
                        ? '收起'
                        : '展开全部角色 (${_characterUsages.length})',
                    style: TextStyle(color: context.themeColors.accentPrimary, fontSize: 11),
                  ),
                  onPressed: () => setState(() => _showAllCharacterUsages = !_showAllCharacterUsages),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildMatchHistorySection() {
    return Container(
      decoration: BoxDecoration(
        color: context.themeColors.bgCard,
        borderRadius: BorderRadius.circular(14),
        boxShadow: context.themeColors.isClaudeWarm ? const [BoxShadow(color: Color(0x0A402010), blurRadius: 8, offset: Offset(0, 2))] : null,
        border: Border.all(color: context.themeColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Segmented Switcher
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    label: Center(child: Text('与我交手 (${_headToHeadRecords.length}场)')),
                    selected: _selectedTab == 0,
                    onSelected: (_) => setState(() => _selectedTab = 0),
                    selectedColor: context.themeColors.accentPrimary.withOpacity(0.25),
                    backgroundColor: context.themeColors.bgSecondary,
                    labelStyle: TextStyle(
                      color: _selectedTab == 0 ? context.themeColors.accentPrimary : context.themeColors.textSecondary,
                      fontWeight: _selectedTab == 0 ? FontWeight.bold : FontWeight.normal,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ChoiceChip(
                    label: const Center(child: Text('近期全网对局')),
                    selected: _selectedTab == 1,
                    onSelected: (_) {
                      setState(() => _selectedTab = 1);
                      if (!_publicReplaysLoaded) _fetchPublicReplays();
                    },
                    selectedColor: context.themeColors.accentSecondary.withOpacity(0.25),
                    backgroundColor: context.themeColors.bgSecondary,
                    labelStyle: TextStyle(
                      color: _selectedTab == 1 ? context.themeColors.accentSecondary : context.themeColors.textSecondary,
                      fontWeight: _selectedTab == 1 ? FontWeight.bold : FontWeight.normal,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // Content body
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            child: _selectedTab == 0 ? _buildHeadToHeadContent() : _buildPublicReplaysContent(),
          ),
        ],
      ),
    );
  }

  Widget _buildHeadToHeadContent() {
    if (_isLoadingHeadToHead) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_headToHeadRecords.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            children: [
              Icon(Icons.history_toggle_off, color: context.themeColors.textTertiary, size: 36),
              SizedBox(height: 8),
              Text('暂无交手记录', style: TextStyle(color: context.themeColors.textSecondary, fontWeight: FontWeight.bold, fontSize: 13)),
              SizedBox(height: 4),
              Text('在排位赛或格斗中心切磋对局后将自动汇总', style: TextStyle(color: context.themeColors.textTertiary, fontSize: 11)),
            ],
          ),
        ),
      );
    }

    final wins = _headToHeadRecords.where((r) => r.isWin).length;
    final total = _headToHeadRecords.length;
    final losses = total - wins;
    final winRate = total > 0 ? (wins / total * 100).toStringAsFixed(1) : '0.0';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Summary bar
        Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          decoration: BoxDecoration(
            color: context.themeColors.bgSecondary,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: context.themeColors.borderSubtle),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Column(
                children: [
                  Text('历史战绩', style: TextStyle(color: context.themeColors.textTertiary, fontSize: 10)),
                  const SizedBox(height: 2),
                  Text('$wins胜 - $losses负', style: TextStyle(color: context.themeColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 13)),
                ],
              ),
              Column(
                children: [
                  Text('我方胜率', style: TextStyle(color: context.themeColors.textTertiary, fontSize: 10)),
                  const SizedBox(height: 2),
                  Text(
                    '$winRate%',
                    style: TextStyle(
                      color: double.parse(winRate) >= 50 ? context.themeColors.winGreen : context.themeColors.loseRed,
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
              Column(
                children: [
                  Text('交手总数', style: TextStyle(color: context.themeColors.textTertiary, fontSize: 10)),
                  const SizedBox(height: 2),
                  Text('$total 场', style: TextStyle(color: context.themeColors.accentPrimary, fontWeight: FontWeight.bold, fontSize: 13)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Recent matches list
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _headToHeadRecords.take(15).length,
          separatorBuilder: (_, __) => const SizedBox(height: 6),
          itemBuilder: (context, idx) {
            final rec = _headToHeadRecords[idx];
            return BattleCardItem(
              record: rec,
              authService: widget.authService,
              isEmbedded: true,
              showViewProfileButton: false,
            );
          },
        ),
      ],
    );
  }

  Widget _buildPublicReplaysContent() {
    if (_isLoadingPublicReplays) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 8),
              Text('正在拉取该玩家官方近期公开对局...', style: TextStyle(color: context.themeColors.textTertiary, fontSize: 12)),
            ],
          ),
        ),
      );
    }

    if (_publicReplaysError.isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Column(
            children: [
              Icon(Icons.info_outline, color: context.themeColors.textTertiary, size: 36),
              const SizedBox(height: 8),
              Text(_publicReplaysError, style: TextStyle(color: context.themeColors.textSecondary, fontSize: 12)),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: context.themeColors.accentPrimary,
                  foregroundColor: context.themeColors.isClaudeWarm ? Colors.white : Colors.black,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('重新加载', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                onPressed: () => _fetchPublicReplays(force: true),
              ),
            ],
          ),
        ),
      );
    }

    if (_publicReplays.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Column(
            children: [
              Text('暂无官方公开战绩', style: TextStyle(color: context.themeColors.textTertiary, fontSize: 12)),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  side: BorderSide(color: context.themeColors.borderSubtle),
                ),
                icon: Icon(Icons.refresh, size: 14, color: context.themeColors.accentPrimary),
                label: Text('刷新重试', style: TextStyle(color: context.themeColors.accentPrimary, fontSize: 11)),
                onPressed: () => _fetchPublicReplays(force: true),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _publicReplays.take(15).length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (context, idx) {
        final rec = _publicReplays[idx];
        return BattleCardItem(
          record: rec,
          authService: widget.authService,
          isEmbedded: true,
          showViewProfileButton: false,
        );
      },
    );
  }

  Widget _buildQuickActionButtons() {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            icon: const Icon(Icons.language, size: 16),
            label: const Text('在内置浏览器查看官方 Buckler 主页', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            style: ElevatedButton.styleFrom(
              backgroundColor: context.themeColors.accentPrimary,
              foregroundColor: context.themeColors.isClaudeWarm ? Colors.white : Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: Text('${widget.fighterId} 的官方主页')),
                    body: InAppWebView(
                      initialUrlRequest: URLRequest(
                        url: WebUri('https://www.streetfighter.com/6/buckler/zh-hans/profile/${widget.shortId}'),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: Icon(Icons.copy, size: 14, color: context.themeColors.textSecondary),
                label: Text('复制 Short ID', style: TextStyle(color: context.themeColors.textPrimary, fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: context.themeColors.borderSubtle),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: widget.shortId));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已复制 Short ID'), duration: Duration(seconds: 1)),
                  );
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                icon: Icon(Icons.badge, size: 14, color: context.themeColors.textSecondary),
                label: Text('复制玩家昵称', style: TextStyle(color: context.themeColors.textPrimary, fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: context.themeColors.borderSubtle),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: widget.fighterId));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已复制玩家昵称'), duration: Duration(seconds: 1)),
                  );
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildNotesSection() {
    final colors = context.themeColors;
    final mainChar = Sf6Characters.getById(widget.mainCharacterId);

    return ListenableBuilder(
      listenable: _notesService,
      builder: (context, _) {
        final matchingNotes = _notesService.getNotesMatching(
          shortId: widget.shortId,
          fighterId: widget.fighterId,
          characterId: mainChar.id != 'unknown' ? mainChar.id : null,
        );

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.bgCard,
            borderRadius: BorderRadius.circular(14),
            boxShadow: colors.isClaudeWarm
                ? const [BoxShadow(color: Color(0x0A402010), blurRadius: 8, offset: Offset(0, 2))]
                : null,
            border: Border.all(color: colors.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.menu_book_outlined, size: 18, color: colors.accentSecondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '玩家与角色对策笔记 (${matchingNotes.length})',
                      style: colors.titleStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: colors.accentPrimary,
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('添加笔记', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    onPressed: () => _openNoteEditor(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (matchingNotes.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: Text(
                      '暂无针对该玩家或 ${mainChar.nameZh} 的对策笔记',
                      style: TextStyle(color: colors.textTertiary, fontSize: 12),
                    ),
                  ),
                )
              else
                Column(
                  children: matchingNotes.map((note) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.bgSecondary,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: colors.borderSubtle),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: (note.isCharacterNote ? colors.accentPrimary : colors.accentSecondary)
                                      .withOpacity(0.15),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  note.isCharacterNote ? '角色对策' : '对手笔记',
                                  style: TextStyle(
                                    color: note.isCharacterNote ? colors.accentPrimary : colors.accentSecondary,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  note.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: Icon(Icons.edit_outlined, size: 17, color: colors.accentPrimary),
                                tooltip: '编辑笔记',
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                onPressed: () => _openNoteEditor(existingNote: note),
                              ),
                              IconButton(
                                icon: Icon(Icons.delete_outline, size: 17, color: colors.loseRed),
                                tooltip: '删除笔记',
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                onPressed: () async {
                                  final confirmed = await showDialog<bool>(
                                    context: context,
                                    builder: (dCtx) => AlertDialog(
                                      backgroundColor: colors.bgCardSolid,
                                      title: Text(
                                        '删除笔记',
                                        style: TextStyle(
                                          color: colors.textPrimary,
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      content: Text(
                                        '确定删除「${note.title}」吗？',
                                        style: TextStyle(color: colors.textSecondary, fontSize: 13),
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.pop(dCtx, false),
                                          child: Text('取消', style: TextStyle(color: colors.textSecondary)),
                                        ),
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: colors.loseRed,
                                            foregroundColor: Colors.white,
                                          ),
                                          onPressed: () => Navigator.pop(dCtx, true),
                                          child: const Text('删除'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (confirmed == true) {
                                    await _notesService.deleteNote(note.id);
                                  }
                                },
                              ),
                            ],
                          ),
                          if (note.content.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              note.content,
                              style: TextStyle(color: colors.textSecondary, fontSize: 12, height: 1.4),
                            ),
                          ],
                        ],
                      ),
                    );
                  }).toList(),
                ),
            ],
          ),
        );
      },
    );
  }

  void _openNoteEditor({PlayerNote? existingNote}) {
    final defaultTarget = widget.shortId.trim().isNotEmpty
        ? widget.shortId.trim()
        : (widget.fighterId.trim().isNotEmpty ? widget.fighterId.trim() : widget.mainCharacterId);
    final displayName = widget.fighterId.trim().isNotEmpty ? widget.fighterId.trim() : widget.shortId.trim();
    final charName = Sf6Characters.getById(widget.mainCharacterId).nameZh;

    showDialog(
      context: context,
      builder: (_) => _ProfileNoteEditorDialog(
        notesService: _notesService,
        existingNote: existingNote,
        initialTargetKey: defaultTarget,
        initialTitle: '对阵 $displayName ($charName) 对策笔记',
      ),
    );
  }
}

class _ProfileNoteEditorDialog extends StatefulWidget {
  final NotesService notesService;
  final PlayerNote? existingNote;
  final String initialTargetKey;
  final String initialTitle;

  const _ProfileNoteEditorDialog({
    required this.notesService,
    this.existingNote,
    required this.initialTargetKey,
    required this.initialTitle,
  });

  @override
  State<_ProfileNoteEditorDialog> createState() => _ProfileNoteEditorDialogState();
}

class _ProfileNoteEditorDialogState extends State<_ProfileNoteEditorDialog> {
  late final TextEditingController _targetController;
  late final TextEditingController _titleController;
  late final TextEditingController _contentController;
  late final TextEditingController _tagsController;
  late bool _isCharacterNote;

  @override
  void initState() {
    super.initState();
    final note = widget.existingNote;
    _isCharacterNote = note?.isCharacterNote ?? false;
    _targetController = TextEditingController(text: note?.targetKey ?? widget.initialTargetKey);
    _titleController = TextEditingController(text: note?.title ?? widget.initialTitle);
    _contentController = TextEditingController(text: note?.content ?? '');
    _tagsController = TextEditingController(text: (note?.tags ?? const ['实战记录']).join(', '));
  }

  @override
  void dispose() {
    _targetController.dispose();
    _titleController.dispose();
    _contentController.dispose();
    _tagsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.themeColors;
    final onAccent = colors.isClaudeWarm ? Colors.white : Colors.black;

    return AlertDialog(
      backgroundColor: colors.bgCardSolid,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        widget.existingNote != null ? '编辑对策心得笔记' : '添加对策心得笔记',
        style: TextStyle(color: colors.textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ChoiceChip(
                  label: const Text('角色对策'),
                  selected: _isCharacterNote,
                  onSelected: (_) => setState(() => _isCharacterNote = true),
                  selectedColor: colors.accentPrimary.withOpacity(0.2),
                  backgroundColor: colors.bgSecondary,
                  labelStyle: TextStyle(
                    color: _isCharacterNote ? colors.accentPrimary : colors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('对手笔记'),
                  selected: !_isCharacterNote,
                  onSelected: (_) => setState(() => _isCharacterNote = false),
                  selectedColor: colors.accentSecondary.withOpacity(0.2),
                  backgroundColor: colors.bgSecondary,
                  labelStyle: TextStyle(
                    color: !_isCharacterNote ? colors.accentSecondary : colors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _targetController,
              style: TextStyle(color: colors.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                labelText: _isCharacterNote ? '目标角色 (如 ryu / ken)' : '对手 ID / Short ID',
                labelStyle: TextStyle(color: colors.textSecondary),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _titleController,
              style: TextStyle(color: colors.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                labelText: '笔记标题',
                labelStyle: TextStyle(color: colors.textSecondary),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _contentController,
              maxLines: 4,
              style: TextStyle(color: colors.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                labelText: '心得对策内容',
                labelStyle: TextStyle(color: colors.textSecondary),
                hintText: '如：该对手喜欢蹲防后抢招，多打拆投压制...',
                hintStyle: TextStyle(color: colors.textTertiary),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _tagsController,
              style: TextStyle(color: colors.textPrimary, fontSize: 12),
              decoration: InputDecoration(
                labelText: '标签 (逗号分隔)',
                labelStyle: TextStyle(color: colors.textSecondary),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('取消', style: TextStyle(color: colors.textSecondary)),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: colors.accentPrimary,
            foregroundColor: onAccent,
          ),
          onPressed: () async {
            final title = _titleController.text.trim();
            if (title.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('请填写笔记标题')),
              );
              return;
            }
            final target = _targetController.text.trim().isNotEmpty
                ? _targetController.text.trim()
                : widget.initialTargetKey;
            final tags = _tagsController.text
                .split(RegExp(r'[,，]'))
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();

            final note = PlayerNote(
              id: widget.existingNote?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
              targetKey: target,
              isCharacterNote: _isCharacterNote,
              title: title,
              content: _contentController.text.trim(),
              tags: tags.isNotEmpty ? tags : const ['实战记录'],
              updatedAt: DateTime.now(),
            );
            await widget.notesService.addOrUpdateNote(note);
            if (!context.mounted) return;
            Navigator.pop(context);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: const Text('对策心得已保存'), backgroundColor: colors.winGreen),
            );
          },
          child: const Text('保存', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}
