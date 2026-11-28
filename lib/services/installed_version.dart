import 'dart:io';

import '../models/app_entry.dart';
import 'installed_version_android.dart';
import 'installed_version_win.dart';

/// 一次已安装版本读取的结果。
class InstalledVersionResult {
  /// 读到/手填的版本字符串；null 表示读不到。
  final String? value;

  /// 读取过程中的错误（面向用户，如「注册表未找到」「包未安装」）。
  final String? error;

  /// 是否为「用户手动填写」来源。
  final bool isManual;

  const InstalledVersionResult.ok(String this.value)
      : error = null,
        isManual = false;

  const InstalledVersionResult.manual(String this.value)
      : error = null,
        isManual = true;

  const InstalledVersionResult.fail(this.error)
      : value = null,
        isManual = false;

  bool get success => value != null && value!.isNotEmpty;
}

/// 已安装版本读取器统一接口。
abstract class InstalledVersionReader {
  /// 读取 [entry] 在本机的已安装版本。
  ///
  /// 不应抛异常——所有异常都应被内部捕获并转成 [InstalledVersionResult.fail]。
  Future<InstalledVersionResult> read(AppEntry entry);
}

/// 按应用配置的来源分派到具体实现。
class InstalledVersionReaderFactory {
  /// 创建读取器。
  ///
  /// - `manual`：直接返回手填值
  /// - Windows：`autoRegistry` / `autoFileVersion`
  /// - Android：`autoPackageName`
  /// 不匹配平台的自动退回 `manual`。
  static InstalledVersionReader create() {
    if (Platform.isWindows) {
      return const WindowsInstalledVersionReader();
    }
    if (Platform.isAndroid) {
      return const AndroidInstalledVersionReader();
    }
    return const _ManualOnlyReader();
  }
}

/// 一次性便捷函数：读取某应用在本机的已安装版本。
Future<InstalledVersionResult> readInstalledVersion(AppEntry entry) async {
  if (entry.installedSource == InstalledVersionSource.manual) {
    final v = entry.manualInstalledVersion.trim();
    if (v.isEmpty) {
      return const InstalledVersionResult.fail('未填写手动版本号');
    }
    return InstalledVersionResult.manual(v);
  }
  return InstalledVersionReaderFactory.create().read(entry);
}

/// 兜底实现：仅支持手动来源，其它来源一律返回失败。
class _ManualOnlyReader implements InstalledVersionReader {
  const _ManualOnlyReader();

  @override
  Future<InstalledVersionResult> read(AppEntry entry) async {
    if (entry.installedSource == InstalledVersionSource.manual) {
      final v = entry.manualInstalledVersion.trim();
      if (v.isEmpty) {
        return const InstalledVersionResult.fail('未填写手动版本号');
      }
      return InstalledVersionResult.manual(v);
    }
    return const InstalledVersionResult.fail('当前平台不支持自动读取已安装版本');
  }
}
