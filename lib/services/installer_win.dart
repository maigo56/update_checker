import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../utils/path_util.dart';
import 'installer_service.dart';

/// Windows 安装/定位实现。
class WindowsInstaller implements PlatformInstaller {
  const WindowsInstaller();

  @override
  Future<InstallResult> runInstaller(
    String filePath, {
    String silentArgs = '',
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      return InstallResult.fail('文件不存在：$filePath');
    }

    final lower = filePath.toLowerCase();
    final isMsi = lower.endsWith('.msi');
    final isExe = lower.endsWith('.exe');

    if (!isMsi && !isExe) {
      return InstallResult.fail('不是可执行的安装包（仅支持 .exe / .msi）');
    }

    // 有静默参数 → 命令行方式，等待进程退出；否则拉起安装向导后立即返回。
    if (silentArgs.trim().isNotEmpty) {
      return _runCommandLine(
        filePath: filePath,
        isMsi: isMsi,
        args: silentArgs,
      );
    }

    try {
      if (isMsi) {
        // msi 必须通过 msiexec 启动。
        await Process.start(
          'msiexec',
          ['/i', filePath],
          mode: ProcessStartMode.detached,
        );
      } else {
        await Process.start(
          filePath,
          const <String>[],
          mode: ProcessStartMode.detached,
          workingDirectory: p.dirname(filePath),
        );
      }
      return InstallResult.started();
    } catch (e) {
      return InstallResult.fail('启动安装程序失败：$e');
    }
  }

  Future<InstallResult> _runCommandLine({
    required String filePath,
    required bool isMsi,
    required String args,
  }) async {
    final argList = _splitArgs(args);
    String exe;
    List<String> finalArgs;
    if (isMsi) {
      exe = 'msiexec';
      finalArgs = ['/i', filePath, ...argList];
    } else {
      exe = filePath;
      finalArgs = argList;
    }

    try {
      final proc = await Process.start(
        exe,
        finalArgs,
        workingDirectory: p.dirname(filePath),
      );
      final exitCode = await proc.exitCode.timeout(
        const Duration(minutes: 30),
        onTimeout: () {
          try {
            proc.kill();
          } catch (_) {}
          return -1;
        },
      );
      if (exitCode == -1) {
        return InstallResult.fail('命令行安装超时（30 分钟）');
      }
      return InstallResult.completed(exitCode: exitCode);
    } catch (e) {
      return InstallResult.fail('命令行安装失败：$e');
    }
  }

  /// 把用户输入的参数字符串切成参数列表。
  ///
  /// 支持双引号包裹的带空格参数（如 `/D="C:\\Program Files\\X"`）；
  /// 不做 shell 展开，原样透传给安装程序。
  List<String> _splitArgs(String raw) {
    final out = <String>[];
    final buf = StringBuffer();
    var inQuote = false;
    for (var i = 0; i < raw.length; i++) {
      final ch = raw[i];
      if (ch == '"') {
        inQuote = !inQuote;
        continue;
      }
      if (!inQuote && (ch == ' ' || ch == '\t')) {
        if (buf.isNotEmpty) {
          out.add(buf.toString());
          buf.clear();
        }
        continue;
      }
      buf.write(ch);
    }
    if (buf.isNotEmpty) out.add(buf.toString());
    return out;
  }

  @override
  Future<void> revealFile(String filePath) async {
    try {
      final abs = p.normalize(p.absolute(filePath));
      if (!File(abs).existsSync()) {
        // 文件已不在 → 退回到打开所在目录。
        final dir = p.dirname(abs);
        if (Directory(dir).existsSync()) {
          await Process.start(
            'explorer',
            [dir],
            mode: ProcessStartMode.detached,
          );
        }
        return;
      }
      await Process.start(
        'explorer',
        ['/select,$abs'],
        mode: ProcessStartMode.detached,
      );
    } catch (_) {
      // 静默失败：UI 会由调用方另行提示。
    }
  }

  @override
  Future<void> openDirectory(String dirPath) async {
    try {
      await PathUtil.ensureDir(dirPath);
      await Process.start(
        'explorer',
        [dirPath],
        mode: ProcessStartMode.detached,
      );
    } catch (_) {}
  }
}
