import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Windows 内嵌浏览器包装。
///
/// 底层是 `flutter_inappwebview` 的 Windows 实现（依赖系统 WebView2 Runtime，
/// Windows 10 21H1+ / Windows 11 默认已安装）。
///
/// 对外暴露：
/// - [load] 加载新地址
/// - [reload] 刷新当前页
/// - [getHtml] 拿到当前页完整 HTML（供元素拾取 / 规则保存用）
/// - [evalJs] 执行任意 JS 并返回结果
/// - [onCreated] 页面创建时回调，上层可持有 controller
class WindowsWebViewBox extends StatefulWidget {
  final String initialUrl;
  final void Function(InAppWebViewController controller)? onCreated;
  final void Function(String url)? onLoadStop;
  final void Function(int progress)? onProgressChanged;
  final void Function(String message)? onConsoleMessage;

  const WindowsWebViewBox({
    super.key,
    required this.initialUrl,
    this.onCreated,
    this.onLoadStop,
    this.onProgressChanged,
    this.onConsoleMessage,
  });

  @override
  State<WindowsWebViewBox> createState() => WindowsWebViewBoxState();
}

class WindowsWebViewBoxState extends State<WindowsWebViewBox> {
  InAppWebViewController? _controller;
  final ValueNotifier<int> _progress = ValueNotifier<int>(0);

  InAppWebViewController? get controller => _controller;

  /// 加载新地址。
  Future<void> load(String url) async {
    final u = url.trim();
    if (u.isEmpty) return;
    try {
      await _controller?.loadUrl(urlRequest: URLRequest(url: WebUri(u)));
    } catch (_) {}
  }

  /// 刷新当前页。
  Future<void> reload() async {
    try {
      await _controller?.reload();
    } catch (_) {}
  }

  /// 取当前页 HTML。失败返回空串。
  Future<String> getHtml() async {
    try {
      final html = await _controller?.getHtml();
      return html ?? '';
    } catch (_) {
      return '';
    }
  }

  /// 执行任意 JS 并返回结果。失败返回 null。
  Future<dynamic> evalJs(String code) async {
    try {
      return await _controller?.evaluateJavascript(source: code);
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = widget.initialUrl.trim();
    final effectiveUrl = trimmed.isEmpty ? 'about:blank' : trimmed;
    final initialRequest = URLRequest(url: WebUri(effectiveUrl));

    return Stack(
      children: [
        InAppWebView(
          initialUrlRequest: initialRequest,
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            supportZoom: true,
            mediaPlaybackRequiresUserGesture: false,
            userAgent:
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                '(KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36',
            isInspectable: false,
            transparentBackground: false,
          ),
          onWebViewCreated: (ctrl) {
            _controller = ctrl;
            widget.onCreated?.call(ctrl);
          },
          onLoadStop: (ctrl, url) {
            widget.onLoadStop?.call(url?.toString() ?? '');
          },
          onProgressChanged: (ctrl, p) {
            _progress.value = p;
            widget.onProgressChanged?.call(p);
          },
          onConsoleMessage: (ctrl, msg) {
            widget.onConsoleMessage?.call(msg.message);
          },
        ),
        ValueListenableBuilder<int>(
          valueListenable: _progress,
          builder: (ctx, p, _) {
            return Align(
              alignment: Alignment.topCenter,
              child: (p > 0 && p < 100)
                  ? LinearProgressIndicator(
                      value: p / 100,
                      minHeight: 2,
                    )
                  : const SizedBox.shrink(),
            );
          },
        ),
      ],
    );
  }
}
