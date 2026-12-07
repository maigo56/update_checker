import 'package:flutter/material.dart';

import '../../models/app_entry.dart';
import '../../models/download_record.dart';
import '../../utils/hashing.dart';
import '../theme.dart';

Color _tint(Color base, double alpha) =>
    base.withAlpha((alpha * 255).round());

/// 单条应用记录。
///
/// 宽度 ≥ 820 用桌面横向行布局；否则用手机卡片布局。
///
/// 按钮（从左到右）：
/// - 检查更新（🔄）
/// - 下载最新版（📥）
/// - 安装（执行）
/// - 定位已下载文件（📂）
/// - 应用设置（⚙）
/// - 打开官网（🌐）
/// - 更多菜单（禁用/启用、删除）
class AppRow extends StatelessWidget {
  final AppEntry app;
  final VoidCallback onCheck;
  final VoidCallback onDownload;
  final VoidCallback onInstall;
  final VoidCallback onSettings;
  final VoidCallback onOpenSite;
  final VoidCallback onReveal;
  final VoidCallback onToggleDisabled;
  final VoidCallback onRemove;

  const AppRow({
    super.key,
    required this.app,
    required this.onCheck,
    required this.onDownload,
    required this.onInstall,
    required this.onSettings,
    required this.onOpenSite,
    required this.onReveal,
    required this.onToggleDisabled,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (ctx, c) {
      if (c.maxWidth < 820) return _card(context);
      return _row(context);
    });
  }

  // ============ 公共：状态 ============

  Color _statusColor(BuildContext context) {
    switch (app.status) {
      case AppRunStatus.hasUpdate:
        return AppTheme.success;
      case AppRunStatus.failed:
        return AppTheme.error;
      case AppRunStatus.checking:
      case AppRunStatus.downloading:
      case AppRunStatus.installing:
        return AppTheme.primary;
      case AppRunStatus.installed:
        return _tint(AppTheme.success, 0.65);
      case AppRunStatus.disabled:
      case AppRunStatus.idle:
      case AppRunStatus.noUpdate:
      case AppRunStatus.downloaded:
        return Theme.of(context).disabledColor;
    }
  }

  String _statusText() {
    switch (app.status) {
      case AppRunStatus.idle:
        return '未检查';
      case AppRunStatus.disabled:
        return '已禁用';
      case AppRunStatus.checking:
        return '检查中…';
      case AppRunStatus.noUpdate:
        return '已是最新';
      case AppRunStatus.hasUpdate:
        return '有新版本';
      case AppRunStatus.downloading:
        final pct = (app.downloadProgress.clamp(0.0, 1.0) * 100).round();
        return '下载中 $pct%';
      case AppRunStatus.downloaded:
        return '待安装';
      case AppRunStatus.installing:
        return '处理中…';
      case AppRunStatus.installed:
        return '已完成';
      case AppRunStatus.failed:
        return '失败';
    }
  }

  String _installedLine() {
    final v = app.displayInstalledVersion;
    return v.isEmpty ? '未知' : v;
  }

  String _siteLine() {
    final v = app.cachedSiteVersion.trim();
    final d = app.cachedUpdateDate.trim();
    if (v.isEmpty && d.isEmpty) return '—';
    if (d.isEmpty) return v;
    if (v.isEmpty) return d;
    return '$v\n$d';
  }

  String _lastDownloadLine() {
    final r = app.lastDownload;
    if (r == null) return '—';
    return '${r.shortVersion}\n${r.shortDate}';
  }

  /// 返回 SHA256 校验徽标；未配置或无需显示时返回 null。
  Widget? _hashBadge() {
    final r = app.lastDownload;
    if (r == null) return null;
    switch (r.hashStatus) {
      case HashCheckStatus.failed:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Icon(AppIcons.warning, size: 11, color: AppTheme.error),
            SizedBox(width: 2),
            Text(
              'SHA256 不符',
              style: TextStyle(fontSize: 10, color: AppTheme.error),
            ),
          ],
        );
      case HashCheckStatus.error:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              AppIcons.warning,
              size: 11,
              color: AppTheme.warning,
            ),
            const SizedBox(width: 2),
            Text(
              '校验未完成',
              style: TextStyle(
                fontSize: 10,
                color: AppTheme.warning.withAlpha(230),
              ),
            ),
          ],
        );
      case HashCheckStatus.passed:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              AppIcons.check,
              size: 11,
              color: AppTheme.success,
            ),
            const SizedBox(width: 2),
            Text(
              '校验通过',
              style: TextStyle(
                fontSize: 10,
                color: AppTheme.success.withAlpha(230),
              ),
            ),
          ],
        );
      case HashCheckStatus.notConfigured:
        return null;
    }
  }

  // ============ 桌面横向行 ============

  Widget _row(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(flex: 4, child: _nameBlock(context)),
          _cell(_installedLine(), width: 110),
          _cell(_lastDownloadLine(), width: 150),
          _cell(_siteLine(), width: 150),
          SizedBox(width: 300, child: _buttonsRow(context)),
        ],
      ),
    );
  }

  Widget _cell(String text, {required double width}) {
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          text,
          style: const TextStyle(fontSize: 12, height: 1.35),
        ),
      ),
    );
  }

  Widget _nameBlock(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          margin: const EdgeInsets.only(right: 8),
          decoration: BoxDecoration(
            color: _statusColor(context),
            shape: BoxShape.circle,
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                app.name.isEmpty ? '（未命名）' : app.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: app.disabled ? theme.disabledColor : null,
                ),
              ),
              if (app.consecutiveCheckFailures >= 3) ...[
                const SizedBox(height: 2),
                Row(
                  children: [
                    const Icon(
                      AppIcons.warning,
                      size: 11,
                      color: AppTheme.error,
                    ),
                    const SizedBox(width: 3),
                    Flexible(
                      child: Text(
                        '规则可能已失效（连续 ${app.consecutiveCheckFailures} 次检查失败）',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppTheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 2),
              Row(
                children: [
                  if (app.group.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: _tint(theme.colorScheme.primary, 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        app.group,
                        style: TextStyle(
                          fontSize: 10,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    _statusText(),
                    style: TextStyle(
                      fontSize: 11,
                      color: _statusColor(context),
                    ),
                  ),
                  if (_hashBadge() != null) ...[
                    const SizedBox(width: 6),
                    _hashBadge()!,
                  ],
                  if (app.lastError != null && app.lastError!.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        app.lastError!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.error,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buttonsRow(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        _checkButton(),
        _downloadButton(),
        _installButton(),
        _revealButton(),
        _settingsButton(),
        _siteButton(),
        _moreButton(context),
      ],
    );
  }

  // ============ 手机卡片 ============

  Widget _card(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: _nameBlock(context)),
            ],
          ),
          const SizedBox(height: 6),
          DefaultTextStyle(
            style: TextStyle(
              fontSize: 11,
              color: theme.textTheme.bodySmall?.color,
              height: 1.4,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _kvLine('本机版本', _installedLine()),
                _kvLine('上次下载', _lastDownloadLine().replaceAll('\n', '  ')),
                _kvLine('官网版本', _siteLine().replaceAll('\n', '  ')),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: _buttonsRow(context),
          ),
        ],
      ),
    );
  }

  Widget _kvLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 70,
            child: Text(label),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  // ============ 按钮 ============

  Widget _checkButton() {
    final checking = app.status == AppRunStatus.checking;
    final enabled = !checking && !app.disabled;
    if (checking) {
      return const Padding(
        padding: EdgeInsets.all(8),
        child: SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return IconButton(
      tooltip: '检查更新',
      iconSize: 18,
      onPressed: enabled ? onCheck : null,
      icon: const Icon(AppIcons.refresh),
    );
  }

  Widget _downloadButton() {
    if (app.isDownloading) {
      final pct = (app.downloadProgress.clamp(0.0, 1.0) * 100).round();
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                value: app.downloadProgress >= 0 ? app.downloadProgress : null,
              ),
            ),
            const SizedBox(width: 4),
            Text('$pct%', style: const TextStyle(fontSize: 11)),
          ],
        ),
      );
    }
    final highlight = app.status == AppRunStatus.hasUpdate;
    final enabled = !app.disabled &&
        app.status != AppRunStatus.installing &&
        app.status != AppRunStatus.checking;
    return IconButton(
      tooltip: highlight ? '下载最新版' : '下载',
      iconSize: 18,
      onPressed: enabled ? onDownload : null,
      icon: Icon(
        AppIcons.download,
        color: highlight ? AppTheme.success : null,
      ),
    );
  }

  Widget _installButton() {
    final canInstall = app.canInstall && !app.disabled;
    return IconButton(
      tooltip: canInstall ? '安装/解压' : '需先下载完成',
      iconSize: 18,
      onPressed: canInstall ? onInstall : null,
      icon: Icon(
        AppIcons.install,
        color: canInstall ? AppTheme.primary : null,
      ),
    );
  }

  Widget _revealButton() {
    final enabled = app.lastDownload != null;
    return IconButton(
      tooltip: enabled ? '打开文件所在目录' : '暂无下载记录',
      iconSize: 18,
      onPressed: enabled ? onReveal : null,
      icon: const Icon(AppIcons.folder),
    );
  }

  Widget _settingsButton() {
    return IconButton(
      tooltip: '应用设置',
      iconSize: 18,
      onPressed: onSettings,
      icon: const Icon(AppIcons.settings),
    );
  }

  Widget _siteButton() {
    return IconButton(
      tooltip: '打开官网',
      iconSize: 18,
      onPressed: onOpenSite,
      icon: const Icon(AppIcons.globe),
    );
  }

  Widget _moreButton(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '更多',
      iconSize: 18,
      icon: const Icon(AppIcons.more),
      onSelected: (v) {
        if (v == 'toggle') onToggleDisabled();
        if (v == 'remove') onRemove();
      },
      itemBuilder: (ctx) => [
        PopupMenuItem(
          value: 'toggle',
          child: Text(app.disabled ? '启用' : '禁用（不参与批量检查）'),
        ),
        const PopupMenuItem(
          value: 'remove',
          child: Text('删除此应用'),
        ),
      ],
    );
  }
}
