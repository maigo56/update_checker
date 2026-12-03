import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:socks5_proxy/socks_client.dart';

import '../models/settings.dart';
import 'logger.dart';

/// 代理配置不可用时的异常，调用方应将其转为用户可见的日志。
class ProxyUnavailableException implements Exception {
  final String message;
  ProxyUnavailableException(this.message);

  @override
  String toString() => message;
}

/// 代理服务：把 ProxyConfig 转成可用的 http.Client。
///
/// 支持：
/// - 直连（type == none 或未配置）
/// - HTTP 代理
/// - HTTPS 代理（走 CONNECT 隧道）
///
/// 暂不支持：
/// - SOCKS5：会在 Phase 3 补实现；当前直接抛出 ProxyUnavailableException。
class ProxyService {
  /// 根据 [cfg] 构造 http.Client。
  ///
  /// [timeoutSeconds] 同时用于连接的建立超时与整体读超时。
  static http.Client buildClient(
    ProxyConfig cfg, {
    int timeoutSeconds = 15,
  }) {
    if (!cfg.configured) {
      final io = HttpClient()
        ..connectionTimeout = Duration(seconds: timeoutSeconds)
        ..findProxy = ((_) => 'DIRECT');
      return IOClient(io);
    }

    switch (cfg.type) {
      case ProxyType.none:
        final io = HttpClient()
          ..connectionTimeout = Duration(seconds: timeoutSeconds)
          ..findProxy = ((_) => 'DIRECT');
        return IOClient(io);

      case ProxyType.http:
      case ProxyType.https:
        return _buildHttpProxyClient(cfg, timeoutSeconds);

      case ProxyType.socks5:
        return _buildSocks5Client(cfg, timeoutSeconds);
    }
  }

  static http.Client _buildSocks5Client(
    ProxyConfig cfg,
    int timeoutSeconds,
  ) {
    final io = HttpClient()
      ..connectionTimeout = Duration(seconds: timeoutSeconds);

    final host = InternetAddress.tryParse(cfg.host) ??
        (InternetAddress(cfg.host, type: InternetAddressType.unix));
    final proxySettings = ProxySettings(
      host,
      cfg.port,
      username: cfg.username.isEmpty ? null : cfg.username,
      password: cfg.password.isEmpty ? null : cfg.password,
    );

    SocksTCPClient.assignToHttpClient(io, [proxySettings]);
    return IOClient(io);
  }

  static http.Client _buildHttpProxyClient(
    ProxyConfig cfg,
    int timeoutSeconds,
  ) {
    final io = HttpClient()
      ..connectionTimeout = Duration(seconds: timeoutSeconds)
      ..findProxy = ((_) => 'PROXY ${cfg.host}:${cfg.port}');

    if (cfg.username.isNotEmpty) {
      io.addProxyCredentials(
        cfg.host,
        cfg.port,
        '',
        HttpClientBasicCredentials(cfg.username, cfg.password),
      );
    }

    return IOClient(io);
  }

  /// 便捷方法：根据「是否使用全局代理 + 应用的独立代理」决定最终 ProxyConfig。
  ///
  /// 用于抓取与下载。
  /// - 若应用 useGlobalProxy 为 true，则返回全局代理配置
  /// - 否则解析应用自己的 ownProxyUrl
  /// - 若全局也未配置代理，则返回 none
  static ProxyConfig resolve({
    required AppSettings settings,
    required bool useGlobalProxy,
    required String ownProxyUrl,
  }) {
    if (useGlobalProxy) {
      return settings.proxy;
    }
    return parseProxyUrl(ownProxyUrl);
  }

  /// 把 `socks5://user:pass@host:1080` 这类字符串解析成 ProxyConfig。
  /// 解析失败返回 ProxyConfig(type: none)。
  static ProxyConfig parseProxyUrl(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return ProxyConfig();
    try {
      final uri = Uri.parse(s.contains('://') ? s : 'http://$s');
      final scheme = uri.scheme.toLowerCase();
      ProxyType type;
      switch (scheme) {
        case 'socks5':
        case 'socks5h':
          type = ProxyType.socks5;
          break;
        case 'https':
          type = ProxyType.https;
          break;
        case 'http':
          type = ProxyType.http;
          break;
        default:
          return ProxyConfig();
      }
      if (uri.host.isEmpty) return ProxyConfig();
      final port = uri.hasPort ? uri.port : (type == ProxyType.https ? 443 : 80);
      return ProxyConfig(
        type: type,
        host: uri.host,
        port: port,
        username: uri.userInfo.contains(':')
            ? uri.userInfo.split(':').first
            : uri.userInfo,
        password: uri.userInfo.contains(':')
            ? uri.userInfo.split(':').sublist(1).join(':')
            : '',
      );
    } catch (e) {
      AppLogger.instance.warning('代理地址解析失败：$raw（$e）');
      return ProxyConfig();
    }
  }

  /// 校验一个 ProxyConfig 是否可用（用于全局设置保存前）。
  /// 返回 null 表示可用，否则返回错误提示。
  static String? validate(ProxyConfig cfg) {
    if (cfg.type == ProxyType.none) return null;
    if (cfg.host.trim().isEmpty) return '代理主机不能为空';
    if (cfg.port <= 0 || cfg.port > 65535) return '代理端口必须在 1~65535 之间';
    return null;
  }
}
