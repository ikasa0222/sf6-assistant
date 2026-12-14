import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:sf6_tracker/models/battle_record.dart';
import 'package:sf6_tracker/models/account_profile.dart';
import 'package:sf6_tracker/core/constants/characters.dart';
import 'package:sf6_tracker/ui/widgets/character_avatar.dart';
import 'package:sf6_tracker/ui/widgets/share_battle_dialog.dart';
import 'package:sf6_tracker/services/auth_service.dart';
import 'package:sf6_tracker/services/notes_service.dart';
import 'package:sf6_tracker/core/theme/app_theme_colors.dart';
import 'package:sf6_tracker/ui/screens/social/player_profile_screen.dart';

class BattleCardItem extends StatefulWidget {
  final BattleRecord record;
  final VoidCallback? onShare;
  final VoidCallback? onAddNote;
  final AuthService? authService;
  final NotesService? notesService;
  final bool isEmbedded;
  final bool showViewProfileButton;
  final EdgeInsetsGeometry? customMargin;

  const BattleCardItem({
    super.key,
    required this.record,
    this.onShare,
    this.onAddNote,
    this.authService,
    this.notesService,
    this.isEmbedded = false,
    this.showViewProfileButton = true,
    this.customMargin,
  });

  @override
  State<BattleCardItem> createState() => _BattleCardItemState();
}

class _BattleCardItemState extends State<BattleCardItem> {
  bool _isExpanded = false;

  void _showShareDialog(BuildContext context, BattleRecord record) {
    ShareBattleDialog.show(context, record);
  }

  String _formatPlatform(String raw) {
    return PlatformType.formatPlatformBadge(raw);
  }

  void _showReplayGuideDialog(BuildContext context) {
    final colors = context.themeColors;
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: colors.bgCardSolid,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.ondemand_video, color: colors.accentPrimary, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '回放使用指南',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Text(
            '【街霸6 游戏内录像回放指引】\n\n'
            '1. 启动《街头霸王 6》主机或 PC 客户端；\n'
            '2. 在主菜单进入【多功能菜单】或【格斗中心 (Battle Hub)】；\n'
            '3. 打开【CFN (Capcom Fighters Network)】-> 选择【对战转播 / 录像】；\n'
            '4. 选择【录像搜索】并在代码框粘贴或输入您复制的 12 位录像代码；\n'
            '5. 点击确认即可立即观看该场对局的完整逐帧录像与按键输入！',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12,
              height: 1.6,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: Text('我知道了', style: TextStyle(color: colors.accentPrimary)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.themeColors;
    final r = widget.record;
    final isWin = r.isWin;
    final oppChar = Sf6Characters.getById(r.opponentCharacterId);

    final defaultMargin = widget.isEmbedded
        ? const EdgeInsets.symmetric(horizontal: 0, vertical: 4)
        : const EdgeInsets.symmetric(horizontal: 16, vertical: 6);
    final cardColor = widget.isEmbedded ? colors.bgSecondary : colors.bgCard;
    final isCompact = MediaQuery.sizeOf(context).width < 360 || widget.isEmbedded;
    final avatarSize = isCompact ? 32.0 : 40.0;
    final outerGap = isCompact ? 5.0 : 12.0;
    final innerGap = isCompact ? 4.0 : 8.0;
    final cardPadding = isCompact ? 10.0 : 12.0;

    return Container(
      margin: widget.customMargin ?? defaultMargin,
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isWin ? colors.accentTertiary.withOpacity(0.35) : colors.accentError.withOpacity(0.35),
          width: 1,
        ),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _isExpanded = !_isExpanded),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: EdgeInsets.all(cardPadding),
              child: Row(
                children: [
                  Container(
                    width: 4,
                    height: 48,
                    decoration: BoxDecoration(
                      color: isWin ? colors.accentTertiary : colors.accentError,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  SizedBox(width: outerGap),
                  Stack(
                    children: [
                      CharacterAvatar(characterId: r.playerCharacterId, size: avatarSize),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                          decoration: BoxDecoration(
                            color: r.playerControlType == 'M' ? const Color(0xFFFFC107) : const Color(0xFF2196F3),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Text(
                            r.playerControlType,
                            style: const TextStyle(color: Colors.black, fontSize: 8, fontWeight: FontWeight.w900),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(width: innerGap),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: isCompact ? 54 : 76),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            padding: EdgeInsets.symmetric(horizontal: isCompact ? 6 : 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: (isWin ? colors.winGreen : colors.loseRed).withOpacity(0.18),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              isWin ? 'WIN' : 'LOSE',
                              style: TextStyle(
                                color: isWin ? colors.accentTertiary : colors.accentError,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${r.playerScore} - ${r.opponentScore}',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: isCompact ? 14 : 16,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(width: innerGap),
                  Stack(
                    children: [
                      CharacterAvatar(characterId: r.opponentCharacterId, size: avatarSize),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                          decoration: BoxDecoration(
                            color: r.opponentControlType == 'M' ? const Color(0xFFFFC107) : const Color(0xFF2196F3),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Text(
                            r.opponentControlType,
                            style: const TextStyle(color: Colors.black, fontSize: 8, fontWeight: FontWeight.w900),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(width: outerGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.opponentFighterId.isNotEmpty ? r.opponentFighterId : '未知对手',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 6,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              oppChar.nameZh,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                            if (r.opponentMr != null && r.opponentMr! > 0)
                              Text(
                                '${r.opponentMr} MR',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.rankMaster,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: isCompact ? 4 : 6),
                  Container(
                    constraints: BoxConstraints(
                      minWidth: isCompact ? 46 : 54,
                      maxWidth: isCompact ? 60 : 92,
                    ),
                    alignment: Alignment.center,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (r.playerMrChange != 0)
                            Text(
                              '${r.playerMrChange > 0 ? '+' : ''}${r.playerMrChange} MR',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: r.playerMrChange > 0 ? colors.winGreen : colors.loseRed,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            )
                          else if (r.playerLpChange != 0)
                            Text(
                              '${r.playerLpChange > 0 ? '+' : ''}${r.playerLpChange} LP',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: r.playerLpChange > 0 ? colors.winGreen : colors.loseRed,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          const SizedBox(height: 2),
                          Text(
                            DateFormat('MM-dd').format(r.playedAt),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 10,
                              height: 1.1,
                            ),
                          ),
                          Text(
                            DateFormat('HH:mm').format(r.playedAt),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 10,
                              height: 1.1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_isExpanded) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          '模式: ${r.battleType.displayName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: colors.textSecondary, fontSize: 12),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: colors.bgSecondary,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: colors.borderSubtle),
                          ),
                          child: Text(
                            '对手平台: ${_formatPlatform(r.opponentPlatform)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: colors.accentPrimary, fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (r.opponentShortId.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: colors.bgSecondary,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: colors.borderSubtle),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () {
                                Clipboard.setData(ClipboardData(text: r.opponentShortId));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('已复制对手 Short ID: ${r.opponentShortId}'),
                                    backgroundColor: colors.winGreen,
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              },
                              child: Row(
                                children: [
                                  Icon(Icons.tag, size: 14, color: colors.accentSecondary),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      'Short ID: ${r.opponentShortId}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: colors.textSecondary, fontSize: 12),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(Icons.copy, size: 12, color: colors.textSecondary),
                                ],
                              ),
                            ),
                          ),
                          if (widget.showViewProfileButton && !widget.isEmbedded && r.opponentShortId.isNotEmpty)
                            InkWell(
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => PlayerProfileScreen(
                                      shortId: r.opponentShortId,
                                      fighterId: r.opponentFighterId,
                                      mainCharacterId: r.opponentCharacterId,
                                      lp: r.opponentLp ?? 0,
                                      mr: r.opponentMr ?? 0,
                                      platform: r.opponentPlatform,
                                      authService: widget.authService,
                                      notesService: widget.notesService,
                                    ),
                                  ),
                                );
                              },
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: colors.accentPrimary.withOpacity(0.15),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: colors.accentPrimary.withOpacity(0.5)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.person_search, size: 13, color: colors.accentPrimary),
                                    SizedBox(width: 4),
                                    Text(
                                      '查看对方资料',
                                      style: TextStyle(
                                        color: colors.accentPrimary,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (r.rounds.isNotEmpty) ...[
                    Text(
                      '回合详情 (Round Breakdown)',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: r.rounds.map((round) {
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: colors.bgSecondary,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: round.isPlayerWin ? colors.winGreen.withOpacity(0.4) : colors.loseRed.withOpacity(0.4),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'R${round.roundNum}: ',
                                style: TextStyle(color: colors.textSecondary, fontSize: 12),
                              ),
                              Text(
                                round.isPlayerWin ? '胜' : '负',
                                style: TextStyle(
                                  color: round.isPlayerWin ? colors.winGreen : colors.loseRed,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '(${round.finishType.displayName})',
                                style: TextStyle(color: colors.textSecondary, fontSize: 11),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: colors.bgSecondary,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: colors.borderSubtle),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.videocam, size: 14, color: colors.accentPrimary),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  r.replayCode.isNotEmpty ? r.replayCode : '无录像代码',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontSize: 12,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ),
                              if (r.replayCode.isNotEmpty) ...[
                                InkWell(
                                  onTap: () {
                                    Clipboard.setData(ClipboardData(text: r.replayCode));
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: const Text('录像代码已复制！在《街霸6》对战转播输入即可观看'),
                                        backgroundColor: colors.winGreen,
                                        duration: Duration(seconds: 2),
                                      ),
                                    );
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.all(2),
                                    child: Icon(Icons.copy, size: 14, color: colors.accentPrimary),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: () => _showReplayGuideDialog(context),
                                  child: Padding(
                                    padding: const EdgeInsets.all(2),
                                    child: Icon(Icons.help_outline, size: 14, color: colors.accentSecondary),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filledTonal(
                        icon: const Icon(Icons.share, size: 18),
                        style: IconButton.styleFrom(
                          backgroundColor: colors.bgSecondary,
                          foregroundColor: colors.accentPrimary,
                        ),
                        onPressed: widget.onShare ?? () => _showShareDialog(context, r),
                        tooltip: '生成战报长图',
                      ),
                      if (widget.onAddNote != null)
                        IconButton.filledTonal(
                          icon: const Icon(Icons.edit_note, size: 18),
                          style: IconButton.styleFrom(
                            backgroundColor: colors.bgSecondary,
                            foregroundColor: colors.accentSecondary,
                          ),
                          onPressed: widget.onAddNote,
                          tooltip: '添加对战笔记',
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
