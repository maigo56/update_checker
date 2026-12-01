import 'dart:async';
import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// 使用 [HeadlessInAppWebView] 在后台加载页面并返回最终 HTML。
///
/// 相比 http 抓取，它能拿到 JS 执行后、动态插入的内容
/// （例如 GitHub Releases 的资产列表）。
///
/// 调用方应在每次抓取后确保资源被释放——本类内部会在成功/失败/超时
/// 三种路径上统一 dispose。
class WebViewFetcher {
  /// 抓取 [url] 的最终 HTML。
  ///
  /// [proxyUrl] 支持 `http://host:port`（SOCKS5 暂未透传，
  /// 若传入非 http/https 代理则忽略并使用直连）。
  /// [timeout] 为整次抓取的上限，超时抛 [TimeoutException]。
  /// [waitAfterLoad] 是在 `onLoadStop` 之后额外等待的时长，
  /// 用于让 SPA 页面完成异步数据填充（GitHub Releases 建议 800~1500ms）。
  static Future<String> fetchHtml({
    required String url,
    String? proxyUrl,
    Duration timeout = const Duration(seconds: 30),
    Duration waitAfterLoad = const Duration(milliseconds: 800),
  }) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('URL 不能为空');
    }

    final completer = Completer<String>();
    HeadlessInAppWebView? headless;
    Timer? timeoutTimer;

    Future<void> safeDispose() async {
      timeoutTimer?.cancel();
      try {
        await headless?.dispose();
      } catch (_) {}
      headless = null;
    }

    timeoutTimer = Timer(timeout, () async {
      if (completer.isCompleted) return;
      await safeDispose();
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('后台加载页面超时（${timeout.inSeconds} 秒）'),
        );
      }
    });

    headless = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(trimmed)),
      initialSize: const Size(1280, 800),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        isInspectable: false,
        userAgent:
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36',
        transparentBackground: false,
      ),
      onWebViewCreated: (controller) async {
        final proxy = _extractHttpProxy(proxyUrl);
        if (proxy != null) {
          try {
            await controller.setProxy(
              settings: ProxySettings(
                proxyRules: 'PROXY ${proxy.host}:${proxy.port}',
              ),
            );
          } catch (_) {
            // 设置代理失败不阻断，退化为直连。
          }
        }
      },
      onLoadStop: (controller, loadedUrl) async {
        if (completer.isCompleted) return;
        try {
          if (waitAfterLoad.inMilliseconds > 0) {
            await Future.delayed(waitAfterLoad);
          }
          final html = await controller.evaluateJavascript(
            source: 'document.documentElement.outerHTML;',
          );
          final text = (html is String) ? html : '';
          if (text.isEmpty) {
            await safeDispose();
            if (!completer.isCompleted) {
              completer.completeError(
                Exception('页面已加载但 HTML 为空：${loadedUrl ?? trimmed}'),
              );
            }
            return;
          }
          await safeDispose();
          if (!completer.isCompleted) {
            completer.complete(text);
          }
        } catch (e) {
          await safeDispose();
          if (!completer.isCompleted) {
            completer.completeError(Exception('获取页面 HTML 失败：$e'));
          }
        }
      },
      onReceivedError: (controller, request, error) async {
        if (completer.isCompleted) return;
        // 只处理主文档加载错误，子资源失败忽略。
        if (!request.isForMainFrame!) return;
        await safeDispose();
        if (!completer.isCompleted) {
          completer.completeError(
            Exception('页面加载失败：${error.description}'),
          );
        }
      },
    );

    try {
      await headless.run();
    } catch (e) {
      await safeDispose();
      if (!completer.isCompleted) {
        completer.completeError(Exception('启动后台 WebView 失败：$e'));
      }
    }

    return completer.future;
  }

  static _HttpProxy? _extractHttpProxy(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final uri = Uri.parse(raw.trim());
      if (uri.scheme != 'http' && uri.scheme != 'https') return null;
      if (uri.host.isEmpty || !uri.hasPort) return null;
      return _HttpProxy(uri.host, uri.port);
    } catch (_) {
      return null;
    }
  }
}

class _HttpProxy {
  final String host;
  final int port;
  const _HttpProxy(this.host, this.port);
}
