import 'dart:async';
import 'dart:ui';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../models/scrape_rule.dart';
import '../utils/picker_js.dart';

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
  /// [proxyUrl] 在当前实现中仅作占位：Windows 上 WebView 代理是系统级，
  /// 插件不支持单独设置；Android 上如需代理可后续用 ProxyController 补上。
  /// [timeout] 为整次抓取的上限，超时抛 [TimeoutException]。
  /// [waitAfterLoad] 是在 `onLoadStop` 之后额外等待的时长，
  /// 用于让 SPA 页面完成异步数据填充（GitHub Releases 建议 800~1500ms）。
  /// [triggerEvents] 是页面加载后、取 HTML 之前依次执行的事件序列
  /// （例如点开「显示更多」按钮）；为空表示不执行任何事件。
  static Future<String> fetchHtml({
    required String url,
    String? proxyUrl,
    Duration timeout = const Duration(seconds: 30),
    Duration waitAfterLoad = const Duration(milliseconds: 800),
    List<TriggerEvent> triggerEvents = const [],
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
      onLoadStop: (controller, loadedUrl) async {
        if (completer.isCompleted) return;
        try {
          if (waitAfterLoad.inMilliseconds > 0) {
            await Future.delayed(waitAfterLoad);
          }
          if (triggerEvents.isNotEmpty) {
            await controller.evaluateJavascript(source: PickerJs.install);
            for (final ev in triggerEvents) {
              if (ev.selector.trim().isEmpty &&
                  ev.type != TriggerEventType.custom) {
                continue;
              }
              await controller.evaluateJavascript(
                source: PickerJs.buildTriggerEventScript(
                  selector: ev.selector,
                  nth: ev.nth,
                  type: triggerEventTypeToString(ev.type),
                  customJs: ev.customJs,
                ),
              );
              if (ev.waitAfterMs > 0) {
                await Future.delayed(Duration(milliseconds: ev.waitAfterMs));
              }
            }
            // 事件执行完后再等一小段，让 DOM 稳定。
            await Future.delayed(const Duration(milliseconds: 200));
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
        if (request.isForMainFrame != true) return;
        await safeDispose();
        if (!completer.isCompleted) {
          completer.completeError(
            Exception('页面加载失败：${error.description}'),
          );
        }
      },
    );

    try {
      await headless!.run();
    } catch (e) {
      await safeDispose();
      if (!completer.isCompleted) {
        completer.completeError(Exception('启动后台 WebView 失败：$e'));
      }
    }

    return completer.future;
  }
}
