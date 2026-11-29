import 'package:flutter/material.dart';

import '../theme.dart';

/// 网页右下角的半透明方向键浮层。
///
/// 布局：
/// ```
///     ↑
/// ←  ↓  →
///    √确认
/// ```
/// 顶部「正在定位：xxx」文字可按住拖动，把整个浮层移到别处，避免遮挡目标。
class ElementPickerOverlay extends StatefulWidget {
  final bool visible;
  final String fieldLabel;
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

  /// 用户拖动后的绝对位置；null 表示停在默认的右下角。
  Offset? _pos;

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

  void flashInvalid() {
    _flashCtrl.forward(from: 0).then((_) => _flashCtrl.reverse());
  }

  void _onDragStart(DragStartDetails d) {
    final box = context.findRenderObject() as RenderBox?;
    if (box != null) {
      _pos = box.localToGlobal(Offset.zero);
    }
  }

  void _onDragUpdate(DragUpdateDetails d) {
    setState(() {
      _pos = (_pos ?? Offset.zero) + d.delta;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) return const SizedBox.shrink();

    final child = AnimatedBuilder(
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
              // 拖动区：标题文字
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: _onDragStart,
                onPanUpdate: _onDragUpdate,
                child: MouseRegion(
                  cursor: SystemMouseCursors.move,
                  child: _buildTopLabel(),
                ),
              ),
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
    );

    if (_pos == null) {
      return Positioned(right: 16, bottom: 16, child: child);
    }
    return Positioned(left: _pos!.dx, top: _pos!.dy, child: child);
  }

  Widget _buildTopLabel() {
    final sel = widget.currentSelector;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.drag_indicator,
              size: 12,
              color: Colors.white70,
            ),
            const SizedBox(width: 4),
            Text(
              '正在定位：${widget.fieldLabel}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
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
      message: '确认此元素',
      child: Material(
        color: AppTheme.primary.withAlpha(220),
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: widget.onConfirm,
          child: SizedBox(
            width: 108,
            height: 32,
            child: Center(
              child: Text(
                '√ 确认',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
