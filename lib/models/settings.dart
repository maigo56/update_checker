/// 代理类型。
enum ProxyType { none, http, https, socks5 }

String proxyTypeToString(ProxyType t) {
  switch (t) {
    case ProxyType.http:
      return 'http';
    case ProxyType.https:
      return 'https';
    case ProxyType.socks5:
      return 'socks5';
    case ProxyType.none:
    default:
      return 'none';
  }
}

ProxyType proxyTypeFromString(String? s) {
  switch (s) {
    case 'http':
      return ProxyType.http;
    case 'https':
      return ProxyType.https;
    case 'socks5':
      return ProxyType.socks5;
    case 'none':
    default:
      return ProxyType.none;
  }
}

/// 全局代理配置。
class ProxyConfig {
  /// 代理类型。
  ProxyType type;

  /// 主机（域名或 IP）。
  String host;

  /// 端口。
  int port;

  /// 用户名（可选）。
  String username;

  /// 密码（可选）。
  String password;

  ProxyConfig({
    this.type = ProxyType.none,
    this.host = '',
    this.port = 0,
    this.username = '',
    this.password = '',
  });

  bool get configured =>
      type != ProxyType.none && host.isNotEmpty && port > 0;

  /// 拼成 URL 形式（供日志/展示用，密码不显示明文）。
  String get displayUrl {
    if (!configured) return '';
    final scheme = proxyTypeToString(type);
    final auth = username.isNotEmpty ? '$username:***@' : '';
    return '$scheme://$auth$host:$port';
  }

  /// 拼成带明文密码的 URL（仅用于实际发请求）。
  String get fullUrl {
    if (!configured) return '';
    final scheme = proxyTypeToString(type);
    final auth = username.isNotEmpty
        ? '$username:${Uri.encodeComponent(password)}@'
        : '';
    return '$scheme://$auth$host:$port';
  }

  Map<String, dynamic> toJson() => {
        'type': proxyTypeToString(type),
        'host': host,
        'port': port,
        'username': username,
        'password': password,
      };

  factory ProxyConfig.fromJson(Map<String, dynamic>? j) {
    if (j == null) return ProxyConfig();
    return ProxyConfig(
      type: proxyTypeFromString(j['type'] as String?),
      host: (j['host'] as String?) ?? '',
      port: (j['port'] as num?)?.toInt() ?? 0,
      username: (j['username'] as String?) ?? '',
      password: (j['password'] as String?) ?? '',
    );
  }

  ProxyConfig copy() => ProxyConfig(
        type: type,
        host: host,
        port: port,
        username: username,
        password: password,
      );
}

/// 定时检查配置。
class ScheduleConfig {
  /// 是否启用定时检查。
  bool enabled;

  /// 检查间隔：天数。
  int days;

  /// 检查间隔：小时数。
  int hours;

  ScheduleConfig({
    this.enabled = false,
    this.days = 1,
    this.hours = 0,
  });

  Duration get interval => Duration(days: days, hours: hours);

  /// 间隔是否合法（至少 1 小时，避免频繁触发被系统限制）。
  bool get isIntervalValid => interval.inMinutes >= 60;

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'days': days,
        'hours': hours,
      };

  factory ScheduleConfig.fromJson(Map<String, dynamic>? j) {
    if (j == null) return ScheduleConfig();
    return ScheduleConfig(
      enabled: (j['enabled'] as bool?) ?? false,
      days: (j['days'] as num?)?.toInt() ?? 1,
      hours: (j['hours'] as num?)?.toInt() ?? 0,
    );
  }

  ScheduleConfig copy() =>
      ScheduleConfig(enabled: enabled, days: days, hours: hours);
}

/// 通知配置。
class NotificationConfig {
  /// 检查完成时发通知（有新版时才发 / 无论有无都发）。
  bool onCheckFinished;

  /// 仅当发现新版时才通知。
  bool onlyWhenHasUpdate;

  /// 下载完成时发通知。
  bool onDownloadFinished;

  /// 规则失效时发通知。
  bool onRuleBroken;

  NotificationConfig({
    this.onCheckFinished = true,
    this.onlyWhenHasUpdate = true,
    this.onDownloadFinished = true,
    this.onRuleBroken = true,
  });

  Map<String, dynamic> toJson() => {
        'onCheckFinished': onCheckFinished,
        'onlyWhenHasUpdate': onlyWhenHasUpdate,
        'onDownloadFinished': onDownloadFinished,
        'onRuleBroken': onRuleBroken,
      };

  factory NotificationConfig.fromJson(Map<String, dynamic>? j) {
    if (j == null) return NotificationConfig();
    return NotificationConfig(
      onCheckFinished: (j['onCheckFinished'] as bool?) ?? true,
      onlyWhenHasUpdate: (j['onlyWhenHasUpdate'] as bool?) ?? true,
      onDownloadFinished: (j['onDownloadFinished'] as bool?) ?? true,
      onRuleBroken: (j['onRuleBroken'] as bool?) ?? true,
    );
  }

  NotificationConfig copy() => NotificationConfig(
        onCheckFinished: onCheckFinished,
        onlyWhenHasUpdate: onlyWhenHasUpdate,
        onDownloadFinished: onDownloadFinished,
        onRuleBroken: onRuleBroken,
      );
}

/// 全局设置。
class AppSettings {
  /// 是否全局使用统一代理。
  bool useGlobalProxy;

  /// 全局代理配置。
  ProxyConfig proxy;

  /// 下载保存目录（绝对路径）。
  String downloadDir;

  /// 解压默认目标目录（可选，空则由每条应用单独设置）。
  String defaultExtractDir;

  /// 定时检查。
  ScheduleConfig schedule;

  /// 通知。
  NotificationConfig notifications;

  /// 关闭主窗口时最小化到托盘（仅 Windows）。
  bool minimizeToTray;

  /// 检查更新时最大并发数（1~10）。
  int checkConcurrency;

  /// 「一键下载所有更新」时的最大并发数（1~3）。
  int downloadConcurrency;

  /// 单次 HTTP 请求超时（秒）。
  int requestTimeoutSeconds;

  /// 日志保留天数（0 表示不自动清理）。
  int logRetentionDays;

  /// Android 是否已完成电池优化白名单引导。
  bool androidBatteryOptimizationAsked;

  /// 分组显示顺序。未出现在此列表里的分组按首次出现顺序追加到末尾。
  List<String> groupOrder;

  /// 检查更新与下载链接抓取时是否优先使用内嵌浏览器（实时 DOM）。
  ///
  /// - true（默认）：用 HeadlessInAppWebView 加载页面再取 HTML，
  ///   能覆盖 JS 动态插入的内容（如 GitHub Releases 的资产列表）。
  /// - false：用 http 直接请求页面 HTML，更快但可能抓不到动态内容。
  bool useBrowserFetch;

  AppSettings({
    this.useGlobalProxy = false,
    ProxyConfig? proxy,
    this.downloadDir = '',
    this.defaultExtractDir = '',
    ScheduleConfig? schedule,
    NotificationConfig? notifications,
    this.minimizeToTray = true,
    this.checkConcurrency = 5,
    this.downloadConcurrency = 1,
    this.requestTimeoutSeconds = 15,
    this.logRetentionDays = 30,
    this.androidBatteryOptimizationAsked = false,
    this.useBrowserFetch = true,
    List<String>? groupOrder,
  })  : groupOrder = groupOrder ?? <String>[],
        proxy = proxy ?? ProxyConfig(),
        schedule = schedule ?? ScheduleConfig(),
        notifications = notifications ?? NotificationConfig();

  Map<String, dynamic> toJson() => {
        'useGlobalProxy': useGlobalProxy,
        'proxy': proxy.toJson(),
        'downloadDir': downloadDir,
        'defaultExtractDir': defaultExtractDir,
        'schedule': schedule.toJson(),
        'notifications': notifications.toJson(),
        'minimizeToTray': minimizeToTray,
        'checkConcurrency': checkConcurrency,
        'downloadConcurrency': downloadConcurrency,
        'requestTimeoutSeconds': requestTimeoutSeconds,
        'logRetentionDays': logRetentionDays,
        'androidBatteryOptimizationAsked': androidBatteryOptimizationAsked,
        'useBrowserFetch': useBrowserFetch,
        'groupOrder': groupOrder,
      };

  factory AppSettings.fromJson(Map<String, dynamic>? j) {
    if (j == null) return AppSettings();
    Map<String, dynamic>? m(Object? v) =>
        v is Map ? Map<String, dynamic>.from(v) : null;
    return AppSettings(
      useGlobalProxy: (j['useGlobalProxy'] as bool?) ?? false,
      proxy: ProxyConfig.fromJson(m(j['proxy'])),
      downloadDir: (j['downloadDir'] as String?) ?? '',
      defaultExtractDir: (j['defaultExtractDir'] as String?) ?? '',
      schedule: ScheduleConfig.fromJson(m(j['schedule'])),
      notifications: NotificationConfig.fromJson(m(j['notifications'])),
      minimizeToTray: (j['minimizeToTray'] as bool?) ?? true,
      checkConcurrency: (j['checkConcurrency'] as num?)?.toInt() ?? 5,
      downloadConcurrency: (j['downloadConcurrency'] as num?)?.toInt() ?? 1,
      requestTimeoutSeconds:
          (j['requestTimeoutSeconds'] as num?)?.toInt() ?? 15,
      logRetentionDays: (j['logRetentionDays'] as num?)?.toInt() ?? 30,
      androidBatteryOptimizationAsked:
          (j['androidBatteryOptimizationAsked'] as bool?) ?? false,
      useBrowserFetch: (j['useBrowserFetch'] as bool?) ?? true,
      groupOrder: ((j['groupOrder'] as List?) ?? [])
          .whereType<String>()
          .toList(),
    );
  }

  AppSettings copy() => AppSettings.fromJson(toJson());
}
