import 'dart:async';
import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../models/scrape_rule.dart';
import '../models/settings.dart';
import '../utils/hashing.dart';
import 'logger.dart';
import 'proxy_service.dart';
import 'webview_fetcher.dart';

/// 下载链接候选（anchor 模式下）。
class AnchorCandidate {
  final String absoluteUrl;
  final String rawHref;
  final String text;

  const AnchorCandidate({
    required this.absoluteUrl,
    required this.rawHref,
    required this.text,
  });
}

/// 一次抓取的结果。
class ScrapeResult {
  final bool success;
  final String? appName;
  final String? version;
  final String? updateDate;
  final String? downloadUrl;
  final String? sha256;
  final int? fileSize;
  final List<AnchorCandidate> anchors;
  final List<String> errors;
  final List<String> warnings;

  const ScrapeResult({
    required this.success,
    this.appName,
    this.version,
    this.updateDate,
    this.downloadUrl,
    this.sha256,
    this.fileSize,
    this.anchors = const [],
    this.errors = const [],
    this.warnings = const [],
  });
}

/// 抓取服务：按规则从网页提取字段。
class ScraperService {
  static const String _defaultUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/122.0.0.0 Safari/537.36';

  /// 抓取并应用规则（优先使用内嵌浏览器获取实时 DOM）。
  ///
  /// 分发策略：
  /// - `settings.useBrowserFetch == true` → 先用 [WebViewFetcher.fetchHtml]
  ///   拿实时 HTML，再用 [parseFromHtml] 解析；浏览器抓取失败时降级 HTTP。
  /// - `settings.useBrowserFetch == false` → 直接走 [scrape]（http 直抓）。
  ///
  /// 动态页面（GitHub Releases 资产列表等）建议保持开关开启；
  /// 静态页面或对速度有要求时可关闭。
  static Future<ScrapeResult> scrapeWithBestStrategy({
    required ScrapeRule rule,
    required AppSettings settings,
    required bool useGlobalProxy,
    required String ownProxyUrl,
    int? timeoutSeconds,
    String? appId,
  }) async {
    if (rule.pageUrl.trim().isEmpty) {
      return ScrapeResult(
        success: false,
        errors: ['规则未设置抓取页面 URL'],
      );
    }

    final hasEvents = rule.triggerEvents.isNotEmpty;

    // 配置了触发事件时，只能用浏览器加载页面才能执行事件；
    // 即使全局关了浏览器抓取也必须走浏览器，否则事件不生效。
    if (!settings.useBrowserFetch && !hasEvents) {
      return scrape(
        rule: rule,
        settings: settings,
        useGlobalProxy: useGlobalProxy,
        ownProxyUrl: ownProxyUrl,
        timeoutSeconds: timeoutSeconds,
        appId: appId,
      );
    }

    final proxyCfg = ProxyService.resolve(
      settings: settings,
      useGlobalProxy: useGlobalProxy,
      ownProxyUrl: ownProxyUrl,
    );
    final proxyUrl = proxyCfg.configured ? proxyCfg.fullUrl : null;

    final requestedSeconds = timeoutSeconds ?? settings.requestTimeoutSeconds;
    final effectiveTimeout = requestedSeconds < 10
        ? const Duration(seconds: 10)
        : Duration(seconds: requestedSeconds);

    final waitMs = rule.waitAfterLoadMs > 0 ? rule.waitAfterLoadMs : 800;

    try {
      final html = await WebViewFetcher.fetchHtml(
        url: rule.pageUrl,
        proxyUrl: proxyUrl,
        timeout: effectiveTimeout,
        waitAfterLoad: Duration(milliseconds: waitMs),
        triggerEvents: rule.triggerEvents,
      );
      final result = parseFromHtml(html, rule);
      if (result.success) return result;

      if (hasEvents) {
        // 配置了事件，HTTP 路径无法执行事件，不能兜底。
        return result;
      }

      AppLogger.instance.warning(
        '浏览器抓取未拿到完整结果，尝试 HTTP 兜底：${result.errors.join('；')}',
        appId: appId,
      );
      final fallback = await scrape(
        rule: rule,
        settings: settings,
        useGlobalProxy: useGlobalProxy,
        ownProxyUrl: ownProxyUrl,
        timeoutSeconds: timeoutSeconds,
        appId: appId,
      );
      return fallback.success ? fallback : result;
    } catch (e) {
      if (hasEvents) {
        // 配置了事件，HTTP 无法执行事件，直接报错而不是兜底。
        return ScrapeResult(
          success: false,
          errors: ['浏览器抓取失败（配置了触发事件，无法用 HTTP 兜底）：$e'],
        );
      }
      AppLogger.instance.warning(
        '浏览器抓取失败，降级 HTTP：$e',
        appId: appId,
      );
      return scrape(
        rule: rule,
        settings: settings,
        useGlobalProxy: useGlobalProxy,
        ownProxyUrl: ownProxyUrl,
        timeoutSeconds: timeoutSeconds,
        appId: appId,
      );
    }
  }

  /// 抓取并应用规则。
  static Future<ScrapeResult> scrape({
    required ScrapeRule rule,
    required AppSettings settings,
    required bool useGlobalProxy,
    required String ownProxyUrl,
    int? timeoutSeconds,
    String? appId,
  }) async {
    final errors = <String>[];
    final warnings = <String>[];

    if (rule.pageUrl.trim().isEmpty) {
      errors.add('规则未设置抓取页面 URL');
      return ScrapeResult(success: false, errors: errors);
    }

    final uri = Uri.tryParse(rule.pageUrl);
    if (uri == null || !uri.hasScheme) {
      errors.add('抓取 URL 格式错误：${rule.pageUrl}');
      return ScrapeResult(success: false, errors: errors);
    }

    final timeout = Duration(
      seconds: timeoutSeconds ?? settings.requestTimeoutSeconds,
    );

    http.Client? client;
    try {
      final proxyCfg = ProxyService.resolve(
        settings: settings,
        useGlobalProxy: useGlobalProxy,
        ownProxyUrl: ownProxyUrl,
      );
      client = ProxyService.buildClient(
        proxyCfg,
        timeoutSeconds: timeout.inSeconds,
      );

      final resp = await client.get(
        uri,
        headers: const {
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,'
              'image/webp,image/apng,*/*;q=0.8,application/signed-exchange;v=b3;q=0.7',
          'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8,ja;q=0.7',
          'Accept-Encoding': 'gzip, deflate, br',
          'User-Agent': _defaultUserAgent,
          'Sec-Ch-Ua':
              '"Chromium";v="122", "Not(A:Brand";v="24", "Google Chrome";v="122"',
          'Sec-Ch-Ua-Mobile': '?0',
          'Sec-Ch-Ua-Platform': '"Windows"',
          'Sec-Fetch-Dest': 'document',
          'Sec-Fetch-Mode': 'navigate',
          'Sec-Fetch-Site': 'none',
          'Sec-Fetch-User': '?1',
          'Upgrade-Insecure-Requests': '1',
        },
      ).timeout(timeout);

      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        errors.add('HTTP ${resp.statusCode}：${uri.toString()}');
        return ScrapeResult(
          success: false,
          errors: errors,
          warnings: warnings,
        );
      }

      final htmlText = _decodeBody(resp);
      return parseFromHtml(htmlText, rule);
    } on ProxyUnavailableException catch (e) {
      errors.add(e.message);
      return ScrapeResult(success: false, errors: errors);
    } on TimeoutException {
      errors.add('请求超时（${timeout.inSeconds} 秒）');
      return ScrapeResult(success: false, errors: errors);
    } catch (e) {
      errors.add('抓取失败：$e');
      return ScrapeResult(success: false, errors: errors);
    } finally {
      client?.close();
    }
  }

  /// 纯 HTML 解析：输入已获取到的页面 HTML 字符串，套用规则提取字段。
  ///
  /// 供 HTTP 抓取（[scrape]）和 WebView 实时抓取复用。不负责获取 HTML。
  static ScrapeResult parseFromHtml(String htmlText, ScrapeRule rule) {
    final errors = <String>[];
    final warnings = <String>[];

    dom.Document doc;
    try {
      doc = html_parser.parse(htmlText);
    } catch (e) {
      errors.add('HTML 解析失败：$e');
      return ScrapeResult(success: false, errors: errors);
    }

    final appName = _applyField(rule.appName, doc, errors, '应用名');
    final version = _applyField(rule.version, doc, errors, '版本号');
    final updateDate =
        _applyField(rule.updateDate, doc, errors, '更新日期');
    final sha256 = _applyField(rule.sha256, doc, errors, 'SHA256');
    final fileSizeRaw = _applyField(rule.fileSize, doc, errors, '文件大小');
    final fileSize = fileSizeRaw == null
        ? null
        : HashingUtil.parseSizeText(fileSizeRaw);

    String? downloadUrl;
    final anchors = <AnchorCandidate>[];
    final dl = rule.downloadLink;
    if (dl.mode == DownloadLinkMode.anchor) {
      final candidates = _collectAnchors(doc, dl.base, rule.pageUrl);
      anchors.addAll(candidates);
      if (candidates.isEmpty) {
        warnings.add('下载链接：定位范围内未找到 a 标签，可改用通用匹配模式');
      } else if (dl.selectedAnchorIndex < 0 ||
          dl.selectedAnchorIndex >= candidates.length) {
        warnings.add(
          '下载链接：期望第 ${dl.selectedAnchorIndex + 1} 个 a 标签，'
          '但只找到 ${candidates.length} 个',
        );
      } else {
        downloadUrl = candidates[dl.selectedAnchorIndex].absoluteUrl;
      }
    } else {
      final generic = _applyGenericDownload(doc, dl.base, errors);
      if (generic != null) {
        downloadUrl = _resolveUrl(rule.pageUrl, generic);
      }
    }

    final success = version != null &&
        version.isNotEmpty &&
        downloadUrl != null &&
        downloadUrl.isNotEmpty;
    if (!success) {
      if (version == null || version.isEmpty) {
        errors.add('未提取到版本号');
      }
      if (downloadUrl == null || downloadUrl.isEmpty) {
        errors.add('未提取到下载链接');
      }
    }

    return ScrapeResult(
      success: success,
      appName: appName,
      version: version,
      updateDate: updateDate,
      downloadUrl: downloadUrl,
      sha256: sha256,
      fileSize: fileSize,
      anchors: anchors,
      errors: errors,
      warnings: warnings,
    );
  }

  // ============ 内部工具 ============

  static String _decodeBody(http.Response resp) {
    final ct = resp.headers['content-type'] ?? '';
    final m = RegExp(
      r'charset=([^;\s]+)',
      caseSensitive: false,
    ).firstMatch(ct);
    final charset = (m?.group(1) ?? '').toLowerCase();
    final bytes = resp.bodyBytes;
    if (charset.contains('utf-8') || charset.contains('utf8')) {
      try {
        return utf8.decode(bytes);
      } catch (_) {}
    }
    try {
      return utf8.decode(bytes);
    } catch (_) {}
    // 兜底：latin-1（保持字节完整，后续可按需再处理）。
    return latin1.decode(bytes);
  }

  static String _normalizeText(String s) =>
      s.replaceAll(RegExp(r'\s+'), ' ').trim();

  static String? _applyField(
    FieldLocator loc,
    dom.Document doc,
    List<String> errors,
    String fieldName,
  ) {
    if (!loc.configured) return null;
    try {
      final elements = doc.querySelectorAll(loc.cssSelector);
      if (elements.isEmpty) {
        errors.add('$fieldName：选择器未匹配到任何元素');
        return null;
      }
      if (loc.nth < 0 || loc.nth >= elements.length) {
        errors.add(
          '$fieldName：选择器匹配到 ${elements.length} 个，'
          '但期望第 ${loc.nth + 1} 个',
        );
        return null;
      }
      final el = elements[loc.nth];
      final raw = _normalizeText(el.text);
      final res = loc.extractor.extract(raw);
      if (!res.ok) {
        errors.add('$fieldName 匹配失败：${res.error}');
        return null;
      }
      return res.value;
    } catch (e) {
      errors.add('$fieldName 处理异常：$e');
      return null;
    }
  }

  static List<AnchorCandidate> _collectAnchors(
    dom.Document doc,
    FieldLocator base,
    String pageUrl,
  ) {
    final out = <AnchorCandidate>[];
    Iterable<dom.Element> scope;
    if (base.configured) {
      final list = doc.querySelectorAll(base.cssSelector);
      if (list.isEmpty) return out;
      if (base.nth < 0 || base.nth >= list.length) return out;
      final root = list[base.nth];
      scope = [
        if (root.localName == 'a') root,
        ...root.querySelectorAll('a'),
      ];
    } else {
      scope = doc.querySelectorAll('a');
    }
    final seen = <String>{};
    for (final a in scope) {
      final href = (a.attributes['href'] ?? '').trim();
      if (href.isEmpty) continue;
      final lower = href.toLowerCase();
      if (lower.startsWith('#') ||
          lower.startsWith('javascript:') ||
          lower.startsWith('mailto:') ||
          lower.startsWith('tel:')) {
        continue;
      }
      final absolute = _resolveUrl(pageUrl, href);
      if (seen.contains(absolute)) continue;
      seen.add(absolute);
      out.add(
        AnchorCandidate(
          absoluteUrl: absolute,
          rawHref: href,
          text: _normalizeText(a.text),
        ),
      );
    }
    return out;
  }

  static String? _applyGenericDownload(
    dom.Document doc,
    FieldLocator base,
    List<String> errors,
  ) {
    String raw;
    if (base.configured) {
      final list = doc.querySelectorAll(base.cssSelector);
      if (list.isEmpty) {
        errors.add('下载链接：选择器未匹配到任何元素');
        return null;
      }
      if (base.nth < 0 || base.nth >= list.length) {
        errors.add(
          '下载链接：选择器匹配到 ${list.length} 个，'
          '但期望第 ${base.nth + 1} 个',
        );
        return null;
      }
      raw = _normalizeText(list[base.nth].text);
    } else {
      raw = _normalizeText(doc.body?.text ?? '');
    }
    final res = base.extractor.extract(raw);
    if (!res.ok) {
      errors.add('下载链接匹配失败：${res.error}');
      return null;
    }
    return res.value;
  }

  static String _resolveUrl(String base, String relative) {
    final r = relative.trim();
    if (r.isEmpty) return '';
    final lower = r.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('ftp://')) {
      return r;
    }
    try {
      return Uri.parse(base).resolve(r).toString();
    } catch (_) {
      return r;
    }
  }
}
