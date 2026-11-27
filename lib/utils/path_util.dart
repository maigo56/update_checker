import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 全平台路径解析。
///
/// - Windows：数据与下载默认都放在 exe 同目录的 `data/` 与 `downloads/`，
///   整个文件夹拷走即完整便携。
/// - Android：数据放应用私有目录，下载默认放应用外部私有目录
///   （可由全局设置覆盖为 SAF 授权目录）。
class PathUtil {
  static String? _cachedBaseDir;

  /// 便携基础目录。
  static Future<String> baseDir() async {
    if (_cachedBaseDir != null) return _cachedBaseDir!;
    if (Platform.isWindows) {
      _cachedBaseDir = _resolveWindowsBaseDir();
    } else {
      final dir = await getApplicationSupportDirectory();
      _cachedBaseDir = dir.path;
    }
    return _cachedBaseDir!;
  }

  static String _resolveWindowsBaseDir() {
    try {
      final exePath = Platform.resolvedExecutable;
      final exeName = p.basename(exePath).toLowerCase();
      // 开发态下 resolvedExecutable 可能是 dart.exe / flutter_tester.exe 等，
      // 此时退回当前工作目录，避免把数据写进 Flutter SDK 目录。
      final isDevExe = exeName == 'dart.exe' ||
          exeName == 'dartaotruntime.exe' ||
          exeName == 'flutter_tester.exe';
      final isInFlutterSdk = exePath.contains('flutter') &&
          exeName != 'update_checker.exe';
      if (isDevExe || isInFlutterSdk) {
        return Directory.current.path;
      }
      return p.dirname(exePath);
    } catch (_) {
      return Directory.current.path;
    }
  }

  /// 数据目录（含 data.json、日志、备份）。
  static Future<String> dataDir() async =>
      p.join(await baseDir(), 'data');

  /// data.json 完整路径。
  static Future<String> dataFile() async =>
      p.join(await dataDir(), 'data.json');

  /// 备份目录（每次保存前备份旧 data.json）。
  static Future<String> backupDir() async =>
      p.join(await dataDir(), 'backups');

  /// 日志目录。
  static Future<String> logDir() async =>
      p.join(await dataDir(), 'logs');

  /// 临时目录（解压中转用）。
  static Future<String> tempDir() async =>
      p.join(await baseDir(), 'temp');

  /// 默认下载目录（全局设置未配置时使用）。
  static Future<String> defaultDownloadDir() async =>
      p.join(await baseDir(), 'downloads');

  /// 确保目录存在，返回路径。
  static Future<String> ensureDir(String path) async {
    final dir = Directory(path);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  /// 确保某个路径的父目录存在。
  static Future<void> ensureParentOf(String filePath) async {
    final parent = p.dirname(filePath);
    await ensureDir(parent);
  }

  /// 生成一个带时间戳的文件名，避免冲突。
  static String timestampedName(String base, String ext) {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final ts = '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    return '${base}_$ts$ext';
  }

  /// 列出目录下全部文件（不递归），按修改时间倒序。
  static Future<List<File>> listFilesByMtime(String dirPath) async {
    final dir = Directory(dirPath);
    if (!await dir.exists()) return <File>[];
    final files = <File>[];
    await for (final e in dir.list(followLinks: false)) {
      if (e is File) files.add(e);
    }
    files.sort((a, b) {
      final ma = a.statSync().modified;
      final mb = b.statSync().modified;
      return mb.compareTo(ma);
    });
    return files;
  }

  /// 清理超过指定天数的旧备份/旧日志。
  static Future<void> cleanOldFiles(String dirPath, int keepDays) async {
    if (keepDays <= 0) return;
    final dir = Directory(dirPath);
    if (!await dir.exists()) return;
    final cutoff = DateTime.now().subtract(Duration(days: keepDays));
    await for (final e in dir.list(followLinks: false)) {
      if (e is File) {
        final st = await e.stat();
        if (st.modified.isBefore(cutoff)) {
          try {
            await e.delete();
          } catch (_) {}
        }
      }
    }
  }
}
