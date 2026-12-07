import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/app_entry.dart';
import '../../models/download_record.dart';
import '../../models/settings.dart';
import '../../services/app_action_service.dart';
import '../../services/archive_service.dart';
import '../../services/download_service.dart';
import '../../services/installer_service.dart';
import '../../services/logger.dart';
import '../../services/storage_service.dart';
import '../../services/update_check_service.dart';
import '../../utils/path_util.dart';
import '../theme.dart';
import '../widgets/app_row.dart';
import '../widgets/app_settings_dialog.dart';
import '../widgets/log_panel.dart';

/// 应用列表主界面。
class AppListTab extends StatefulWidget {
  /// 点击应用的 🌐 按钮时，优先用内置「新增应用」tab 打开该 URL，
  /// 方便用户重新定位字段或直接在里面点下载。
  /// 若为 null，则退化为用系统默认浏览器打开。
  final void Function(String url)? onOpenUrlInTab;

  const AppListTab({super.key, this.onOpenUrlInTab});

  @override
  State<AppListTab> createState() => AppListTabState();
}

class AppListTabState extends State<AppListTab> {
  String _groupFilter = '';
  bool _busy = false;
  UpdateCheckCancel? _checkCancel;
  DownloadCancelToken? _downloadCancel;

  // ============ 操作 ============

  Future<void> _checkAll(StorageService storage) async {
    if (_busy) return;
    final settings = storage.settings;
    final apps = storage.apps;
    if (apps.isEmpty) {
      _snack('应用列表为空，请先添加应用');
      return;
    }
    setState(() {
      _busy = true;
      _checkCancel = UpdateCheckCancel();
    });

    try {
      final report = await UpdateCheckService.checkAll(
        apps: apps,
        settings: settings,
        cancel: _checkCancel,
        onAppUpdated: (updated) {
          storage.replaceAppInPlace(updated);
        },
      );
      await storage.saveNow(summary: '批量检查更新');

      AppLogger.instance.info(
        '批量检查完成：共 ${report.total}，已检查 ${report.checked}，'
        '有新版 ${report.hasUpdate}，最新 ${report.noUpdate}，'
        '失败 ${report.failed}，跳过 ${report.skipped}'
        '${report.cancelled ? '（已取消）' : ''}',
      );
    } catch (e) {
      AppLogger.instance.error('批量检查异常：$e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _checkCancel = null;
        });
      }
    }
  }

  void _cancelCheck() {
    _checkCancel?.cancel();
    AppLogger.instance.warning('正在取消检查…');
  }

  /// 供外部触发「一键检查全部更新」，例如托盘右键菜单。
  ///
  /// 内部复用 [_checkAll] 的忙碌保护，重复触发是安全的。
  Future<void> triggerCheckAll() async {
    if (!mounted) return;
    final storage = context.read<StorageService>();
    await _checkAll(storage);
  }

  Future<void> _checkOne(StorageService storage, AppEntry app) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _checkCancel = UpdateCheckCancel();
    });
    try {
      final report = await UpdateCheckService.checkAll(
        apps: [app],
        settings: storage.settings,
        cancel: _checkCancel,
        onAppUpdated: (updated) {
          storage.replaceAppInPlace(updated);
        },
      );
      await storage.saveNow(summary: '检查 ${app.name}');
      AppLogger.instance.info(
        '${app.name} 检查完成：${report.hasUpdate > 0 ? '有新版本' : '已是最新'}',
      );
    } catch (e) {
      AppLogger.instance.error('检查异常：$e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _checkCancel = null;
        });
      }
    }
  }

  Future<void> _downloadAll(StorageService storage) async {
    if (_busy) return;
    final apps = storage.apps
        .where((a) => !a.disabled && a.status == AppRunStatus.hasUpdate)
        .toList();
    if (apps.isEmpty) {
      _snack('没有需要下载的更新');
      return;
    }
    final dir = await _resolveDownloadDir(storage.settings);
    if (dir == null) return;

    setState(() {
      _busy = true;
      _downloadCancel = DownloadCancelToken();
    });

    var done = 0;
    var failed = 0;
    try {
      for (final app in apps) {
        if (_downloadCancel?.cancelled == true) break;
        final r = await AppActionService.download(
          app: app,
          settings: storage.settings,
          downloadDir: dir,
          cancelToken: _downloadCancel,
          onUpdated: (updated) {
            storage.replaceAppInPlace(updated);
          },
        );
        if (r.success) {
          done++;
        } else if (!r.cancelled) {
          failed++;
        }
      }
      await storage.saveNow(summary: '批量下载更新');
      AppLogger.instance.info(
        '批量下载完成：成功 $done，失败 $failed'
        '${_downloadCancel?.cancelled == true ? '（已取消）' : ''}',
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _downloadCancel = null;
        });
      }
    }
  }

  Future<void> _downloadOne(StorageService storage, AppEntry app) async {
    if (_busy) return;
    final dir = await _resolveDownloadDir(storage.settings);
    if (dir == null) return;

    setState(() {
      _busy = true;
      _downloadCancel = DownloadCancelToken();
    });
    try {
      await AppActionService.download(
        app: app,
        settings: storage.settings,
        downloadDir: dir,
        cancelToken: _downloadCancel,
        onUpdated: (updated) {
          storage.replaceAppInPlace(updated);
        },
      );
      await storage.saveNow(summary: '下载 ${app.name}');
    } catch (e) {
      AppLogger.instance.error('下载异常：$e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _downloadCancel = null;
        });
      }
    }
  }

  Future<void> _installOne(StorageService storage, AppEntry app) async {
    if (_busy) return;
    if (app.lastDownload == null) {
      _snack('该应用还没有下载记录');
      return;
    }

    setState(() => _busy = true);
    try {
      final prep = await AppActionService.prepareInstall(app: app);
      if (!prep.success) {
        _snack(prep.error ?? '准备安装失败');
        return;
      }

      if (prep.kind == DownloadedFileKind.installer ||
          prep.kind == DownloadedFileKind.other) {
        final r = await AppActionService.runInstall(
          app: app,
          onUpdated: (u) => storage.replaceAppInPlace(u),
        );
        await storage.saveNow(summary: '安装 ${app.name}');
        if (!r.success && r.error != null) _snack(r.error!);
        return;
      }

      // archive：弹窗让用户确认目标目录和策略
      final archivePrep = prep.archivePrep!;
      if (archivePrep.detectedInstallers.isNotEmpty) {
        final useInstaller = await _askRunInstaller(archivePrep);
        if (useInstaller == true) {
          // 打开临时目录，用户手动处理
          await revealFile(archivePrep.tempDir ?? '');
          return;
        }
      }

      final choice = await _askExtractTarget(app, archivePrep);
      if (choice == null) return;

      await AppActionService.extractAndMove(
        app: app,
        srcRoot: archivePrep.effectiveSrcRoot ?? archivePrep.tempDir ?? '',
        targetDir: choice.targetDir,
        policy: choice.policy,
        tempDirToCleanup: archivePrep.tempDir,
        onUpdated: (u) => storage.replaceAppInPlace(u),
      );
      await storage.saveNow(summary: '解压 ${app.name}');
    } catch (e) {
      AppLogger.instance.error('安装异常：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _askRunInstaller(ArchivePrepareResult prep) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('检测到安装程序'),
        content: Text(
          '解压后发现了安装程序：\n\n'
          '${prep.detectedInstallers.join('\n')}\n\n'
          '是否直接运行安装程序？\n'
          '选择「取消」将继续按文件移动方式处理。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('继续移文件'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('运行安装'),
          ),
        ],
      ),
    );
  }

  Future<_ExtractChoice?> _askExtractTarget(
    AppEntry app,
    ArchivePrepareResult prep,
  ) async {
    var targetDir = app.extractTargetDir.isNotEmpty
        ? app.extractTargetDir
        : await PathUtil.defaultDownloadDir();
    var policy = app.conflictPolicy;

    return showDialog<_ExtractChoice>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setLocal) {
          return AlertDialog(
            title: const Text('解压并移动到目标目录'),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '模式：${_modeLabel(prep.effectiveMode)}'
                    '${prep.hint != null ? '\n${prep.hint}' : ''}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  Text('目标目录：$targetDir',
                      style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Text('同名冲突：', style: TextStyle(fontSize: 12)),
                      DropdownButton<ArchiveConflictPolicy>(
                        value: policy,
                        items: const [
                          DropdownMenuItem(
                            value: ArchiveConflictPolicy.ask,
                            child: Text('跳过（保守）'),
                          ),
                          DropdownMenuItem(
                            value: ArchiveConflictPolicy.overwrite,
                            child: Text('覆盖'),
                          ),
                          DropdownMenuItem(
                            value: ArchiveConflictPolicy.skip,
                            child: Text('全部跳过'),
                          ),
                          DropdownMenuItem(
                            value: ArchiveConflictPolicy.rename,
                            child: Text('重命名保留两个'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) setLocal(() => policy = v);
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              OutlinedButton(
                onPressed: () async {
                  final dir = await FilePicker.getDirectoryPath(
                    dialogTitle: '选择解压目标目录',
                    initialDirectory: targetDir,
                  );
                  if (dir != null) setLocal(() => targetDir = dir);
                },
                child: const Text('选择目录…'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(
                  ctx,
                  _ExtractChoice(targetDir: targetDir, policy: policy),
                ),
                child: const Text('开始解压'),
              ),
            ],
          );
        },
      ),
    );
  }

  String _modeLabel(ArchiveExtractMode m) {
    switch (m) {
      case ArchiveExtractMode.auto:
        return '自动识别';
      case ArchiveExtractMode.flat:
        return '扁平（只移第一层）';
      case ArchiveExtractMode.skip1:
        return '跳过 1 层';
      case ArchiveExtractMode.skip2:
        return '跳过 2 层';
      case ArchiveExtractMode.tempOnly:
        return '仅解压到临时目录';
    }
  }

  Future<String?> _resolveDownloadDir(AppSettings settings) async {
    if (settings.downloadDir.trim().isNotEmpty) {
      return settings.downloadDir.trim();
    }
    final dir = await FilePicker.getDirectoryPath(
      dialogTitle: '选择下载保存位置',
    );
    if (dir == null) return null;
    final storage = context.read<StorageService>();
    final newSettings = settings.copy()..downloadDir = dir;
    storage.updateSettings(newSettings, summary: '设置下载位置');
    return dir;
  }

  Future<void> _pickDownloadDir(StorageService storage) async {
    final dir = await FilePicker.getDirectoryPath(
      dialogTitle: '选择下载保存位置',
      initialDirectory: storage.settings.downloadDir,
    );
    if (dir == null) return;
    final s = storage.settings.copy()..downloadDir = dir;
    storage.updateSettings(s, summary: '设置下载位置');
    AppLogger.instance.info('下载位置已设为：$dir');
  }

  Future<void> _openSite(AppEntry app) async {
    final url = app.rule.pageUrl.trim();
    if (url.isEmpty) {
      _snack('该应用未设置抓取页面 URL');
      return;
    }
    final uri = Uri.tryParse(url);
    if (uri == null) {
      _snack('URL 格式错误：$url');
      return;
    }

    // 优先用内置「新增应用」tab 打开（WebView 里可直接重新拾取字段）。
    final opener = widget.onOpenUrlInTab;
    if (opener != null) {
      opener(url);
      return;
    }

    // 兜底：系统默认浏览器。
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      _snack('打开失败：$e');
    }
  }

  Future<void> _revealOne(AppEntry app) async {
    if (app.lastDownload == null) {
      _snack('该应用还没有下载记录');
      return;
    }
    await AppActionService.revealLastDownload(app);
  }

  Future<void> _toggleDisabled(StorageService storage, AppEntry app) async {
    app.disabled = !app.disabled;
    app.status = app.disabled ? AppRunStatus.disabled : AppRunStatus.idle;
    storage.updateApp(app, save: true);
    await storage.saveNow(summary: app.disabled ? '禁用应用' : '启用应用');
  }

  Future<void> _remove(StorageService storage, AppEntry app) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除应用'),
        content: Text('确认删除「${app.name}」？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    storage.removeApp(app.id);
    await storage.saveNow(summary: '删除应用：${app.name}');
  }

  Future<void> _openAppSettings(
    StorageService storage,
    AppEntry app,
  ) async {
    final updated = await showDialog<AppEntry>(
      context: context,
      builder: (ctx) => AppSettingsDialog(
        entry: app,
        globalSettings: storage.settings,
        existingGroups: storage.groups,
      ),
    );
    if (updated == null) return;
    storage.updateApp(updated, save: true);
    await storage.saveNow(summary: '修改应用设置：${updated.name}');
    AppLogger.instance.info('应用设置已保存：${updated.name}');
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
    final storage = context.watch<StorageService>();

    final allApps = storage.apps;
    final groups = storage.groups;
    final visible = _groupFilter.isEmpty
        ? allApps
        : allApps.where((a) => a.group == _groupFilter).toList();

    return Column(
      children: [
        _buildToolbar(context, storage),
        if (groups.isNotEmpty) _buildGroupBar(context, groups),
        Expanded(
          child: visible.isEmpty
              ? _emptyState(context)
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: visible.length,
                  itemBuilder: (ctx, i) {
                    final app = visible[i];
                    return AppRow(
                      key: ValueKey(app.id),
                      app: app,
                      onCheck: () => _checkOne(storage, app),
                      onDownload: () => _downloadOne(storage, app),
                      onInstall: () => _installOne(storage, app),
                      onSettings: () => _openAppSettings(storage, app),
                      onOpenSite: () => _openSite(app),
                      onReveal: () => _revealOne(app),
                      onToggleDisabled: () => _toggleDisabled(storage, app),
                      onRemove: () => _remove(storage, app),
                    );
                  },
                ),
        ),
        const LogPanel(),
      ],
    );
  }

  Widget _buildToolbar(BuildContext context, StorageService storage) {
    final theme = Theme.of(context);
    final dirText = storage.settings.downloadDir.isEmpty
        ? '（未设置，将每次询问）'
        : storage.settings.downloadDir;

    final checking = _busy && _checkCancel != null;

    final buttonsRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: '点击选择下载保存位置\n当前：$dirText',
          child: OutlinedButton.icon(
            onPressed: () => _pickDownloadDir(storage),
            icon: const Icon(AppIcons.folder, size: 16),
            label: const Text('下载位置', style: TextStyle(fontSize: 12)),
          ),
        ),
        const SizedBox(width: 8),
        if (checking)
          OutlinedButton.icon(
            onPressed: _cancelCheck,
            icon: const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            label: const Text('取消检查', style: TextStyle(fontSize: 12)),
          )
        else
          FilledButton.icon(
            onPressed: _busy ? null : () => _checkAll(storage),
            icon: const Icon(AppIcons.refresh, size: 16),
            label: const Text('一键检查更新', style: TextStyle(fontSize: 12)),
          ),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _downloadAll(storage),
          icon: const Icon(AppIcons.download, size: 16),
          label: const Text('一键下载所有更新', style: TextStyle(fontSize: 12)),
        ),
      ],
    );

    final statusText = Text(
      '共 ${storage.apps.length} 个应用，'
      '${storage.apps.where((a) => a.status == AppRunStatus.hasUpdate).length} 个有新版本',
      style: TextStyle(
        fontSize: 12,
        color: theme.textTheme.bodySmall?.color,
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: LayoutBuilder(builder: (ctx, c) {
        if (c.maxWidth >= 700) {
          return Row(
            children: [
              buttonsRow,
              const Spacer(),
              statusText,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: buttonsRow,
            ),
            const SizedBox(height: 4),
            statusText,
          ],
        );
      }),
    );
  }

  Widget _buildGroupBar(BuildContext context, List<String> groups) {
    final theme = Theme.of(context);
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _groupChip('全部', ''),
            for (var i = 0; i < groups.length; i++) ...[
              const SizedBox(width: 6),
              DragTarget<String>(
                onWillAcceptWithDetails: (d) => d.data != groups[i],
                onAcceptWithDetails: (d) {
                  final from = groups.indexOf(d.data);
                  if (from < 0) return;
                  _moveGroup(from, i);
                },
                builder: (ctx, candidates, rejected) {
                  final isTarget = candidates.isNotEmpty;
                  final chip = _groupChip(
                    groups[i],
                    groups[i],
                    draggable: true,
                    highlighted: isTarget,
                  );
                  if (!isTarget) return chip;
                  return Container(
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          color: theme.colorScheme.primary,
                          width: 2,
                        ),
                      ),
                    ),
                    child: chip,
                  );
                },
              ),
            ],
            const SizedBox(width: 6),
            IconButton(
              tooltip: '编辑分组',
              iconSize: 16,
              onPressed: _showGroupManager,
              icon: const Icon(AppIcons.edit),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _moveGroup(int from, int to) async {
    final storage = context.read<StorageService>();
    await storage.moveGroup(from, to);
  }

  Future<void> _showGroupManager() async {
    final storage = context.read<StorageService>();
    if (storage.groups.isEmpty) {
      _snack('暂无分组');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => _GroupManagerDialog(
        groups: storage.groups,
        onRename: (oldName, newName) async {
          await storage.renameGroup(oldName, newName);
        },
        onDelete: (name) async {
          await storage.deleteGroup(name);
        },
      ),
    );
  }

  Widget _groupChip(
    String label,
    String value, {
    bool draggable = false,
    bool highlighted = false,
  }) {
    final selected = _groupFilter == value;
    final theme = Theme.of(context);
    final isAll = value.isEmpty;
    final emphasized = selected || highlighted;
    final body = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: emphasized
            ? theme.colorScheme.primary.withAlpha(30)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: emphasized
              ? theme.colorScheme.primary
              : theme.dividerColor,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          color: emphasized
              ? theme.colorScheme.primary
              : theme.textTheme.bodySmall?.color,
        ),
      ),
    );
    final tap = InkWell(
      onTap: () => setState(() => _groupFilter = value),
      onSecondaryTap: isAll ? null : () => _showGroupMenu(value),
      borderRadius: BorderRadius.circular(12),
      child: body,
    );
    if (!draggable) return tap;
    return Tooltip(
      message: '长按拖动可调整顺序；右键可重命名或删除',
      child: LongPressDraggable<String>(
        data: value,
        feedback: Material(
          color: Colors.transparent,
          child: Opacity(opacity: 0.85, child: body),
        ),
        childWhenDragging: Opacity(opacity: 0.3, child: tap),
        child: tap,
      ),
    );
  }

  Future<void> _showGroupMenu(String groupName) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(AppIcons.edit, size: 20),
              title: Text('重命名分组：$groupName'),
              onTap: () => Navigator.pop(ctx, 'rename'),
            ),
            ListTile(
              leading: const Icon(AppIcons.delete, size: 20),
              title: const Text('删除分组（应用变为未分组）'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (action == 'rename') {
      await _renameGroupDialog(groupName);
    } else if (action == 'delete') {
      await _deleteGroupConfirm(groupName);
    }
  }

  Future<void> _renameGroupDialog(String oldName) async {
    final ctrl = TextEditingController(text: oldName);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名分组'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '新分组名称',
            hintText: '留空则把应用移出该分组',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result == null) return;
    if (result == oldName) return;
    final storage = context.read<StorageService>();
    final count = await storage.renameGroup(oldName, result);
    if (!mounted) return;
    if (_groupFilter == oldName) {
      setState(() => _groupFilter = result);
    }
    _snack('已更新 $count 个应用的分组');
  }

  Future<void> _deleteGroupConfirm(String groupName) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除分组'),
        content: Text(
          '确认删除分组「$groupName」？\n'
          '组内应用不会被删除，只变成未分组。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除分组'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final storage = context.read<StorageService>();
    final count = await storage.deleteGroup(groupName);
    if (!mounted) return;
    if (_groupFilter == groupName) {
      setState(() => _groupFilter = '');
    }
    _snack('已移出 $count 个应用');
  }

  Widget _emptyState(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.apps,
            size: 48,
            color: theme.disabledColor,
          ),
          const SizedBox(height: 12),
          Text(
            '还没有应用。点击上方「+」新增。',
            style: TextStyle(color: theme.disabledColor),
          ),
        ],
      ),
    );
  }
}

class _ExtractChoice {
  final String targetDir;
  final ArchiveConflictPolicy policy;
  _ExtractChoice({required this.targetDir, required this.policy});
}

/// 分组管理弹窗：列出全部分组，每行可重命名 / 删除。
class _GroupManagerDialog extends StatefulWidget {
  final List<String> groups;
  final Future<void> Function(String oldName, String newName) onRename;
  final Future<void> Function(String name) onDelete;

  const _GroupManagerDialog({
    required this.groups,
    required this.onRename,
    required this.onDelete,
  });

  @override
  State<_GroupManagerDialog> createState() => _GroupManagerDialogState();
}

class _GroupManagerDialogState extends State<_GroupManagerDialog> {
  late List<String> _groups;

  @override
  void initState() {
    super.initState();
    _groups = List.of(widget.groups);
  }

  Future<void> _handleRename(String oldName) async {
    final ctrl = TextEditingController(text: oldName);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名分组'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '新分组名称',
            hintText: '留空则把应用移出该分组',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newName == null) return;
    if (newName == oldName) return;
    await widget.onRename(oldName, newName);
    if (!mounted) return;
    setState(() {
      final idx = _groups.indexOf(oldName);
      if (idx < 0) return;
      if (newName.isEmpty) {
        _groups.removeAt(idx);
      } else {
        _groups[idx] = newName;
      }
    });
  }

  Future<void> _handleDelete(String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除分组'),
        content: Text(
          '确认删除分组「$name」？\n组内应用不会被删除，只变成未分组。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除分组'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await widget.onDelete(name);
    if (!mounted) return;
    setState(() => _groups.remove(name));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('编辑分组'),
      content: SizedBox(
        width: 420,
        child: _groups.isEmpty
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: Text('暂无分组')),
              )
            : ListView.separated(
                shrinkWrap: true,
                itemCount: _groups.length,
                separatorBuilder: (ctx, i) => const Divider(height: 1),
                itemBuilder: (ctx, i) {
                  final g = _groups[i];
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      g,
                      style: const TextStyle(fontSize: 13),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '重命名',
                          iconSize: 18,
                          onPressed: () => _handleRename(g),
                          icon: const Icon(AppIcons.edit),
                        ),
                        IconButton(
                          tooltip: '删除',
                          iconSize: 18,
                          onPressed: () => _handleDelete(g),
                          icon: const Icon(AppIcons.delete),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
