import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'installer_service.dart';

/// Android 原生侧提供的安装/文件通道。
///
/// 方法：
/// - `installApk(String filePath) -> bool`
///   通过 FileProvider 构造 content:// URI 并拉起系统安装器；用户需在
///   系统界面手动点「安装」。返回 true 表示 Intent 已启动。
/// - `openDirectory(String dirPath) -> bool`
///   打开指定目录（通常是下载目录）；返回 true 表示已启动。
///
/// 需要在 Android 原生侧注册同名 MethodChannel（由 CI 配置脚本注入
/// MainActivity.kt，见 `.github/workflows/build-android.yml`）。
class _InstallerChannel {
  static const MethodChannel _channel =
      MethodChannel('com.example.update_checker/installer');

  static Future<bool> installApk(String filePath) async {
    try {
      final r = await _channel.invokeMethod<bool>(
        'installApk',
        {'filePath': filePath},
      );
      return r ?? false;
    } on PlatformException catch (e) {
      throw Exception('原生侧启动安装器失败：${e.message}');
    } on MissingPluginException {
      throw Exception('Android 原生安装通道未注册（请确认安装的是正式 apk）');
    }
  }

  static Future<bool> openDirectory(String dirPath) async {
    try {
      final r = await _channel.invokeMethod<bool>(
        'openDirectory',
        {'dirPath': dirPath},
      );
      return r ?? false;
    } on PlatformException catch (e) {
      throw Exception('原生侧打开目录失败：${e.message}');
    } on MissingPluginException {
      throw Exception('Android 原生安装通道未注册（请确认安装的是正式 apk）');
    }
  }
}

/// Android 安装/定位实现。
///
/// Android 的安装必须由用户手动点击系统弹窗的「安装」按钮，我们只能拉起
/// 系统安装器；因此 runInstaller 成功时返回 started。
class AndroidInstaller implements PlatformInstaller {
  const AndroidInstaller();

  @override
  Future<InstallResult> runInstaller(
    String filePath, {
    String silentArgs = '',
  }) async {
    final lower = filePath.toLowerCase();
    if (!lower.endsWith('.apk')) {
      return InstallResult.fail('Android 上只能安装 .apk 文件');
    }
    if (silentArgs.trim().isNotEmpty) {
      return InstallResult.fail(
        'Android 上不支持静默参数，请在系统弹窗里手动完成安装',
      );
    }
    try {
      final ok = await _InstallerChannel.installApk(filePath);
      if (!ok) {
        return InstallResult.fail('未能启动系统安装器');
      }
      return InstallResult.started();
    } catch (e) {
      return InstallResult.fail('$e');
    }
  }

  @override
  Future<void> revealFile(String filePath) async {
    // Android 无法高亮单个文件，退化为打开所在目录。
    final dir = p.dirname(filePath);
    await openDirectory(dir);
  }

  @override
  Future<void> openDirectory(String dirPath) async {
    try {
      await _InstallerChannel.openDirectory(dirPath);
    } catch (_) {
      // 静默失败：调用方会再提示用户。
    }
  }
}
