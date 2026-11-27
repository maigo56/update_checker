import 'dart:io';

import 'installer_android.dart';
import 'installer_win.dart';

/// 安装/启动结果。
///
/// 注意：`started` 表示「已把安装程序交给系统」，我们无法得知用户是否
/// 完成了安装。UI 层按「乐观假设」把 5 秒后无异常的 started 视为已安装。
enum InstallOutcome {
  /// 已启动安装程序 / 系统安装 Intent（用户后续手动完成配置）。
  started,

  /// 命令行安装完成，进程已退出。
  completed,

  /// 用户取消（例如系统弹窗被用户拒绝）。
  cancelled,

  /// 失败。
  failed,
}

class InstallResult {
  final InstallOutcome outcome;
  final String? error;

  /// 命令行安装时进程退出码（非命令行场景为 null）。
  final int? exitCode;

  const InstallResult._(this.outcome, {this.error, this.exitCode});

  factory InstallResult.started() =>
      const InstallResult._(InstallOutcome.started);

  factory InstallResult.completed({int? exitCode}) =>
      InstallResult._(InstallOutcome.completed, exitCode: exitCode);

  factory InstallResult.cancelled() =>
      const InstallResult._(InstallOutcome.cancelled);

  factory InstallResult.fail(String error) =>
      InstallResult._(InstallOutcome.failed, error: error);

  bool get success =>
      outcome == InstallOutcome.started || outcome == InstallOutcome.completed;

  @override
  String toString() {
    switch (outcome) {
      case InstallOutcome.started:
        return '已启动安装程序';
      case InstallOutcome.completed:
        return '安装命令已执行完成（退出码 ${exitCode ?? '?'}）';
      case InstallOutcome.cancelled:
        return '已取消';
      case InstallOutcome.failed:
        return '失败：${error ?? '未知错误'}';
    }
  }
}

/// 平台安装/打开抽象接口。
///
/// 三个方法都**不应抛异常**——所有失败都要被实现类转成 [InstallResult.fail]
/// 或静默返回（revealFile / openDirectory）。
abstract class PlatformInstaller {
  /// 运行安装包。
  ///
  /// - Windows：直接运行 exe / msi；若 [silentArgs] 不为空则通过命令行安装
  /// - Android：通过 FileProvider 拉起系统安装器
  Future<InstallResult> runInstaller(
    String filePath, {
    String silentArgs = '',
  });

  /// 打开文件所在目录并尽量高亮该文件（📂 按钮）。
  ///
  /// - Windows：`explorer /select,` 打开并选中
  /// - Android：打开所在目录（无法高亮单个文件）
  Future<void> revealFile(String filePath);

  /// 打开某个目录。
  Future<void> openDirectory(String dirPath);
}

/// 按平台分派。
class PlatformInstallerFactory {
  static PlatformInstaller create() {
    if (Platform.isWindows) return const WindowsInstaller();
    if (Platform.isAndroid) return const AndroidInstaller();
    return const _NoopInstaller();
  }
}

/// 便捷：运行安装包。
Future<InstallResult> runInstaller(
  String filePath, {
  String silentArgs = '',
}) =>
    PlatformInstallerFactory.create()
        .runInstaller(filePath, silentArgs: silentArgs);

/// 便捷：在文件管理器中定位文件（📂 按钮）。
Future<void> revealFile(String filePath) =>
    PlatformInstallerFactory.create().revealFile(filePath);

/// 便捷：打开目录。
Future<void> openDirectory(String dirPath) =>
    PlatformInstallerFactory.create().openDirectory(dirPath);

/// 兜底实现：当前平台不支持自动安装，但保留定位/打开目录的降级行为。
class _NoopInstaller implements PlatformInstaller {
  const _NoopInstaller();

  @override
  Future<InstallResult> runInstaller(
    String filePath, {
    String silentArgs = '',
  }) async =>
      InstallResult.fail('当前平台不支持自动运行安装包');

  @override
  Future<void> revealFile(String filePath) async {}

  @override
  Future<void> openDirectory(String dirPath) async {}
}
