import 'package:sf6_tracker/core/theme/app_theme_colors.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sf6_tracker/models/battle_record.dart';
import 'package:sf6_tracker/models/player_note.dart';
import 'package:sf6_tracker/core/constants/characters.dart';
import 'package:sf6_tracker/core/network/capcom_sync_engine.dart';
import 'package:sf6_tracker/services/auth_service.dart';
import 'package:sf6_tracker/services/battle_log_service.dart';
import 'package:sf6_tracker/services/notes_service.dart';
import 'package:sf6_tracker/services/stats_service.dart';
import 'package:sf6_tracker/services/social_service.dart';
import 'package:sf6_tracker/ui/widgets/character_avatar.dart';
import 'package:sf6_tracker/ui/widgets/battle_card_item.dart';
import 'package:sf6_tracker/ui/widgets/share_battle_dialog.dart';

class BattleLogScreen extends StatefulWidget {
  final AuthService authService;
  final BattleLogService battleLogService;
  final NotesService notesService;
  final StatsService? statsService;
  final SocialService? socialService;

  const BattleLogScreen({
    super.key,
    required this.authService,
    required this.battleLogService,
    required this.notesService,
    this.statsService,
    this.socialService,
  });

  @override
  State<BattleLogScreen> createState() => _BattleLogScreenState();
}

class _BattleLogScreenState extends State<BattleLogScreen> {
  BattleType? _selectedFilter;
  String _selectedCharacterId = 'all';
  bool _isCharGridExpanded = false;
  String _charSortMode = 'matches'; // 'matches' or 'default'
  bool _isSyncing = false;
  String _lastIdentityKey = '';

  String _computeIdentityKey() {
    final acc = widget.authService.activeAccount;
    final plat = widget.authService.activePlatform;
    return '${acc?.id ?? ''}|${plat?.platformType.code ?? ''}|${plat?.shortId ?? ''}';
  }

  @override
  void initState() {
    super.initState();
    _lastIdentityKey = _computeIdentityKey();
    widget.authService.addListener(_onAuthChanged);
  }

  void _onAuthChanged() {
    final newKey = _computeIdentityKey();
    if (newKey != _lastIdentityKey) {
      _lastIdentityKey = newKey;
      if (mounted) {
        setState(() {
          _selectedFilter = null;
          _selectedCharacterId = 'all';
        });
      }
    }
  }

  @override
  void dispose() {
    widget.authService.removeListener(_onAuthChanged);
    super.dispose();
  }

  Future<void> _performOnlineSync() async {
    if (_isSyncing || widget.battleLogService.isBackgroundSyncing) return;
    final activePlatform = widget.authService.activePlatform;
    if (activePlatform == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录或绑定 Capcom ID')),
      );
      return;
    }

    setState(() => _isSyncing = true);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('正在从卡普空官方同步最新战绩...'),
        duration: Duration(seconds: 2),
      ),
    );

    final res = await CapcomSyncEngine.performFullSync(
      authService: widget.authService,
      battleLogService: widget.battleLogService,
      statsService: widget.statsService,
      socialService: widget.socialService,
    );

    if (!mounted) return;
    setState(() => _isSyncing = false);

    if (res.needLogin) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('卡普空官方登录会话已过期，请重新登录'),
          backgroundColor: context.themeColors.loseRed,
        ),
      );
    } else if (res.success) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.recordsUpdated > 0 ? '同步完成，已更新 ${res.recordsUpdated} 局最新对战' : '同步完成，当前已是最新战绩'),
          backgroundColor: context.themeColors.winGreen,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.message.isNotEmpty ? res.message : '网络同步未完成，已展示本地缓存'),
          backgroundColor: context.themeColors.accentSecondary,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.authService, widget.battleLogService]),
      builder: (context, _) {
        final records = widget.battleLogService.records;
        final isLoading = widget.battleLogService.isLoading || _isSyncing;

        // 1. Mode Filter
        final modeFiltered = _selectedFilter == null
            ? records
            : records.where((r) => r.battleType == _selectedFilter).toList();

        // Count matches per character in current mode filter using normalized character ID
        final charCounts = <String, int>{};
        for (final r in modeFiltered) {
          final stdId = Sf6Characters.getById(r.playerCharacterId).id;
          charCounts[stdId] = (charCounts[stdId] ?? 0) + 1;
        }

        // 2. Character Filter using normalized character ID
        final filteredRecords = _selectedCharacterId == 'all'
            ? modeFiltered
            : modeFiltered.where((r) {
                final stdId = Sf6Characters.getById(r.playerCharacterId).id;
                return stdId == _selectedCharacterId;
              }).toList();

        final colors = context.themeColors;

        return Scaffold(
          backgroundColor: colors.isClaudeWarm ? Colors.transparent : null,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text('无限对战战绩库', style: colors.titleStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            iconTheme: IconThemeData(color: colors.textPrimary),
            actions: [
              IconButton(
                icon: Icon(Icons.menu_book_outlined, color: colors.accentSecondary),
                onPressed: () => _showMatchupNotesSheet(context),
                tooltip: '对战笔记管理',
              ),
              IconButton(
                icon: _isSyncing || widget.battleLogService.isBackgroundSyncing
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: colors.accentPrimary),
                      )
                    : Icon(Icons.sync, color: colors.accentPrimary),
                onPressed: _performOnlineSync,
                tooltip: '从官方拉取最新战绩',
              ),
            ],
          ),
          body: Column(
            children: [
              // Mode Filter Bar
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  children: [
                    _buildModeFilterChip('全部模式', null, colors),
                    const SizedBox(width: 8),
                    _buildModeFilterChip('排位赛', BattleType.ranked, colors),
                    const SizedBox(width: 8),
                    _buildModeFilterChip('休闲赛', BattleType.casual, colors),
                    const SizedBox(width: 8),
                    _buildModeFilterChip('比赛间对战', BattleType.customRoom, colors),
                    const SizedBox(width: 8),
                    _buildModeFilterChip('格斗中心对战', BattleType.battleHub, colors),
                  ],
                ),
              ),

              // Character Filter Bar (Matches AnalyticsScreen design)
              _buildCharacterFilterBar(charCounts, colors),

              // Summary Stats Bar
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: colors.cardDecoration(
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        '已归档 ${filteredRecords.length} 局对战',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colors.textSecondary, fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '胜率: ${_calculateWinRate(filteredRecords)}%',
                      style: TextStyle(color: colors.accentTertiary, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),

              // Records List
              Expanded(
                child: isLoading
                    ? Center(child: CircularProgressIndicator(color: colors.accentPrimary))
                    : filteredRecords.isEmpty
                        ? Center(
                            child: Text(
                              '暂无符合条件的战绩记录',
                              style: TextStyle(color: colors.textSecondary),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _performOnlineSync,
                            child: ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.only(bottom: 110, top: 4),
                              itemCount: filteredRecords.length,
                              itemBuilder: (context, index) {
                                final record = filteredRecords[index];
                                return BattleCardItem(
                                  record: record,
                                  authService: widget.authService,
                                  notesService: widget.notesService,
                                  onShare: () => _showShareDialog(context, record),
                                  onAddNote: () => _showAddNoteDialog(context, record),
                                );
                              },
                            ),
                          ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildModeFilterChip(String label, BattleType? type, AppThemeColors colors) {
    final isSelected = _selectedFilter == type;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => setState(() => _selectedFilter = type),
      selectedColor: colors.accentPrimary.withOpacity(0.18),
      backgroundColor: colors.bgCard,
      labelStyle: TextStyle(
        color: isSelected ? colors.accentPrimary : colors.textSecondary,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      side: BorderSide(
        color: isSelected ? colors.accentPrimary : colors.borderSubtle,
      ),
    );
  }

  Widget _buildCharacterFilterBar(Map<String, int> charCounts, AppThemeColors colors) {
    final sortedChars = List<Sf6Character>.from(Sf6Characters.all);
    if (_charSortMode == 'matches') {
      sortedChars.sort((a, b) {
        final countA = charCounts[a.id] ?? 0;
        final countB = charCounts[b.id] ?? 0;
        if (countA != countB) return countB.compareTo(countA);
        return a.nameZh.compareTo(b.nameZh);
      });
    }

    return Container(
      color: colors.isClaudeWarm ? Colors.transparent : colors.bgSecondary,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Icon(Icons.person_pin, size: 16, color: colors.accentPrimary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '我方角色筛选',
                    style: TextStyle(color: colors.textSecondary, fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
                InkWell(
                  onTap: () {
                    setState(() {
                      _charSortMode = _charSortMode == 'matches' ? 'default' : 'matches';
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(
                      color: colors.bgCard,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: colors.borderSubtle),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _charSortMode == 'matches' ? Icons.sort : Icons.sort_by_alpha,
                          size: 12,
                          color: colors.accentSecondary,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          _charSortMode == 'matches' ? '按场次' : '默认序',
                          style: TextStyle(color: colors.accentSecondary, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: () => setState(() => _isCharGridExpanded = !_isCharGridExpanded),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(
                      color: _isCharGridExpanded ? colors.accentPrimary.withOpacity(0.18) : colors.bgCard,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: _isCharGridExpanded ? colors.accentPrimary : colors.borderSubtle),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(_isCharGridExpanded ? Icons.view_carousel : Icons.grid_view, size: 12, color: colors.accentPrimary),
                        const SizedBox(width: 3),
                        Text(
                          _isCharGridExpanded ? '收起' : '展开',
                          style: TextStyle(color: colors.accentPrimary, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          if (_isCharGridExpanded)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('全部角色综合'),
                    selected: _selectedCharacterId == 'all',
                    onSelected: (_) => setState(() => _selectedCharacterId = 'all'),
                    selectedColor: colors.accentPrimary.withOpacity(0.18),
                    backgroundColor: colors.bgCard,
                    side: BorderSide(color: _selectedCharacterId == 'all' ? colors.accentPrimary : colors.borderSubtle),
                    labelStyle: TextStyle(
                      color: _selectedCharacterId == 'all' ? colors.accentPrimary : colors.textSecondary,
                      fontWeight: _selectedCharacterId == 'all' ? FontWeight.bold : FontWeight.normal,
                      fontSize: 11,
                    ),
                  ),
                  ...sortedChars.map((c) {
                    final isSelected = _selectedCharacterId == c.id;
                    final matchCount = charCounts[c.id] ?? 0;
                    return ChoiceChip(
                      avatar: CharacterAvatar(characterId: c.id, size: 20, showBorder: false),
                      label: Text(
                        c.nameZh + (matchCount > 0 ? ' ($matchCount)' : ''),
                        style: TextStyle(
                          color: isSelected ? colors.accentPrimary : (matchCount > 0 ? colors.textPrimary : colors.textSecondary),
                          fontWeight: isSelected || matchCount > 0 ? FontWeight.bold : FontWeight.normal,
                          fontSize: 11,
                        ),
                      ),
                      selected: isSelected,
                      onSelected: (_) => setState(() => _selectedCharacterId = c.id),
                      selectedColor: colors.accentPrimary.withOpacity(0.18),
                      backgroundColor: colors.bgCard,
                      side: BorderSide(color: isSelected ? colors.accentPrimary : colors.borderSubtle),
                    );
                  }),
                ],
              ),
            )
          else
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  ChoiceChip(
                    label: const Text('全部角色综合'),
                    selected: _selectedCharacterId == 'all',
                    onSelected: (_) => setState(() => _selectedCharacterId = 'all'),
                    selectedColor: colors.accentPrimary.withOpacity(0.18),
                    backgroundColor: colors.bgCard,
                    side: BorderSide(color: _selectedCharacterId == 'all' ? colors.accentPrimary : colors.borderSubtle),
                    labelStyle: TextStyle(
                      color: _selectedCharacterId == 'all' ? colors.accentPrimary : colors.textSecondary,
                      fontWeight: _selectedCharacterId == 'all' ? FontWeight.bold : FontWeight.normal,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(width: 6),
                  ...sortedChars.map((c) {
                    final isSelected = _selectedCharacterId == c.id;
                    final matchCount = charCounts[c.id] ?? 0;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        avatar: CharacterAvatar(characterId: c.id, size: 20, showBorder: false),
                        label: Text(
                          c.nameZh + (matchCount > 0 ? ' ($matchCount)' : ''),
                          style: TextStyle(
                            color: isSelected ? colors.accentPrimary : (matchCount > 0 ? colors.textPrimary : colors.textSecondary),
                            fontWeight: isSelected || matchCount > 0 ? FontWeight.bold : FontWeight.normal,
                            fontSize: 11,
                          ),
                        ),
                        selected: isSelected,
                        onSelected: (_) => setState(() => _selectedCharacterId = c.id),
                        selectedColor: colors.accentPrimary.withOpacity(0.18),
                        backgroundColor: colors.bgCard,
                        side: BorderSide(color: isSelected ? colors.accentPrimary : colors.borderSubtle),
                      ),
                    );
                  }),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _calculateWinRate(List<BattleRecord> list) {
    if (list.isEmpty) return '0.0';
    final wins = list.where((r) => r.isWin).length;
    return ((wins / list.length) * 100.0).toStringAsFixed(1);
  }

  void _showShareDialog(BuildContext context, BattleRecord record) {
    ShareBattleDialog.show(context, record);
  }

  void _showAddNoteDialog(BuildContext context, BattleRecord record) {
    final targetKey = record.opponentShortId.trim().isNotEmpty
        ? record.opponentShortId.trim()
        : (record.opponentFighterId.trim().isNotEmpty
            ? record.opponentFighterId.trim()
            : record.opponentCharacterId);
    showDialog(
      context: context,
      builder: (_) => _NoteEditorDialog(
        notesService: widget.notesService,
        initialTargetKey: targetKey,
        initialIsCharacterNote: false,
        initialTitle: '对阵 ${Sf6Characters.getById(record.opponentCharacterId).nameZh} 对策心得',
        initialTags: const ['实战记录'],
        onSavedMessage: '对策心得已保存',
      ),
    );
  }

  void _showMatchupNotesSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _MatchupNotesSheet(notesService: widget.notesService),
    );
  }
}

class _NoteEditorDialog extends StatefulWidget {
  final NotesService notesService;
  final PlayerNote? existingNote;
  final String initialTargetKey;
  final bool initialIsCharacterNote;
  final String initialTitle;
  final List<String> initialTags;
  final String onSavedMessage;

  const _NoteEditorDialog({
    required this.notesService,
    this.existingNote,
    required this.initialTargetKey,
    this.initialIsCharacterNote = true,
    required this.initialTitle,
    this.initialTags = const [],
    this.onSavedMessage = '对策心得已保存',
  });

  @override
  State<_NoteEditorDialog> createState() => _NoteEditorDialogState();
}

class _NoteEditorDialogState extends State<_NoteEditorDialog> {
  late final TextEditingController _targetController;
  late final TextEditingController _titleController;
  late final TextEditingController _contentController;
  late final TextEditingController _tagsController;
  late bool _isCharacterNote;

  @override
  void initState() {
    super.initState();
    final note = widget.existingNote;
    _isCharacterNote = note?.isCharacterNote ?? widget.initialIsCharacterNote;
    _targetController = TextEditingController(
      text: note?.targetKey ?? widget.initialTargetKey,
    );
    _titleController = TextEditingController(
      text: note?.title ?? widget.initialTitle,
    );
    _contentController = TextEditingController(
      text: note?.content ?? '',
    );
    _tagsController = TextEditingController(
      text: (note?.tags ?? widget.initialTags).join(', '),
    );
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
            Wrap(
              spacing: 8,
              runSpacing: 6,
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
                hintText: '如：该对手起身喜欢凹升龙，注意诱导防守确反...',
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
                : 'general';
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
              tags: tags.isNotEmpty ? tags : ['实战记录'],
              updatedAt: DateTime.now(),
            );
            await widget.notesService.addOrUpdateNote(note);
            if (!context.mounted) return;
            Navigator.pop(context);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(widget.onSavedMessage), backgroundColor: colors.winGreen),
            );
          },
          child: const Text('保存', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}

class _MatchupNotesSheet extends StatefulWidget {
  final NotesService notesService;

  const _MatchupNotesSheet({required this.notesService});

  @override
  State<_MatchupNotesSheet> createState() => _MatchupNotesSheetState();
}

class _MatchupNotesSheetState extends State<_MatchupNotesSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _categoryFilter = 'all'; // 'all', 'character', 'player'

  @override
  void initState() {
    super.initState();
    widget.notesService.loadNotes();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.themeColors;
    final onAccent = colors.isClaudeWarm ? Colors.white : Colors.black;

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      decoration: BoxDecoration(
        color: colors.bgCardSolid,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: ListenableBuilder(
        listenable: widget.notesService,
        builder: (context, _) {
          final allNotes = widget.notesService.notes;
          final filtered = allNotes.where((n) {
            if (_categoryFilter == 'character' && !n.isCharacterNote) return false;
            if (_categoryFilter == 'player' && n.isCharacterNote) return false;
            if (_searchQuery.isNotEmpty) {
              final q = _searchQuery.toLowerCase();
              final hit = n.title.toLowerCase().contains(q) ||
                  n.content.toLowerCase().contains(q) ||
                  n.targetKey.toLowerCase().contains(q) ||
                  n.tags.any((t) => t.toLowerCase().contains(q));
              if (!hit) return false;
            }
            return true;
          }).toList();

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.menu_book_outlined, color: colors.accentPrimary, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '对战笔记管理 (${filtered.length})',
                      style: colors.titleStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.accentPrimary,
                      foregroundColor: onAccent,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('新建', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    onPressed: () {
                      showDialog(
                        context: context,
                        builder: (_) => _NoteEditorDialog(
                          notesService: widget.notesService,
                          initialTargetKey: 'ryu',
                          initialIsCharacterNote: true,
                          initialTitle: '',
                          initialTags: const ['对策心得'],
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: Icon(Icons.close, color: colors.textSecondary),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _searchController,
                style: TextStyle(color: colors.textPrimary, fontSize: 13),
                onChanged: (v) => setState(() => _searchQuery = v.trim()),
                decoration: InputDecoration(
                  hintText: '搜索角色、对手或笔记关键字...',
                  prefixIcon: Icon(Icons.search, size: 18, color: colors.accentPrimary),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: Icon(Icons.clear, size: 16, color: colors.textSecondary),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _buildFilterChip('全部', 'all', colors),
                  _buildFilterChip('角色对策', 'character', colors),
                  _buildFilterChip('对手笔记', 'player', colors),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: widget.notesService.isLoading
                    ? Center(child: CircularProgressIndicator(color: colors.accentPrimary))
                    : filtered.isEmpty
                        ? Center(
                            child: Text(
                              '暂无符合条件的对策笔记，点击右上角“新建”开始记录',
                              style: TextStyle(color: colors.textTertiary, fontSize: 12),
                            ),
                          )
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (context, idx) {
                              final note = filtered[idx];
                              final charObj = note.isCharacterNote
                                  ? Sf6Characters.getById(note.targetKey)
                                  : null;
                              return Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: colors.bgSecondary,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: colors.borderSubtle),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (charObj != null && charObj.id != 'unknown') ...[
                                          CharacterAvatar(characterId: charObj.id, size: 28, showBorder: false),
                                          const SizedBox(width: 8),
                                        ] else ...[
                                          Icon(
                                            note.isCharacterNote ? Icons.sports_martial_arts : Icons.person_outline,
                                            color: colors.accentSecondary,
                                            size: 20,
                                          ),
                                          const SizedBox(width: 8),
                                        ],
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                note.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: colors.textPrimary,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13.5,
                                                ),
                                              ),
                                              Text(
                                                '${note.isCharacterNote ? "角色" : "对手"}: ${note.targetKey}  •  ${DateFormat('MM-dd HH:mm').format(note.updatedAt)}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(color: colors.textTertiary, fontSize: 10.5),
                                              ),
                                            ],
                                          ),
                                        ),
                                        IconButton(
                                          icon: Icon(Icons.edit_outlined, size: 18, color: colors.accentPrimary),
                                          tooltip: '编辑笔记',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () {
                                            showDialog(
                                              context: context,
                                              builder: (_) => _NoteEditorDialog(
                                                notesService: widget.notesService,
                                                existingNote: note,
                                                initialTargetKey: note.targetKey,
                                                initialIsCharacterNote: note.isCharacterNote,
                                                initialTitle: note.title,
                                                initialTags: note.tags,
                                              ),
                                            );
                                          },
                                        ),
                                        IconButton(
                                          icon: Icon(Icons.delete_outline, size: 18, color: colors.loseRed),
                                          tooltip: '删除笔记',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () async {
                                            final confirmed = await showDialog<bool>(
                                              context: context,
                                              builder: (dCtx) => AlertDialog(
                                                backgroundColor: colors.bgCardSolid,
                                                title: Text('删除笔记', style: TextStyle(color: colors.textPrimary, fontSize: 15, fontWeight: FontWeight.bold)),
                                                content: Text('确定删除「${note.title}」吗？', style: TextStyle(color: colors.textSecondary, fontSize: 13)),
                                                actions: [
                                                  TextButton(
                                                    onPressed: () => Navigator.pop(dCtx, false),
                                                    child: Text('取消', style: TextStyle(color: colors.textSecondary)),
                                                  ),
                                                  ElevatedButton(
                                                    style: ElevatedButton.styleFrom(backgroundColor: colors.loseRed, foregroundColor: Colors.white),
                                                    onPressed: () => Navigator.pop(dCtx, true),
                                                    child: const Text('删除'),
                                                  ),
                                                ],
                                              ),
                                            );
                                            if (confirmed == true) {
                                              await widget.notesService.deleteNote(note.id);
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
                                    if (note.tags.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: note.tags.map((t) {
                                          return Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: colors.accentPrimary.withOpacity(0.12),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              '#$t',
                                              style: TextStyle(color: colors.accentPrimary, fontSize: 10, fontWeight: FontWeight.bold),
                                            ),
                                          );
                                        }).toList(),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFilterChip(String label, String value, AppThemeColors colors) {
    final isSelected = _categoryFilter == value;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => setState(() => _categoryFilter = value),
      selectedColor: colors.accentPrimary.withOpacity(0.2),
      backgroundColor: colors.bgSecondary,
      side: BorderSide(color: isSelected ? colors.accentPrimary : colors.borderSubtle),
      labelStyle: TextStyle(
        color: isSelected ? colors.accentPrimary : colors.textSecondary,
        fontSize: 11.5,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
      ),
    );
  }
}
