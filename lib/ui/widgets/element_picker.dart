import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

/// 网页上的元素拾取浮层。
///
/// 布局：
/// ```
///     ↑
/// ←  ↓  →
///    √确认
/// ```
/// 顶部「正在定位：xxx」可按住拖动整个浮层；坐标使用相对父 Stack 的局部坐标，
/// 不会跳变、不会移出边界。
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
  static const double _panelW = 220;
  static const double _panelH = 220;

  late AnimationController _flashCtrl;

  /// 用户拖动后的位置（相对父 Stack 左上角）。null 表示使用默认右下角。
  Offset? _pos;

  /// 每次 build 时记录当前实际显示位置，供拖动累加使用。
  Offset _currentPos = Offset.zero;

  @override
  void initState() {
    super.initState();
    _flashCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    HardwareKeyboard.instance.addHandler(_handleKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    _flashCtrl.dispose();
    super.dispose();
  }

  /// 浮层可见时拦截方向键 / WASD，触发导航。
  /// 返回 true 表示事件已被消费，不再向下传递。
  bool _handleKey(KeyEvent event) {
    if (!mounted || !widget.visible) return false;
    if (event is! KeyDownEvent) return false;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.keyW) {
      widget.onParent();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.keyS) {
      widget.onFirstChild();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.keyA) {
      widget.onPrev();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.keyD) {
      widget.onNext();
      return true;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      widget.onConfirm();
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      widget.onCancel();
      return true;
    }
    return false;
  }

  void flashInvalid() {
    _flashCtrl.forward(from: 0).then((_) => _flashCtrl.reverse());
  }

  void _onDragUpdate(DragUpdateDetails d) {
    setState(() => _pos = _currentPos + d.delta);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) return const SizedBox.shrink();
    return Positioned.fill(
      child: LayoutBuilder(builder: (ctx, c) {
        final w = c.maxWidth;
        final h = c.maxHeight;
        final pos = _pos ?? Offset(w - _panelW - 16, h - _panelH - 16);
        _currentPos = pos;
        final maxX = (w - _panelW).clamp(0.0, double.infinity);
        final maxY = (h - _panelH).clamp(0.0, double.infinity);
        final clamped = Offset(
          pos.dx.clamp(0.0, maxX),
          pos.dy.clamp(0.0, maxY),
        );
        return Stack(
          children: [
            Positioned(
              left: clamped.dx,
              top: clamped.dy,
              width: _panelW,
              child: _buildPanel(),
            ),
          ],
        );
      }),
    );
  }

  Widget _buildPanel() {
    return AnimatedBuilder(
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
              GestureDetector(
                behavior: HitTestBehavior.opaque,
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
            Expanded(
              child: Text(
                '正在定位：${widget.fieldLabel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        if (sel != null && sel.isNotEmpty)
          Text(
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
          child: const SizedBox(
            width: 108,
            height: 32,
            child: Center(
              child: Text(
                '√ 确认',
                style: TextStyle(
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
