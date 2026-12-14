import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LogEntry {
  final DateTime timestamp;
  final String level; // NET, SQL, AUTH, UI, SYNC, INFO, WARN, ERROR
  final String tag;
  final String message;

  LogEntry({
    required this.timestamp,
    required this.level,
    required this.tag,
    required this.message,
  });

  @override
  String toString() {
    final timeStr = DateFormat('HH:mm:ss.SSS').format(timestamp);
    return '[$timeStr] [$level] [$tag] $message';
  }
}

class AppLogger {
  AppLogger._();
  static final AppLogger instance = AppLogger._();

  static const String currentAppVersion = 'v1.2.9';
  static const String currentBuildNumber = '2900';
  final List<LogEntry> _logs = [];
  static const int _maxLogs = 600;
  static const String _crashLogPrefKey = 'sf6_persisted_crash_logs';
  DateTime? _lastPersistTime;
  String? _lastPersistMsg;

  /// Initialize logger and restore any crashes that were persisted prior to app restarts
  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedJson = prefs.getString(_crashLogPrefKey);
      if (savedJson != null && savedJson.isNotEmpty) {
        final list = jsonDecode(savedJson) as List;
        for (final item in list) {
          if (item is Map) {
            _logs.add(LogEntry(
              timestamp: DateTime.tryParse(item['timestamp']?.toString() ?? '') ?? DateTime.now(),
              level: item['level']?.toString() ?? 'ERROR',
              tag: item['tag']?.toString() ?? 'PersistedCrash',
              message: item['message']?.toString() ?? '',
            ));
          }
        }
      }
    } catch (_) {}
  }

  void info(String tag, String message) => _add('INFO', tag, message);
  void net(String tag, String message) => _add('NET', tag, message);
  void sql(String tag, String message) => _add('SQL', tag, message);
  void auth(String tag, String message) => _add('AUTH', tag, message);
  void ui(String tag, String message) => _add('UI', tag, message);
  void sync(String tag, String message) => _add('SYNC', tag, message);
  void warn(String tag, String message) => _add('WARN', tag, sanitizeMessage(message));
  void error(String tag, String message, [dynamic stackTrace]) {
    String cleanMsg = sanitizeMessage(message);
    if (stackTrace != null) {
      final stStr = stackTrace.toString();
      final lines = stStr.split('\n').where((l) => l.trim().isNotEmpty).take(3).join('\n  ');
      cleanMsg = '$cleanMsg\n  Stack: $lines';
    }
    _add('ERROR', tag, cleanMsg);
    _persistCrashLog(tag, cleanMsg);
  }

  void _persistCrashLog(String tag, String message) async {
    final now = DateTime.now();
    if (_lastPersistMsg == message && _lastPersistTime != null && now.difference(_lastPersistTime!) < const Duration(seconds: 2)) {
      return; // Debounce duplicate writes to disk
    }
    _lastPersistTime = now;
    _lastPersistMsg = message;

    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = prefs.getString(_crashLogPrefKey);
      List<dynamic> list = [];
      if (existing != null && existing.isNotEmpty) {
        try { list = jsonDecode(existing); } catch (_) {}
      }
      list.add({
        'timestamp': now.toIso8601String(),
        'level': 'ERROR',
        'tag': tag,
        'message': message,
      });
      if (list.length > 30) list.removeAt(0);
      await prefs.setString(_crashLogPrefKey, jsonEncode(list));
    } catch (_) {}
  }

  static String sanitizeMessage(String message) {
    if (message.contains('This exception was thrown because the response has a status code of')) {
      final m = RegExp(r'status code of (\d+)').firstMatch(message);
      final code = m != null ? m.group(1) : 'HTTP 错误';
      if (code == '503') {
        return '[503] 卡普空服务器维护或临时访问受限，已保留本地离线数据';
      } else if (code == '403') {
        return '[403] 官方登录会话已过期，请重新登录授权';
      } else if (code == '400') {
        return '[400] 请求参数有误或目标玩家数据未公开';
      }
      return '[$code] 接口响应异常 (请确认网络连接或稍后重试)';
    }
    var sanitized = message
        .replaceAllMapped(
          RegExp(
            r'''(["']?)\b(set-cookie|cookie)\1\s*[:=]\s*(?:"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|[^\s;,\n\]\}]+(?:\s*;\s*[a-z0-9_.\-]+(?:=(?:"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|[^\s;,\n\]\}]+))?)*)''',
            caseSensitive: false,
          ),
          (m) {
            final quote = m[1]!;
            final key = m[2]!;
            return quote.isNotEmpty
                ? '$quote$key$quote: $quote[REDACTED]$quote'
                : '$key: [REDACTED]';
          },
        )
        .replaceAllMapped(
          RegExp(
            r'''(["']?)\b(authorization)\1\s*([:=])\s*(?:"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|(?:(?:Bearer|Basic|Token)\s+)?[^\s,;\]\}\n"']+)''',
            caseSensitive: false,
          ),
          (m) {
            final quote = m[1]!;
            final key = m[2]!;
            final sep = m[3] == ':' ? ': ' : '=';
            return quote.isNotEmpty
                ? '$quote$key$quote$sep$quote[REDACTED]$quote'
                : '$key: [REDACTED]';
          },
        )
        .replaceAllMapped(
          RegExp(
            r'''(["']?)\b((?:(?:access|refresh|auth|csrf|id|cookie)_?)?(?:session(?:_id)?|token|secret|password|passwd))\1\s*([:=])\s*(?:"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|(?:(?:Bearer|Basic)\s+)?[^\s&;,\n\]\}"']+)''',
            caseSensitive: false,
          ),
          (m) {
            final quote = m[1]!;
            final key = m[2]!;
            final sep = m[3] == ':' ? ': ' : '=';
            return quote.isNotEmpty
                ? '$quote$key$quote$sep$quote[REDACTED]$quote'
                : '$key$sep[REDACTED]';
          },
        );
    if (sanitized.length > 300 && sanitized.contains('DioException')) {
      return sanitized.split('\n').first;
    }
    return sanitized;
  }

  void _add(String level, String tag, String message) {
    final entry = LogEntry(
      timestamp: DateTime.now(),
      level: level,
      tag: tag,
      message: message,
    );
    _logs.add(entry);
    if (_logs.length > _maxLogs) {
      _logs.removeAt(0);
    }
    if (kDebugMode) {
      print(entry.toString());
    }
  }

  List<LogEntry> get logs => List.unmodifiable(_logs);

  int get errorCount => _logs.where((e) => e.level == 'ERROR').length;
  int get warnCount => _logs.where((e) => e.level == 'WARN').length;
  int get syncCount => _logs.where((e) => e.level == 'SYNC').length;
  int get netCount => _logs.where((e) => e.level == 'NET').length;

  List<LogEntry> getLogsByLevel(String? level) {
    if (level == null || level == 'ALL') return List.unmodifiable(_logs);
    if (level == 'ISSUES') {
      return _logs.where((e) => e.level == 'ERROR' || e.level == 'WARN').toList();
    }
    return _logs.where((e) => e.level == level).toList();
  }

  String exportFormattedLogs({String? filterLevel, int maxEntries = 200}) {
    if (_logs.isEmpty) return '[暂无流水日志]';
    final target = getLogsByLevel(filterLevel);
    if (target.isEmpty) return '[该分类暂无日志记录]';
    final takeList = target.length > maxEntries ? target.sublist(target.length - maxEntries) : target;
    return takeList.map((e) => e.toString()).join('\n');
  }

  String _resolveRuntimeEnvLabel() {
    final platformName = switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iOS',
      TargetPlatform.windows => 'Windows',
      TargetPlatform.macOS => 'macOS',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.fuchsia => 'Fuchsia',
    };
    final buildMode = kReleaseMode ? 'Release' : (kProfileMode ? 'Profile' : 'Debug');
    return '$platformName $buildMode';
  }

  /// Builds a concise summary report (~15 lines) ideal for fast sharing with developer
  String buildConciseDiagnosticSummary({
    String appVersion = currentAppVersion,
    String buildNumber = currentBuildNumber,
    String activeAccountName = '未登录',
    String activePlatformName = '未选择',
    String activeShortId = '无',
    int activeLp = 0,
    int activeMr = 0,
    String clubName = '',
    int dbBattleRecordsCount = 0,
    String? currentUrl,
  }) {
    final nowStr = DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());
    final sb = StringBuffer();
    sb.writeln('【街霸6助手 - 运行诊断摘要】 ($nowStr)');
    sb.writeln('版本: $appVersion | 构建: $buildNumber | 环境: ${_resolveRuntimeEnvLabel()}');
    sb.writeln('账号: $activeAccountName (Short ID: $activeShortId, 平台: $activePlatformName)');
    sb.writeln('段位: $activeLp LP | $activeMr MR' + (clubName.isNotEmpty ? ' | 战队: [$clubName]' : ''));
    sb.writeln('本地 SQLite 对局库: 已缓存 $dbBattleRecordsCount 场历史战绩');
    if (currentUrl != null && currentUrl.isNotEmpty) {
      sb.writeln('网页定位: $currentUrl');
    }
    sb.writeln('日志状态: 异常 $errorCount 次 | 警告 $warnCount 次 | 同步流水 $syncCount 条');

    final recentIssues = _logs.where((e) => e.level == 'ERROR' || e.level == 'WARN').toList();
    if (recentIssues.isEmpty) {
      sb.writeln('健康状态: 运行稳定，未检测到关键报错');
    } else {
      sb.writeln('核心异常简报 (最新 ${recentIssues.length > 4 ? 4 : recentIssues.length} 项):');
      for (final issue in recentIssues.reversed.take(4)) {
        final timeStr = DateFormat('HH:mm:ss').format(issue.timestamp);
        sb.writeln('  [$timeStr] [${issue.level}] ${issue.tag}: ${issue.message}');
      }
    }
    return sb.toString();
  }

  /// Builds a comprehensive report with both summary and full execution logs
  String buildComprehensiveReport({
    String appVersion = currentAppVersion,
    String buildNumber = currentBuildNumber,
    String activeAccountName = '未登录',
    String activePlatformName = '未选择',
    String activeShortId = '无',
    int activeLp = 0,
    int activeMr = 0,
    String clubName = '',
    int dbBattleRecordsCount = 0,
    String? currentUrl,
    String? pageTitle,
    String? webviewDiagnosticJson,
  }) {
    final sb = StringBuffer();
    sb.writeln(buildConciseDiagnosticSummary(
      appVersion: appVersion,
      buildNumber: buildNumber,
      activeAccountName: activeAccountName,
      activePlatformName: activePlatformName,
      activeShortId: activeShortId,
      activeLp: activeLp,
      activeMr: activeMr,
      clubName: clubName,
      dbBattleRecordsCount: dbBattleRecordsCount,
      currentUrl: currentUrl,
    ));
    sb.writeln('');

    if (webviewDiagnosticJson != null && webviewDiagnosticJson.isNotEmpty) {
      sb.writeln('------------------ 网页抓包与 Next.js 数据 ------------------');
      sb.writeln(webviewDiagnosticJson);
      sb.writeln('');
    }

    sb.writeln('------------------ 全量运行流水 (最新 ${_logs.length} 条) ------------------');
    sb.writeln(exportFormattedLogs(maxEntries: 150));
    sb.writeln('========================================================================');

    return sb.toString();
  }

  void clear() async {
    _logs.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_crashLogPrefKey);
    } catch (_) {}
  }
}
