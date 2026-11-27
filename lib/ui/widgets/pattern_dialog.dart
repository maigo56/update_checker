import 'package:flutter/material.dart';

import '../../models/extractor.dart';
import '../theme.dart';

/// 通用匹配弹窗。
///
/// 展示标签内全部文本（作为匹配源），让用户选择简易/正则匹配并实时预览结果。
/// 返回修改后的 [Extractor]；取消返回 null。
class PatternDialog extends StatefulWidget {
  /// 标签内所有文本内容（匹配源）。
  final String sourceText;

  /// 字段名（用于标题，如「版本号」）。
  final String fieldLabel;

  /// 初始匹配器（可选）。
  final Extractor? initial;

  const PatternDialog({
    super.key,
    required this.sourceText,
    required this.fieldLabel,
    this.initial,
  });

  @override
  State<PatternDialog> createState() => _PatternDialogState();
}

class _PatternDialogState extends State<PatternDialog> {
  late Extractor _draft;
  late TextEditingController _regexCtrl;

  // 每条裁剪规则的输入文本控制器，与 _draft.trimRules 一一对应。
  final List<TextEditingController> _trimCtrls = [];

  @override
  void initState() {
    super.initState();
    _draft = widget.initial?.copy() ?? Extractor();
    _regexCtrl = TextEditingController(text: _draft.regexPattern);
    for (final r in _draft.trimRules) {
      _trimCtrls.add(TextEditingController(text: r.pattern));
    }
  }

  @override
  void dispose() {
    _regexCtrl.dispose();
    for (final c in _trimCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  void _addTrimRule() {
    setState(() {
      _draft.trimRules.add(TrimRule());
      _trimCtrls.add(TextEditingController());
    });
  }

  Future<void> _removeTrimRule(int index) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除裁剪规则'),
        content: Text('确认删除第 ${index + 1} 条裁剪规则？'),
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
    setState(() {
      _draft.trimRules.removeAt(index);
      _trimCtrls.removeAt(index).dispose();
    });
  }

  /// 当前模式下的完整提取器（含从输入框同步来的裁剪规则文本）。
  Extractor _buildExtractor() {
    final e = Extractor(
      mode: _draft.mode,
      regexPattern: _regexCtrl.text,
      trimRules: [],
    );
    for (var i = 0; i < _draft.trimRules.length; i++) {
      final rule = _draft.trimRules[i].copy();
      rule.pattern = _trimCtrls[i].text;
      e.trimRules.add(rule);
    }
    return e;
  }

  void _confirm() {
    final e = _buildExtractor();
    if (e.mode == ExtractMode.regex) {
      if (e.regexPattern.trim().isEmpty) {
        _snack('请先填写正则表达式');
        return;
      }
    } else {
      if (e.trimRules.isEmpty) {
        _snack('请至少添加一条裁剪规则');
        return;
      }
      for (var i = 0; i < e.trimRules.length; i++) {
        if (e.trimRules[i].pattern.trim().isEmpty) {
          _snack('第 ${i + 1} 条裁剪规则的匹配文本不能为空');
          return;
        }
      }
    }
    final preview = e.extract(widget.sourceText);
    if (!preview.ok) {
      _snack('匹配测试失败：${preview.error}');
      return;
    }
    if (preview.value.trim().isEmpty) {
      _snack('匹配结果为空，请调整规则');
      return;
    }
    Navigator.pop(context, e);
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 760),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '通用匹配：${widget.fieldLabel}',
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionTitle('标签内文本内容'),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceVariant,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: SelectableText(
                        widget.sourceText.isEmpty
                            ? '（标签内没有文本内容）'
                            : widget.sourceText,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _sectionTitle('匹配模式'),
                    Row(
                      children: [
                        _modeChip('简易匹配', ExtractMode.simple),
                        const SizedBox(width: 8),
                        _modeChip('正则匹配', ExtractMode.regex),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (_draft.mode == ExtractMode.simple)
                      _buildSimpleSection()
                    else
                      _buildRegexSection(),
                    const SizedBox(height: 14),
                    _sectionTitle('模拟匹配结果'),
                    _buildPreview(),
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

  Widget _modeChip(String label, ExtractMode value) {
    final selected = _draft.mode == value;
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => setState(() => _draft.mode = value),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primary.withAlpha(30)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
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
              color: selected
                  ? theme.colorScheme.primary
                  : theme.disabledColor,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: selected
                    ? theme.colorScheme.primary
                    : theme.textTheme.bodyMedium?.color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============ 简易匹配区 ============

  Widget _buildSimpleSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _sectionTitle('裁剪规则（按顺序依次执行）'),
            const Spacer(),
            OutlinedButton.icon(
              onPressed: _addTrimRule,
              icon: const Icon(AppIcons.add, size: 16),
              label: const Text('添加规则', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        if (_draft.trimRules.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              '暂无规则，点击「添加规则」开始',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).disabledColor,
              ),
            ),
          )
        else
          for (var i = 0; i < _draft.trimRules.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _buildTrimRuleRow(i),
            ),
      ],
    );
  }

  Widget _buildTrimRuleRow(int index) {
    final rule = _draft.trimRules[index];
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '规则 ${index + 1}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: '删除此规则',
                iconSize: 18,
                onPressed: () => _removeTrimRule(index),
                icon: const Icon(AppIcons.delete),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              _toggleChip(
                label: rule.direction == MatchDirection.leftToRight
                    ? '从左到右'
                    : '从右到左',
                onTap: () {
                  setState(() {
                    rule.direction =
                        rule.direction == MatchDirection.leftToRight
                            ? MatchDirection.rightToLeft
                            : MatchDirection.leftToRight;
                  });
                },
              ),
              const Text('匹配', style: TextStyle(fontSize: 12)),
              SizedBox(
                width: 220,
                child: TextField(
                  controller: _trimCtrls[index],
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    hintText: '输入文本',
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  ),
                ),
              ),
              const Text('，保留', style: TextStyle(fontSize: 12)),
              _toggleChip(
                label: rule.containsMatch ? '含匹配区内' : '不含匹配区',
                onTap: () =>
                    setState(() => rule.containsMatch = !rule.containsMatch),
              ),
              _toggleChip(
                label: rule.keepSide == KeepSide.left ? '左侧' : '右侧',
                onTap: () => setState(() {
                  rule.keepSide = rule.keepSide == KeepSide.left
                      ? KeepSide.right
                      : KeepSide.left;
                }),
              ),
              const Text('内容', style: TextStyle(fontSize: 12)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _toggleChip({required String label, required VoidCallback onTap}) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: theme.colorScheme.primary.withAlpha(20),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: theme.colorScheme.primary.withAlpha(120)),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }

  // ============ 正则区 ============

  Widget _buildRegexSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('正则表达式'),
        TextField(
          controller: _regexCtrl,
          style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText: '例如：版本[:：]\\s*([0-9.]+)',
            helperText: '优先取第一个捕获组；没有分组则取整个匹配。忽略大小写、多行模式。',
            helperMaxLines: 2,
          ),
        ),
      ],
    );
  }

  // ============ 预览 ============

  Widget _buildPreview() {
    final extractor = _buildExtractor();
    final result = extractor.extract(widget.sourceText);
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: result.ok
            ? AppTheme.success.withAlpha(18)
            : AppTheme.error.withAlpha(18),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: result.ok
              ? AppTheme.success.withAlpha(80)
              : AppTheme.error.withAlpha(80),
        ),
      ),
      child: result.ok
          ? SelectableText(
              result.value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppTheme.success,
              ),
            )
          : Text(
              result.error ?? '未匹配',
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.error,
              ),
            ),
    );
  }
}
