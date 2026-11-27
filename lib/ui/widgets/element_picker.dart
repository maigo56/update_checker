import 'package:flutter/material.dart';

import '../theme.dart';

/// 网页右下角的半透明方向键浮层。
///
/// 布局：
/// ```
///     ↑
/// ←  ↓  →
///     √
/// ```
/// 通过 [GlobalKey<ElementPickerOverlayState>] 可在父组件调用 [flashInvalid]
/// 让整个浮层短暂红一下，提示用户「此方向没有可移动的目标」。
class ElementPickerOverlay extends StatefulWidget {
  final bool visible;

  /// 当前正在定位的字段名（仅用于展示，例如「正在定位：版本号」）。
  final String fieldLabel;

  /// 当前选中元素的 CSS 选择器（展示用，可空）。
  final String? currentSelector;

  final VoidCallback onParent;
  final VoidCallback onFirstChild;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  const ElementPickerOverlay({
    super.key,
    required this.visible,
    required this.fieldLabel,
    required this.onParent,
    required this.onFirstChild,
    required this.onPrev,
    required this.onNext,
    required this.onConfirm,
    required this.onCancel,
    this.currentSelector,
  });

  @override
  State<ElementPickerOverlay> createState() => ElementPickerOverlayState();
}

class ElementPickerOverlayState extends State<ElementPickerOverlay>
    with SingleTickerProviderStateMixin {
  late AnimationController _flashCtrl;

  @override
  void initState() {
    super.initState();
    _flashCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
  }

  @override
  void dispose() {
    _flashCtrl.dispose();
    super.dispose();
  }

  /// 父组件在「该方向没有可移动目标」时调用，让浮层红一下。
  void flashInvalid() {
    _flashCtrl.forward(from: 0).then((_) => _flashCtrl.reverse());
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) return const SizedBox.shrink();

    return Positioned(
      right: 16,
      bottom: 16,
      child: AnimatedBuilder(
        animation: _flashCtrl,
        builder: (ctx, _) {
          final flashAmount = Curves.easeOut.transform(_flashCtrl.value);
          final borderColor = Color.lerp(
            Colors.white.withAlpha(60),
            AppTheme.error,
            flashAmount,
          )!;

          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black.withAlpha(140),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor, width: 1.5),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildTopLabel(),
                const SizedBox(height: 4),
                _buildArrowButton(
                  icon: AppIcons.arrowUp,
                  tooltip: '选中父级标签（↑ / W）',
                  onTap: widget.onParent,
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildArrowButton(
                      icon: AppIcons.arrowLeft,
                      tooltip: '选中前一个同级（← / A）',
                      onTap: widget.onPrev,
                    ),
                    const SizedBox(width: 4),
                    _buildArrowButton(
                      icon: AppIcons.arrowDown,
                      tooltip: '进入第一个子级（↓ / S）',
                      onTap: widget.onFirstChild,
                    ),
                    const SizedBox(width: 4),
                    _buildArrowButton(
                      icon: AppIcons.arrowRight,
                      tooltip: '选中后一个同级（→ / D）',
                      onTap: widget.onNext,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                _buildConfirmButton(),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildTopLabel() {
    final sel = widget.currentSelector;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          '正在定位：${widget.fieldLabel}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (sel != null && sel.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Text(
              sel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: Colors.white.withAlpha(180),
                fontSize: 10,
                fontFamily: 'monospace',
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildArrowButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withAlpha(38),
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: SizedBox(
            width: 32,
            height: 32,
            child: Icon(icon, color: Colors.white, size: 18),
          ),
        ),
      ),
    );
  }

  Widget _buildConfirmButton() {
    return Tooltip(
      message: '确认此元素（√）',
      child: Material(
        color: AppTheme.primary.withAlpha(220),
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: widget.onConfirm,
          child: SizedBox(
            width: 108,
            height: 32,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: const [
                Icon(AppIcons.check, color: Colors.white, size: 18),
                SizedBox(width: 4),
                Text(
                  '√',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
