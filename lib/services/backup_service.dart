import 'dart:convert';
import 'dart:io';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sf6_tracker/core/storage/database_helper.dart';
import 'package:sf6_tracker/core/storage/secure_storage.dart';
import 'package:sf6_tracker/core/utils/app_logger.dart';
import 'package:sf6_tracker/models/account_profile.dart';
import 'package:sf6_tracker/models/app_settings.dart';
import 'package:sf6_tracker/models/battle_record.dart';
import 'package:sf6_tracker/models/friend_model.dart';
import 'package:sf6_tracker/models/home_card_config.dart';
import 'package:sf6_tracker/models/player_note.dart';
import 'package:sf6_tracker/models/user_profile.dart';

class ExportResult {
  final bool success;
  final String filePath;
  final int recordCount;
  final int noteCount;
  final String? errorMessage;

  const ExportResult({
    required this.success,
    this.filePath = '',
    this.recordCount = 0,
    this.noteCount = 0,
    this.errorMessage,
  });
}

class ImportResult {
  final bool success;
  final int recordsImported;
  final int notesImported;
  final int skippedCount;
  final String message;

  const ImportResult({
    required this.success,
    this.recordsImported = 0,
    this.notesImported = 0,
    this.skippedCount = 0,
    required this.message,
  });
}

class BackupService {
  static final BackupService instance = BackupService._init();
  final DatabaseHelper _db = DatabaseHelper.instance;

  BackupService._init();

  /// Resolves the primary writable directory where backups should be stored.
  Future<Directory> getBackupDirectory() async {
    // 1. Try public Android Download directory if writable
    try {
      final publicDownload = Directory('/storage/emulated/0/Download/SF6_Assistant_Backups');
      if (await _isWritableDir(publicDownload)) {
        return publicDownload;
      }
    } catch (_) {}

    // 2. Try path_provider getDownloadsDirectory
    try {
      final dDir = await getDownloadsDirectory();
      if (dDir != null) {
        final target = Directory('${dDir.path}/SF6_Assistant_Backups');
        if (await _isWritableDir(target)) {
          return target;
        }
      }
    } catch (_) {}

    // 3. Fallback to external storage / application documents
    try {
      final ext = await getExternalStorageDirectory();
      if (ext != null) {
        final target = Directory('${ext.path}/SF6_Assistant_Backups');
        if (await _isWritableDir(target)) {
          return target;
        }
      }
    } catch (_) {}

    final appDoc = await getApplicationDocumentsDirectory();
    final target = Directory('${appDoc.path}/SF6_Assistant_Backups');
    if (!await target.exists()) {
      await target.create(recursive: true);
    }
    return target;
  }

  Future<bool> _isWritableDir(Directory dir) async {
    try {
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final probe = File('${dir.path}/.sf6_write_probe_${DateTime.now().microsecondsSinceEpoch}');
      await probe.writeAsString('ok', flush: true);
      if (await probe.exists()) {
        await probe.delete();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Exports all battle records, notes, settings, matchups, sanitized accounts & caches to JSON.
  Future<ExportResult> exportBackup({
    String? shortId,
    String? platform,
    bool invokeShare = true,
  }) async {
    try {
      final records = await _db.getAllBattleRecords(shortId: shortId);
      final notes = await _db.getAllNotes();
      final officialMatchups = await _db.getAllOfficialMatchupRows(shortId: shortId);
      final followedPlayers = await StorageService.instance.getFollowedPlayers(ownerShortId: shortId);
      final followedShortIds = await StorageService.instance.getFollowedShortIds(ownerShortId: shortId);
      final cleanPlatform = (platform != null && platform.trim().isNotEmpty)
          ? platform.trim().toLowerCase()
          : null;
      final clubName = await StorageService.instance.getClubName(shortId, cleanPlatform);
      final accounts = await StorageService.instance.getAccounts();
      final settings = await StorageService.instance.getSettings();
      final homeCardConfigs = await StorageService.instance.getHomeCardConfigs();

      final Map<String, ({String shortId, String? platform})> cacheScopes = {};
      void addScope(String rawSid, String? rawPlat) {
        final sid = rawSid.trim();
        if (sid.isEmpty) return;
        final plat = (rawPlat != null && rawPlat.trim().isNotEmpty)
            ? rawPlat.trim().toLowerCase()
            : null;
        final key = plat != null ? '${sid}_$plat' : sid;
        cacheScopes[key] = (shortId: sid, platform: plat);
      }

      for (final acc in accounts) {
        final platformSids = <String>{};
        for (final plat in acc.linkedPlatforms) {
          final pSid = plat.shortId.trim();
          if (pSid.isNotEmpty) {
            platformSids.add(pSid);
            addScope(pSid, plat.platformType.code);
          }
        }
        final cid = acc.capcomId.trim();
        if (cid.isNotEmpty && !platformSids.contains(cid)) {
          addScope(cid, null);
        }
      }

      if (shortId != null && shortId.trim().isNotEmpty) {
        final argSid = shortId.trim();
        if (cleanPlatform != null) {
          addScope(argSid, cleanPlatform);
        } else if (!cacheScopes.values.any((s) => s.shortId == argSid)) {
          addScope(argSid, null);
        }
      }

      final Map<String, dynamic> accountCaches = {};
      for (final entry in cacheScopes.entries) {
        final scopeKey = entry.key;
        final sid = entry.value.shortId;
        final platCode = entry.value.platform;
        final radar = await StorageService.instance.getRadarStatsJson(sid, platform: platCode);
        final playTime = await StorageService.instance.getPlayTimeJson(sid, platform: platCode);
        final usages = await StorageService.instance.getCharacterUsagesJson(sid, platform: platCode);
        final friends = await StorageService.instance.getFriendsJson(sid, platform: platCode);
        final clubs = await StorageService.instance.getClubsJson(sid, platform: platCode);
        final sidFollowed = await StorageService.instance.getFollowedPlayers(ownerShortId: sid);
        final sidFollowedIds = await StorageService.instance.getFollowedShortIds(ownerShortId: sid);
        final sidClub = await StorageService.instance.getClubName(sid, platCode);

        final cacheEntry = <String, dynamic>{};
        if (radar != null && RadarStats.fromJson(radar).hasData) {
          cacheEntry['radarStats'] = radar;
        }
        if (playTime != null && playTime.isNotEmpty) {
          cacheEntry['playTime'] = playTime;
        }
        if (usages.isNotEmpty) {
          cacheEntry['characterUsages'] = usages;
        }
        if (friends.isNotEmpty) {
          cacheEntry['friends'] = friends;
        }
        if (clubs.isNotEmpty) {
          cacheEntry['clubs'] = clubs;
        }
        if (sidFollowed.isNotEmpty) {
          cacheEntry['followedPlayers'] = sidFollowed.map((p) => p.toJson()).toList();
        }
        if (sidFollowedIds.isNotEmpty) {
          cacheEntry['followedShortIds'] = sidFollowedIds;
        }
        if (sidClub.isNotEmpty) {
          cacheEntry['clubName'] = sidClub;
        }
        if (cacheEntry.isNotEmpty) {
          cacheEntry['shortId'] = sid;
          if (platCode != null) {
            cacheEntry['platform'] = platCode;
          }
          accountCaches[scopeKey] = cacheEntry;
        }
      }

      final now = DateTime.now();
      final dateStr = DateFormat('yyyyMMdd_HHmmss').format(now);

      final Map<String, dynamic> backupData = {
        'appName': '街霸6助手 (SF6 Assistant)',
        'appVersion': AppLogger.currentAppVersion,
        'exportedAt': now.toIso8601String(),
        'shortId': shortId ?? '',
        if (cleanPlatform != null) 'platform': cleanPlatform,
        'totalRecords': records.length,
        'totalNotes': notes.length,
        'clubName': clubName,
        'settings': settings.toJson(),
        'homeCardConfigs': homeCardConfigs.map((c) => c.toJson()).toList(),
        'accounts': accounts
            .map(
              (a) => a
                  .copyWith(
                    cookieSession: '',
                    linkedPlatforms: a.linkedPlatforms
                        .map((p) => p.copyWith(cookieSession: ''))
                        .toList(),
                  )
                  .toJson(),
            )
            .toList(),
        'followedPlayers': followedPlayers.map((p) => p.toJson()).toList(),
        'followedShortIds': followedShortIds,
        'officialMatchups': officialMatchups,
        'accountCaches': accountCaches,
        'records': records.map((r) => r.toMap()).toList(),
        'notes': notes.map((n) => n.toMap()).toList(),
      };

      final jsonString = const JsonEncoder.withIndent('  ').convert(backupData);
      final dir = await getBackupDirectory();
      final fileName = 'sf6_backup_${shortId != null && shortId.isNotEmpty ? "${shortId}_" : ""}$dateStr.json';
      final file = File('${dir.path}/$fileName');

      try {
        await file.writeAsString(jsonString);
      } catch (e) {
        AppLogger.instance.warn('BackupService', '主备份目录写入受限，降级写入应用私有目录: $e');
        final appDoc = await getApplicationDocumentsDirectory();
        final fallbackDir = Directory('${appDoc.path}/SF6_Assistant_Backups');
        if (!await fallbackDir.exists()) {
          await fallbackDir.create(recursive: true);
        }
        final fallbackFile = File('${fallbackDir.path}/$fileName');
        await fallbackFile.writeAsString(jsonString);
        return await _finishExport(fallbackFile, records.length, notes.length, dateStr, invokeShare);
      }

      return await _finishExport(file, records.length, notes.length, dateStr, invokeShare);
    } catch (e, stack) {
      AppLogger.instance.error('BackupService', '导出备份失败: $e\n$stack');
      return ExportResult(
        success: false,
        errorMessage: e.toString(),
      );
    }
  }

  Future<ExportResult> _finishExport(
    File file,
    int recordCount,
    int noteCount,
    String dateStr,
    bool invokeShare,
  ) async {
    if (invokeShare) {
      try {
        await Share.shareXFiles(
          [XFile(file.path)],
          text: '街霸6助手战绩备份 ($dateStr, 共 $recordCount 局对战)',
          subject: 'SF6 Assistant Backup',
        );
      } catch (e) {
        AppLogger.instance.warn('BackupService', '调用系统分享异常 (文件已安全保存在本地): $e');
      }
    }

    AppLogger.instance.info(
      'BackupService',
      '数据备份成功: $recordCount 局对战, $noteCount 条笔记, 文件路径: ${file.path}',
    );

    return ExportResult(
      success: true,
      filePath: file.path,
      recordCount: recordCount,
      noteCount: noteCount,
    );
  }

  /// Lists existing backup files found in the backup directory.
  Future<List<File>> listLocalBackups() async {
    try {
      final dir = await getBackupDirectory();
      if (!await dir.exists()) return [];
      final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList();
      files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      return files;
    } catch (e) {
      AppLogger.instance.warn('BackupService', '获取备份列表异常: $e');
      return [];
    }
  }

  /// Imports and restores data from a JSON string.
  Future<ImportResult> importBackupJson(String jsonString) async {
    try {
      final dynamic decoded = jsonDecode(jsonString);
      if (decoded is! Map<String, dynamic>) {
        return const ImportResult(
          success: false,
          message: '备份文件格式非法: 必须为 JSON 对象',
        );
      }

      int skippedCount = 0;

      final rawRecords = decoded['records'];
      int recordsCount = 0;
      if (rawRecords is List) {
        final List<BattleRecord> battleList = [];
        for (final r in rawRecords) {
          if (r is Map) {
            try {
              battleList.add(BattleRecord.fromMap(Map<String, dynamic>.from(r)));
            } catch (e) {
              skippedCount++;
              AppLogger.instance.warn('BackupService', '跳过损坏的对战记录条目: $e');
            }
          } else {
            skippedCount++;
          }
        }
        if (battleList.isNotEmpty) {
          await _db.batchInsertBattleRecords(battleList);
          recordsCount = battleList.length;
        }
      }

      final rawNotes = decoded['notes'];
      int notesCount = 0;
      if (rawNotes is List) {
        for (final n in rawNotes) {
          if (n is Map) {
            try {
              final note = PlayerNote.fromMap(Map<String, dynamic>.from(n));
              await _db.saveNote(note);
              notesCount++;
            } catch (e) {
              skippedCount++;
              AppLogger.instance.warn('BackupService', '跳过损坏的笔记条目: $e');
            }
          } else {
            skippedCount++;
          }
        }
      }

      final rawMatchups = decoded['officialMatchups'];
      if (rawMatchups is List) {
        final validRows = <Map<String, dynamic>>[];
        for (final m in rawMatchups) {
          if (m is Map) {
            validRows.add(Map<String, dynamic>.from(m));
          } else {
            skippedCount++;
          }
        }
        if (validRows.isNotEmpty) {
          final inserted = await _db.batchInsertOfficialMatchupRows(validRows);
          skippedCount += (validRows.length - inserted);
        }
      }

      final rawAccounts = decoded['accounts'];
      if (rawAccounts is List) {
        final parsedAccounts = <CapcomAccount>[];
        for (final a in rawAccounts) {
          if (a is Map) {
            try {
              final parsed = CapcomAccount.fromJson(Map<String, dynamic>.from(a));
              parsedAccounts.add(
                parsed.copyWith(
                  cookieSession: '',
                  linkedPlatforms: parsed.linkedPlatforms
                      .map((p) => p.copyWith(cookieSession: ''))
                      .toList(),
                ),
              );
            } catch (e) {
              skippedCount++;
              AppLogger.instance.warn('BackupService', '跳过损坏的账号条目: $e');
            }
          } else {
            skippedCount++;
          }
        }
        if (parsedAccounts.isNotEmpty) {
          await StorageService.instance.mergeBackupAccounts(parsedAccounts);
        }
      }

      final backupSid = decoded['shortId']?.toString().trim();
      final normalizedBackupSid = (backupSid != null && backupSid.isNotEmpty) ? backupSid : null;
      final backupPlat = decoded['platform']?.toString().trim().toLowerCase();
      final normalizedBackupPlat = (backupPlat != null && backupPlat.isNotEmpty) ? backupPlat : null;

      final rawClubName = decoded['clubName']?.toString().trim() ?? '';
      if (rawClubName.isNotEmpty) {
        await StorageService.instance.saveClubName(rawClubName, normalizedBackupSid, normalizedBackupPlat);
      }

      final rawPlayers = decoded['followedPlayers'];
      if (rawPlayers is List) {
        final List<FriendModel> friends = [];
        for (final p in rawPlayers) {
          if (p is Map) {
            try {
              friends.add(FriendModel.fromJson(Map<String, dynamic>.from(p)));
            } catch (e) {
              skippedCount++;
              AppLogger.instance.warn('BackupService', '跳过损坏的关注玩家条目: $e');
            }
          } else {
            skippedCount++;
          }
        }
        if (friends.isNotEmpty) {
          await StorageService.instance.mergeFollowedPlayers(
            friends,
            ownerShortId: normalizedBackupSid,
          );
        }
      }

      final rawFollowedIds = decoded['followedShortIds'];
      if (rawFollowedIds is List) {
        final ids = rawFollowedIds.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
        if (ids.isNotEmpty) {
          await StorageService.instance.mergeFollowedShortIds(
            ids,
            ownerShortId: normalizedBackupSid,
          );
        }
      }

      final rawSettings = decoded['settings'];
      if (rawSettings is Map) {
        try {
          final restoredSettings = AppSettings.fromJson(Map<String, dynamic>.from(rawSettings));
          await StorageService.instance.saveSettings(restoredSettings);
        } catch (e) {
          skippedCount++;
          AppLogger.instance.warn('BackupService', '跳过损坏的设置数据: $e');
        }
      } else if (rawSettings != null) {
        skippedCount++;
      }

      final rawCardConfigs = decoded['homeCardConfigs'];
      if (rawCardConfigs is List) {
        final configs = <HomeCardConfig>[];
        for (final c in rawCardConfigs) {
          if (c is Map) {
            try {
              final parsed = HomeCardConfig.fromJson(Map<String, dynamic>.from(c));
              if (parsed.key.isNotEmpty) {
                configs.add(parsed);
              } else {
                skippedCount++;
              }
            } catch (e) {
              skippedCount++;
            }
          } else {
            skippedCount++;
          }
        }
        if (configs.isNotEmpty) {
          await StorageService.instance.saveHomeCardConfigs(configs);
        }
      } else if (rawCardConfigs != null) {
        skippedCount++;
      }

      final rawAccountCaches = decoded['accountCaches'];
      if (rawAccountCaches is Map) {
        final scopedKeyRegex = RegExp(r'^(.+)_(steam|switch2|psn|xbox)$', caseSensitive: false);
        for (final entry in rawAccountCaches.entries) {
          final rawKey = entry.key.toString().trim();
          if (rawKey.isEmpty || entry.value is! Map) {
            skippedCount++;
            continue;
          }
          final cacheMap = Map<String, dynamic>.from(entry.value as Map);
          final explicitSid = cacheMap['shortId']?.toString().trim() ?? '';
          final explicitPlat = cacheMap['platform']?.toString().trim().toLowerCase() ?? '';
          late final String sid;
          late final String? platCode;
          if (explicitSid.isNotEmpty) {
            sid = explicitSid;
            platCode = explicitPlat.isNotEmpty ? explicitPlat : null;
          } else {
            final match = scopedKeyRegex.firstMatch(rawKey);
            if (match != null) {
              sid = match.group(1)!.trim();
              platCode = match.group(2)!.toLowerCase();
            } else {
              sid = rawKey;
              platCode = explicitPlat.isNotEmpty ? explicitPlat : null;
            }
          }
          if (sid.isEmpty) {
            skippedCount++;
            continue;
          }
          try {
            if (cacheMap['radarStats'] is Map) {
              final rMap = Map<String, dynamic>.from(cacheMap['radarStats'] as Map);
              if (RadarStats.fromJson(rMap).hasData) {
                await StorageService.instance.saveRadarStatsJson(sid, rMap, platform: platCode);
              }
            } else if (cacheMap['radarStats'] != null) {
              skippedCount++;
            }
            if (cacheMap['playTime'] is Map) {
              await StorageService.instance.savePlayTimeJson(
                sid,
                Map<String, dynamic>.from(cacheMap['playTime'] as Map),
                platform: platCode,
              );
            } else if (cacheMap['playTime'] != null) {
              skippedCount++;
            }
            if (cacheMap['characterUsages'] is List) {
              final usagesList = <Map<String, dynamic>>[];
              for (final item in cacheMap['characterUsages'] as List) {
                if (item is Map) {
                  usagesList.add(Map<String, dynamic>.from(item));
                } else {
                  skippedCount++;
                }
              }
              if (usagesList.isNotEmpty) {
                await StorageService.instance.saveCharacterUsagesJson(sid, usagesList, platform: platCode);
              }
            } else if (cacheMap['characterUsages'] != null) {
              skippedCount++;
            }
            List<Map<String, dynamic>>? friendsList;
            if (cacheMap['friends'] is List) {
              final parsed = <Map<String, dynamic>>[];
              for (final item in cacheMap['friends'] as List) {
                if (item is Map) {
                  parsed.add(Map<String, dynamic>.from(item));
                } else {
                  skippedCount++;
                }
              }
              if (parsed.isNotEmpty) friendsList = parsed;
            } else if (cacheMap['friends'] != null) {
              skippedCount++;
            }
            List<Map<String, dynamic>>? clubsList;
            if (cacheMap['clubs'] is List) {
              final parsed = <Map<String, dynamic>>[];
              for (final item in cacheMap['clubs'] as List) {
                if (item is Map) {
                  parsed.add(Map<String, dynamic>.from(item));
                } else {
                  skippedCount++;
                }
              }
              if (parsed.isNotEmpty) clubsList = parsed;
            } else if (cacheMap['clubs'] != null) {
              skippedCount++;
            }
            if (friendsList != null || clubsList != null) {
              await StorageService.instance.saveSocialData(
                sid,
                platform: platCode,
                friends: friendsList,
                clubs: clubsList,
              );
            }
            final cachedClub = cacheMap['clubName']?.toString().trim() ?? '';
            if (cachedClub.isNotEmpty) {
              await StorageService.instance.saveClubName(cachedClub, sid, platCode);
            }
            if (cacheMap['followedPlayers'] is List) {
              final fList = <FriendModel>[];
              for (final p in cacheMap['followedPlayers'] as List) {
                if (p is Map) {
                  try {
                    fList.add(FriendModel.fromJson(Map<String, dynamic>.from(p)));
                  } catch (_) {
                    skippedCount++;
                  }
                } else {
                  skippedCount++;
                }
              }
              if (fList.isNotEmpty) {
                await StorageService.instance.mergeFollowedPlayers(fList, ownerShortId: sid);
              }
            } else if (cacheMap['followedPlayers'] != null) {
              skippedCount++;
            }
            if (cacheMap['followedShortIds'] is List) {
              final fIds = <String>[];
              for (final item in cacheMap['followedShortIds'] as List) {
                final s = item?.toString().trim() ?? '';
                if (s.isNotEmpty) {
                  fIds.add(s);
                } else {
                  skippedCount++;
                }
              }
              if (fIds.isNotEmpty) {
                await StorageService.instance.mergeFollowedShortIds(fIds, ownerShortId: sid);
              }
            } else if (cacheMap['followedShortIds'] != null) {
              skippedCount++;
            }
          } catch (e) {
            skippedCount++;
            AppLogger.instance.warn('BackupService', '恢复账号缓存 [$sid] 时跳过异常数据: $e');
          }
        }
      } else if (rawAccountCaches != null) {
        skippedCount++;
      }

      AppLogger.instance.info(
        'BackupService',
        '数据恢复完成: 成功导入 $recordsCount 局对战, $notesCount 条笔记, 跳过损坏条目 $skippedCount 条',
      );

      final skippedNote = skippedCount > 0 ? '（已跳过 $skippedCount 条损坏或格式异常条目）' : '';
      return ImportResult(
        success: true,
        recordsImported: recordsCount,
        notesImported: notesCount,
        skippedCount: skippedCount,
        message: '数据恢复成功！已增量合并 $recordsCount 局对战、$notesCount 条笔记与账号配置。$skippedNote',
      );
    } catch (e, stack) {
      AppLogger.instance.error('BackupService', '导入恢复失败: $e\n$stack');
      return ImportResult(
        success: false,
        message: '导入失败: $e',
      );
    }
  }

  /// Reads a file and restores from it.
  Future<ImportResult> importBackupFromFile(File file) async {
    try {
      if (!await file.exists()) {
        return const ImportResult(success: false, message: '备份文件不存在');
      }
      final content = await file.readAsString();
      return await importBackupJson(content);
    } catch (e) {
      return ImportResult(success: false, message: '读取文件异常: $e');
    }
  }
}
