import 'package:flutter/services.dart';

import '../models/app_entry.dart';
import 'installed_version.dart';

/// Android 原生侧提供的包信息通道。
///
/// 方法：
/// - `getPackageVersion(String packageName) -> String?`
///   读取已安装包 versionName；未安装时返回 null。
///
/// 需要在 Android 原生侧注册同名 MethodChannel（由 CI 配置脚本注入
/// MainActivity.kt，见 `.github/workflows/build-android.yml`）。
class _PackageManagerChannel {
  static const MethodChannel _channel =
      MethodChannel('com.example.update_checker/package_manager');

  static Future<String?> getVersionName(String packageName) async {
    try {
      final result = await _channel.invokeMethod<String>(
        'getPackageVersion',
        {'packageName': packageName},
      );
      return result;
    } on PlatformException catch (e) {
      throw Exception('原生侧读取包版本失败：${e.message}');
    } on MissingPluginException {
      throw Exception('Android 原生包信息通道未注册（请确认安装的是正式 apk）');
    }
  }

  static Future<bool> isInstalled(String packageName) async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'isPackageInstalled',
        {'packageName': packageName},
      );
      return result ?? false;
    } on PlatformException catch (e) {
      throw Exception('原生侧查询包是否存在失败：${e.message}');
    } on MissingPluginException {
      throw Exception('Android 原生包信息通道未注册（请确认安装的是正式 apk）');
    }
  }
}

/// Android 上的已安装版本读取。
///
/// - `autoPackageName`：按包名通过原生 `PackageManager` 读 versionName
/// - `manual`：直接返回手填值
/// - 其余来源：Android 上不支持，返回失败
class AndroidInstalledVersionReader implements InstalledVersionReader {
  const AndroidInstalledVersionReader();

  @override
  Future<InstalledVersionResult> read(AppEntry entry) async {
    switch (entry.installedSource) {
      case InstalledVersionSource.manual:
        final v = entry.manualInstalledVersion.trim();
        if (v.isEmpty) {
          return const InstalledVersionResult.fail('未填写手动版本号');
        }
        return InstalledVersionResult.manual(v);

      case InstalledVersionSource.autoPackageName:
        return _readByPackageName(entry);

      case InstalledVersionSource.autoRegistry:
        return const InstalledVersionResult.fail(
          'Android 上不支持注册表读取方式，请改用包名方式',
        );

      case InstalledVersionSource.autoFileVersion:
        return const InstalledVersionResult.fail(
          'Android 上不支持 exe 文件版本读取方式，请改用包名方式',
        );
    }
  }

  Future<InstalledVersionResult> _readByPackageName(AppEntry entry) async {
    final pkg = entry.installedPackageName.trim();
    if (pkg.isEmpty) {
      return const InstalledVersionResult.fail('未填写应用包名');
    }

    // 包名格式粗校验：至少两段、只含字母数字下划线点。
    final valid = RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$');
    if (!valid.hasMatch(pkg)) {
      return InstalledVersionResult.fail('包名格式不正确：$pkg');
    }

    try {
      final version = await _PackageManagerChannel.getVersionName(pkg);
      if (version == null || version.trim().isEmpty) {
        return InstalledVersionResult.fail('设备上未安装包名为「$pkg」的应用');
      }
      return InstalledVersionResult.ok(version.trim());
    } catch (e) {
      return InstalledVersionResult.fail('$e');
    }
  }
}
