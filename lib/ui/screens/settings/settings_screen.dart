import 'package:sf6_tracker/core/theme/app_theme_colors.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sf6_tracker/core/constants/characters.dart';
import 'package:sf6_tracker/core/storage/database_helper.dart';
import 'package:sf6_tracker/core/storage/secure_storage.dart';
import 'package:sf6_tracker/core/utils/app_logger.dart';
import 'package:sf6_tracker/models/app_settings.dart';
import 'package:sf6_tracker/models/account_profile.dart';
import 'package:sf6_tracker/services/auth_service.dart';
import 'package:sf6_tracker/services/backup_service.dart';
import 'package:sf6_tracker/services/battle_log_service.dart';
import 'package:sf6_tracker/services/stats_service.dart';
import 'package:sf6_tracker/services/social_service.dart';


import 'package:sf6_tracker/services/update_service.dart';
import 'package:sf6_tracker/ui/screens/auth/login_webview_screen.dart';
import 'package:sf6_tracker/ui/widgets/character_avatar.dart';
import 'package:sf6_tracker/ui/widgets/quick_sync_dialog.dart';
import 'package:sf6_tracker/ui/screens/settings/home_cards_management_screen.dart';

class SettingsScreen extends StatelessWidget {
  final AuthService authService;
  final BattleLogService? battleLogService;
  final StatsService? statsService;
  final SocialService? socialService;
  final AppSettings settings;
  final Function(AppSettings) onUpdateSettings;
  final VoidCallback? onHomeCardsChanged;

  const SettingsScreen({
    super.key,
    required this.authService,
    this.battleLogService,
    this.statsService,
    this.socialService,
    required this.settings,
    required this.onUpdateSettings,
    this.onHomeCardsChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: authService,
      builder: (context, _) {
        final activeAccount = authService.activeAccount;

        final colors = context.themeColors;

        return Scaffold(
          backgroundColor: colors.isClaudeWarm ? Colors.transparent : null,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text(
              '设置与账号管理',
              style: colors.titleStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            iconTheme: IconThemeData(color: colors.textPrimary),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 110),
            children: [
          // 1. Multi-Account Management Section
          _buildSectionHeader(context, '多账号管理与切换 (Accounts & Profiles)'),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: colors.cardDecoration(borderRadius: BorderRadius.circular(16)),
            child: Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Icon(Icons.manage_accounts, color: colors.accentPrimary, size: 18),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  '已保存的账号 (${authService.accounts.length})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: colors.textPrimary, fontWeight: FontWeight.bold, fontSize: 14),
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.add, size: 14),
                          label: Text('添加账号', style: TextStyle(fontSize: 12)),
                          style: TextButton.styleFrom(
                            foregroundColor: colors.accentPrimary,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () => _showAddAccountMenu(context),
                        ),
                      ],
                    ),
                  ),
                if (authService.accounts.isEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                      child: Column(
                        children: [
                          Text('尚未添加任何玩家账号', style: TextStyle(color: colors.textSecondary, fontSize: 12)),
                          const SizedBox(height: 8),
                          ElevatedButton.icon(
                            icon: const Icon(Icons.language, size: 16),
                            label: Text('前往网页登录官方账号'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: colors.accentPrimary,
                              foregroundColor: colors.isClaudeWarm ? Colors.white : Colors.black,
                            ),
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => LoginWebViewScreen(
                                    authService: authService,
                                    battleLogService: battleLogService,
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ] else ...[
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    itemCount: authService.accounts.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      final acc = authService.accounts[index];
                      final isActive = acc.id == activeAccount?.id;
                      final plat = acc.activePlatform;
                      final fighterName = plat?.fighterId.isNotEmpty == true ? plat!.fighterId : acc.displayName;
                      final shortId = plat?.shortId.isNotEmpty == true ? plat!.shortId : acc.capcomId;
                      final lp = plat?.currentLp ?? 0;
                      final mr = plat?.currentMr ?? 0;
                      final platName = plat?.platformType.displayName ?? 'Steam';
                      final mainChar = plat?.mainCharId.isNotEmpty == true ? plat!.mainCharId : 'luke';

                      return Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: isActive ? colors.accentPrimary.withOpacity(0.08) : colors.bgSecondary,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isActive ? colors.accentPrimary : colors.borderSubtle.withOpacity(0.5),
                            width: isActive ? 1.5 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            CharacterAvatar(characterId: mainChar, size: 36),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          fighterName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: isActive ? colors.accentPrimary : colors.textPrimary,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      if (isActive)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: colors.accentPrimary,
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            '使用中',
                                            style: TextStyle(
                                              color: colors.isClaudeWarm ? Colors.white : Colors.black,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Short ID: $shortId  •  $platName  •  ${mr > 0 ? "$mr MR" : "$lp LP"}',
                                    style: TextStyle(color: colors.textSecondary, fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                            if (!isActive) ...[
                              TextButton(
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  visualDensity: VisualDensity.compact,
                                  backgroundColor: colors.accentPrimary.withOpacity(0.15),
                                  foregroundColor: colors.accentPrimary,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                ),
                                onPressed: () async {
                                  await authService.switchAccount(acc.id);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('已切换至账号: $fighterName ($shortId)')),
                                    );
                                  }
                                },
                                child: Text('切换', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              ),
                              const SizedBox(width: 4),
                            ],
                            IconButton(
                              icon: Icon(Icons.delete_outline, size: 18, color: colors.textTertiary),
                              tooltip: '移除该账号',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              onPressed: () => _showConfirmDeleteAccountDialog(context, acc),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(height: 8),
                const Divider(height: 1),

                // Quick Silent Sync Action
                ListTile(
                  leading: Icon(Icons.sync, color: colors.accentTertiary),
                  title: Text('一键静默同步官方最新数据', style: TextStyle(color: colors.accentTertiary, fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: Text('使用已保存会话静默更新 100 场战绩、全角色积分与战队，无需重新登录', style: TextStyle(color: colors.textSecondary, fontSize: 12)),
                  onTap: () {
                    if (battleLogService != null && statsService != null && socialService != null) {
                      QuickSyncDialog.show(
                        context,
                        authService: authService,
                        battleLogService: battleLogService!,
                        statsService: statsService!,
                        socialService: socialService!,
                      );
                    }
                  },
                ),
                const Divider(height: 1),

                // Edit Profile & Quick Bind Actions
                ListTile(
                  leading: Icon(Icons.edit_note, color: colors.accentSecondary),
                  title: Text('修改当前玩家资料 (昵称/积分/平台)', style: TextStyle(color: colors.textPrimary, fontSize: 14)),
                  subtitle: Text('随时自定义当前玩家名称、Short ID 与段位积分', style: TextStyle(color: colors.textSecondary, fontSize: 12)),
                  onTap: () => _showEditProfileDialog(context),
                ),

                // Platform Switcher Chips (Steam, NS2, PSN, Xbox) + Multi-platform Binding
                if (activeAccount != null) ...[
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '当前生效的游玩平台：',
                          style: TextStyle(color: colors.textSecondary, fontSize: 12),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ...List.generate(activeAccount.linkedPlatforms.length, (index) {
                              final plat = activeAccount.linkedPlatforms[index];
                              final isSelected = activeAccount.activePlatformIndex == index;
                              return ChoiceChip(
                                label: Text(plat.platformType.displayName),
                                selected: isSelected,
                                onSelected: (_) async {
                                  await authService.switchPlatform(index);
                                },
                                selectedColor: colors.accentPrimary.withOpacity(0.25),
                                backgroundColor: colors.bgSecondary,
                                labelStyle: TextStyle(
                                  color: isSelected ? colors.accentPrimary : colors.textSecondary,
                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                  fontSize: 12,
                                ),
                              );
                            }),
                            ActionChip(
                              avatar: Icon(Icons.add_link, size: 15, color: colors.accentPrimary),
                              label: Text(
                                '+ 绑定/关联其他平台档案',
                                style: TextStyle(
                                  color: colors.accentPrimary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                              backgroundColor: colors.accentPrimary.withOpacity(0.10),
                              side: BorderSide(color: colors.accentPrimary.withOpacity(0.45)),
                              onPressed: () => _showBindPlatformDialog(context, activeAccount),
                            ),
                          ],
                        ),
                        if (activeAccount.activePlatform != null) ...[
                          const SizedBox(height: 8),
                          Builder(
                            builder: (ctx) {
                              final activePlat = activeAccount.activePlatform!;
                              final hasPlatCookie = activePlat.cookieSession.trim().isNotEmpty;
                              final hasAccountCookie = activeAccount.cookieSession.trim().isNotEmpty;
                              final sessionLabel = hasPlatCookie
                                  ? '独立平台会话已保存'
                                  : (hasAccountCookie ? '复用主账号会话' : '仅 Short ID（未保存会话）');
                              return Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    'Short ID: ${activePlat.shortId} • $sessionLabel',
                                    style: TextStyle(color: colors.textTertiary, fontSize: 11),
                                  ),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      foregroundColor: colors.accentPrimary,
                                    ),
                                    icon: const Icon(Icons.login, size: 13),
                                    label: const Text(
                                      '网页登录更新该平台会话',
                                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                                    ),
                                    onPressed: () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => LoginWebViewScreen(
                                            authService: authService,
                                            battleLogService: battleLogService,
                                            initialPlatform: activePlat.platformType,
                                            targetAccountId: activeAccount.id,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
            ),
          ),

          const SizedBox(height: 16),

          // 2. Theme & Aesthetics Section
          _buildSectionHeader(context, '界面主题与视觉美学 (Themes & Aesthetics)'),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: colors.cardDecoration(borderRadius: BorderRadius.circular(16)),
            child: Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: Row(
                    children: [
                      Icon(
                        Icons.palette_outlined,
                        color: colors.accentPrimary,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '选择应用设计系统与视觉风格',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: colors.accentPrimary.withOpacity(0.18),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          settings.themeMode == AppThemeMode.claudeWarm ? '暖纸已生效' : '电竞已生效',
                          style: TextStyle(
                            color: colors.accentPrimary,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                _buildThemeOptionTile(
                  context,
                  mode: AppThemeMode.claudeWarm,
                  title: '暖纸美学',
                  subtitle: 'Anthropic 浅色暖纸 · 莫奈流动呼吸背景 · 苹果液态玻璃悬浮 Dock · 典雅衬线标题',
                  colorPalette: const [
                    Color(0xFFFAF7F2),
                    Color(0xFFFFFFFF),
                    Color(0xFFD97757),
                    Color(0xFF3B7248),
                    Color(0xFFD97706),
                  ],
                  badgeText: '全新浅色设计',
                  badgeColor: const Color(0xFFD97757),
                ),
                Divider(height: 1, color: colors.borderSubtle),
                _buildThemeOptionTile(
                  context,
                  mode: AppThemeMode.esportsDark,
                  title: '电竞朋克',
                  subtitle: '沉浸式经典电竞暗黑底色 · 荧光青粉双色霓虹 · 苹果液态玻璃悬浮 Dock',
                  colorPalette: [
                    Color(0xFF0D0E12),
                    Color(0xFF1E212B),
                    Color(0xFF00E5FF),
                    Color(0xFFFF2A85),
                    Color(0xFFFFD600),
                  ],
                ),
              ],
            ),
            ),
          ),

          const SizedBox(height: 16),

          // 3. Feature Toggles
          _buildSectionHeader(context, '功能与展示选项 (Features)'),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: colors.cardDecoration(borderRadius: BorderRadius.circular(16)),
            child: Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.dashboard_customize_outlined, color: colors.accentPrimary),
                    title: Text('首页卡片管理', style: TextStyle(color: colors.textPrimary, fontSize: 14)),
                    subtitle: Text('自定义首页卡片显示顺序与显隐状态', style: TextStyle(color: colors.textSecondary, fontSize: 12)),
                    trailing: Icon(Icons.chevron_right, color: colors.textTertiary, size: 20),
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const HomeCardsManagementScreen(),
                        ),
                      );
                      onHomeCardsChanged?.call();
                    },
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // 3. Data & Sync
          _buildSectionHeader(context, '数据归档与系统更新 (Archive & Updates)'),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: colors.cardDecoration(borderRadius: BorderRadius.circular(16)),
            child: Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                ListTile(
                  leading: Icon(Icons.system_update_alt, color: colors.accentPrimary),
                  title: Text('检查新版本 (GitHub Releases)', style: TextStyle(color: colors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600)),
                  subtitle: Text('在线比对 GitHub 最新发布包与更新日志', style: TextStyle(color: colors.textSecondary, fontSize: 11)),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: colors.accentPrimary.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: colors.accentPrimary.withOpacity(0.4)),
                    ),
                    child: Text(AppLogger.currentAppVersion, style: TextStyle(color: colors.accentPrimary, fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                  onTap: () => _checkForUpdates(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.file_download, color: colors.accentPrimary),
                  title: Text('导出战绩与数据备份 (JSON)', style: TextStyle(color: colors.textPrimary, fontSize: 14, fontWeight: FontWeight.bold)),
                  subtitle: Text('将突破官方上限的全部对局、心得笔记与关注列表导出并分享归档', style: TextStyle(color: colors.textSecondary, fontSize: 11)),
                  onTap: () => _exportDataBackup(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.restore_page, color: colors.accentSecondary),
                  title: Text('从本地备份恢复数据 (JSON)', style: TextStyle(color: colors.accentSecondary, fontSize: 14, fontWeight: FontWeight.bold)),
                  subtitle: Text('一键读取本地备份文件或粘贴数据增量合并恢复，换机重装不丢数据', style: TextStyle(color: colors.textSecondary, fontSize: 11)),
                  onTap: () => _showImportDataModal(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.bug_report, color: colors.accentSecondary),
                  title: Text('全局抓包与流水诊断控制台', style: TextStyle(color: colors.accentSecondary, fontSize: 14, fontWeight: FontWeight.bold)),
                  subtitle: Text('查看运行日志、网页抓包与一键复制排查报告', style: TextStyle(color: colors.textSecondary, fontSize: 11)),
                  onTap: () => _showGlobalDiagnosticModal(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.delete_forever, color: colors.accentError),
                  title: Text('清空本地战绩缓存', style: TextStyle(color: colors.accentError, fontSize: 14)),
                  subtitle: Text('清理已缓存的本地对局记录与官方接口缓存（保留账号与笔记）', style: TextStyle(color: colors.textSecondary, fontSize: 11)),
                  onTap: () => _showConfirmClearCacheDialog(context),
                ),
              ],
            ),
            ),
          ),

          const SizedBox(height: 20),

          // 4. Open Source Info & Version
          Center(
            child: Text(
              '街霸6助手 ${AppLogger.currentAppVersion} (SF6 Assistant Open Source)\nPowered by Buckler\'s Boot Camp & Flutter\nDeveloper: Ayakoi',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textTertiary, fontSize: 11, height: 1.6),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  },
);
}

  void _checkForUpdates(BuildContext context) async {
    final colors = context.themeColors;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => Center(
        child: CircularProgressIndicator(color: colors.accentPrimary),
      ),
    );

    final release = await UpdateService.instance.checkForUpdates(isManual: true);
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop(); // Close spinner
    }

    if (!context.mounted) return;

    if (UpdateService.instance.errorMessage.isNotEmpty && release == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('未能连接到更新服务器，请确认 GitHub 是否有已发布的 Release 或稍后重试。'),
          backgroundColor: colors.loseRed,
          duration: const Duration(seconds: 4),
        ),
      );
    } else if (release != null && UpdateService.instance.hasNewVersion) {
      UpdateService.instance.showUpdateDialog(context, release);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('当前已是最新版本 (${AppLogger.currentAppVersion})，暂无更新！'),
          backgroundColor: colors.winGreen,
        ),
      );
    }
  }

  Widget _buildSectionHeader(BuildContext context, String title) {
    final colors = context.themeColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Text(
        title,
        style: TextStyle(
          color: colors.accentPrimary,
          fontSize: 12,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildThemeOptionTile(
    BuildContext context, {
    required AppThemeMode mode,
    required String title,
    required String subtitle,
    required List<Color> colorPalette,
    String? badgeText,
    Color? badgeColor,
  }) {
    final colors = context.themeColors;

    final isSelected = settings.themeMode == mode;
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onUpdateSettings(settings.copyWith(themeMode: mode));
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected
              ? (mode == AppThemeMode.claudeWarm
                  ? const Color(0xFFD97757).withOpacity(0.08)
                  : const Color(0xFF00E5FF).withOpacity(0.06))
              : Colors.transparent,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                isSelected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                size: 20,
                color: isSelected
                    ? (mode == AppThemeMode.claudeWarm
                        ? const Color(0xFFD97757)
                        : const Color(0xFF00E5FF))
                    : (colors.isClaudeWarm ? const Color(0xFF8C8578) : colors.textTertiary),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            color: colors.isClaudeWarm
                                ? const Color(0xFF1E1D1B)
                                : (isSelected ? const Color(0xFF00E5FF) : colors.textPrimary),
                            fontWeight: FontWeight.w900,
                            fontSize: 14.5,
                            fontFamily: colors.titleFontFamily,
                            letterSpacing: colors.isClaudeWarm ? -0.2 : 0.3,
                          ),
                        ),
                      ),
                      if (badgeText != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: (badgeColor ?? const Color(0xFFD97757)).withOpacity(0.18),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: (badgeColor ?? const Color(0xFFD97757)).withOpacity(0.4),
                            ),
                          ),
                          child: Text(
                            badgeText,
                            style: TextStyle(
                              color: badgeColor ?? const Color(0xFFD97757),
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: colors.isClaudeWarm
                          ? const Color(0xFF524E46)
                          : colors.textSecondary,
                      fontSize: 11.5,
                      height: 1.4,
                      fontWeight: colors.isClaudeWarm ? FontWeight.w500 : FontWeight.normal,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: colorPalette.map((c) {
                      return Container(
                        width: 14,
                        height: 14,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white24, width: 1),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showConfirmClearCacheDialog(BuildContext context) {
    final colors = context.themeColors;
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: colors.bgCardSolid,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.borderSubtle),
        ),
        title: Row(
          children: [
            Icon(Icons.delete_forever, color: colors.accentError),
            const SizedBox(width: 8),
            Text('清空本地战绩缓存', style: TextStyle(color: colors.textPrimary, fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Text(
          '确认清空本地战绩与缓存数据吗？\n\n将会清理：\n• 本地对战记录 (battle_records)\n• 官方全生涯克制缓存 (official_rival_matchups)\n• 好友/战队/五维能力/时长/角色积分缓存及图片内存缓存\n\n将会保留：\n• 已登录账号与会话\n• 个人对战对策笔记 (player_notes)',
          style: TextStyle(color: colors.textSecondary, fontSize: 12.5, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text('取消', style: TextStyle(color: colors.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.accentError,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(dialogCtx);
              final dbCleared = await DatabaseHelper.instance.clearCachedBattleData();
              final prefsCleared = await StorageService.instance.clearCachedApiPrefs();
              PaintingBinding.instance.imageCache.clear();
              PaintingBinding.instance.imageCache.clearLiveImages();

              battleLogService?.clear();
              statsService?.clear();
              socialService?.clear();

              final activePlat = authService.activePlatform;
              if (activePlat != null) {
                await battleLogService?.loadRecords(
                  shortId: activePlat.shortId,
                  platform: activePlat.platformType.code,
                  fighterId: activePlat.fighterId,
                  lp: activePlat.currentLp,
                  mr: activePlat.currentMr,
                  mainCharId: activePlat.mainCharId,
                  clubName: activePlat.clubName,
                  characterUsages: activePlat.characterUsages,
                );
                await statsService?.loadStats(
                  shortId: activePlat.shortId,
                  platform: activePlat.platformType.code,
                );
                await socialService?.loadSocialData(
                  clubName: activePlat.clubName,
                  shortId: activePlat.shortId,
                  platform: activePlat.platformType.code,
                );
              }

              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      '已清空 ${dbCleared.battleRecords} 条对战缓存、${dbCleared.rivalMatchups} 条克制表与 $prefsCleared 项本地缓存（账号与笔记已保留）',
                    ),
                    backgroundColor: colors.winGreen,
                  ),
                );
              }
            },
            child: const Text('确认清空', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showEditProfileDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => _SettingsEditProfileDialog(
        authService: authService,
        battleLogService: battleLogService,
      ),
    );
  }

  void _showAddAccountMenu(BuildContext context) {
    final colors = context.themeColors;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: colors.bgCardSolid,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colors.borderSubtle, width: 1.5),
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.person_add, color: colors.accentPrimary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '添加玩家账号',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          fontFamily: colors.titleFontFamily,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: colors.accentPrimary.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(Icons.language, color: colors.accentPrimary, size: 22),
                  ),
                  title: Text('通过网页登录官方卡普空账号', style: TextStyle(color: colors.textPrimary, fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: Text('支持多账号同时共存，登录后自动嗅探抓取 100 场战绩与官方全量数据', style: TextStyle(color: colors.textSecondary, fontSize: 11)),
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => LoginWebViewScreen(
                          authService: authService,
                          battleLogService: battleLogService,
                        ),
                      ),
                    );
                  },
                ),
                Divider(color: colors.borderSubtle),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: colors.accentWarning.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(Icons.tag, color: colors.accentWarning, size: 22),
                  ),
                  title: Text('通过 10 位 Short ID 快速绑定', style: TextStyle(color: colors.textPrimary, fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: Text('无需密码即可快速添加并绑定其他玩家或小号', style: TextStyle(color: colors.textSecondary, fontSize: 11)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showQuickBindDialog(context);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showConfirmDeleteAccountDialog(BuildContext context, CapcomAccount acc) {
    final colors = context.themeColors;
    final name = acc.activePlatform?.fighterId.isNotEmpty == true ? acc.activePlatform!.fighterId : acc.displayName;
    final sid = acc.activePlatform?.shortId.isNotEmpty == true ? acc.activePlatform!.shortId : acc.capcomId;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          backgroundColor: colors.bgCardSolid,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: colors.borderSubtle),
          ),
          title: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: colors.loseRed),
              const SizedBox(width: 8),
              Text('移除账号确认', style: TextStyle(color: colors.textPrimary, fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: Text(
            '确定要从本机移除账号 [$name] (Short ID: $sid) 吗？\n\n提示：该账号已保存在本地数据库中的对战历史、胜率记录不会丢失，再次添加该 Short ID 时即可重新读取。',
            style: TextStyle(color: colors.textSecondary, fontSize: 13, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: Text('取消', style: TextStyle(color: colors.textSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.loseRed,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(dialogCtx);
                await authService.logoutAccount(acc.id);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('已从本机移除账号: $name'), backgroundColor: colors.loseRed),
                  );
                }
              },
              child: const Text('确认移除', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  void _showQuickBindDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => _SettingsQuickBindDialog(authService: authService),
    );
  }

  void _showGlobalDiagnosticModal(BuildContext context) async {
    final colors = context.themeColors;
    final activeAccount = authService.activeAccount;
    final activePlatform = authService.activePlatform;
    final dbRecords = await DatabaseHelper.instance.getBattleRecords(
      shortId: activePlatform?.shortId ?? '',
      platform: activePlatform?.platformType.code ?? '',
    );

    if (!context.mounted) return;

    String selectedFilter = 'ALL';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalContext, setModalState) {
            final logs = AppLogger.instance.getLogsByLevel(selectedFilter);
            final errorWarnCount = AppLogger.instance.errorCount + AppLogger.instance.warnCount;
            final syncCount = AppLogger.instance.syncCount;
            final netCount = AppLogger.instance.netCount;

            final conciseSummary = AppLogger.instance.buildConciseDiagnosticSummary(
              activeAccountName: activeAccount?.displayName ?? '未登录',
              activePlatformName: activePlatform?.platformType.displayName ?? '未选择',
              activeShortId: activePlatform?.shortId ?? '无',
              activeLp: activePlatform?.currentLp ?? 0,
              activeMr: activePlatform?.currentMr ?? 0,
              clubName: activePlatform?.clubName ?? '',
              dbBattleRecordsCount: dbRecords.length,
            );

            final fullReport = AppLogger.instance.buildComprehensiveReport(
              activeAccountName: activeAccount?.displayName ?? '未登录',
              activePlatformName: activePlatform?.platformType.displayName ?? '未选择',
              activeShortId: activePlatform?.shortId ?? '无',
              activeLp: activePlatform?.currentLp ?? 0,
              activeMr: activePlatform?.currentMr ?? 0,
              clubName: activePlatform?.clubName ?? '',
              dbBattleRecordsCount: dbRecords.length,
            );

            return Container(
              height: MediaQuery.of(context).size.height * 0.85,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.bgCardSolid,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                border: Border.all(color: colors.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Title & Action Header
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.monitor_heart, color: colors.accentWarning, size: 22),
                          const SizedBox(width: 8),
                          Text(
                            '运行黑匣子与诊断日志',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: colors.textPrimary,
                              fontFamily: colors.titleFontFamily,
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          IconButton(
                            icon: Icon(Icons.delete_sweep, color: colors.textTertiary, size: 20),
                            tooltip: '清空历史日志',
                            onPressed: () {
                              AppLogger.instance.clear();
                              setModalState(() {});
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: const Text('已清空运行日志缓存'), backgroundColor: colors.accentPrimary, duration: const Duration(seconds: 1)),
                              );
                            },
                          ),
                          IconButton(
                            icon: Icon(Icons.close, color: colors.textSecondary),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Filter Chips
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildLogFilterChip(
                          context,
                          '全部 (${AppLogger.instance.logs.length})',
                          selectedFilter == 'ALL',
                          () => setModalState(() => selectedFilter = 'ALL'),
                        ),
                        const SizedBox(width: 6),
                        _buildLogFilterChip(
                          context,
                          '异常/警告 ($errorWarnCount)',
                          selectedFilter == 'ISSUES',
                          () => setModalState(() => selectedFilter = 'ISSUES'),
                          alertColor: colors.loseRed,
                        ),
                        const SizedBox(width: 6),
                        _buildLogFilterChip(
                          context,
                          '同步流水 ($syncCount)',
                          selectedFilter == 'SYNC',
                          () => setModalState(() => selectedFilter = 'SYNC'),
                          alertColor: colors.winGreen,
                        ),
                        const SizedBox(width: 6),
                        _buildLogFilterChip(
                          context,
                          '网络抓包 ($netCount)',
                          selectedFilter == 'NET',
                          () => setModalState(() => selectedFilter = 'NET'),
                          alertColor: colors.accentPrimary,
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 18, color: colors.borderSubtle),

                  // Log Entries List
                  Expanded(
                    child: logs.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.check_circle_outline, size: 48, color: colors.winGreen.withOpacity(0.5)),
                                const SizedBox(height: 8),
                                Text('当前分类下暂无日志记录，运行良好', style: TextStyle(color: colors.textTertiary, fontSize: 13)),
                              ],
                            ),
                          )
                        : ListView.separated(
                            itemCount: logs.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 6),
                            itemBuilder: (c, idx) {
                              final entry = logs[idx];
                              Color badgeColor;
                              Color badgeBg;
                              switch (entry.level) {
                                case 'ERROR':
                                  badgeColor = colors.loseRed;
                                  badgeBg = colors.loseRed.withOpacity(0.18);
                                  break;
                                case 'WARN':
                                  badgeColor = colors.accentWarning;
                                  badgeBg = colors.accentWarning.withOpacity(0.18);
                                  break;
                                case 'SYNC':
                                  badgeColor = colors.winGreen;
                                  badgeBg = colors.winGreen.withOpacity(0.18);
                                  break;
                                case 'NET':
                                  badgeColor = colors.accentPrimary;
                                  badgeBg = colors.accentPrimary.withOpacity(0.18);
                                  break;
                                default:
                                  badgeColor = colors.textSecondary;
                                  badgeBg = colors.bgSecondary;
                              }

                              final timeStr = DateFormat('HH:mm:ss.SSS').format(entry.timestamp);

                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                decoration: BoxDecoration(
                                  color: colors.bgSecondary,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: badgeColor.withOpacity(0.25)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                          decoration: BoxDecoration(
                                            color: badgeBg,
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            entry.level,
                                            style: TextStyle(color: badgeColor, fontSize: 9.5, fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          '[$timeStr]',
                                          style: TextStyle(color: colors.textTertiary, fontSize: 10.5, fontFamily: 'monospace'),
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            entry.tag,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(color: colors.textSecondary, fontSize: 11, fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    SelectableText(
                                      entry.message,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: entry.level == 'ERROR' ? colors.loseRed : colors.textPrimary,
                                        fontFamily: 'monospace',
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 10),

                  // Bottom Action Buttons: Quick Summary (Recommended) & Full Blackbox
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.content_paste_go, color: Colors.black, size: 16),
                          label: const Text('复制精简诊断报告 (发给开发)', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 12.5)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colors.accentWarning,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: conciseSummary));
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: const Text('已复制精简诊断报告！内容精炼，无冗余刷屏，可直接发给开发排查。'), backgroundColor: colors.winGreen),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: OutlinedButton.icon(
                          icon: Icon(Icons.copy_all, size: 15, color: colors.accentPrimary),
                          label: Text('复制全量黑匣子', style: TextStyle(color: colors.accentPrimary, fontSize: 11.5)),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: colors.accentPrimary),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: fullReport));
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: const Text('已复制全量黑匣子流水日志！'), backgroundColor: colors.accentPrimary),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildLogFilterChip(
    BuildContext context,
    String label,
    bool isSelected,
    VoidCallback onSelected, {
    Color? alertColor,
  }) {
    final colors = context.themeColors;
    final activeColor = alertColor ?? colors.accentPrimary;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => onSelected(),
      selectedColor: activeColor.withOpacity(0.25),
      backgroundColor: colors.bgSecondary,
      labelStyle: TextStyle(
        color: isSelected ? activeColor : colors.textSecondary,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: 11.5,
      ),
    );
  }

  Future<void> _exportDataBackup(BuildContext context) async {
    final colors = context.themeColors;
    final activePlat = authService.activePlatform;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Center(
        child: Card(
          color: colors.bgCardSolid,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: colors.borderSubtle)),
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: colors.accentPrimary),
                const SizedBox(height: 16),
                Text('正在导出全量战绩与笔记备份...', style: TextStyle(color: colors.textPrimary)),
              ],
            ),
          ),
        ),
      ),
    );

    final res = await BackupService.instance.exportBackup(
      shortId: activePlat?.shortId,
      platform: activePlat?.platformType.code,
    );
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop(); // dismiss loading dialog

    if (res.success) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: colors.bgCardSolid,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: colors.borderSubtle),
          ),
          title: Row(
            children: [
              Icon(Icons.check_circle, color: colors.winGreen),
              const SizedBox(width: 8),
              Text('本地备份导出成功', style: TextStyle(color: colors.textPrimary, fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('已成功备份归档 ${res.recordCount} 局历史对战 (含突破官方限制的无限记录) 及 ${res.noteCount} 条心得笔记。',
                  style: TextStyle(color: colors.textPrimary, fontSize: 13, height: 1.4)),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.bgSecondary,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colors.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('文件保存位置：', style: TextStyle(color: colors.textSecondary, fontSize: 11)),
                    const SizedBox(height: 4),
                    SelectableText(
                      res.filePath,
                      style: TextStyle(color: colors.accentPrimary, fontSize: 11, fontFamily: 'monospace'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text('文件已保存至手机存储，并已调起系统分享。你可将备份文件通过微信、QQ、网盘或邮件长期归档。',
                  style: TextStyle(color: colors.textTertiary, fontSize: 11, height: 1.3)),
            ],
          ),
          actions: [
            TextButton.icon(
              icon: Icon(Icons.share, size: 16, color: colors.accentPrimary),
              label: Text('再次分享 / 另存为', style: TextStyle(color: colors.accentPrimary)),
              onPressed: () {
                Share.shareXFiles([XFile(res.filePath)], text: '街霸6助手战绩备份');
              },
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.accentPrimary,
                foregroundColor: colors.isClaudeWarm ? Colors.white : Colors.black,
              ),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('确定', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导出失败: ${res.errorMessage}'), backgroundColor: colors.loseRed),
      );
    }
  }

  Future<void> _showBindPlatformDialog(
    BuildContext context,
    CapcomAccount activeAccount,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _SettingsBindPlatformDialog(
        authService: authService,
        battleLogService: battleLogService,
        activeAccount: activeAccount,
      ),
    );
  }

  Future<void> _showImportDataModal(BuildContext context) async {
    final files = await BackupService.instance.listLocalBackups();
    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ImportBackupModalSheet(
        files: files,
        authService: authService,
        battleLogService: battleLogService,
        statsService: statsService,
        socialService: socialService,
        onSettingsReloaded: onUpdateSettings,
      ),
    );
  }
}

class _SettingsEditProfileDialog extends StatefulWidget {
  final AuthService authService;
  final BattleLogService? battleLogService;

  const _SettingsEditProfileDialog({
    required this.authService,
    this.battleLogService,
  });

  @override
  State<_SettingsEditProfileDialog> createState() => _SettingsEditProfileDialogState();
}

class _SettingsEditProfileDialogState extends State<_SettingsEditProfileDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _shortIdController;
  late final TextEditingController _lpController;
  late final TextEditingController _mrController;
  late PlatformType _selectedPlatform;
  late String _selectedMainCharId;

  @override
  void initState() {
    super.initState();
    final activePlat = widget.authService.activePlatform;
    _nameController = TextEditingController(text: activePlat?.fighterId ?? '');
    _shortIdController = TextEditingController(text: activePlat?.shortId ?? '');
    _lpController = TextEditingController(text: '${activePlat?.currentLp ?? 0}');
    _mrController = TextEditingController(text: '${activePlat?.currentMr ?? 0}');
    _selectedPlatform = activePlat?.platformType ?? PlatformType.steam;
    final rawChar = activePlat?.mainCharId.isNotEmpty == true ? activePlat!.mainCharId : 'ryu';
    _selectedMainCharId = Sf6Characters.all.any((c) => c.id == rawChar) ? rawChar : 'ryu';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _shortIdController.dispose();
    _lpController.dispose();
    _mrController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.themeColors;
    final activePlat = widget.authService.activePlatform;
    final guardedCharId = Sf6Characters.all.any((c) => c.id == _selectedMainCharId)
        ? _selectedMainCharId
        : 'ryu';

    return AlertDialog(
      backgroundColor: colors.bgCardSolid,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.borderSubtle),
      ),
      title: Row(
        children: [
          Icon(Icons.edit, color: colors.accentPrimary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '修改玩家资料与主用角色',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colors.textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameController,
              decoration: InputDecoration(
                labelText: '玩家昵称 (Fighter ID)',
                prefixIcon: Icon(Icons.person, size: 20, color: colors.accentPrimary),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _shortIdController,
              decoration: InputDecoration(
                labelText: 'Short ID (个人主页 10 位识别码)',
                prefixIcon: Icon(Icons.tag, size: 20, color: colors.accentWarning),
              ),
            ),
            const SizedBox(height: 12),
            Text('选择主玩角色 (Main Character)：', style: TextStyle(color: colors.textSecondary, fontSize: 12, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: colors.bgSecondary,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colors.borderSubtle),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: guardedCharId,
                  isExpanded: true,
                  dropdownColor: colors.bgCardSolid,
                  items: Sf6Characters.all.map((c) {
                    return DropdownMenuItem<String>(
                      value: c.id,
                      child: Row(
                        children: [
                          CharacterAvatar(characterId: c.id, size: 26, showBorder: false),
                          const SizedBox(width: 8),
                          Text(c.nameZh, style: TextStyle(color: colors.textPrimary, fontSize: 13, fontWeight: FontWeight.bold)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '(${c.archetype})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: colors.textTertiary, fontSize: 10),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _selectedMainCharId = val;
                        final usages = widget.battleLogService?.userProfile?.characterUsages ?? [];
                        final match = usages.where((u) => u.characterId.toLowerCase() == val.toLowerCase()).toList();
                        if (match.isNotEmpty && (match.first.lp > 0 || match.first.mr > 0)) {
                          _lpController.text = '${match.first.lp}';
                          _mrController.text = '${match.first.mr}';
                        }
                      });
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _lpController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '当前 LP 积分'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _mrController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '当前 MR 评分'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text('选择游玩平台：', style: TextStyle(color: colors.textSecondary, fontSize: 12, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: PlatformType.values.map((p) {
                final isSelected = _selectedPlatform == p;
                return ChoiceChip(
                  label: Text(p.displayName),
                  selected: isSelected,
                  onSelected: (_) => setState(() => _selectedPlatform = p),
                  selectedColor: colors.accentPrimary.withOpacity(0.25),
                  backgroundColor: colors.bgSecondary,
                  labelStyle: TextStyle(
                    color: isSelected ? colors.accentPrimary : colors.textSecondary,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    fontSize: 12,
                  ),
                );
              }).toList(),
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
            foregroundColor: colors.isClaudeWarm ? Colors.white : Colors.black,
          ),
          onPressed: () async {
            final newSid = _shortIdController.text.trim().isNotEmpty ? _shortIdController.text.trim() : (activePlat?.shortId ?? '');
            final newName = _nameController.text.trim().isNotEmpty
                ? _nameController.text.trim()
                : (activePlat?.fighterId.isNotEmpty == true ? activePlat!.fighterId : (newSid.isNotEmpty ? '玩家_$newSid' : '未命名玩家'));
            final newLp = int.tryParse(_lpController.text.trim()) ?? (activePlat?.currentLp ?? 0);
            final newMr = int.tryParse(_mrController.text.trim()) ?? (activePlat?.currentMr ?? 0);

            await widget.authService.updateActiveProfile(
              fighterId: newName,
              shortId: newSid,
              platformType: _selectedPlatform,
              lp: newLp,
              mr: newMr,
              mainCharId: guardedCharId,
              clubName: activePlat?.clubName,
              characterUsages: activePlat?.characterUsages,
            );

            if (!context.mounted) return;
            Navigator.pop(context);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('已成功更新玩家档案：$newName (主用角色: ${Sf6Characters.getById(guardedCharId).nameZh})'),
                backgroundColor: colors.winGreen,
              ),
            );
          },
          child: const Text('保存修改', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}

class _SettingsQuickBindDialog extends StatefulWidget {
  final AuthService authService;

  const _SettingsQuickBindDialog({required this.authService});

  @override
  State<_SettingsQuickBindDialog> createState() => _SettingsQuickBindDialogState();
}

class _SettingsQuickBindDialogState extends State<_SettingsQuickBindDialog> {
  final TextEditingController _controller = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _lpController = TextEditingController(text: '0');
  final TextEditingController _mrController = TextEditingController(text: '0');
  PlatformType _selectedPlatform = PlatformType.steam;

  @override
  void dispose() {
    _controller.dispose();
    _nameController.dispose();
    _lpController.dispose();
    _mrController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.themeColors;

    return AlertDialog(
      backgroundColor: colors.bgCardSolid,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.borderSubtle),
      ),
      title: Row(
        children: [
          Icon(Icons.person_add, color: colors.accentPrimary),
          const SizedBox(width: 8),
          Text('绑定玩家 Short ID / 链接', style: TextStyle(color: colors.textPrimary, fontSize: 16, fontWeight: FontWeight.bold)),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '输入 10 位 Short ID 或粘贴个人主页 URL：',
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _controller,
              decoration: const InputDecoration(
                labelText: 'Short ID 或个人主页网址',
                hintText: '例如 1234567890 或 https://.../profile/1234567890',
              ),
              onChanged: (val) {
                final reg = RegExp(r'/profile/(\d+)');
                final match = reg.firstMatch(val);
                if (match != null) {
                  _controller.text = match.group(1)!;
                }
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: '玩家昵称 (Fighter ID)',
                hintText: '输入你的游戏内昵称',
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _lpController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '当前 LP 积分',
                      hintText: '0',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _mrController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '当前 MR 评分',
                      hintText: '0',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text('选择游玩平台：', style: TextStyle(color: colors.textSecondary, fontSize: 12)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: PlatformType.values.map((p) {
                final isSelected = _selectedPlatform == p;
                return ChoiceChip(
                  label: Text(p.displayName),
                  selected: isSelected,
                  onSelected: (_) => setState(() => _selectedPlatform = p),
                  selectedColor: colors.accentPrimary.withOpacity(0.25),
                  backgroundColor: colors.bgSecondary,
                  labelStyle: TextStyle(
                    color: isSelected ? colors.accentPrimary : colors.textSecondary,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    fontSize: 12,
                  ),
                );
              }).toList(),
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
            foregroundColor: colors.isClaudeWarm ? Colors.white : Colors.black,
          ),
          onPressed: () async {
            final input = _controller.text.trim();
            final reg = RegExp(r'(\d{8,12})');
            final match = reg.firstMatch(input);
            final extractedId = match != null ? match.group(1)! : input;
            if (!RegExp(r'^\d{8,12}$').hasMatch(extractedId)) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('请输入有效的 8-12 位数字 Short ID 或个人主页 URL')),
              );
              return;
            }
            final lpVal = int.tryParse(_lpController.text.trim()) ?? 0;
            final mrVal = int.tryParse(_mrController.text.trim()) ?? 0;
            final fighterName = _nameController.text.trim().isNotEmpty
                ? _nameController.text.trim()
                : '玩家_$extractedId';

            await widget.authService.addAccountFromShortId(
              shortId: extractedId,
              fighterId: fighterName,
              platformType: _selectedPlatform,
              lp: lpVal,
              mr: mrVal,
            );
            if (!context.mounted) return;
            Navigator.pop(context);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('已成功绑定玩家: $fighterName (Short ID: $extractedId)'),
                backgroundColor: colors.winGreen,
              ),
            );
          },
          child: const Text('确认绑定', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}

class _ImportBackupModalSheet extends StatefulWidget {
  final List<File> files;
  final AuthService authService;
  final BattleLogService? battleLogService;
  final StatsService? statsService;
  final SocialService? socialService;
  final Function(AppSettings) onSettingsReloaded;

  const _ImportBackupModalSheet({
    required this.files,
    required this.authService,
    this.battleLogService,
    this.statsService,
    this.socialService,
    required this.onSettingsReloaded,
  });

  @override
  State<_ImportBackupModalSheet> createState() => _ImportBackupModalSheetState();
}

class _ImportBackupModalSheetState extends State<_ImportBackupModalSheet> {
  final TextEditingController _pasteController = TextEditingController();

  @override
  void dispose() {
    _pasteController.dispose();
    super.dispose();
  }

  Future<void> _handleImportResult(ImportResult res) async {
    final colors = context.themeColors;
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    if (res.success) {
      await widget.authService.initialize();
      final restoredSettings = await StorageService.instance.getSettings();
      widget.onSettingsReloaded(restoredSettings);

      final activePlat = widget.authService.activePlatform;
      if (activePlat != null) {
        await widget.battleLogService?.loadRecords(
          shortId: activePlat.shortId,
          platform: activePlat.platformType.code,
          fighterId: activePlat.fighterId,
          lp: activePlat.currentLp,
          mr: activePlat.currentMr,
          mainCharId: activePlat.mainCharId,
          clubName: activePlat.clubName,
          characterUsages: activePlat.characterUsages,
        );
        await widget.statsService?.loadStats(
          shortId: activePlat.shortId,
          platform: activePlat.platformType.code,
        );
        await widget.socialService?.loadSocialData(
          clubName: activePlat.clubName,
          shortId: activePlat.shortId,
          platform: activePlat.platformType.code,
        );
      }
      messenger.showSnackBar(
        SnackBar(content: Text(res.message), backgroundColor: colors.winGreen),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(content: Text(res.message), backgroundColor: colors.loseRed),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.themeColors;

    return Container(
      height: MediaQuery.of(context).size.height * 0.75,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.bgCardSolid,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          Row(
            children: [
              Icon(Icons.restore, color: colors.accentPrimary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '从本地备份恢复战绩与数据',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    fontFamily: colors.titleFontFamily,
                  ),
                ),
              ),
              IconButton(
                icon: Icon(Icons.close, color: colors.textTertiary),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '支持选择本地 SF6_Assistant_Backups 目录中的备份文件一键恢复，或直接粘贴 JSON 文本。导入采用增量合并，不会丢失现有对战。',
            style: TextStyle(color: colors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 14),
          Text('已发现的本地备份文件：', style: TextStyle(color: colors.accentPrimary, fontSize: 12, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          if (widget.files.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.bgSecondary,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text('暂未检测到历史导出备份，可在上方点击“导出战绩与数据备份”先建立备份。', style: TextStyle(color: colors.textSecondary, fontSize: 11)),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: widget.files.length,
                separatorBuilder: (_, __) => Divider(height: 1, color: colors.borderSubtle),
                itemBuilder: (c, idx) {
                  final f = widget.files[idx];
                  final fileName = f.path.split(Platform.pathSeparator).last;
                  final sizeKb = (f.lengthSync() / 1024).toStringAsFixed(1);
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.description, color: colors.accentWarning, size: 20),
                    title: Text(fileName, style: TextStyle(color: colors.textPrimary, fontSize: 12, fontWeight: FontWeight.bold)),
                    subtitle: Text('$sizeKb KB • 点击立即恢复', style: TextStyle(color: colors.textTertiary, fontSize: 10)),
                    trailing: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.accentPrimary,
                        foregroundColor: colors.isClaudeWarm ? Colors.white : Colors.black,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        minimumSize: Size.zero,
                      ),
                      child: const Text('导入', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      onPressed: () async {
                        final res = await BackupService.instance.importBackupFromFile(f);
                        await _handleImportResult(res);
                      },
                    ),
                  );
                },
              ),
            ),
          const SizedBox(height: 14),
          Text('或直接粘贴备份 JSON 文本：', style: TextStyle(color: colors.accentWarning, fontSize: 12, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          TextField(
            controller: _pasteController,
            maxLines: 3,
            style: TextStyle(color: colors.textPrimary, fontSize: 11, fontFamily: 'monospace'),
            decoration: InputDecoration(
              hintText: '在此粘贴导出的 JSON 数据文本...',
              hintStyle: TextStyle(color: colors.textTertiary, fontSize: 11),
              filled: true,
              fillColor: colors.bgSecondary,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: colors.borderSubtle)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: colors.borderSubtle)),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.winGreen,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: const Icon(Icons.file_upload, size: 18),
              label: const Text('解析并合并导入粘贴的数据', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              onPressed: () async {
                final textVal = _pasteController.text.trim();
                if (textVal.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('请先粘贴备份 JSON 内容')),
                  );
                  return;
                }
                final res = await BackupService.instance.importBackupJson(textVal);
                await _handleImportResult(res);
              },
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _SettingsBindPlatformDialog extends StatefulWidget {
  final AuthService authService;
  final BattleLogService? battleLogService;
  final CapcomAccount activeAccount;

  const _SettingsBindPlatformDialog({
    required this.authService,
    this.battleLogService,
    required this.activeAccount,
  });

  @override
  State<_SettingsBindPlatformDialog> createState() =>
      _SettingsBindPlatformDialogState();
}

class _SettingsBindPlatformDialogState
    extends State<_SettingsBindPlatformDialog> {
  late final TextEditingController _shortIdController;
  late final TextEditingController _fighterIdController;
  late PlatformType _selectedPlatform;
  late bool _reuseCurrentCookie;
  bool _overwriteExistingCookie = false;

  PlatformProfile? _findLinkedPlatform(PlatformType type) {
    for (final p in widget.activeAccount.linkedPlatforms) {
      if (p.platformType == type) return p;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final linkedTypes =
        widget.activeAccount.linkedPlatforms.map((p) => p.platformType).toSet();
    _selectedPlatform = PlatformType.values.firstWhere(
      (t) => !linkedTypes.contains(t),
      orElse: () => PlatformType.steam,
    );
    final existing = _findLinkedPlatform(_selectedPlatform);
    _shortIdController = TextEditingController(text: existing?.shortId ?? '');
    _fighterIdController = TextEditingController(
      text: existing?.fighterId ?? widget.activeAccount.displayName,
    );
    _reuseCurrentCookie =
        widget.activeAccount.effectiveCookieSession.trim().isNotEmpty;
    _overwriteExistingCookie = false;
  }

  @override
  void dispose() {
    _shortIdController.dispose();
    _fighterIdController.dispose();
    super.dispose();
  }

  void _onSelectPlatform(PlatformType platform) {
    final existing = _findLinkedPlatform(platform);
    setState(() {
      _selectedPlatform = platform;
      _overwriteExistingCookie = false;
      if (existing != null) {
        _shortIdController.text = existing.shortId;
        _fighterIdController.text = existing.fighterId;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.themeColors;
    final existingSelected = _findLinkedPlatform(_selectedPlatform);
    final hasOwnExistingCookie = existingSelected != null &&
        existingSelected.cookieSession.trim().isNotEmpty;
    final hasSession =
        widget.activeAccount.effectiveCookieSession.trim().isNotEmpty;

    return AlertDialog(
      backgroundColor: colors.bgCardSolid,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.borderSubtle),
      ),
      title: Row(
        children: [
          Icon(Icons.add_link, color: colors.accentPrimary, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '绑定/关联其他平台档案',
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '为当前账号（${widget.activeAccount.displayName}）新增或更新其他游玩平台的档案与 Short ID：',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '选择目标平台',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: PlatformType.values.map((p) {
                final isSelected = _selectedPlatform == p;
                final isLinked = _findLinkedPlatform(p) != null;
                return ChoiceChip(
                  label: Text('${p.displayName}${isLinked ? ' (已绑定)' : ''}'),
                  selected: isSelected,
                  onSelected: (_) => _onSelectPlatform(p),
                  selectedColor: colors.accentPrimary.withOpacity(0.25),
                  backgroundColor: colors.bgSecondary,
                  labelStyle: TextStyle(
                    color: isSelected
                        ? colors.accentPrimary
                        : colors.textSecondary,
                    fontWeight:
                        isSelected ? FontWeight.bold : FontWeight.normal,
                    fontSize: 12,
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _shortIdController,
              style: TextStyle(color: colors.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                labelText: '目标平台 Short ID 或主页链接',
                labelStyle: TextStyle(color: colors.textSecondary, fontSize: 12),
                hintText: '例如 2332899051 或 /profile/2332899051',
                hintStyle: TextStyle(color: colors.textTertiary, fontSize: 11),
                filled: true,
                fillColor: colors.bgSecondary,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: colors.borderSubtle),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: colors.borderSubtle),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _fighterIdController,
              style: TextStyle(color: colors.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                labelText: '该平台 Fighter ID (可选)',
                labelStyle: TextStyle(color: colors.textSecondary, fontSize: 12),
                hintText: '留空则沿用当前账号昵称',
                hintStyle: TextStyle(color: colors.textTertiary, fontSize: 11),
                filled: true,
                fillColor: colors.bgSecondary,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: colors.borderSubtle),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: colors.borderSubtle),
                ),
              ),
            ),
            if (hasOwnExistingCookie) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: colors.bgSecondary,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.borderSubtle),
                ),
                child: hasSession
                    ? Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '使用当前账号会话覆盖现有会话',
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '关闭时默认保留该平台现有独立会话，仅更新档案信息',
                                  style: TextStyle(
                                    color: colors.textTertiary,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: _overwriteExistingCookie,
                            activeThumbColor: colors.accentPrimary,
                            onChanged: (v) =>
                                setState(() => _overwriteExistingCookie = v),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          Icon(
                            Icons.verified_user_outlined,
                            color: colors.accentPrimary,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '保留该平台现有独立会话',
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '当前未改动会话凭证，保存仅更新平台档案信息',
                                  style: TextStyle(
                                    color: colors.textTertiary,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
            ] else if (hasSession) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: colors.bgSecondary,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.borderSubtle),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '复用当前账号登录会话 (Cookie)',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '切至该平台时可自动静默同步官方战绩',
                            style: TextStyle(
                              color: colors.textTertiary,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: _reuseCurrentCookie,
                      activeColor: colors.accentPrimary,
                      onChanged: (v) => setState(() => _reuseCurrentCookie = v),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('取消', style: TextStyle(color: colors.textSecondary)),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.accentPrimary,
            side: BorderSide(color: colors.accentPrimary.withOpacity(0.5)),
          ),
          icon: const Icon(Icons.login, size: 15),
          label: const Text('网页登录绑定会话', style: TextStyle(fontSize: 12)),
          onPressed: () {
            final navigator = Navigator.of(context);
            navigator.pop();
            navigator.push(
              MaterialPageRoute(
                builder: (_) => LoginWebViewScreen(
                  authService: widget.authService,
                  battleLogService: widget.battleLogService,
                  initialPlatform: _selectedPlatform,
                  targetAccountId: widget.activeAccount.id,
                ),
              ),
            );
          },
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: colors.accentPrimary,
            foregroundColor: colors.isClaudeWarm ? Colors.white : Colors.black,
          ),
          onPressed: () async {
            final input = _shortIdController.text.trim();
            final reg = RegExp(r'(\d{8,12})');
            final match = reg.firstMatch(input);
            final extractedId = match != null ? match.group(1)! : input;
            if (!RegExp(r'^\d{8,12}$').hasMatch(extractedId)) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('请输入有效的 8-12 位数字 Short ID 或个人主页 URL'),
                ),
              );
              return;
            }
            final fighterName = _fighterIdController.text.trim().isNotEmpty
                ? _fighterIdController.text.trim()
                : widget.activeAccount.displayName;
            final String? cookieToSave = hasOwnExistingCookie
                ? (_overwriteExistingCookie
                    ? widget.activeAccount.effectiveCookieSession.trim()
                    : null)
                : (_reuseCurrentCookie
                    ? widget.activeAccount.effectiveCookieSession.trim()
                    : '');

            await widget.authService.linkPlatformToActiveAccount(
              targetAccountId: widget.activeAccount.id,
              platformType: _selectedPlatform,
              shortId: extractedId,
              fighterId: fighterName,
              cookieSession: cookieToSave,
              switchToPlatform: true,
            );
            if (!context.mounted) return;
            Navigator.pop(context);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '已关联 ${_selectedPlatform.displayName} 档案 (Short ID: $extractedId)',
                ),
                backgroundColor: colors.winGreen,
              ),
            );
          },
          child: const Text(
            '保存平台档案',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}
