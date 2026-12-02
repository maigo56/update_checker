import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'services/storage_service.dart';
import 'ui/theme.dart';
import 'utils/path_util.dart';
import 'ui/tabs/app_list_tab.dart';
import 'ui/tabs/new_app_tab.dart';
import 'ui/tabs/settings_tab.dart';

class UpdateCheckerApp extends StatelessWidget {
  const UpdateCheckerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'update_checker',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WindowListener, TrayListener {
  int _currentIndex = 0;
  final List<int> _newTabIds = [];
  final Map<int, String?> _newTabInitialUrls = {};
  int _nextNewTabId = 1;
  final GlobalKey<AppListTabState> _appListKey = GlobalKey<AppListTabState>();

  int get _totalTabs => 2 + _newTabIds.length;

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) {
      _setupWindowsTray();
    }
  }

  @override
  void dispose() {
    if (Platform.isWindows) {
      windowManager.removeListener(this);
      trayManager.removeListener(this);
    }
    super.dispose();
  }

  Future<void> _setupWindowsTray() async {
    windowManager.addListener(this);
    trayManager.addListener(this);
    final iconPath = await _resolveTrayIconPath();
    if (iconPath != null) {
      try {
        await trayManager.setIcon(iconPath);
      } catch (e) {
        debugPrint('托盘图标设置失败：$e');
      }
    } else {
      debugPrint('无法解析托盘图标，托盘可能显示为空白');
    }
    try {
      await trayManager.setToolTip('update_checker');
      await trayManager.setContextMenu(Menu(items: [
        MenuItem(key: 'checkAll', label: '立即检查全部更新'),
        MenuItem.separator(),
        MenuItem(key: 'toggle', label: '显示/隐藏主界面'),
        MenuItem.separator(),
        MenuItem(key: 'exit', label: '退出'),
      ]));
    } catch (e) {
      debugPrint('托盘菜单设置失败：$e');
    }
  }

  /// 依次尝试：
  /// 1. 打包进来的 assets/tray_icon.ico（用户放了并声明 assets 时）
  /// 2. Flutter 打包路径 data/flutter_assets/assets/tray_icon.ico
  /// 3. 从当前 exe 提取关联图标到临时文件（等同任务栏图标）
  /// 都失败则返回 null。
  Future<String?> _resolveTrayIconPath() async {
    final candidates = <String>[
      'assets/tray_icon.ico',
      'data/flutter_assets/assets/tray_icon.ico',
    ];
    for (final c in candidates) {
      try {
        if (await File(c).exists()) return c;
      } catch (_) {}
    }
    try {
      final exe = Platform.resolvedExecutable;
      final tempDir = await PathUtil.tempDir();
      await PathUtil.ensureDir(tempDir);
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final tmp = p.join(tempDir, 'uc_tray_$stamp.ico');
      final escapedExe = exe.replaceAll("'", "''");
      final escapedTmp = tmp.replaceAll("'", "''");
      final ps = '''
Add-Type -AssemblyName System.Drawing
\$ico = [System.Drawing.Icon]::ExtractAssociatedIcon('$escapedExe')
if (\$ico) {
  \$fs = [System.IO.File]::Create('$escapedTmp')
  \$ico.Save(\$fs)
  \$fs.Close()
}
''';
      final r = await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-ExecutionPolicy',
          'Bypass',
          '-Command',
          ps,
        ],
      );
      if (r.exitCode == 0 && await File(tmp).exists()) return tmp;
    } catch (e) {
      debugPrint('从 exe 提取托盘图标失败：$e');
    }
    return null;
  }

  @override
  void onWindowClose() async {
    if (!mounted) return;
    final minimize = context.read<StorageService>().settings.minimizeToTray;
    if (minimize && Platform.isWindows) {
      await windowManager.hide();
      return;
    }
    await windowManager.destroy();
  }

  @override
  void onTrayIconMouseDown() async {
    if (!await windowManager.isVisible()) {
      await windowManager.show();
    }
    await windowManager.focus();
  }

  @override
  void onTrayIconRightMouseDown() {
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayIconRightMouseUp() {
    // 右键菜单已在 MouseDown 弹出，这里不再重复。
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) async {
    if (menuItem.key == 'checkAll') {
      _appListKey.currentState?.triggerCheckAll();
    } else if (menuItem.key == 'toggle') {
      final visible = await windowManager.isVisible();
      if (visible) {
        await windowManager.hide();
      } else {
        await windowManager.show();
        await windowManager.focus();
      }
    } else if (menuItem.key == 'exit') {
      await windowManager.destroy();
    }
  }

  void _openNewAppTab({String? initialUrl}) {
    setState(() {
      final id = _nextNewTabId++;
      _newTabIds.add(id);
      _newTabInitialUrls[id] = initialUrl;
      _currentIndex = _newTabIds.length;
    });
  }

  Future<void> _closeNewAppTab(int id, {bool force = false}) async {
    if (!force) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('关闭标签页'),
          content: const Text('该「新增应用」尚未完成，关闭后已填写的内容会丢失，确认关闭？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() {
      final idx = _newTabIds.indexOf(id);
      if (idx < 0) return;
      final globalIdx = 1 + idx;
      _newTabIds.removeAt(idx);
      _newTabInitialUrls.remove(id);
      if (_currentIndex == globalIdx) {
        _currentIndex = 0;
      } else if (_currentIndex > globalIdx) {
        _currentIndex -= 1;
      }
      if (_currentIndex >= _totalTabs) {
        _currentIndex = _totalTabs - 1;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      AppListTab(
        key: _appListKey,
        onOpenUrlInTab: (url) => _openNewAppTab(initialUrl: url),
      ),
      for (final id in _newTabIds)
        NewAppTab(
          key: ValueKey(id),
          tabId: id,
          initialUrl: _newTabInitialUrls[id],
          onFinished: () => _closeNewAppTab(id, force: true),
        ),
      const SettingsTab(),
    ];

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _TabBar(
              currentIndex: _currentIndex,
              newTabIds: _newTabIds,
              onSelect: (i) => setState(() => _currentIndex = i),
              onAdd: _openNewAppTab,
              onClose: _closeNewAppTab,
            ),
            Expanded(
              child: IndexedStack(
                index: _currentIndex.clamp(0, _totalTabs - 1),
                children: pages,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  final int currentIndex;
  final List<int> newTabIds;
  final ValueChanged<int> onSelect;
  final VoidCallback onAdd;
  final ValueChanged<int> onClose;

  const _TabBar({
    required this.currentIndex,
    required this.newTabIds,
    required this.onSelect,
    required this.onAdd,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: theme.dividerColor),
        ),
      ),
      child: Row(
        children: [
          _tabButton(context, index: 0, label: '应用列表'),
          IconButton(
            tooltip: '新增应用',
            iconSize: 20,
            onPressed: onAdd,
            icon: const Icon(Icons.add),
          ),
          for (var i = 0; i < newTabIds.length; i++)
            _tabButton(
              context,
              index: 1 + i,
              label: '新增应用 ${newTabIds[i]}',
              closeId: newTabIds[i],
            ),
          const Spacer(),
          _tabButton(
            context,
            index: 1 + newTabIds.length,
            label: '全局设置',
            leadingIcon: Icons.settings,
          ),
        ],
      ),
    );
  }

  Widget _tabButton(
    BuildContext context, {
    required int index,
    required String label,
    IconData? leadingIcon,
    int? closeId,
  }) {
    final theme = Theme.of(context);
    final selected = currentIndex == index;
    return InkWell(
      onTap: () => onSelect(index),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? theme.colorScheme.primary : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leadingIcon != null) ...[
              Icon(leadingIcon, size: 16, color: theme.iconTheme.color),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: selected
                    ? theme.colorScheme.primary
                    : theme.textTheme.bodyMedium?.color,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
            if (closeId != null)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: InkWell(
                  onTap: () => onClose(closeId),
                  child: const Padding(
                    padding: EdgeInsets.all(2),
                    child: Icon(Icons.close, size: 14),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
