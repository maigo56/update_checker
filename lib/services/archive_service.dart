import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../models/app_entry.dart';
import '../utils/path_util.dart';
import 'logger.dart';

/// 解压准备结果。
class ArchivePrepareResult {
  final bool success;

  /// 解压后的临时目录（用户可手动处理 / tempOnly 模式）。
  final String? tempDir;

  /// 临时目录第一层的条目名列表（用于展示）。
  final List<String> topLevelEntries;

  /// 自动识别 / 按配置确定的「实际要移动的源根目录」。
  /// 为 null 表示结构复杂，需要用户手动选择 mode 或手动处理。
  final String? effectiveSrcRoot;

  /// 实际生效的解压模式（自动识别后填这里）。
  final ArchiveExtractMode effectiveMode;

  /// 检测到的安装程序（相对临时目录根的路径）。
  final List<String> detectedInstallers;

  /// 面向用户的建议 / 说明。
  final String? hint;

  final String? error;

  const ArchivePrepareResult({
    required this.success,
    this.tempDir,
    this.topLevelEntries = const [],
    this.effectiveSrcRoot,
    this.effectiveMode = ArchiveExtractMode.auto,
    this.detectedInstallers = const [],
    this.hint,
    this.error,
  });

  factory ArchivePrepareResult.fail(String error) =>
      ArchivePrepareResult(success: false, error: error);
}

/// 移动结果。
class ArchiveMoveResult {
  final bool success;
  final int movedCount;
  final int skippedCount;
  final int overwrittenCount;
  final int renamedCount;
  final String? error;
  final List<String> details;

  const ArchiveMoveResult({
    required this.success,
    this.movedCount = 0,
    this.skippedCount = 0,
    this.overwrittenCount = 0,
    this.renamedCount = 0,
    this.error,
    this.details = const [],
  });

  factory ArchiveMoveResult.fail(String error) =>
      ArchiveMoveResult(success: false, error: error);
}

/// 需要向用户询问的冲突（供 UI 弹窗用）。
class ArchiveConflict {
  final String relativePath;
  final String existingPath;
  final String incomingPath;
  ArchiveConflict({
    required this.relativePath,
    required this.existingPath,
    required this.incomingPath,
  });
}

/// 压缩包处理服务。
///
/// 支持的格式：zip / tar / tar.gz / tgz / gz
/// 不支持的格式：7z / rar（需要外部工具，直接提示用户手动处理）
class ArchiveService {
  /// 单个压缩包体积上限（字节）。超过直接报错，避免爆内存。
  static const int maxArchiveBytes = 2 * 1024 * 1024 * 1024;

  /// 解压 [archivePath] 到临时目录并扫描结构。
  ///
  /// 临时目录由 [PathUtil.tempDir] + 时间戳生成。
  static Future<ArchivePrepareResult> prepare({
    required String archivePath,
    required ArchiveExtractMode mode,
  }) async {
    final file = File(archivePath);
    if (!await file.exists()) {
      return ArchivePrepareResult.fail('压缩包不存在：$archivePath');
    }
    final size = await file.length();
    if (size <= 0) {
      return ArchivePrepareResult.fail('压缩包为空');
    }
    if (size > maxArchiveBytes) {
      return ArchivePrepareResult.fail(
        '压缩包过大（${(size / 1024 / 1024).toStringAsFixed(1)} MB），'
        '暂不支持自动解压，请手动处理',
      );
    }

    final kind = _detectKind(archivePath);
    if (kind == _ArchiveKind.unsupported) {
      return ArchivePrepareResult.fail(
        '不支持的压缩包格式：${p.basename(archivePath)}（仅支持 zip / tar / tar.gz），'
        '请手动解压',
      );
    }

    final tempRoot = await PathUtil.tempDir();
    await PathUtil.ensureDir(tempRoot);
    final outDir = p.join(
      tempRoot,
      PathUtil.timestampedName('extract', ''),
    );
    await PathUtil.ensureDir(outDir);

    try {
      await _extractTo(archivePath, kind, outDir);
    } catch (e) {
      AppLogger.instance.error('解压失败：$e');
      return ArchivePrepareResult.fail('解压失败：$e');
    }

    final entries = await _scanTopLevel(outDir);
    if (entries.isEmpty) {
      return ArchivePrepareResult(
        success: false,
        tempDir: outDir,
        error: '解压后为空（已排除系统垃圾文件）',
      );
    }

    final installers = await _detectInstallers(outDir);

    // 决定实际源根目录与模式。
    final resolved = await _resolveSourceRoot(
      outDir: outDir,
      topLevel: entries,
      mode: mode,
    );

    return ArchivePrepareResult(
      success: true,
      tempDir: outDir,
      topLevelEntries: entries,
      effectiveSrcRoot: resolved.srcRoot,
      effectiveMode: resolved.mode,
      detectedInstallers: installers,
      hint: resolved.hint,
    );
  }

  /// 把 [prepare] 得到的源目录内容移动到 [targetDir]。
  ///
  /// [conflictPolicy] 为 [ArchiveConflictPolicy.ask] 时，遇到冲突会把冲突记入
  /// 返回值的 details 并跳过该条（不覆盖）。调用方可逐条询问后再调用本方法
  /// 传入具体策略。
  static Future<ArchiveMoveResult> moveTo({
    required String srcRoot,
    required String targetDir,
    required ArchiveConflictPolicy conflictPolicy,
  }) async {
    final srcDir = Directory(srcRoot);
    if (!await srcDir.exists()) {
      return ArchiveMoveResult.fail('源目录不存在：$srcRoot');
    }
    await PathUtil.ensureDir(targetDir);

    var moved = 0;
    var skipped = 0;
    var overwritten = 0;
    var renamed = 0;
    final details = <String>[];

    final entries = await srcDir.list(followLinks: false).toList();
    for (final entity in entries) {
      final name = p.basename(entity.path);
      if (_isSystemJunk(name)) {
        skipped++;
        continue;
      }
      final dest = p.join(targetDir, name);
      try {
        final r = await _moveOne(
          entity,
          dest,
          policy: conflictPolicy,
        );
        switch (r) {
          case _MoveOutcome.moved:
            moved++;
            break;
          case _MoveOutcome.overwritten:
            overwritten++;
            break;
          case _MoveOutcome.skipped:
            skipped++;
            break;
          case _MoveOutcome.renamed:
            renamed++;
            details.add('重命名保留：$name → ${p.basename(r.renamedTo!)}');
            break;
        }
      } catch (e) {
        details.add('$name 移动失败：$e');
      }
    }

    return ArchiveMoveResult(
      success: true,
      movedCount: moved,
      skippedCount: skipped,
      overwrittenCount: overwritten,
      renamedCount: renamed,
      details: details,
    );
  }

  /// 清理临时目录（成功后调用）。
  static Future<void> cleanupTemp(String tempDir) async {
    try {
      final dir = Directory(tempDir);
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (e) {
      AppLogger.instance.warning('清理临时目录失败：$e');
    }
  }

  /// 列出临时目录第一层条目（用于 UI 展示 / 手动处理）。
  static Future<List<String>> _scanTopLevel(String dir) async {
    final d = Directory(dir);
    if (!await d.exists()) return [];
    final names = <String>[];
    await for (final e in d.list(followLinks: false)) {
      final name = p.basename(e.path);
      if (_isSystemJunk(name)) continue;
      names.add(name);
    }
    names.sort();
    return names;
  }

  /// 递归找 setup.exe / install.exe / *.msi。
  static Future<List<String>> _detectInstallers(String root) async {
    final d = Directory(root);
    if (!await d.exists()) return [];
    final out = <String>[];
    await for (final e in d.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final lower = p.basename(e.path).toLowerCase();
      if (lower == 'setup.exe' ||
          lower == 'install.exe' ||
          lower.endsWith('.msi')) {
        out.add(p.relative(e.path, from: root));
        if (out.length >= 5) break;
      }
    }
    return out;
  }

  /// 自动/手动识别实际源根目录。
  static Future<_ResolvedRoot> _resolveSourceRoot({
    required String outDir,
    required List<String> topLevel,
    required ArchiveExtractMode mode,
  }) async {
    if (mode == ArchiveExtractMode.tempOnly) {
      return _ResolvedRoot(
        srcRoot: null,
        mode: mode,
        hint: '仅解压到临时目录，未移动文件。'
            '点击「打开文件夹」手动处理，完成后临时目录可安全删除',
      );
    }

    if (mode == ArchiveExtractMode.flat) {
      return _ResolvedRoot(srcRoot: outDir, mode: mode);
    }

    if (mode == ArchiveExtractMode.skip1) {
      if (topLevel.length != 1) {
        return _ResolvedRoot(
          srcRoot: outDir,
          mode: ArchiveExtractMode.flat,
          hint: '第一层有 ${topLevel.length} 个条目，跳过 1 层不适用，已改按扁平处理',
        );
      }
      final only = p.join(outDir, topLevel.first);
      if (await FileSystemEntity.isDirectory(only)) {
        return _ResolvedRoot(srcRoot: only, mode: mode);
      }
      return _ResolvedRoot(
        srcRoot: outDir,
        mode: ArchiveExtractMode.flat,
        hint: '第一层唯一项不是文件夹，已改按扁平处理',
      );
    }

    if (mode == ArchiveExtractMode.skip2) {
      final r1 = await _descendOnce(outDir, topLevel);
      if (r1 == null) {
        return _ResolvedRoot(
          srcRoot: outDir,
          mode: ArchiveExtractMode.flat,
          hint: '跳过 2 层不适用，已改按扁平处理',
        );
      }
      final inner = await _scanTopLevel(r1);
      final r2 = await _descendOnce(r1, inner);
      if (r2 == null) {
        return _ResolvedRoot(srcRoot: r1, mode: ArchiveExtractMode.skip1);
      }
      return _ResolvedRoot(srcRoot: r2, mode: mode);
    }

    // auto：
    if (topLevel.length != 1) {
      return _ResolvedRoot(srcRoot: outDir, mode: ArchiveExtractMode.flat);
    }
    final only = p.join(outDir, topLevel.first);
    if (!await FileSystemEntity.isDirectory(only)) {
      // 只有一个文件 → 扁平。
      return _ResolvedRoot(srcRoot: outDir, mode: ArchiveExtractMode.flat);
    }
    // 只有一个文件夹 → 再看里面。
    final inner = await _scanTopLevel(only);
    if (inner.isEmpty) {
      return _ResolvedRoot(
        srcRoot: outDir,
        mode: ArchiveExtractMode.flat,
        hint: '第一层唯一文件夹内部为空，已按扁平处理',
      );
    }
    if (inner.length == 1) {
      final innerOnly = p.join(only, inner.first);
      if (await FileSystemEntity.isDirectory(innerOnly)) {
        // 再嵌套（压→文件夹→文件夹→文件），不自动跳两层。
        return _ResolvedRoot(
          srcRoot: outDir,
          mode: ArchiveExtractMode.flat,
          hint: '检测到嵌套两层文件夹，为避免误移动未自动跳过。'
              '如需要，请在设置里选择「跳过 2 层」或手动处理',
        );
      }
    }
    // 一个文件夹里含多个条目 → 跳过 1 层。
    return _ResolvedRoot(srcRoot: only, mode: ArchiveExtractMode.skip1);
  }

  static Future<String?> _descendOnce(
    String root,
    List<String> topLevel,
  ) async {
    if (topLevel.length != 1) return null;
    final only = p.join(root, topLevel.first);
    if (!await FileSystemEntity.isDirectory(only)) return null;
    return only;
  }

  // ============ 解压实现 ============

  static _ArchiveKind _detectKind(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.zip')) return _ArchiveKind.zip;
    if (lower.endsWith('.tar.gz') || lower.endsWith('.tgz')) {
      return _ArchiveKind.tarGz;
    }
    if (lower.endsWith('.tar')) return _ArchiveKind.tar;
    if (lower.endsWith('.gz')) return _ArchiveKind.gz;
    if (lower.endsWith('.7z') || lower.endsWith('.rar')) {
      return _ArchiveKind.unsupported;
    }
    return _ArchiveKind.unsupported;
  }

  static Future<void> _extractTo(
    String archivePath,
    _ArchiveKind kind,
    String outDir,
  ) async {
    final bytes = await File(archivePath).readAsBytes();
    Archive archive;
    switch (kind) {
      case _ArchiveKind.zip:
        archive = ZipDecoder().decodeBytes(bytes);
        break;
      case _ArchiveKind.tar:
        archive = TarDecoder().decodeBytes(bytes);
        break;
      case _ArchiveKind.tarGz:
        final tarBytes = GZipDecoder().decodeBytes(bytes);
        archive = TarDecoder().decodeBytes(tarBytes);
        break;
      case _ArchiveKind.gz:
        final out = GZipDecoder().decodeBytes(bytes);
        final base = p.basenameWithoutExtension(archivePath);
        final f = File(p.join(outDir, base));
        await f.writeAsBytes(out, flush: true);
        return;
      case _ArchiveKind.unsupported:
        throw UnsupportedError('不支持的压缩包格式');
    }

    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      final name = entry.name;
      if (name.isEmpty) continue;
      // 安全校验：禁止绝对路径和 .. 逃逸。
      if (p.isAbsolute(name) || name.contains('..')) continue;
      final outPath = p.join(outDir, name);
      await PathUtil.ensureParentOf(outPath);
      final data = entry.content as List<int>?;
      if (data == null) continue;
      await File(outPath).writeAsBytes(data, flush: true);
    }
  }

  // ============ 移动单个条目 ============

  static Future<_MoveResult> _moveOne(
    FileSystemEntity src,
    String dest, {
    required ArchiveConflictPolicy policy,
  }) async {
    final destType = await FileSystemEntity.type(dest, followLinks: false);
    final exists = destType != FileSystemEntityType.notFound;

    if (!exists) {
      await _copyEntity(src.path, dest);
      await _deleteEntity(src.path);
      return const _MoveResult(_MoveOutcome.moved);
    }

    switch (policy) {
      case ArchiveConflictPolicy.overwrite:
        await _deleteEntity(dest);
        await _copyEntity(src.path, dest);
        await _deleteEntity(src.path);
        return const _MoveResult(_MoveOutcome.overwritten);

      case ArchiveConflictPolicy.skip:
        return const _MoveResult(_MoveOutcome.skipped);

      case ArchiveConflictPolicy.rename:
        final newDest = _uniqueName(dest);
        await _copyEntity(src.path, newDest);
        await _deleteEntity(src.path);
        return _MoveResult(_MoveOutcome.renamed, renamedTo: newDest);

      case ArchiveConflictPolicy.ask:
        // 未指定时按跳过处理（避免静默覆盖）；调用方应先询问用户。
        return const _MoveResult(_MoveOutcome.skipped);
    }
  }

  static Future<void> _copyEntity(String from, String to) async {
    final type = await FileSystemEntity.type(from, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      await _copyDir(Directory(from), to);
    } else if (type == FileSystemEntityType.file) {
      await PathUtil.ensureParentOf(to);
      await File(from).copy(to);
    }
  }

  static Future<void> _copyDir(Directory from, String to) async {
    await PathUtil.ensureDir(to);
    await for (final e in from.list(followLinks: false)) {
      final name = p.basename(e.path);
      final dest = p.join(to, name);
      if (e is Directory) {
        await _copyDir(e, dest);
      } else if (e is File) {
        await e.copy(dest);
      }
    }
  }

  static Future<void> _deleteEntity(String path) async {
    try {
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type == FileSystemEntityType.directory) {
        await Directory(path).delete(recursive: true);
      } else if (type == FileSystemEntityType.file) {
        await File(path).delete();
      }
    } catch (_) {}
  }

  static String _uniqueName(String dest) {
    final dir = p.dirname(dest);
    final name = p.basename(dest);
    final ext = p.extension(name);
    final base = ext.isEmpty ? name : name.substring(0, name.length - ext.length);
    var i = 1;
    while (true) {
      final candidate = p.join(dir, '$base($i)$ext');
      if (!FileSystemEntity.isFileSync(candidate) &&
          !FileSystemEntity.isDirectorySync(candidate)) {
        return candidate;
      }
      i++;
      if (i > 9999) return candidate;
    }
  }

  static bool _isSystemJunk(String name) {
    if (name == '__MACOSX') return true;
    if (name == '.DS_Store') return true;
    if (name == 'Thumbs.db') return true;
    if (name == 'desktop.ini') return true;
    if (name.startsWith('.')) return true;
    return false;
  }
}

enum _ArchiveKind { zip, tar, tarGz, gz, unsupported }

class _ResolvedRoot {
  final String? srcRoot;
  final ArchiveExtractMode mode;
  final String? hint;
  const _ResolvedRoot({
    required this.srcRoot,
    required this.mode,
    this.hint,
  });
}

enum _MoveOutcome { moved, overwritten, skipped, renamed }

class _MoveResult {
  final _MoveOutcome outcome;
  final String? renamedTo;
  const _MoveResult(this.outcome, {this.renamedTo});
}
