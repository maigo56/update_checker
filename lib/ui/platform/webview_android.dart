import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Android 内嵌浏览器包装。
///
/// 对外 API 与 [WindowsWebViewBox] 完全一致，便于「新增应用」页统一调用：
/// - [load] 加载新地址
/// - [reload] 刷新当前页
/// - [getHtml] 拿到当前页完整 HTML
/// - [evalJs] 执行任意 JS
class AndroidWebViewBox extends StatefulWidget {
  final String initialUrl;
  final void Function(InAppWebViewController controller)? onCreated;
  final void Function(String url)? onLoadStop;
  final void Function(int progress)? onProgressChanged;
  final void Function(String message)? onConsoleMessage;

  const AndroidWebViewBox({
    super.key,
    required this.initialUrl,
    this.onCreated,
    this.onLoadStop,
    this.onProgressChanged,
    this.onConsoleMessage,
  });

  @override
  State<AndroidWebViewBox> createState() => AndroidWebViewBoxState();
}

class AndroidWebViewBoxState extends State<AndroidWebViewBox> {
  InAppWebViewController? _controller;
  final ValueNotifier<int> _progress = ValueNotifier<int>(0);

  InAppWebViewController? get controller => _controller;

  Future<void> load(String url) async {
    final u = url.trim();
    if (u.isEmpty) return;
    try {
      await _controller?.loadUrl(urlRequest: URLRequest(url: WebUri(u)));
    } catch (_) {}
  }

  Future<void> reload() async {
    try {
      await _controller?.reload();
    } catch (_) {}
  }

  Future<String> getHtml() async {
    try {
      final html = await _controller?.getHtml();
      return html ?? '';
    } catch (_) {
      return '';
    }
  }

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
    final initialRequest =
        trimmed.isEmpty ? null : URLRequest(url: WebUri(trimmed));

    return Stack(
      children: [
        InAppWebView(
          initialUrlRequest: initialRequest,
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            supportZoom: true,
            mediaPlaybackRequiresUserGesture: false,
            userAgent:
                'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
                '(KHTML, like Gecko) Chrome/122.0.0.0 Mobile Safari/537.36',
            isInspectable: false,
            transparentBackground: false,
            useHybridComposition: true,
            allowsInlineMediaPlayback: true,
            disableDefaultErrorPage: false,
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
