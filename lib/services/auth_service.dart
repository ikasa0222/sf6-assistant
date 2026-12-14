import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:sf6_tracker/models/account_profile.dart';
import 'package:sf6_tracker/models/user_profile.dart';
import 'package:sf6_tracker/core/storage/secure_storage.dart';

typedef CookieClearer = Future<void> Function();

class AuthService extends ChangeNotifier {
  final StorageService _storage;
  final CookieClearer _clearWebViewCookies;

  AuthService({
    StorageService? storage,
    CookieClearer? clearWebViewCookies,
  })  : _storage = storage ?? StorageService.instance,
        _clearWebViewCookies = clearWebViewCookies ?? _defaultClearWebViewCookies;

  static Future<void> _defaultClearWebViewCookies() async {
    try {
      await CookieManager.instance().deleteAllCookies();
    } catch (e) {
      debugPrint('AuthService clearWebViewCookies skipped: $e');
    }
  }
  
  List<CapcomAccount> _accounts = [];
  CapcomAccount? _activeAccount;
  bool _isLoading = false;
  int _stateRevision = 0;
  String? _lastManualSyncScopeKey;
  DateTime? _lastManualSyncAt;

  List<CapcomAccount> get accounts => _accounts;
  CapcomAccount? get activeAccount => _activeAccount;
  bool get isLoggedIn => _activeAccount != null;
  bool get isLoading => _isLoading;
  int get stateRevision => _stateRevision;
  String? get lastManualSyncScopeKey => _lastManualSyncScopeKey;
  DateTime? get lastManualSyncAt => _lastManualSyncAt;

  PlatformProfile? get activePlatform => _activeAccount?.activePlatform;

  void markPlatformJustSynced(String platformCode, String shortId, {DateTime? at}) {
    final cleanPlat = platformCode.trim().toLowerCase();
    final cleanSid = shortId.trim();
    if (cleanPlat.isEmpty || cleanSid.isEmpty) return;
    _lastManualSyncScopeKey = '$cleanPlat|$cleanSid';
    _lastManualSyncAt = at ?? DateTime.now();
  }

  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    try {
      _accounts = await _storage.getAccounts();
      _activeAccount = await _storage.getActiveAccount();
    } catch (e) {
      debugPrint('AuthService initialization error: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> switchAccount(String accountId) async {
    _accounts = await _storage.getAccounts();
    if (_accounts.isEmpty) {
      _activeAccount = null;
      await _storage.clearActiveAccountId();
      await _clearWebViewCookies();
      notifyListeners();
      return;
    }
    final idx = _accounts.indexWhere((a) => a.id == accountId);
    final account = idx >= 0 ? _accounts[idx] : _accounts.first;
    _activeAccount = account;
    await _storage.setActiveAccountId(account.id);
    await _clearWebViewCookies();
    notifyListeners();
  }

  Future<void> switchPlatform(int platformIndex) async {
    if (_activeAccount == null) return;
    if (platformIndex >= 0 && platformIndex < _activeAccount!.linkedPlatforms.length) {
      _activeAccount = _activeAccount!.copyWith(activePlatformIndex: platformIndex);
      await _storage.addOrUpdateAccount(_activeAccount!);
      _accounts = await _storage.getAccounts();
      _activeAccount = await _storage.getActiveAccount() ?? _activeAccount;
      notifyListeners();
    }
  }

  Future<void> updateActiveProfile({
    String? targetAccountId,
    required String fighterId,
    required String shortId,
    required PlatformType platformType,
    required int lp,
    required int mr,
    String? mainCharId,
    String? clubName,
    List<CharacterUsage>? characterUsages,
    String? cookieSession,
  }) async {
    // Abort when logged out or when a specific targetAccountId no longer matches the active account
    if (_activeAccount == null || (targetAccountId != null && _activeAccount?.id != targetAccountId)) {
      debugPrint('[AuthService] 当前未登录或目标账号已切换 (target: $targetAccountId, current: ${_activeAccount?.id})，跳过写入');
      return;
    }

    final cleanShortId = shortId.trim();
    final cleanFighterId = fighterId.trim().isNotEmpty ? fighterId.trim() : 'Fighter_$cleanShortId';

    final currentPlatforms = List<PlatformProfile>.from(_activeAccount?.linkedPlatforms ?? []);
    final platIdx = currentPlatforms.indexWhere((p) => p.platformType == platformType);
    final existingPlat = platIdx >= 0 ? currentPlatforms[platIdx] : null;

    final resolvedMainChar = (mainCharId != null && mainCharId.trim().isNotEmpty)
        ? mainCharId.trim()
        : (existingPlat?.mainCharId ?? '');

    final resolvedPlatCookie = (cookieSession != null && cookieSession.trim().isNotEmpty)
        ? cookieSession.trim()
        : (existingPlat?.cookieSession ?? '');

    final updatedPlatform = PlatformProfile(
      platformType: platformType,
      shortId: cleanShortId,
      fighterId: cleanFighterId,
      avatarUrl: existingPlat?.avatarUrl ?? '',
      currentLp: lp > 0 ? lp : 0,
      currentMr: mr > 0 ? mr : 0,
      clubName: clubName ?? existingPlat?.clubName ?? '',
      mainCharId: resolvedMainChar,
      characterUsages: characterUsages ?? existingPlat?.characterUsages ?? const [],
      cookieSession: resolvedPlatCookie,
    );

    int activeIdx = 0;
    if (platIdx >= 0) {
      currentPlatforms[platIdx] = updatedPlatform;
      activeIdx = platIdx;
    } else {
      currentPlatforms.add(updatedPlatform);
      activeIdx = currentPlatforms.length - 1;
    }

    final currentId = targetAccountId ?? _activeAccount!.id;
    final preservedCapcomId = _activeAccount?.capcomId.isNotEmpty == true ? _activeAccount!.capcomId : cleanShortId;
    final updatedAccount = CapcomAccount(
      id: currentId,
      capcomId: preservedCapcomId,
      displayName: cleanFighterId,
      email: _activeAccount?.email ?? '',
      cookieSession: _activeAccount?.cookieSession ?? '',
      linkedPlatforms: currentPlatforms,
      activePlatformIndex: activeIdx,
      lastLoginAt: DateTime.now(),
    );

    await _storage.addOrUpdateAccount(updatedAccount);
    _accounts = await _storage.getAccounts();
    _activeAccount = await _storage.getActiveAccount() ?? updatedAccount;
    _stateRevision++;
    notifyListeners();
  }

  CapcomAccount? _findExistingAccount(String capcomId, List<PlatformProfile> incomingPlatforms) {
    final cleanCid = capcomId.trim();
    final incomingSids = <String>{
      if (cleanCid.isNotEmpty) cleanCid,
      for (final p in incomingPlatforms)
        if (p.shortId.trim().isNotEmpty) p.shortId.trim(),
    };

    for (final acc in _accounts) {
      if (cleanCid.isNotEmpty && (acc.id == 'acc_$cleanCid' || acc.capcomId.trim() == cleanCid)) {
        return acc;
      }
      final accSids = <String>{
        if (acc.capcomId.trim().isNotEmpty) acc.capcomId.trim(),
        for (final p in acc.linkedPlatforms)
          if (p.shortId.trim().isNotEmpty) p.shortId.trim(),
      };
      if (incomingSids.any(accSids.contains)) {
        return acc;
      }
    }
    return null;
  }

  CapcomAccount _buildMergedAccount({
    CapcomAccount? existing,
    required String preferredId,
    required String capcomId,
    required String displayName,
    required String cookieSession,
    required List<PlatformProfile> incomingPlatforms,
  }) {
    final cleanCapcomId = capcomId.trim();
    final incomingTemp = CapcomAccount(
      id: existing != null && existing.id.isNotEmpty ? existing.id : preferredId,
      capcomId: cleanCapcomId,
      displayName: displayName.trim().isNotEmpty ? displayName.trim() : (existing?.displayName ?? 'SF6_Player'),
      email: existing?.email ?? '',
      cookieSession: cookieSession,
      linkedPlatforms: incomingPlatforms,
      activePlatformIndex: 0,
      lastLoginAt: DateTime.now(),
    );
    if (existing == null) return incomingTemp;
    return StorageService.mergeAccountPair(existing, incomingTemp);
  }

  Future<void> addAccountFromShortId({
    required String shortId,
    required String fighterId,
    required PlatformType platformType,
    int lp = 0,
    int mr = 0,
    String mainCharId = 'luke',
    String clubName = '',
    List<CharacterUsage>? characterUsages,
  }) async {
    _accounts = await _storage.getAccounts();
    final cleanShortId = shortId.trim();
    final cleanFighterId = fighterId.trim().isNotEmpty ? fighterId.trim() : 'SF6_Player';

    final platform = PlatformProfile(
      platformType: platformType,
      shortId: cleanShortId,
      fighterId: cleanFighterId,
      avatarUrl: '',
      currentLp: lp,
      currentMr: mr,
      clubName: clubName,
      mainCharId: mainCharId,
      characterUsages: characterUsages ?? const [],
    );

    final existing = _findExistingAccount(cleanShortId, [platform]);
    final mergedAccount = _buildMergedAccount(
      existing: existing,
      preferredId: cleanShortId.isNotEmpty ? 'acc_$cleanShortId' : 'acc_${DateTime.now().millisecondsSinceEpoch}',
      capcomId: cleanShortId,
      displayName: cleanFighterId,
      cookieSession: '',
      incomingPlatforms: [platform],
    );

    await _storage.addOrUpdateAccount(mergedAccount);
    _accounts = await _storage.getAccounts();
    _activeAccount = await _storage.getActiveAccount() ?? mergedAccount;
    _stateRevision++;
    notifyListeners();
  }

  Future<void> addAccountFromLogin({
    required String capcomId,
    required String displayName,
    required String cookieSession,
    required List<PlatformProfile> platforms,
  }) async {
    _accounts = await _storage.getAccounts();
    final cleanCid = capcomId.trim();
    final cleanCookie = cookieSession.trim();
    final normalizedPlatforms = platforms
        .map(
          (p) => p.cookieSession.trim().isEmpty && cleanCookie.isNotEmpty
              ? p.copyWith(cookieSession: cleanCookie)
              : p,
        )
        .toList();
    final preferredId = cleanCid.isNotEmpty
        ? 'acc_$cleanCid'
        : 'acc_${DateTime.now().millisecondsSinceEpoch}';
    final existing = _findExistingAccount(cleanCid, normalizedPlatforms);
    final mergedAccount = _buildMergedAccount(
      existing: existing,
      preferredId: preferredId,
      capcomId: cleanCid,
      displayName: displayName,
      cookieSession: cookieSession,
      incomingPlatforms: normalizedPlatforms,
    );

    await _storage.addOrUpdateAccount(mergedAccount);
    _accounts = await _storage.getAccounts();
    _activeAccount = await _storage.getActiveAccount() ?? mergedAccount;
    _stateRevision++;
    notifyListeners();
  }

  Future<void> linkPlatformToActiveAccount({
    String? targetAccountId,
    required PlatformType platformType,
    required String shortId,
    String fighterId = '',
    int? lp,
    int? mr,
    String? mainCharId,
    String? clubName,
    List<CharacterUsage>? characterUsages,
    String? cookieSession,
    bool switchToPlatform = true,
  }) async {
    if (_activeAccount == null ||
        (targetAccountId != null && _activeAccount?.id != targetAccountId)) {
      debugPrint(
          '[AuthService] 当前未登录或目标账号已切换 (target: $targetAccountId, current: ${_activeAccount?.id})，跳过平台关联');
      return;
    }

    final cleanShortId = shortId.trim();
    if (cleanShortId.isEmpty) return;

    final currentPlatforms =
        List<PlatformProfile>.from(_activeAccount!.linkedPlatforms);
    final platIdx =
        currentPlatforms.indexWhere((p) => p.platformType == platformType);
    final existingPlat = platIdx >= 0 ? currentPlatforms[platIdx] : null;

    final cleanFighterId = fighterId.trim().isNotEmpty
        ? fighterId.trim()
        : (existingPlat?.fighterId.trim().isNotEmpty == true
            ? existingPlat!.fighterId
            : (_activeAccount!.displayName.trim().isNotEmpty
                ? _activeAccount!.displayName
                : 'Fighter_$cleanShortId'));

    final resolvedCookie = cookieSession != null
        ? cookieSession.trim()
        : (existingPlat?.cookieSession ?? '');

    final updatedPlatform = PlatformProfile(
      platformType: platformType,
      shortId: cleanShortId,
      fighterId: cleanFighterId,
      avatarUrl: existingPlat?.avatarUrl ?? '',
      currentLp: lp ?? existingPlat?.currentLp ?? 0,
      currentMr: mr ?? existingPlat?.currentMr ?? 0,
      clubName: (clubName != null && clubName.trim().isNotEmpty)
          ? clubName.trim()
          : (existingPlat?.clubName ?? ''),
      mainCharId: (mainCharId != null && mainCharId.trim().isNotEmpty)
          ? mainCharId.trim()
          : (existingPlat?.mainCharId ?? ''),
      characterUsages: (characterUsages != null && characterUsages.isNotEmpty)
          ? characterUsages
          : (existingPlat?.characterUsages ?? const []),
      cookieSession: resolvedCookie,
    );

    int targetIdx;
    if (platIdx >= 0) {
      currentPlatforms[platIdx] = updatedPlatform;
      targetIdx = platIdx;
    } else {
      currentPlatforms.add(updatedPlatform);
      targetIdx = currentPlatforms.length - 1;
    }

    final resolvedAccountCookie =
        _activeAccount!.cookieSession.trim().isNotEmpty
            ? _activeAccount!.cookieSession
            : resolvedCookie;

    final updatedAccount = _activeAccount!.copyWith(
      capcomId: _activeAccount!.capcomId.trim().isNotEmpty
          ? _activeAccount!.capcomId
          : cleanShortId,
      cookieSession: resolvedAccountCookie,
      linkedPlatforms: currentPlatforms,
      activePlatformIndex:
          switchToPlatform ? targetIdx : _activeAccount!.activePlatformIndex,
      lastLoginAt: DateTime.now(),
    );

    await _storage.addOrUpdateAccount(updatedAccount);
    _accounts = await _storage.getAccounts();
    _activeAccount = await _storage.getActiveAccount() ?? updatedAccount;
    _stateRevision++;
    notifyListeners();
  }

  Future<void> logoutAccount(String accountId) async {
    await _storage.deleteAccount(accountId);
    _accounts = await _storage.getAccounts();
    _activeAccount = await _storage.getActiveAccount();
    await _clearWebViewCookies();
    notifyListeners();
  }
}
