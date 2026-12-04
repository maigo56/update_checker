import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/settings.dart';
import '../../services/logger.dart';
import '../../services/proxy_service.dart';
import '../../services/storage_service.dart';
import '../../utils/path_util.dart';
import '../theme.dart';

class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key});

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  // 代理相关控制器
  final _proxyHostCtrl = TextEditingController();
  final _proxyPortCtrl = TextEditingController();
  final _proxyUserCtrl = TextEditingController();
  final _proxyPassCtrl = TextEditingController();
  final _downloadDirCtrl = TextEditingController();
  final _extractDirCtrl = TextEditingController();

  // 定时检查
  final _scheduleDaysCtrl = TextEditingController();
  final _scheduleHoursCtrl = TextEditingController();

  // 数值
  final _checkConcurrencyCtrl = TextEditingController();
  final _downloadConcurrencyCtrl = TextEditingController();
  final _timeoutCtrl = TextEditingController();
  final _logRetentionCtrl = TextEditingController();

  AppSettings? _draft;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      final s = context.read<StorageService>().settings;
      _draft = s.copy();
      _syncControllersFromDraft();
      _loaded = true;
    }
  }

  void _syncControllersFromDraft() {
    final s = _draft!;
    _proxyHostCtrl.text = s.proxy.host;
    _proxyPortCtrl.text = s.proxy.port > 0 ? '${s.proxy.port}' : '';
    _proxyUserCtrl.text = s.proxy.username;
    _proxyPassCtrl.text = s.proxy.password;
    _downloadDirCtrl.text = s.downloadDir;
    _extractDirCtrl.text = s.defaultExtractDir;
    _scheduleDaysCtrl.text = '${s.schedule.days}';
    _scheduleHoursCtrl.text = '${s.schedule.hours}';
    _checkConcurrencyCtrl.text = '${s.checkConcurrency}';
    _downloadConcurrencyCtrl.text = '${s.downloadConcurrency}';
    _timeoutCtrl.text = '${s.requestTimeoutSeconds}';
    _logRetentionCtrl.text = '${s.logRetentionDays}';
  }

  @override
  void dispose() {
    _proxyHostCtrl.dispose();
    _proxyPortCtrl.dispose();
    _proxyUserCtrl.dispose();
    _proxyPassCtrl.dispose();
    _downloadDirCtrl.dispose();
    _extractDirCtrl.dispose();
    _scheduleDaysCtrl.dispose();
    _scheduleHoursCtrl.dispose();
    _checkConcurrencyCtrl.dispose();
    _downloadConcurrencyCtrl.dispose();
    _timeoutCtrl.dispose();
    _logRetentionCtrl.dispose();
    super.dispose();
  }

  void _updateDraft(AppSettings s, {String summary = '更新全局设置'}) {
    final storage = context.read<StorageService>();
    setState(() => _draft = s);
    storage.updateSettings(s, summary: summary);
    storage.saveNow(summary: summary);
  }

  // ============ 代理 ============

  Future<void> _applyProxy() async {
    final s = _draft!;
    final type = s.proxy.type;
    final host = _proxyHostCtrl.text.trim();
    final port = int.tryParse(_proxyPortCtrl.text.trim()) ?? 0;
    final cfg = ProxyConfig(
      type: type,
      host: host,
      port: port,
      username: _proxyUserCtrl.text.trim(),
      password: _proxyPassCtrl.text,
    );
    final err = ProxyService.validate(cfg);
    if (err != null) {
      _snack(err);
      return;
    }
    final next = s.copy()..proxy = cfg;
    _updateDraft(next, summary: '更新代理配置');
    _snack('代理已保存');
  }

  Future<void> _testProxy() async {
    final host = _proxyHostCtrl.text.trim();
    final port = int.tryParse(_proxyPortCtrl.text.trim()) ?? 0;
    final type = _draft!.proxy.type;
    if (type == ProxyType.none) {
      _snack('当前为直连，无需测试');
      return;
    }
    final cfg = ProxyConfig(
      type: type,
      host: host,
      port: port,
      username: _proxyUserCtrl.text.trim(),
      password: _proxyPassCtrl.text,
    );
    final err = ProxyService.validate(cfg);
    if (err != null) {
      _snack(err);
      return;
    }
    try {
      final client = ProxyService.buildClient(cfg, timeoutSeconds: 8);
      final resp = await client
          .get(Uri.parse('https://www.example.com/'))
          .timeout(const Duration(seconds: 10));
      client.close();
      if (resp.statusCode >= 200 && resp.statusCode < 400) {
        _snack('代理连接成功（HTTP ${resp.statusCode}）');
      } else {
        _snack('代理已连接但响应异常：HTTP ${resp.statusCode}');
      }
    } catch (e) {
      _snack('代理测试失败：$e');
    }
  }

  // ============ 下载位置 ============

  Future<void> _pickDownloadDir() async {
    final dir = await FilePicker.getDirectoryPath(
      dialogTitle: '选择默认下载位置',
      initialDirectory: _downloadDirCtrl.text,
    );
    if (dir == null) return;
    setState(() => _downloadDirCtrl.text = dir);
    final next = _draft!.copy()..downloadDir = dir;
    _updateDraft(next, summary: '设置下载位置');
  }

  Future<void> _pickDefaultExtractDir() async {
    final dir = await FilePicker.getDirectoryPath(
      dialogTitle: '选择默认解压位置',
      initialDirectory: _extractDirCtrl.text,
    );
    if (dir == null) return;
    setState(() => _extractDirCtrl.text = dir);
    final next = _draft!.copy()..defaultExtractDir = dir;
    _updateDraft(next, summary: '设置解压位置');
  }

  // ============ 定时检查 ============

  Future<void> _applySchedule() async {
    final days = int.tryParse(_scheduleDaysCtrl.text.trim()) ?? 0;
    final hours = int.tryParse(_scheduleHoursCtrl.text.trim()) ?? 0;
    if (days < 0 || hours < 0) {
      _snack('间隔不能为负数');
      return;
    }
    if (days * 24 + hours < 1) {
      _snack('间隔至少 1 小时');
      return;
    }
    final sched = _draft!.schedule.copy()
      ..days = days
      ..hours = hours;
    final next = _draft!.copy()..schedule = sched;
    _updateDraft(next, summary: '更新定时检查');
    _snack('定时检查配置已保存');
  }

  Future<void> _toggleSchedule(bool v) async {
    if (v && Platform.isAndroid) {
      final ok = await _askAndroidBackgroundConfirm();
      if (ok != true) return;
    }
    final s = _draft!.schedule.copy()..enabled = v;
    final next = _draft!.copy()..schedule = s;
    _updateDraft(next, summary: v ? '开启定时检查' : '关闭定时检查');
  }

  Future<bool?> _askAndroidBackgroundConfirm() {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('开启定时检查'),
        content: const Text(
          'Android 系统的后台调度可能会延迟或跳过检查（尤其在低电量时）。\n\n'
          '如需更准时，可在系统设置里将本应用加入「电池优化白名单」。\n\n'
          '是否继续开启？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('继续开启'),
          ),
        ],
      ),
    );
  }

  // ============ 数值项保存 ============

  Future<void> _applyNumeric() async {
    final s = _draft!.copy();
    s.checkConcurrency =
        (int.tryParse(_checkConcurrencyCtrl.text.trim()) ?? 5).clamp(1, 10);
    s.downloadConcurrency =
        (int.tryParse(_downloadConcurrencyCtrl.text.trim()) ?? 1).clamp(1, 3);
    s.requestTimeoutSeconds =
        (int.tryParse(_timeoutCtrl.text.trim()) ?? 15).clamp(5, 300);
    s.logRetentionDays =
        (int.tryParse(_logRetentionCtrl.text.trim()) ?? 30).clamp(0, 3650);
    _checkConcurrencyCtrl.text = '${s.checkConcurrency}';
    _downloadConcurrencyCtrl.text = '${s.downloadConcurrency}';
    _timeoutCtrl.text = '${s.requestTimeoutSeconds}';
    _logRetentionCtrl.text = '${s.logRetentionDays}';
    _updateDraft(s, summary: '更新并发与超时');
    _snack('已保存');
  }

  // ============ 工具 ============

  Future<void> _clearLogs() async {
    AppLogger.instance.clear();
    try {
      final dir = await PathUtil.logDir();
      final logDir = Directory(dir);
      if (await logDir.exists()) {
        await for (final e in logDir.list()) {
          if (e is File) {
            try {
              await e.delete();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
    _snack('日志已清空');
  }

  Future<void> _exportData() async {
    final storage = context.read<StorageService>();
    final jsonStr = storage.exportToJson();
    final dir = await FilePicker.getDirectoryPath(
      dialogTitle: '选择导出目录',
    );
    if (dir == null) return;
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final ts = '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final sep = Platform.pathSeparator;
    final filePath = '$dir${sep}update_checker_backup_$ts.json';
    try {
      await File(filePath).writeAsString(jsonStr, flush: true);
      _snack('已导出到 $filePath');
      AppLogger.instance.success('已导出备份：$filePath');
    } catch (e) {
      _snack('导出失败：$e');
    }
  }

  Future<void> _importData() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: '选择备份文件',
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (files.isEmpty) return;
    final p = files.first.path;
    if (p == null) {
      _snack('无法读取文件路径');
      return;
    }
    String content;
    try {
      content = await File(p).readAsString();
    } catch (e) {
      _snack('读取文件失败：$e');
      return;
    }

    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入数据'),
        content: const Text(
          '导入会追加备份里的应用和模板，不会覆盖已有的。确认继续？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final err = await context.read<StorageService>().importFromJson(content);
    if (!mounted) return;
    if (err == null) {
      _snack('导入成功');
      AppLogger.instance.success('已从 $p 导入数据');
    } else {
      _snack(err);
      AppLogger.instance.error('导入失败：$err');
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  // ============ UI ============

  @override
  Widget build(BuildContext context) {
    final s = _draft;
    if (s == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionCard(
                title: '代理',
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('全局使用统一代理',
                        style: TextStyle(fontSize: 13)),
                    subtitle: const Text(
                      '关闭后，各应用可在自己的设置里单独指定代理',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: s.useGlobalProxy,
                    onChanged: (v) {
                      final next = s.copy()..useGlobalProxy = v;
                      _updateDraft(next, summary: v ? '启用统一代理' : '关闭统一代理');
                    },
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const SizedBox(
                        width: 70,
                        child: Text('类型', style: TextStyle(fontSize: 12)),
                      ),
                      Expanded(
                        child: DropdownButton<ProxyType>(
                          value: s.proxy.type,
                          isExpanded: true,
                          items: const [
                            DropdownMenuItem(
                              value: ProxyType.none,
                              child: Text('不使用代理'),
                            ),
                            DropdownMenuItem(
                              value: ProxyType.http,
                              child: Text('HTTP 代理'),
                            ),
                            DropdownMenuItem(
                              value: ProxyType.https,
                              child: Text('HTTPS 代理'),
                            ),
                            DropdownMenuItem(
                              value: ProxyType.socks5,
                              child: Text('SOCKS5 代理'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            final p = s.proxy.copy()..type = v;
                            final next = s.copy()..proxy = p;
                            _updateDraft(next, summary: '切换代理类型');
                          },
                        ),
                      ),
                    ],
                  ),
                  if (s.proxy.type != ProxyType.none) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: _proxyHostCtrl,
                            style: const TextStyle(fontSize: 13),
                            decoration: const InputDecoration(
                              labelText: '主机',
                              hintText: '例如 127.0.0.1',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 1,
                          child: TextField(
                            controller: _proxyPortCtrl,
                            style: const TextStyle(fontSize: 13),
                            decoration: const InputDecoration(
                              labelText: '端口',
                              hintText: '7890',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _proxyUserCtrl,
                            style: const TextStyle(fontSize: 13),
                            decoration: const InputDecoration(
                              labelText: '用户名（可选）',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _proxyPassCtrl,
                            style: const TextStyle(fontSize: 13),
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: '密码（可选）',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: _testProxy,
                          icon: const Icon(AppIcons.refresh, size: 16),
                          label: const Text('测试代理',
                              style: TextStyle(fontSize: 12)),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: _applyProxy,
                          child: const Text('保存代理',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    if (s.proxy.type == ProxyType.socks5)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          '提示：SOCKS5 对检查更新和下载有效，但内置浏览器'
                          '（新增应用页）在 Windows 上走系统代理，可能仍直连。',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTheme.warning,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              _sectionCard(
                title: '下载与解压位置',
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _downloadDirCtrl,
                          style: const TextStyle(fontSize: 13),
                          decoration: const InputDecoration(
                            labelText: '默认下载目录',
                            hintText: '留空则每次下载时询问',
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '选择目录',
                        onPressed: _pickDownloadDir,
                        icon: const Icon(AppIcons.folder, size: 18),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _extractDirCtrl,
                          style: const TextStyle(fontSize: 13),
                          decoration: const InputDecoration(
                            labelText: '默认解压目录（可选）',
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '选择目录',
                        onPressed: _pickDefaultExtractDir,
                        icon: const Icon(AppIcons.folder, size: 18),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _sectionCard(
                title: '定时检查',
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('启用定时检查',
                        style: TextStyle(fontSize: 13)),
                    subtitle: const Text(
                      '默认关闭。开启后按下方间隔在后台检查更新',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: s.schedule.enabled,
                    onChanged: _toggleSchedule,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Text('间隔', style: TextStyle(fontSize: 12)),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 60,
                        child: TextField(
                          controller: _scheduleDaysCtrl,
                          style: const TextStyle(fontSize: 13),
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: '天'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 60,
                        child: TextField(
                          controller: _scheduleHoursCtrl,
                          style: const TextStyle(fontSize: 13),
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: '小时'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _applySchedule,
                        child: const Text('保存间隔',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _sectionCard(
                title: '通知',
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('检查完成时通知',
                        style: TextStyle(fontSize: 13)),
                    value: s.notifications.onCheckFinished,
                    onChanged: (v) {
                      final n = s.notifications.copy()
                        ..onCheckFinished = v;
                      final next = s.copy()..notifications = n;
                      _updateDraft(next, summary: '更新通知设置');
                    },
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('仅在发现新版时通知',
                        style: TextStyle(fontSize: 13)),
                    value: s.notifications.onlyWhenHasUpdate,
                    onChanged: (v) {
                      final n = s.notifications.copy()
                        ..onlyWhenHasUpdate = v;
                      final next = s.copy()..notifications = n;
                      _updateDraft(next, summary: '更新通知设置');
                    },
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('下载完成时通知',
                        style: TextStyle(fontSize: 13)),
                    value: s.notifications.onDownloadFinished,
                    onChanged: (v) {
                      final n = s.notifications.copy()
                        ..onDownloadFinished = v;
                      final next = s.copy()..notifications = n;
                      _updateDraft(next, summary: '更新通知设置');
                    },
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _sectionCard(
                title: '高级',
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('优先使用浏览器实时抓取',
                        style: TextStyle(fontSize: 13)),
                    subtitle: const Text(
                      '检查更新时用内置浏览器加载页面再取内容，'
                      '能覆盖动态加载的页面（如 GitHub Releases）。'
                      '关闭后改用直接请求，更快但可能抓不全。',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: s.useBrowserFetch,
                    onChanged: (v) {
                      final next = s.copy()..useBrowserFetch = v;
                      _updateDraft(next, summary: v ? '启用实时抓取' : '关闭实时抓取');
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _checkConcurrencyCtrl,
                          style: const TextStyle(fontSize: 13),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: '检查并发数（1~10）',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _downloadConcurrencyCtrl,
                          style: const TextStyle(fontSize: 13),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: '下载并发数（1~3）',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _timeoutCtrl,
                          style: const TextStyle(fontSize: 13),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: '请求超时（秒）',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _logRetentionCtrl,
                          style: const TextStyle(fontSize: 13),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: '日志保留天数（0 表示不清理）',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      FilledButton(
                        onPressed: _applyNumeric,
                        child: const Text('保存高级项',
                            style: TextStyle(fontSize: 12)),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: _clearLogs,
                        icon: const Icon(AppIcons.delete, size: 16),
                        label: const Text('清空日志',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _sectionCard(
                title: '数据备份',
                children: [
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      '导出的 JSON 包含全部应用配置、模板和全局设置，'
                      '可在其它设备上导入恢复。导入为追加模式，不会覆盖已有数据。',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: _exportData,
                        icon: const Icon(AppIcons.download, size: 16),
                        label: const Text('导出备份',
                            style: TextStyle(fontSize: 12)),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: _importData,
                        icon: const Icon(Icons.upload_file, size: 16),
                        label: const Text('导入备份',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ],
              ),
              if (Platform.isWindows) ...[
                const SizedBox(height: 14),
                _sectionCard(
                  title: 'Windows',
                  children: [
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('关闭窗口时最小化到托盘',
                          style: TextStyle(fontSize: 13)),
                      value: s.minimizeToTray,
                      onChanged: (v) {
                        final next = s.copy()..minimizeToTray = v;
                        _updateDraft(next, summary: '更新托盘设置');
                      },
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required List<Widget> children,
  }) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}
