import 'package:flutter/material.dart';

import '../../models/scrape_rule.dart';
import '../theme.dart';

/// 事件编辑弹窗。
///
/// 编辑单个 [TriggerEvent] 的类型、目标序号、执行后等待时长；
/// custom 类型时额外填写 JS 片段。
///
/// 返回编辑后的 [TriggerEvent]；取消返回 null。
class TriggerEventEditor extends StatefulWidget {
  /// 已有的选择器（由拾取器确定，本弹窗不可改）。
  final String selector;

  /// 选择器在页面上匹配到的元素数量（用于提示 nth 的合法范围）。
  final int matchedCount;

  /// 待编辑的事件；null 表示新建。
  final TriggerEvent? initial;

  const TriggerEventEditor({
    super.key,
    required this.selector,
    required this.matchedCount,
    this.initial,
  });

  @override
  State<TriggerEventEditor> createState() => _TriggerEventEditorState();
}

class _TriggerEventEditorState extends State<TriggerEventEditor> {
  late TriggerEventType _type;
  late int _nth;
  late int _waitAfterMs;
  late TextEditingController _customCtrl;

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    _type = init?.type ?? TriggerEventType.click;
    _nth = init?.nth ?? 0;
    _waitAfterMs = init?.waitAfterMs ?? 300;
    _customCtrl = TextEditingController(text: init?.customJs ?? '');
  }

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_type == TriggerEventType.custom && _customCtrl.text.trim().isEmpty) {
      _snack('自定义 JS 不能为空');
      return;
    }
    if (_type != TriggerEventType.custom) {
      if (widget.matchedCount > 0 &&
          (_nth < 0 || _nth >= widget.matchedCount)) {
        _snack('序号超出范围（1~${widget.matchedCount}）');
        return;
      }
    }
    final event = TriggerEvent(
      selector: widget.selector,
      nth: _nth,
      type: _type,
      customJs: _type == TriggerEventType.custom
          ? _customCtrl.text.trim()
          : '',
      waitAfterMs: _waitAfterMs,
    );
    Navigator.pop(context, event);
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
    return AlertDialog(
      title: Text(widget.initial == null ? '添加触发事件' : '编辑触发事件'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle('目标元素'),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: SelectableText(
                  widget.selector.isEmpty ? '（空）' : widget.selector,
                  style: const TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              if (widget.matchedCount > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '页面上共匹配 ${widget.matchedCount} 个元素',
                    style: TextStyle(
                      fontSize: 11,
                      color: theme.disabledColor,
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              _sectionTitle('事件类型'),
              _buildTypeChip('点击', TriggerEventType.click),
              const SizedBox(height: 4),
              _buildTypeChip('鼠标悬停', TriggerEventType.mouseover),
              const SizedBox(height: 4),
              _buildTypeChip('聚焦', TriggerEventType.focus),
              const SizedBox(height: 4),
              _buildTypeChip('自定义 JS', TriggerEventType.custom),
              const SizedBox(height: 14),
              if (_type == TriggerEventType.custom) ...[
                _sectionTitle('自定义 JS 片段'),
                TextField(
                  controller: _customCtrl,
                  minLines: 3,
                  maxLines: 6,
                  style: const TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                  ),
                  decoration: const InputDecoration(
                    hintText: '例如：document.querySelector(\'.more\').click()',
                    helperText: '整段 JS 会被包在 new Function(...)() 里执行，'
                        '可直接 return 一个值（会被记录到日志）。',
                    helperMaxLines: 2,
                  ),
                ),
              ] else ...[
                _sectionTitle('匹配序号'),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: TextEditingController(
                          text: '${_nth + 1}',
                        ),
                        keyboardType: TextInputType.number,
                        style: const TextStyle(fontSize: 13),
                        decoration: InputDecoration(
                          labelText: '第几个（从 1 开始）',
                          hintText:
                              widget.matchedCount > 0
                                  ? '1~${widget.matchedCount}'
                                  : '1',
                        ),
                        onChanged: (v) {
                          final n = int.tryParse(v.trim());
                          if (n != null) setState(() => _nth = n - 1);
                        },
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              _sectionTitle('执行后等待'),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: TextEditingController(
                        text: '$_waitAfterMs',
                      ),
                      keyboardType: TextInputType.number,
                      style: const TextStyle(fontSize: 13),
                      decoration: const InputDecoration(
                        labelText: '毫秒',
                        hintText: '300',
                        helperText: '执行事件后等待多少毫秒再继续下一个事件或抓取',
                      ),
                      onChanged: (v) {
                        final n = int.tryParse(v.trim());
                        if (n != null && n >= 0) {
                          setState(() => _waitAfterMs = n);
                        }
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _confirm,
          child: const Text('确认'),
        ),
      ],
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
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

  Widget _buildTypeChip(String label, TriggerEventType value) {
    final selected = _type == value;
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => setState(() => _type = value),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primary.withAlpha(24)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected
                ? theme.colorScheme.primary
                : theme.dividerColor,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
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
}
