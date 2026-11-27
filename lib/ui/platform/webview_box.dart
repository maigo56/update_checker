import 'dart:io';

import 'package:flutter/material.dart';

import 'webview_android.dart';
import 'webview_win.dart';

/// 平台无关的内嵌浏览器控制器。
///
/// 上层「新增应用」页只依赖这一个类；内部按平台分派到
/// [WindowsWebViewBoxState] 或 [AndroidWebViewBoxState]。
class WebViewBoxController {
  final _WebViewBoxState? _owner;
  const WebViewBoxController._(this._owner);

  WindowsWebViewBoxState? get _win => _owner?._win;
  AndroidWebViewBoxState? get _android => _owner?._android;

  /// 底层是否已就绪（控制器可用）。
  bool get isReady =>
      _win?.controller != null || _android?.controller != null;

  Future<void> load(String url) async {
    if (_win != null) {
      await _win!.load(url);
      return;
    }
    if (_android != null) {
      await _android!.load(url);
      return;
    }
  }

  Future<void> reload() async {
    if (_win != null) {
      await _win!.reload();
      return;
    }
    if (_android != null) {
      await _android!.reload();
      return;
    }
  }

  Future<String> getHtml() async {
    if (_win != null) return await _win!.getHtml();
    if (_android != null) return await _android!.getHtml();
    return '';
  }

  Future<dynamic> evalJs(String code) async {
    if (_win != null) return await _win!.evalJs(code);
    if (_android != null) return await _android!.evalJs(code);
    return null;
  }
}

/// 平台无关的内嵌浏览器组件。
///
/// 用法：
/// ```dart
/// WebViewBox(
///   initialUrl: 'https://...',
///   onCreated: (ctrl) { _browser = ctrl; },
///   onLoadStop: (url) { ... },
/// )
/// ```
class WebViewBox extends StatefulWidget {
  final String initialUrl;

  /// 浏览器控制器就绪时回调（只需一次）。
  final void Function(WebViewBoxController controller)? onCreated;

  /// 页面加载完成后回调当前 URL。
  final void Function(String url)? onLoadStop;

  /// 加载进度 0~100。
  final void Function(int progress)? onProgressChanged;

  const WebViewBox({
    super.key,
    required this.initialUrl,
    this.onCreated,
    this.onLoadStop,
    this.onProgressChanged,
  });

  @override
  State<WebViewBox> createState() => _WebViewBoxState();
}

class _WebViewBoxState extends State<WebViewBox> {
  final _winKey = GlobalKey<WindowsWebViewBoxState>();
  final _androidKey = GlobalKey<AndroidWebViewBoxState>();
  bool _createdFired = false;

  WindowsWebViewBoxState? get _win => _winKey.currentState;
  AndroidWebViewBoxState? get _android => _androidKey.currentState;

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryFireCreated());

    if (Platform.isWindows) {
      return WindowsWebViewBox(
        key: _winKey,
        initialUrl: widget.initialUrl,
        onLoadStop: widget.onLoadStop,
        onProgressChanged: widget.onProgressChanged,
      );
    }
    if (Platform.isAndroid) {
      return AndroidWebViewBox(
        key: _androidKey,
        initialUrl: widget.initialUrl,
        onLoadStop: widget.onLoadStop,
        onProgressChanged: widget.onProgressChanged,
      );
    }
    return Center(
      child: Text(
        '当前平台不支持内嵌浏览器',
        style: TextStyle(color: Theme.of(context).disabledColor),
      ),
    );
  }

  /// 在底层控制器就绪后触发一次 [WebViewBox.onCreated]。
  void _tryFireCreated() {
    if (_createdFired || !mounted) return;
    final ready =
        _win?.controller != null || _android?.controller != null;
    if (!ready) {
      // 还没好，下一帧继续检查。
      WidgetsBinding.instance.addPostFrameCallback((_) => _tryFireCreated());
      return;
    }
    _createdFired = true;
    widget.onCreated?.call(WebViewBoxController._(this));
  }
}
