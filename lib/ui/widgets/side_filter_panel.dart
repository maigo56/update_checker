import 'package:flutter/material.dart';

import '../../models/extractor.dart';
import '../../models/scrape_rule.dart';
import '../theme.dart';
import 'pattern_dialog.dart';

/// 第二步筛选结果。
class SideFilterResult {
  final DownloadLinkMode mode;
  final int selectedAnchorIndex;
  final Extractor extractor;

  const SideFilterResult({
    required this.mode,
    required this.selectedAnchorIndex,
    required this.extractor,
  });
}

/// 一个 a 标签候选（展示用）。
class AnchorItemView {
  final String absoluteUrl;
  final String text;
  const AnchorItemView({required this.absoluteUrl, required this.text});
}

/// 第二步筛选侧边栏。
///
/// - 下载链接字段：列出初筛范围内的所有 a 标签候选，单选一个；同时提供
///   「使用通用匹配」入口（无 a 标签时自动落入通用匹配）
/// - 应用名 / 版本号 / 更新日期 / SHA256 / 大小：直接走通用匹配
class SideFilterPanel extends StatefulWidget {
  final String fieldLabel;

  /// 初筛标签内全部文本（通用匹配的匹配源）。
  final String sourceText;

  /// 是否为下载链接字段（决定是否展示 a 标签候选）。
  final bool isDownloadLink;

  /// a 标签候选列表（仅下载链接字段有意义）。
  final List<AnchorItemView> anchors;

  /// 已有匹配器（编辑场景），可空。
  final Extractor? initialExtractor;

  /// 已选中的 a 标签索引（编辑场景）。
  final int initialAnchorIndex;

  const SideFilterPanel({
    super.key,
    required this.fieldLabel,
    required this.sourceText,
    required this.isDownloadLink,
    this.anchors = const [],
    this.initialExtractor,
    this.initialAnchorIndex = 0,
  });

  @override
  State<SideFilterPanel> createState() => _SideFilterPanelState();
}

class _SideFilterPanelState extends State<SideFilterPanel> {
  late int _selectedAnchor;
  late Extractor? _extractor;
  late DownloadLinkMode _mode;

  @override
  void initState() {
    super.initState();
    _selectedAnchor = widget.initialAnchorIndex;
    _extractor = widget.initialExtractor?.copy();

    if (!widget.isDownloadLink) {
      _mode = DownloadLinkMode.generic;
    } else {
      if (widget.anchors.isEmpty) {
        _mode = DownloadLinkMode.generic;
      } else if (widget.initialExtractor != null &&
          extractorIsUsable(widget.initialExtractor!)) {
        // 编辑场景已有通用匹配规则：默认仍走 anchor（保守）；
        // 用户可点「使用通用匹配」切换。
        _mode = DownloadLinkMode.anchor;
      } else {
        _mode = DownloadLinkMode.anchor;
      }
    }
  }

  Future<void> _editGenericPattern() async {
    final result = await showDialog<Extractor>(
      context: context,
      builder: (ctx) => PatternDialog(
        sourceText: widget.sourceText,
        fieldLabel: widget.fieldLabel,
        initial: _extractor,
      ),
    );
    if (result == null) return;
    setState(() {
      _extractor = result;
      _mode = DownloadLinkMode.generic;
    });
  }

  void _confirm() {
    if (widget.isDownloadLink && _mode == DownloadLinkMode.anchor) {
      if (widget.anchors.isEmpty) {
        _snack('没有可选的 a 标签，请改用通用匹配');
        return;
      }
      if (_selectedAnchor < 0 || _selectedAnchor >= widget.anchors.length) {
        _snack('请选择一个 a 标签');
        return;
      }
      Navigator.pop(
        context,
        SideFilterResult(
          mode: DownloadLinkMode.anchor,
          selectedAnchorIndex: _selectedAnchor,
          extractor: Extractor(),
        ),
      );
      return;
    }

    final e = _extractor;
    if (e == null || !extractorIsUsable(e)) {
      _snack('请先配置通用匹配规则');
      return;
    }
    final test = e.extract(widget.sourceText);
    if (!test.ok) {
      _snack('通用匹配测试失败：${test.error}');
      return;
    }
    if (test.value.trim().isEmpty) {
      _snack('匹配结果为空，请调整规则');
      return;
    }
    Navigator.pop(
      context,
      SideFilterResult(
        mode: DownloadLinkMode.generic,
        selectedAnchorIndex: 0,
        extractor: e,
      ),
    );
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '第二步筛选：${widget.fieldLabel}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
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
                child: widget.isDownloadLink
                    ? _buildDownloadLinkBody(theme)
                    : _buildGenericOnlyBody(theme),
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
                    onPressed: _confirm,
                    child: const Text('确认'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============ 下载链接字段 ============

  Widget _buildDownloadLinkBody(ThemeData theme) {
    final anchors = widget.anchors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('模式选择'),
        Row(
          children: [
            _modeChip('从 a 标签中选择', DownloadLinkMode.anchor,
                enabled: anchors.isNotEmpty),
            const SizedBox(width: 8),
            _modeChip('使用通用匹配', DownloadLinkMode.generic),
          ],
        ),
        if (anchors.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '初筛范围内没有 a 标签，只能使用通用匹配。',
              style: TextStyle(
                fontSize: 11,
                color: theme.colorScheme.error,
              ),
            ),
          ),
        const SizedBox(height: 14),
        if (_mode == DownloadLinkMode.anchor) ...[
          _sectionTitle('候选 a 标签（共 ${anchors.length} 个）'),
          if (anchors.isEmpty)
            Text(
              '（无）',
              style: TextStyle(
                fontSize: 12,
                color: theme.disabledColor,
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: theme.dividerColor),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < anchors.length; i++)
                    _buildAnchorTile(i, anchors[i], theme),
                ],
              ),
            ),
        ] else ...[
          _sectionTitle('通用匹配规则'),
          _buildGenericSummary(theme),
        ],
      ],
    );
  }

  Widget _buildAnchorTile(int i, AnchorItemView a, ThemeData theme) {
    final selected = _selectedAnchor == i;
    return InkWell(
      onTap: () => setState(() => _selectedAnchor = i),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? theme.colorScheme.primary.withAlpha(20) : null,
          border: Border(
            bottom: BorderSide(
              color: theme.dividerColor,
              width: i == widget.anchors.length - 1 ? 0 : 1,
            ),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              size: 16,
              color: selected
                  ? theme.colorScheme.primary
                  : theme.disabledColor,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    a.text.isEmpty ? '（无文本）' : a.text,
                    style: const TextStyle(fontSize: 12),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  SelectableText(
                    a.absoluteUrl,
                    style: TextStyle(
                      fontSize: 11,
                      color: theme.colorScheme.primary,
                      fontFamily: 'monospace',
                    ),
                    maxLines: 2,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============ 仅通用匹配（应用名/版本/日期/SHA256/大小） ============

  Widget _buildGenericOnlyBody(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('通用匹配规则'),
        _buildGenericSummary(theme),
      ],
    );
  }

  Widget _buildGenericSummary(ThemeData theme) {
    final e = _extractor;
    final configured = e != null && extractorIsUsable(e);
    final preview = configured ? e.extract(widget.sourceText) : null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  configured
                      ? (e!.mode == ExtractMode.regex
                          ? '已配置（正则匹配）'
                          : (e.trimRules.isEmpty
                              ? '已配置（简易匹配，取全部文本）'
                              : '已配置（简易匹配，${e.trimRules.length} 条裁剪规则）'))
                      : '尚未配置（点击右侧「配置」开始）',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _editGenericPattern,
                icon: const Icon(AppIcons.edit, size: 14),
                label: const Text(
                  '配置',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          if (preview != null) ...[
            const SizedBox(height: 8),
            Text(
              '当前匹配结果：',
              style: TextStyle(
                fontSize: 11,
                color: theme.textTheme.bodySmall?.color,
              ),
            ),
            const SizedBox(height: 4),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: preview.ok
                    ? AppTheme.success.withAlpha(18)
                    : AppTheme.error.withAlpha(18),
                borderRadius: BorderRadius.circular(4),
              ),
              child: SelectableText(
                preview.ok ? preview.value : (preview.error ?? '未匹配'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: preview.ok
                      ? AppTheme.success
                      : theme.colorScheme.error,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ============ 通用小组件 ============

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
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

  Widget _modeChip(
    String label,
    DownloadLinkMode value, {
    bool enabled = true,
  }) {
    final selected = _mode == value;
    final theme = Theme.of(context);
    final color = !enabled
        ? theme.disabledColor
        : (selected ? theme.colorScheme.primary : null);
    return InkWell(
      onTap: enabled ? () => setState(() => _mode = value) : null,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected && enabled
              ? theme.colorScheme.primary.withAlpha(30)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected && enabled
                ? theme.colorScheme.primary
                : theme.dividerColor,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected ? Icons.check_circle : Icons.circle_outlined,
              size: 14,
              color: color ?? theme.disabledColor,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: color),
            ),
          ],
        ),
      ),
    );
  }
}
