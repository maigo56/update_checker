import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/logger.dart';
import '../theme.dart';

/// 底部日志输出区。
///
/// - 订阅 [AppLogger.instance]，自动滚动到底部
/// - 支持按级别过滤、清空、复制全部
/// - 可折叠
class LogPanel extends StatefulWidget {
  /// 高度；折叠时不占空间。
  final double expandedHeight;

  const LogPanel({super.key, this.expandedHeight = 180});

  @override
  State<LogPanel> createState() => _LogPanelState();
}

class _LogPanelState extends State<LogPanel> {
  final ScrollController _scroll = ScrollController();
  final AppLogger _logger = AppLogger.instance;

  bool _collapsed = false;
  LogLevel? _levelFilter;
  bool _autoScroll = true;

  @override
  void initState() {
    super.initState();
    _logger.addListener(_onLogChanged);
  }

  @override
  void dispose() {
    _logger.removeListener(_onLogChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _onLogChanged() {
    if (!mounted) return;
    setState(() {});
    if (_autoScroll && !_collapsed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  List<LogEntry> get _filtered {
    if (_levelFilter == null) return _logger.entries;
    return _logger.entries.where((e) => e.level == _levelFilter).toList();
  }

  Color _levelColor(LogLevel l) {
    switch (l) {
      case LogLevel.success:
        return AppTheme.success;
      case LogLevel.warning:
        return AppTheme.warning;
      case LogLevel.error:
        return AppTheme.error;
      case LogLevel.info:
        return Theme.of(context).textTheme.bodyMedium?.color ?? Colors.grey;
    }
  }

  String _levelLabel(LogLevel l) {
    switch (l) {
      case LogLevel.success:
        return '✓';
      case LogLevel.warning:
        return '!';
      case LogLevel.error:
        return '✕';
      case LogLevel.info:
        return '·';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _filtered;

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildHeader(context),
          if (!_collapsed)
            SizedBox(
              height: widget.expandedHeight,
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        '暂无日志',
                        style: TextStyle(
                          color: theme.disabledColor,
                          fontSize: 12,
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      itemCount: items.length,
                      itemBuilder: (ctx, i) => _buildRow(items[i]),
                    ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Row(
        children: [
          IconButton(
            tooltip: _collapsed ? '展开日志' : '折叠日志',
            iconSize: 18,
            onPressed: () => setState(() => _collapsed = !_collapsed),
            icon: Icon(_collapsed ? AppIcons.expand : AppIcons.collapse),
          ),
          Text(
            '日志（${_logger.entries.length}）',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 12),
          _levelChip('全部', null),
          const SizedBox(width: 4),
          _levelChip('信息', LogLevel.info),
          const SizedBox(width: 4),
          _levelChip('成功', LogLevel.success),
          const SizedBox(width: 4),
          _levelChip('警告', LogLevel.warning),
          const SizedBox(width: 4),
          _levelChip('错误', LogLevel.error),
          const Spacer(),
          Tooltip(
            message: _autoScroll ? '自动滚动：开' : '自动滚动：关',
            child: IconButton(
              iconSize: 18,
              onPressed: () => setState(() => _autoScroll = !_autoScroll),
              icon: Icon(
                _autoScroll ? Icons.vertical_align_bottom : Icons.pause,
                color: _autoScroll
                    ? theme.colorScheme.primary
                    : theme.disabledColor,
              ),
            ),
          ),
          Tooltip(
            message: '复制全部',
            child: IconButton(
              iconSize: 18,
              onPressed: () {
                final text = _logger.exportText();
                Clipboard.setData(ClipboardData(text: text));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('日志已复制到剪贴板'),
                    duration: Duration(seconds: 1),
                  ),
                );
              },
              icon: const Icon(Icons.content_copy),
            ),
          ),
          Tooltip(
            message: '清空日志',
            child: IconButton(
              iconSize: 18,
              onPressed: () => setState(() => _logger.clear()),
              icon: Icon(AppIcons.delete),
            ),
          ),
        ],
      ),
    );
  }

  Widget _levelChip(String label, LogLevel? level) {
    final selected = _levelFilter == level;
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => setState(() => _levelFilter = level),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: selected
              ? theme.colorScheme.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          border: Border.all(
            color: selected
                ? theme.colorScheme.primary
                : theme.dividerColor,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: selected
                ? theme.colorScheme.primary
                : theme.textTheme.bodySmall?.color,
          ),
        ),
      ),
    );
  }

  Widget _buildRow(LogEntry e) {
    final color = _levelColor(e.level);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 62,
            child: Text(
              e.formattedTime,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).disabledColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          SizedBox(
            width: 14,
            child: Text(
              _levelLabel(e.level),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              e.message,
              style: TextStyle(fontSize: 12, color: color),
            ),
          ),
        ],
      ),
    );
  }
}
