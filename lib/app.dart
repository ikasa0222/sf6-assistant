import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sf6_tracker/core/theme/app_theme.dart';
import 'package:sf6_tracker/core/theme/liquid_glass_container.dart';
import 'package:sf6_tracker/core/theme/monet_ambient_canvas.dart';
import 'package:sf6_tracker/models/app_settings.dart';
import 'package:sf6_tracker/models/account_profile.dart';
import 'package:sf6_tracker/services/auth_service.dart';
import 'package:sf6_tracker/services/battle_log_service.dart';
import 'package:sf6_tracker/services/stats_service.dart';
import 'package:sf6_tracker/services/social_service.dart';
import 'package:sf6_tracker/services/notes_service.dart';
import 'package:sf6_tracker/core/storage/secure_storage.dart';
import 'package:sf6_tracker/ui/screens/auth/login_webview_screen.dart';
import 'package:sf6_tracker/ui/screens/home/home_screen.dart';
import 'package:sf6_tracker/ui/screens/battle_log/battle_log_screen.dart';
import 'package:sf6_tracker/ui/screens/analytics/analytics_screen.dart';
import 'package:sf6_tracker/ui/screens/social/social_screen.dart';
import 'package:sf6_tracker/ui/screens/settings/settings_screen.dart';
import 'package:sf6_tracker/core/network/capcom_sync_engine.dart';
import 'package:sf6_tracker/services/update_service.dart';
import 'package:sf6_tracker/core/utils/app_logger.dart';
import 'package:sf6_tracker/ui/widgets/announcement_dialog.dart';

class Sf6App extends StatefulWidget {
  final Duration switchSyncCooldown;
  final DateTime Function()? clock;

  const Sf6App({
    super.key,
    this.switchSyncCooldown = const Duration(seconds: 15),
    this.clock,
  });

  @override
  State<Sf6App> createState() => _Sf6AppState();
}

class _Sf6AppState extends State<Sf6App> {
  final AuthService _authService = AuthService();
  final BattleLogService _battleLogService = BattleLogService();
  final StatsService _statsService = StatsService();
  final SocialService _socialService = SocialService();
  final NotesService _notesService = NotesService();

  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  AppSettings _settings = const AppSettings();
  int _currentIndex = 0;
  int _homeCardConfigVersion = 0;
  bool _isInitialized = false;
  DateTime? _lastBackPressTime;
  Timer? _startupNoticeTimer;
  Timer? _startupSyncTimer;
  Timer? _backgroundSyncTimer;

  String? _lastActivePlatformKey;
  String? _lastProfileSignature;
  int _authLoadGeneration = 0;
  final Map<String, DateTime> _lastAutoSyncAttemptAt = {};
  final Map<String, DateTime> _lastLoginPromptAt = {};
  String? _pendingAutoSyncKey;
  int _pendingAutoSyncGeneration = 0;

  DateTime _now() => widget.clock?.call() ?? DateTime.now();

  String _resolveEffectiveCookie(CapcomAccount? acc, PlatformProfile? plat) {
    final platCookie = (plat?.cookieSession ?? '').trim();
    if (platCookie.isNotEmpty) return platCookie;
    return (acc?.cookieSession ?? '').trim();
  }

  bool _isWithinCooldown(String identityKey, DateTime now) {
    final last = _lastAutoSyncAttemptAt[identityKey];
    if (last == null) return false;
    return now.difference(last) < widget.switchSyncCooldown;
  }

  String _computeIdentityKey(CapcomAccount? acc, PlatformProfile? plat) =>
      '${acc?.id ?? ''}|${plat?.platformType.code ?? ''}|${plat?.shortId ?? ''}';

  String _computeProfileSignature(CapcomAccount? acc, PlatformProfile? plat) =>
      '${_authService.stateRevision}|${acc?.lastLoginAt.millisecondsSinceEpoch ?? 0}|${plat?.fighterId ?? ''}|${plat?.currentLp ?? 0}|${plat?.currentMr ?? 0}|${plat?.mainCharId ?? ''}|${plat?.clubName ?? ''}|${plat?.characterUsages.length ?? 0}';

  @override
  void initState() {
    super.initState();
    _initializeApp();
  }

  Future<void> _initializeApp() async {
    _settings = await StorageService.instance.getSettings();
    await _authService.initialize();

    _lastActivePlatformKey = _computeIdentityKey(_authService.activeAccount, _authService.activePlatform);
    _lastProfileSignature = _computeProfileSignature(_authService.activeAccount, _authService.activePlatform);
    await _loadAllData(_authService.activePlatform);

    _authService.addListener(_onAuthChanged);
    _battleLogService.addListener(_onBattleLogSyncChanged);

    if (!mounted) return;
    setState(() {
      _isInitialized = true;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _startupNoticeTimer = Timer(const Duration(milliseconds: 600), () {
        if (mounted) {
          _checkAnnouncement();
          _checkDailyUpdate();
        }
      });
      _startupSyncTimer = Timer(const Duration(seconds: 4), () {
        _triggerSilentBackgroundSync();
      });
      _backgroundSyncTimer = Timer.periodic(const Duration(minutes: 10), (_) {
        _triggerSilentBackgroundSync();
      });
    });
  }

  Future<void> _checkAnnouncement() async {
    try {
      final navContext = _navigatorKey.currentContext;
      if (navContext == null || !mounted) return;
      final lastSeen = await StorageService.instance.getLastSeenAnnouncementVersion();
      final currentVer = AppLogger.currentAppVersion;
      if (lastSeen != currentVer && mounted) {
        final activeContext = _navigatorKey.currentContext;
        if (activeContext != null && mounted) {
          await AnnouncementDialog.show(activeContext);
          await StorageService.instance.setLastSeenAnnouncementVersion(currentVer);
        }
      }
    } catch (e) {
      AppLogger.instance.warn('App', '检查公告异常: $e');
    }
  }

  Future<void> _checkDailyUpdate() async {
    try {
      final now = DateTime.now();
      final todayStr = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final lastCheck = await StorageService.instance.getLastUpdateCheckDate();
      if (lastCheck == todayStr) return;

      final release = await UpdateService.instance.checkForUpdates(isManual: false);
      if (UpdateService.instance.errorMessage.isEmpty) {
        await StorageService.instance.setLastUpdateCheckDate(todayStr);
      }
      final activeContext = _navigatorKey.currentContext;
      if (release != null && UpdateService.instance.hasNewVersion && mounted && activeContext != null) {
        UpdateService.instance.showUpdateDialog(activeContext, release);
      }
    } catch (e) {
      AppLogger.instance.warn('App', '检查每日更新异常: $e');
    }
  }

  Future<void> _loadAllData(PlatformProfile? activePlatform, {int? generation}) async {
    if (activePlatform == null) {
      _battleLogService.clear();
      _statsService.clear();
      _socialService.clear();
      return;
    }
    await _battleLogService.loadRecords(
      shortId: activePlatform.shortId,
      platform: activePlatform.platformType.code,
      fighterId: activePlatform.fighterId,
      lp: activePlatform.currentLp,
      mr: activePlatform.currentMr,
      mainCharId: activePlatform.mainCharId,
      clubName: activePlatform.clubName,
      characterUsages: activePlatform.characterUsages,
    );
    if (generation != null && generation != _authLoadGeneration) return;
    await _statsService.loadStats(
      shortId: activePlatform.shortId,
      platform: activePlatform.platformType.code,
    );
    if (generation != null && generation != _authLoadGeneration) return;
    await _socialService.loadSocialData(
      clubName: activePlatform.clubName,
      shortId: activePlatform.shortId,
      platform: activePlatform.platformType.code,
    );
  }

  void _onAuthChanged() async {
    final acc = _authService.activeAccount;
    final plat = _authService.activePlatform;
    final currentKey = _computeIdentityKey(acc, plat);
    final currentSig = _computeProfileSignature(acc, plat);

    if (currentKey != _lastActivePlatformKey) {
      _lastActivePlatformKey = currentKey;
      _lastProfileSignature = currentSig;
      final gen = ++_authLoadGeneration;
      await _loadAllData(plat, generation: gen);
      if (!mounted || gen != _authLoadGeneration) return;
      setState(() {});
      unawaited(_scheduleSwitchSilentSync(acc, plat, currentKey, gen));
      return;
    }

    if (currentSig != _lastProfileSignature) {
      _lastProfileSignature = currentSig;
      if (!_battleLogService.isBackgroundSyncing) {
        final gen = ++_authLoadGeneration;
        await _loadAllData(plat, generation: gen);
        if (mounted && gen == _authLoadGeneration) setState(() {});
      }
    }
  }

  void _onBattleLogSyncChanged() {
    if (!mounted) return;
    if (_battleLogService.isBackgroundSyncing || CapcomSyncEngine.isSyncing) {
      return;
    }
    final pendingKey = _pendingAutoSyncKey;
    if (pendingKey == null) return;
    final acc = _authService.activeAccount;
    final plat = _authService.activePlatform;
    final activeKey = _computeIdentityKey(acc, plat);
    final pendingGen = _pendingAutoSyncGeneration;
    _pendingAutoSyncKey = null;
    if (activeKey == pendingKey && pendingGen == _authLoadGeneration) {
      unawaited(
        _triggerSilentBackgroundSync(
          expectedIdentityKey: activeKey,
          expectedGeneration: pendingGen,
        ),
      );
    }
  }

  Future<void> _scheduleSwitchSilentSync(
    CapcomAccount? acc,
    PlatformProfile? plat,
    String currentKey,
    int generation,
  ) async {
    if (!mounted || generation != _authLoadGeneration) return;
    if (acc == null || plat == null) {
      _pendingAutoSyncKey = null;
      return;
    }
    if (_resolveEffectiveCookie(acc, plat).isEmpty) {
      _pendingAutoSyncKey = null;
      return;
    }

    final manualScope = _authService.lastManualSyncScopeKey;
    final manualAt = _authService.lastManualSyncAt;
    final platScope = '${plat.platformType.code.toLowerCase()}|${plat.shortId.trim()}';
    if (manualScope == platScope && manualAt != null) {
      final now = _now();
      if (now.difference(manualAt) < widget.switchSyncCooldown) {
        final existingAttemptAt = _lastAutoSyncAttemptAt[currentKey];
        if (existingAttemptAt == null || manualAt.isAfter(existingAttemptAt)) {
          _lastAutoSyncAttemptAt[currentKey] = manualAt;
        }
      }
    }

    if (_isWithinCooldown(currentKey, _now())) {
      return;
    }

    if (_battleLogService.isBackgroundSyncing || CapcomSyncEngine.isSyncing) {
      _pendingAutoSyncKey = currentKey;
      _pendingAutoSyncGeneration = generation;
      return;
    }

    _pendingAutoSyncKey = null;
    await _triggerSilentBackgroundSync(
      expectedIdentityKey: currentKey,
      expectedGeneration: generation,
    );
  }

  Future<void> _triggerSilentBackgroundSync({
    String? expectedIdentityKey,
    int? expectedGeneration,
  }) async {
    if (!mounted) return;
    final acc = _authService.activeAccount;
    final plat = _authService.activePlatform;
    if (acc == null || plat == null) return;

    final identityKey = _computeIdentityKey(acc, plat);
    if (expectedIdentityKey != null && identityKey != expectedIdentityKey) {
      return;
    }
    if (expectedGeneration != null && expectedGeneration != _authLoadGeneration) {
      return;
    }
    if (_resolveEffectiveCookie(acc, plat).isEmpty) {
      return;
    }

    if (_battleLogService.isBackgroundSyncing || CapcomSyncEngine.isSyncing) {
      if (expectedIdentityKey != null) {
        _pendingAutoSyncKey = identityKey;
        _pendingAutoSyncGeneration = expectedGeneration ?? _authLoadGeneration;
      }
      return;
    }

    final now = _now();
    if (_isWithinCooldown(identityKey, now)) {
      return;
    }
    _lastAutoSyncAttemptAt[identityKey] = now;

    try {
      final res = await _battleLogService.performBackgroundSyncWithResult(
        authService: _authService,
        statsService: _statsService,
        socialService: _socialService,
      );
      if (!mounted) return;
      final afterKey = _computeIdentityKey(
        _authService.activeAccount,
        _authService.activePlatform,
      );
      if (afterKey != identityKey) return;

      if (res.needLogin) {
        final promptNow = _now();
        final lastPrompt = _lastLoginPromptAt[identityKey];
        if (lastPrompt != null &&
            promptNow.difference(lastPrompt) < const Duration(seconds: 60)) {
          return;
        }
        _lastLoginPromptAt[identityKey] = promptNow;
        final messenger = _scaffoldMessengerKey.currentState;
        if (messenger != null) {
          messenger.hideCurrentSnackBar();
          messenger.showSnackBar(
            SnackBar(
              content: const Text('当前账号官方会话已过期，本地战绩仍可正常浏览；如需同步最新数据请重新登录'),
              duration: const Duration(seconds: 4),
              action: SnackBarAction(
                label: '去登录',
                onPressed: () {
                  final nav = _navigatorKey.currentState;
                  if (nav != null) {
                    nav.push(
                      MaterialPageRoute(
                        builder: (_) => LoginWebViewScreen(
                          authService: _authService,
                          battleLogService: _battleLogService,
                          initialPlatform: plat.platformType,
                          targetAccountId: acc.id,
                        ),
                      ),
                    );
                  }
                },
              ),
            ),
          );
        }
      }
    } catch (e) {
      AppLogger.instance.warn('App', '后台静默同步异常: $e');
    }
  }

  @override
  void dispose() {
    _startupNoticeTimer?.cancel();
    _startupSyncTimer?.cancel();
    _backgroundSyncTimer?.cancel();
    _authService.removeListener(_onAuthChanged);
    _battleLogService.removeListener(_onBattleLogSyncChanged);
    super.dispose();
  }

  void _updateSettings(AppSettings newSettings) async {
    setState(() => _settings = newSettings);
    await StorageService.instance.saveSettings(newSettings);
  }

  @override
  Widget build(BuildContext context) {
    if (!_isInitialized) {
      return MaterialApp(
        navigatorKey: _navigatorKey,
        scaffoldMessengerKey: _scaffoldMessengerKey,
        title: '街霸6助手',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.getTheme(_settings.themeMode),
        home: const Scaffold(
          body: Center(
            child: CircularProgressIndicator(),
          ),
        ),
      );
    }

    // Build navigation items based on settings toggles
    final navItems = <_NavigationItem>[
      _NavigationItem(
        label: '首页',
        icon: const Icon(Icons.dashboard),
        screen: HomeScreen(
          authService: _authService,
          battleLogService: _battleLogService,
          statsService: _statsService,
          socialService: _socialService,
          cardConfigVersion: _homeCardConfigVersion,
          onNavigateToBattleLog: () => _navigateToTab('战绩'),
          onNavigateToAnalytics: () => _navigateToTab('分析'),
        ),
      ),
      _NavigationItem(
        label: '战绩',
        icon: const Icon(Icons.history),
        screen: BattleLogScreen(
          authService: _authService,
          battleLogService: _battleLogService,
          notesService: _notesService,
          statsService: _statsService,
          socialService: _socialService,
        ),
      ),
      if (_settings.showMatchupAnalytics)
        _NavigationItem(
          label: '分析',
          icon: const Icon(Icons.bar_chart),
          screen: AnalyticsScreen(
            authService: _authService,
            statsService: _statsService,
            battleLogService: _battleLogService,
            socialService: _socialService,
          ),
        ),
      if (_settings.showFriendsClub)
        _NavigationItem(
          label: '社交',
          icon: const Icon(Icons.people),
          screen: SocialScreen(
            socialService: _socialService,
            authService: _authService,
            battleLogService: _battleLogService,
            statsService: _statsService,
            notesService: _notesService,
          ),
        ),
      _NavigationItem(
        label: '设置',
        icon: const Icon(Icons.settings),
        screen: SettingsScreen(
          authService: _authService,
          battleLogService: _battleLogService,
          statsService: _statsService,
          socialService: _socialService,
          settings: _settings,
          onUpdateSettings: _updateSettings,
          onHomeCardsChanged: () {
            if (mounted) {
              setState(() => _homeCardConfigVersion++);
            }
          },
        ),
      ),
    ];

    final clampedIndex = _currentIndex.clamp(0, navItems.length - 1);
    final isClaudeWarm = _settings.themeMode == AppThemeMode.claudeWarm;

    return MaterialApp(
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _scaffoldMessengerKey,
      title: '街霸6助手',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.getTheme(_settings.themeMode),
      builder: (context, child) {
        if (isClaudeWarm && child != null) {
          return MonetAmbientCanvas(
            child: child,
          );
        }
        return child ?? const SizedBox();
      },
      home: Builder(
        builder: (context) {
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, result) {
              if (didPop) return;
              if (_currentIndex != 0) {
                setState(() => _currentIndex = 0);
              } else {
                final now = DateTime.now();
                if (_lastBackPressTime == null || now.difference(_lastBackPressTime!) > const Duration(seconds: 2)) {
                  _lastBackPressTime = now;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('再次滑动返回退出应用'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                } else {
                  SystemNavigator.pop();
                }
              }
            },
            child: Scaffold(
              backgroundColor: isClaudeWarm ? Colors.transparent : null,
              extendBody: true,
              body: Stack(
                children: [
                  Positioned.fill(
                    child: IndexedStack(
                      index: clampedIndex,
                      children: navItems.map((item) => item.screen).toList(),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _buildLiquidGlassFloatingDock(context, navItems, clampedIndex, isClaudeWarm),
                  ),
                ],
              ),
              bottomNavigationBar: null,
            ),
          );
        },
      ),
    );
  }

  Widget _buildLiquidGlassFloatingDock(
    BuildContext context,
    List<_NavigationItem> items,
    int currentIndex,
    bool isClaudeWarm,
  ) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final effectiveBottom = math.max(14.0, bottomInset);

    // 暖纸美学：象牙白微透温润液态玻璃 + 柔和暖调阴影；电竞朋克：极客暗黑微透液态玻璃 + 霓虹青微光阴影
    final glassBg = isClaudeWarm
        ? const Color(0xC7FFFFFF) // 78% 象牙白温润液态玻璃
        : const Color(0xB80E1424); // 72% 暗黑数码液态玻璃
    final glassBorder = isClaudeWarm
        ? const Color(0x60E5DFC9) // 极细暖纸边框
        : const Color(0x5900E5FF); // 赛博荧光青边框
    final glassShadows = isClaudeWarm
        ? [
            const BoxShadow(
              color: Color(0x1A402010),
              blurRadius: 28,
              spreadRadius: 0,
              offset: Offset(0, 8),
            ),
            BoxShadow(
              color: const Color(0xFFD97757).withOpacity(0.08),
              blurRadius: 12,
              spreadRadius: 1,
              offset: const Offset(0, -1),
            ),
          ]
        : [
            BoxShadow(
              color: Colors.black.withOpacity(0.65),
              blurRadius: 28,
              spreadRadius: 0,
              offset: const Offset(0, 10),
            ),
            BoxShadow(
              color: const Color(0xFF00E5FF).withOpacity(0.18),
              blurRadius: 18,
              spreadRadius: 1,
              offset: const Offset(0, -1),
            ),
          ];

    final activeColor = isClaudeWarm ? const Color(0xFFD97757) : const Color(0xFF00E5FF);
    final inactiveColor = isClaudeWarm ? const Color(0xFF7A756D) : const Color(0xFF6B7280);

    return Container(
      color: Colors.transparent,
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        bottom: effectiveBottom,
        top: 6,
      ),
      child: LiquidGlassContainer(
        borderRadius: 30,
        blurSigma: 24,
        backgroundColor: glassBg,
        borderColor: glassBorder,
        borderWidth: 1.0,
        shadows: glassShadows,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: List.generate(items.length, (index) {
            final item = items[index];
            final isSelected = index == currentIndex;
            return Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _currentIndex = index);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                  decoration: BoxDecoration(
                    gradient: isSelected
                        ? LinearGradient(
                            colors: [
                              activeColor.withOpacity(isClaudeWarm ? 0.20 : 0.25),
                              activeColor.withOpacity(isClaudeWarm ? 0.08 : 0.08),
                            ],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          )
                        : null,
                    borderRadius: BorderRadius.circular(20),
                    border: isSelected
                        ? Border.all(
                            color: activeColor.withOpacity(isClaudeWarm ? 0.45 : 0.65),
                            width: 1,
                          )
                        : null,
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: activeColor.withOpacity(isClaudeWarm ? 0.18 : 0.35),
                              blurRadius: 10,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconTheme(
                        data: IconThemeData(
                          color: isSelected ? activeColor : inactiveColor,
                          size: 21,
                        ),
                        child: item.icon,
                      ),
                      const SizedBox(height: 3),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          item.label,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                            color: isSelected ? activeColor : inactiveColor,
                            letterSpacing: -0.1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  List<String> get _visibleTabLabels => [
    '首页',
    '战绩',
    if (_settings.showMatchupAnalytics) '分析',
    if (_settings.showFriendsClub) '社交',
    '设置',
  ];

  void _navigateToTab(String label) {
    final index = _visibleTabLabels.indexOf(label);
    if (index >= 0) {
      setState(() => _currentIndex = index);
    }
  }
}

class _NavigationItem {
  final String label;
  final Widget icon;
  final Widget screen;

  _NavigationItem({
    required this.label,
    required this.icon,
    required this.screen,
  });
}
