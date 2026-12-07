import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../models/app_entry.dart';
import '../../models/scrape_rule.dart';
import '../../models/settings.dart';
import '../../models/version.dart';
import '../theme.dart';
import 'trigger_event_editor.dart';

/// 应用设置弹窗（⚙）。
///
/// 返回修改后的 [AppEntry] 副本；取消返回 null。
class AppSettingsDialog extends StatefulWidget {
  final AppEntry entry;
  final AppSettings globalSettings;
  final List<String> existingGroups;

  const AppSettingsDialog({
    super.key,
    required this.entry,
    required this.globalSettings,
    required this.existingGroups,
  });

  @override
  State<AppSettingsDialog> createState() => _AppSettingsDialogState();
}

class _AppSettingsDialogState extends State<AppSettingsDialog> {
  late AppEntry _draft;

  late TextEditingController _nameCtrl;
  late TextEditingController _groupCtrl;
  late TextEditingController _compareRegexCtrl;
  late TextEditingController _exePathCtrl;
  late TextEditingController _pkgNameCtrl;
  late TextEditingController _registryKeyCtrl;
  late TextEditingController _manualVerCtrl;
  late TextEditingController _silentArgsCtrl;
  late TextEditingController _extractDirCtrl;
  late TextEditingController _ownProxyCtrl;

  @override
  void initState() {
    super.initState();
    _draft = widget.entry.copy();
    _nameCtrl = TextEditingController(text: _draft.name);
    _groupCtrl = TextEditingController(text: _draft.group);
    _compareRegexCtrl = TextEditingController(text: _draft.compareRegex);
    _exePathCtrl = TextEditingController(text: _draft.installedExePath);
    _pkgNameCtrl = TextEditingController(text: _draft.installedPackageName);
    _registryKeyCtrl = TextEditingController(text: _draft.registryMatchKey);
    _manualVerCtrl = TextEditingController(text: _draft.manualInstalledVersion);
    _silentArgsCtrl = TextEditingController(text: _draft.silentArgs);
    _extractDirCtrl = TextEditingController(text: _draft.extractTargetDir);
    _ownProxyCtrl = TextEditingController(text: _draft.ownProxyUrl);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _groupCtrl.dispose();
    _compareRegexCtrl.dispose();
    _exePathCtrl.dispose();
    _pkgNameCtrl.dispose();
    _registryKeyCtrl.dispose();
    _manualVerCtrl.dispose();
    _silentArgsCtrl.dispose();
    _extractDirCtrl.dispose();
    _ownProxyCtrl.dispose();
    super.dispose();
  }

  void _applyDraftFromControllers() {
    _draft.name = _nameCtrl.text.trim();
    _draft.group = _groupCtrl.text.trim();
    _draft.compareRegex = _compareRegexCtrl.text.trim();
    _draft.installedExePath = _exePathCtrl.text.trim();
    _draft.installedPackageName = _pkgNameCtrl.text.trim();
    _draft.registryMatchKey = _registryKeyCtrl.text.trim();
    _draft.manualInstalledVersion = _manualVerCtrl.text.trim();
    _draft.silentArgs = _silentArgsCtrl.text.trim();
    _draft.extractTargetDir = _extractDirCtrl.text.trim();
    _draft.ownProxyUrl = _ownProxyCtrl.text.trim();
  }

  void _save() {
    _applyDraftFromControllers();
    if (_draft.name.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('应用名称不能为空')),
      );
      return;
    }
    Navigator.pop(context, _draft);
  }

  @override
  Widget build(BuildContext context) {
    final globalUsesProxy = widget.globalSettings.useGlobalProxy;

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 720),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  const Icon(AppIcons.settings, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '应用设置：${_draft.name}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionTitle('基本信息'),
                    _labeledField('应用名称', _nameCtrl),
                    const SizedBox(height: 8),
                    _groupField(context),

                    _sectionTitle('版本比较'),
                    _compareModeField(context),
                    if (_draft.compareMode ==
                        VersionCompareMode.regexThenSemantic) ...[
                      const SizedBox(height: 8),
                      _labeledField('版本提取正则', _compareRegexCtrl,
                          hint: '从官网版本文本中提取版本号；留空则用原文'),
                    ],

                    _sectionTitle('本机版本来源'),
                    _sourceField(context),
                    const SizedBox(height: 8),
                    ..._sourceParamFields(),

                    _sectionTitle('下载完成后的处理'),
                    _installMethodField(context),
                    const SizedBox(height: 8),
                    if (_draft.installMethod == InstallMethod.commandLine)
                      _labeledField(
                        '静默安装参数',
                        _silentArgsCtrl,
                        hint: '例：NSIS 用 /S，Inno Setup 用 /VERYSILENT /NORESTART',
                      ),
                    if (_draft.installMethod == InstallMethod.extractArchive) ...[
                      _labeledField('解压目标目录', _extractDirCtrl),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: _pickExtractDir,
                            icon: const Icon(AppIcons.folder, size: 16),
                            label: const Text('选择目录…'),
                          ),
                        ],
                      ),
                    ],

                    _sectionTitle('压缩包处理'),
                    _archiveModeField(context),
                    const SizedBox(height: 8),
                    _conflictPolicyField(context),

                    _sectionTitle('触发事件（抓取前执行）'),
                    _triggerEventsField(context),

                    _sectionTitle('代理'),
                    _proxyField(context, globalUsesProxy),

                    _sectionTitle('状态'),
                    _statusField(context),
                    const SizedBox(height: 4),
                    Text(
                      '提示：若手动完成安装或想重新检查，可把状态复位为「未检查」。',
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).disabledColor,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _save,
                    child: const Text('保存'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============ 各段 ============

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  Widget _labeledField(
    String label,
    TextEditingController ctrl, {
    String? hint,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: TextField(
        controller: ctrl,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          helperText: hint,
          helperMaxLines: 2,
        ),
      ),
    );
  }

  Widget _groupField(BuildContext context) {
    final groups = widget.existingGroups.toSet().toList()..sort();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _groupCtrl,
              style: const TextStyle(fontSize: 13),
              decoration: const InputDecoration(
                labelText: '分组标签',
                hintText: '留空表示未分组；可随意填写，筛选栏会自动出现',
              ),
            ),
          ),
          if (groups.isNotEmpty) ...[
            const SizedBox(width: 6),
            PopupMenuButton<String>(
              tooltip: '选择已有分组',
              icon: const Icon(AppIcons.group, size: 18),
              onSelected: (v) => setState(() => _groupCtrl.text = v),
              itemBuilder: (ctx) => groups
                  .map(
                    (g) => PopupMenuItem(
                      value: g,
                      child: Text(g),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _compareModeField(BuildContext context) {
    return RadioGroup<VersionCompareMode>(
      groupValue: _draft.compareMode,
      onChanged: (v) {
        if (v != null) setState(() => _draft.compareMode = v);
      },
      child: Column(
        children: [
          _radioTile(
            title: '语义化比较（推荐）',
            subtitle: '去掉前导 v 后按 . 逐段比较，3.2.1 > 3.2.0',
            value: VersionCompareMode.semantic,
          ),
          _radioTile(
            title: '字符串不同即新版',
            subtitle: '版本号格式特殊时使用，只要和本机版本不一致即视为有新版',
            value: VersionCompareMode.stringDiff,
          ),
          _radioTile(
            title: '正则提取后比较',
            subtitle: '先用正则从官网版本文本中提取数字部分，再做语义化比较',
            value: VersionCompareMode.regexThenSemantic,
          ),
        ],
      ),
    );
  }

  Widget _sourceField(BuildContext context) {
    return RadioGroup<InstalledVersionSource>(
      groupValue: _draft.installedSource,
      onChanged: (v) {
        if (v != null) setState(() => _draft.installedSource = v);
      },
      child: Column(
        children: [
          _radioTile(
            title: '自动读取注册表（Windows）',
            subtitle: '按软件名称模糊匹配系统卸载列表',
            value: InstalledVersionSource.autoRegistry,
          ),
          _radioTile(
            title: '自动读取 exe 文件版本（Windows）',
            subtitle: '需要指定程序文件路径',
            value: InstalledVersionSource.autoFileVersion,
          ),
          _radioTile(
            title: '自动读取已安装包（Android）',
            subtitle: '需要填写包名',
            value: InstalledVersionSource.autoPackageName,
          ),
          _radioTile(
            title: '手动填写',
            subtitle: '不自动读取，只用手工填写的版本号',
            value: InstalledVersionSource.manual,
          ),
        ],
      ),
    );
  }

  List<Widget> _sourceParamFields() {
    switch (_draft.installedSource) {
      case InstalledVersionSource.autoRegistry:
        return [
          _labeledField('注册表匹配关键字', _registryKeyCtrl,
              hint: '留空则用应用名称匹配；如果名称与系统显示不同，可在这里单独填'),
        ];
      case InstalledVersionSource.autoFileVersion:
        return [
          Row(
            children: [
              Expanded(
                child: _labeledField(
                  '程序文件路径',
                  _exePathCtrl,
                  hint: '例如 C:\\Program Files\\App\\app.exe',
                ),
              ),
              IconButton(
                tooltip: '选择文件',
                onPressed: _pickExeFile,
                icon: const Icon(Icons.folder_open, size: 18),
              ),
            ],
          ),
        ];
      case InstalledVersionSource.autoPackageName:
        return [
          _labeledField('包名', _pkgNameCtrl,
              hint: '例如 com.example.app'),
        ];
      case InstalledVersionSource.manual:
        return [
          _labeledField('本机版本号', _manualVerCtrl,
              hint: '直接填写本机已安装的版本，例如 3.2.0'),
        ];
    }
  }

  Widget _installMethodField(BuildContext context) {
    return RadioGroup<InstallMethod>(
      groupValue: _draft.installMethod,
      onChanged: (v) {
        if (v != null) setState(() => _draft.installMethod = v);
      },
      child: Column(
        children: [
          _radioTile(
            title: '运行安装包（推荐）',
            subtitle: '下载后点击「安装」即可拉起安装向导',
            value: InstallMethod.runInstaller,
          ),
          _radioTile(
            title: '命令行静默安装（Windows）',
            subtitle: '需填写安装参数；适合 NSIS / Inno Setup 等',
            value: InstallMethod.commandLine,
          ),
          _radioTile(
            title: '解压到指定位置（压缩包）',
            subtitle: '适合便携版；会自动识别是否多套一层文件夹',
            value: InstallMethod.extractArchive,
          ),
        ],
      ),
    );
  }

  Widget _archiveModeField(BuildContext context) {
    return Row(
      children: [
        const SizedBox(
          width: 110,
          child: Text('结构识别：', style: TextStyle(fontSize: 12)),
        ),
        Expanded(
          child: DropdownButton<ArchiveExtractMode>(
            isExpanded: true,
            value: _draft.archiveMode,
            style: const TextStyle(fontSize: 12),
            items: const [
              DropdownMenuItem(
                value: ArchiveExtractMode.auto,
                child: Text('自动识别（推荐）'),
              ),
              DropdownMenuItem(
                value: ArchiveExtractMode.flat,
                child: Text('扁平：只移第一层'),
              ),
              DropdownMenuItem(
                value: ArchiveExtractMode.skip1,
                child: Text('跳过 1 层文件夹'),
              ),
              DropdownMenuItem(
                value: ArchiveExtractMode.skip2,
                child: Text('跳过 2 层文件夹（谨慎）'),
              ),
              DropdownMenuItem(
                value: ArchiveExtractMode.tempOnly,
                child: Text('仅解压到临时目录（手动处理）'),
              ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _draft.archiveMode = v);
            },
          ),
        ),
      ],
    );
  }

  Widget _conflictPolicyField(BuildContext context) {
    return Row(
      children: [
        const SizedBox(
          width: 110,
          child: Text('同名冲突：', style: TextStyle(fontSize: 12)),
        ),
        Expanded(
          child: DropdownButton<ArchiveConflictPolicy>(
            isExpanded: true,
            value: _draft.conflictPolicy,
            style: const TextStyle(fontSize: 12),
            items: const [
              DropdownMenuItem(
                value: ArchiveConflictPolicy.ask,
                child: Text('每次询问'),
              ),
              DropdownMenuItem(
                value: ArchiveConflictPolicy.overwrite,
                child: Text('覆盖（升级场景推荐）'),
              ),
              DropdownMenuItem(
                value: ArchiveConflictPolicy.skip,
                child: Text('跳过'),
              ),
              DropdownMenuItem(
                value: ArchiveConflictPolicy.rename,
                child: Text('重命名保留两个'),
              ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _draft.conflictPolicy = v);
            },
          ),
        ),
      ],
    );
  }

  Widget _proxyField(BuildContext context, bool globalUsesProxy) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text(
            '使用全局统一代理',
            style: TextStyle(fontSize: 13),
          ),
          subtitle: Text(
            globalUsesProxy
                ? '全局设置里已启用统一代理，本条应用会跟随全局'
                : '全局设置里未启用统一代理，可在这里为这条应用单独设置',
            style: const TextStyle(fontSize: 11),
          ),
          value: globalUsesProxy ? true : _draft.useGlobalProxy,
          onChanged: globalUsesProxy
              ? null
              : (v) {
                  setState(() => _draft.useGlobalProxy = v);
                },
        ),
        if (!globalUsesProxy && !_draft.useGlobalProxy) ...[
          const SizedBox(height: 4),
          TextField(
            controller: _ownProxyCtrl,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(
              labelText: '独立代理地址',
              hintText: '例如 http://127.0.0.1:7890；SOCKS5 暂未启用',
            ),
          ),
        ],
      ],
    );
  }

  Widget _triggerEventsField(BuildContext context) {
    final theme = Theme.of(context);
    final events = _draft.rule.triggerEvents;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          events.isEmpty
              ? '暂无触发事件；抓取时直接读取页面。'
              : '将按下列顺序依次执行，然后再抓取页面内容。',
          style: TextStyle(
            fontSize: 11,
            color: theme.textTheme.bodySmall?.color,
          ),
        ),
        const SizedBox(height: 6),
        for (var i = 0; i < events.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _buildEventRow(context, i, events[i]),
          ),
        const SizedBox(height: 4),
        OutlinedButton.icon(
          onPressed: _addTriggerEvent,
          icon: const Icon(AppIcons.add, size: 16),
          label: const Text('手动添加事件', style: TextStyle(fontSize: 12)),
        ),
      ],
    );
  }

  Widget _buildEventRow(
    BuildContext context,
    int index,
    TriggerEvent e,
  ) {
    final theme = Theme.of(context);
    String typeLabel;
    switch (e.type) {
      case TriggerEventType.mouseover:
        typeLabel = '悬停';
        break;
      case TriggerEventType.focus:
        typeLabel = '聚焦';
        break;
      case TriggerEventType.custom:
        typeLabel = '自定义 JS';
        break;
      case TriggerEventType.click:
      default:
        typeLabel = '点击';
    }
    final target = e.type == TriggerEventType.custom
        ? typeLabel
        : '$typeLabel #${e.nth + 1}';
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Text(
              '${index + 1}.',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(target, style: const TextStyle(fontSize: 12)),
                if (e.selector.isNotEmpty)
                  Text(
                    e.selector,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontFamily: 'monospace',
                      color: theme.disabledColor,
                    ),
                  ),
                if (e.type == TriggerEventType.custom &&
                    e.customJs.isNotEmpty)
                  Text(
                    e.customJs,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontFamily: 'monospace',
                      color: theme.disabledColor,
                    ),
                  ),
              ],
            ),
          ),
          Text(
            '等待 ${e.waitAfterMs}ms',
            style: TextStyle(fontSize: 10, color: theme.disabledColor),
          ),
          IconButton(
            tooltip: '编辑',
            iconSize: 16,
            onPressed: () => _editTriggerEvent(index),
            icon: const Icon(AppIcons.edit),
          ),
          IconButton(
            tooltip: '删除',
            iconSize: 16,
            onPressed: () => setState(() {
              _draft.rule.triggerEvents.removeAt(index);
            }),
            icon: const Icon(AppIcons.delete),
          ),
        ],
      ),
    );
  }

  Future<void> _addTriggerEvent() async {
    final editor = await showDialog<TriggerEvent>(
      context: context,
      builder: (ctx) => const TriggerEventEditor(
        selector: '',
        matchedCount: 0,
      ),
    );
    if (editor == null) return;
    setState(() {
      _draft.rule.triggerEvents.add(editor);
    });
  }

  Future<void> _editTriggerEvent(int index) async {
    final current = _draft.rule.triggerEvents[index];
    final editor = await showDialog<TriggerEvent>(
      context: context,
      builder: (ctx) => TriggerEventEditor(
        selector: current.selector,
        matchedCount: 0,
        initial: current,
      ),
    );
    if (editor == null) return;
    setState(() {
      _draft.rule.triggerEvents[index] = editor;
    });
  }

  Widget _statusField(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            '当前状态：${_statusLabel(_draft.status)}',
            style: const TextStyle(fontSize: 12),
          ),
        ),
        OutlinedButton(
          onPressed: () {
            setState(() {
              _draft.status = _draft.disabled
                  ? AppRunStatus.disabled
                  : AppRunStatus.idle;
              _draft.lastError = null;
            });
          },
          child: const Text('复位为「未检查」'),
        ),
      ],
    );
  }

  Widget _radioTile({
    required String title,
    required String subtitle,
    required dynamic value,
  }) {
    return RadioListTile<dynamic>(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(title, style: const TextStyle(fontSize: 13)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 11)),
      value: value,
    );
  }

  String _statusLabel(AppRunStatus s) {
    switch (s) {
      case AppRunStatus.idle:
        return '未检查';
      case AppRunStatus.disabled:
        return '已禁用';
      case AppRunStatus.checking:
        return '检查中';
      case AppRunStatus.noUpdate:
        return '已是最新';
      case AppRunStatus.hasUpdate:
        return '有新版本';
      case AppRunStatus.downloading:
        return '下载中';
      case AppRunStatus.downloaded:
        return '待安装';
      case AppRunStatus.installing:
        return '处理中';
      case AppRunStatus.installed:
        return '已完成';
      case AppRunStatus.failed:
        return '失败';
    }
  }

  // ============ 文件选择 ============

  Future<void> _pickExtractDir() async {
    final dir = await FilePicker.getDirectoryPath(
      dialogTitle: '选择解压目标目录',
      initialDirectory: _extractDirCtrl.text,
    );
    if (dir != null) setState(() => _extractDirCtrl.text = dir);
  }

  Future<void> _pickExeFile() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: '选择 exe 文件',
      type: FileType.custom,
      allowedExtensions: ['exe'],
    );
    if (files.isEmpty) return;
    final p = files.first.path;
    if (p != null) setState(() => _exePathCtrl.text = p);
  }
}
