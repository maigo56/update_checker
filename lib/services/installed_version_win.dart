import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/app_entry.dart';
import 'installed_version.dart';

/// 注册表里的 (DisplayName, DisplayVersion) 条目。
class _RegEntry {
  final String name;
  final String version;
  _RegEntry(this.name, this.version);
}

/// Windows 上的已安装版本读取。
///
/// - `autoRegistry`：查注册表卸载分支（HKLM 64/32 位 + HKCU），按 DisplayName 模糊匹配
/// - `autoFileVersion`：读指定 exe 的 ProductVersion（为空时退回 FileVersion）
/// - `autoPackageName`：Windows 不支持，直接返回失败
class WindowsInstalledVersionReader implements InstalledVersionReader {
  const WindowsInstalledVersionReader();

  /// 注册表列表缓存：一次批量检查里 20 个应用只会真正调用一次 PowerShell。
  static List<_RegEntry>? _registryCache;
  static DateTime? _registryCacheAt;
  static const Duration _cacheTtl = Duration(seconds: 60);

  @override
  Future<InstalledVersionResult> read(AppEntry entry) async {
    switch (entry.installedSource) {
      case InstalledVersionSource.manual:
        final v = entry.manualInstalledVersion.trim();
        if (v.isEmpty) {
          return const InstalledVersionResult.fail('未填写手动版本号');
        }
        return InstalledVersionResult.manual(v);
      case InstalledVersionSource.autoRegistry:
        return _readFromRegistry(entry);
      case InstalledVersionSource.autoFileVersion:
        return _readFromExeFileVersion(entry);
      case InstalledVersionSource.autoPackageName:
        return const InstalledVersionResult.fail(
          'Windows 上不支持按包名读取版本，请改用注册表或文件版本方式',
        );
    }
  }

  // ============ 注册表读取 ============

  Future<InstalledVersionResult> _readFromRegistry(AppEntry entry) async {
    final key = entry.registryMatchKey.trim().isEmpty
        ? entry.name.trim()
        : entry.registryMatchKey.trim();
    if (key.isEmpty) {
      return const InstalledVersionResult.fail('未填写注册表匹配关键字');
    }
    final List<_RegEntry> entries;
    try {
      entries = await _loadRegistryEntries();
    } catch (e) {
      return InstalledVersionResult.fail('读取注册表失败：$e');
    }
    if (entries.isEmpty) {
      return const InstalledVersionResult.fail('注册表里没有找到任何已安装软件');
    }
    final lowerKey = key.toLowerCase();
    final matched = entries
        .where((e) => e.name.toLowerCase().contains(lowerKey))
        .toList();
    if (matched.isEmpty) {
      return InstalledVersionResult.fail('注册表里未找到名称包含「$key」的软件');
    }
    // 名称完全相等优先；否则取最短名称（通常最匹配）。
    matched.sort((a, b) {
      final aEq = a.name.toLowerCase() == lowerKey;
      final bEq = b.name.toLowerCase() == lowerKey;
      if (aEq != bEq) return aEq ? -1 : 1;
      return a.name.length.compareTo(b.name.length);
    });
    final best = matched.first;
    if (best.version.trim().isEmpty) {
      return InstalledVersionResult.fail(
        '找到「${best.name}」但未读取到版本号',
      );
    }
    return InstalledVersionResult.ok(best.version.trim());
  }

  Future<List<_RegEntry>> _loadRegistryEntries() async {
    final now = DateTime.now();
    if (_registryCache != null &&
        _registryCacheAt != null &&
        now.difference(_registryCacheAt!) < _cacheTtl) {
      return _registryCache!;
    }

    const script = r'''
$ErrorActionPreference = 'SilentlyContinue'
$paths = @(
  'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
  'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
  'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
)
foreach ($p in $paths) {
  if (Test-Path $p) {
    Get-ChildItem -Path $p -ErrorAction SilentlyContinue | ForEach-Object {
      try {
        $props = Get-ItemProperty -Path $_.PSPath -ErrorAction Stop
        if ($props.DisplayName -and $props.DisplayVersion) {
          $s = [string]$props.DisplayName + '|' + [string]$props.DisplayVersion
          [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($s))
        }
      } catch {}
    }
  }
}
''';

    final result = await Process.run(
      'powershell',
      [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        script,
      ],
    ).timeout(
      const Duration(seconds: 15),
      onTimeout: () {
        throw TimeoutException('读取注册表超时');
      },
    );

    if (result.exitCode != 0) {
      debugPrint('reg 读取退出码 ${result.exitCode}: ${result.stderr}');
      throw Exception('PowerShell 退出码 ${result.exitCode}');
    }

    final out = (result.stdout as String?) ?? '';
    final list = <_RegEntry>[];
    for (final rawLine in out.split(RegExp(r'[\r\n]+'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      try {
        final decoded = utf8.decode(base64.decode(line));
        final idx = decoded.indexOf('|');
        if (idx <= 0) continue;
        final name = decoded.substring(0, idx).trim();
        final version = decoded.substring(idx + 1).trim();
        if (name.isEmpty) continue;
        list.add(_RegEntry(name, version));
      } catch (_) {
        // 非 base64 行忽略。
      }
    }
    _registryCache = list;
    _registryCacheAt = DateTime.now();
    return list;
  }

  // ============ exe 文件版本 ============

  Future<InstalledVersionResult> _readFromExeFileVersion(
    AppEntry entry,
  ) async {
    final path = entry.installedExePath.trim();
    if (path.isEmpty) {
      return const InstalledVersionResult.fail('未设置 exe 文件路径');
    }
    final file = File(path);
    if (!await file.exists()) {
      return InstalledVersionResult.fail('文件不存在：$path');
    }
    final escaped = path.replaceAll("'", "''");
    final script = '''
\$ErrorActionPreference = 'SilentlyContinue'
try {
  \$info = [System.Diagnostics.FileVersionInfo]::GetVersionInfo('$escaped')
  \$v = \$info.ProductVersion
  if (-not \$v) { \$v = \$info.FileVersion }
  if (\$v) {
    [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes([string]\$v))
  }
} catch {}
''';
    try {
      final result = await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-ExecutionPolicy',
          'Bypass',
          '-Command',
          script,
        ],
      ).timeout(
        const Duration(seconds: 10),
        onTimeout: () => throw TimeoutException('读取文件版本超时'),
      );
      final out = (result.stdout as String?)?.trim() ?? '';
      if (out.isEmpty) {
        return InstalledVersionResult.fail('该文件没有版本信息：$path');
      }
      final decoded = utf8.decode(base64.decode(out)).trim();
      if (decoded.isEmpty) {
        return const InstalledVersionResult.fail('文件版本信息为空');
      }
      return InstalledVersionResult.ok(decoded);
    } catch (e) {
      return InstalledVersionResult.fail('读取文件版本失败：$e');
    }
  }

  /// 清除注册表缓存（用户手动「重新读取本机版本」时调用）。
  static void clearCache() {
    _registryCache = null;
    _registryCacheAt = null;
  }
}
