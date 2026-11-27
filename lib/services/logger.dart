import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../utils/path_util.dart';

/// 日志级别。
enum LogLevel { info, success, warning, error }

String logLevelLabel(LogLevel l) {
  switch (l) {
    case LogLevel.success:
      return '成功';
    case LogLevel.warning:
      return '警告';
    case LogLevel.error:
      return '错误';
    case LogLevel.info:
    default:
      return '信息';
  }
}

/// 单条日志。
class LogEntry {
  final DateTime time;
  final LogLevel level;
  final String message;

  /// 关联的应用 ID（可空）。UI 可据此过滤。
  final String? appId;

  LogEntry({
    required this.time,
    required this.level,
    required this.message,
    this.appId,
  });

  String get formattedTime {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }

  String get fullTimestamp {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }
}

/// 全局日志总线。
///
/// - 内存保留最近 [maxInMemory] 条，供 UI 即时展示
/// - 同时异步写文件，按天分文件，位于 data/logs/YYYY-MM-DD.log
/// - UI 通过 ChangeNotifier 订阅
class AppLogger extends ChangeNotifier {
  AppLogger._();

  static final AppLogger instance = AppLogger._();

  static const int maxInMemory = 2000;

  final List<LogEntry> _entries = [];
  final StreamController<LogEntry> _stream =
      StreamController<LogEntry>.broadcast();

  IOSink? _sink;
  String? _sinkDate;
  bool _fileEnabled = true;

  List<LogEntry> get entries => List.unmodifiable(_entries);
  Stream<LogEntry> get stream => _stream.stream;

  /// 关闭文件写入（测试用）。
  void setFileEnabled(bool v) {
    _fileEnabled = v;
  }

  void info(String message, {String? appId}) =>
      _add(LogLevel.info, message, appId);

  void success(String message, {String? appId}) =>
      _add(LogLevel.success, message, appId);

  void warning(String message, {String? appId}) =>
      _add(LogLevel.warning, message, appId);

  void error(String message, {String? appId}) =>
      _add(LogLevel.error, message, appId);

  void _add(LogLevel level, String message, String? appId) {
    final entry = LogEntry(
      time: DateTime.now(),
      level: level,
      message: message,
      appId: appId,
    );
    _entries.add(entry);
    if (_entries.length > maxInMemory) {
      _entries.removeRange(0, _entries.length - maxInMemory);
    }
    _stream.add(entry);
    _writeToFile(entry);
    // 高频日志时避免每次 notify 造成 UI 抖动：合并到微任务。
    scheduleMicrotask(notifyListeners);
  }

  Future<void> _writeToFile(LogEntry entry) async {
    if (!_fileEnabled) return;
    try {
      final now = entry.time;
      String two(int v) => v.toString().padLeft(2, '0');
      final dateStr =
          '${now.year}-${two(now.month)}-${two(now.day)}';
      if (_sink == null || _sinkDate != dateStr) {
        await _sink?.flush();
        await _sink?.close();
        _sink = null;
        final logDir = await PathUtil.logDir();
        await PathUtil.ensureDir(logDir);
        final file = File(p.join(logDir, '$dateStr.log'));
        _sink = file.openWrite(mode: FileMode.append);
        _sinkDate = dateStr;
      }
      final tag = logLevelLabel(entry.level);
      _sink!.writeln('[${entry.fullTimestamp}] [$tag] ${entry.message}');
    } catch (e) {
      // 写文件失败不阻断 UI 日志，只 debugPrint。
      debugPrint('日志写文件失败：$e');
    }
  }

  /// 清空内存日志（不动已写文件）。
  void clear() {
    _entries.clear();
    notifyListeners();
  }

  /// 导出当前内存日志为文本。
  String exportText() {
    final buf = StringBuffer();
    for (final e in _entries) {
      buf.writeln(
        '[${e.fullTimestamp}] [${logLevelLabel(e.level)}] ${e.message}',
      );
    }
    return buf.toString();
  }

  /// 关闭日志文件句柄（退出前调用）。
  Future<void> close() async {
    await _sink?.flush();
    await _sink?.close();
    _sink = null;
    _sinkDate = null;
  }

  @override
  void dispose() {
    _sink?.close();
    _stream.close();
    super.dispose();
  }
}
