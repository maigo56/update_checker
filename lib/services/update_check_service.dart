import 'dart:async';

import '../models/app_entry.dart';
import '../models/settings.dart';
import '../models/version.dart';
import 'installed_version.dart';
import 'logger.dart';
import 'notification_service.dart';
import 'scraper_service.dart';

/// 取消令牌。
class UpdateCheckCancel {
  bool _cancelled = false;
  bool get cancelled => _cancelled;
  void cancel() => _cancelled = true;
}

/// 一次批量检查的统计。
class UpdateCheckReport {
  final int total;
  final int checked;
  final int hasUpdate;
  final int noUpdate;
  final int failed;
  final int skipped;
  final bool cancelled;

  const UpdateCheckReport({
    required this.total,
    required this.checked,
    required this.hasUpdate,
    required this.noUpdate,
    required this.failed,
    required this.skipped,
    required this.cancelled,
  });
}

/// 批量检查更新服务。
///
/// - 跳过 disabled 的应用
/// - 按 settings.checkConcurrency 并发（1~10）
/// - 每个应用检查完成即回调 onAppUpdated，便于 UI 即时刷新
/// - 检查过程中用户可取消；已开始的检查会做完，未开始的不再开始
class UpdateCheckService {
  static Future<UpdateCheckReport> checkAll({
    required List<AppEntry> apps,
    required AppSettings settings,
    required void Function(AppEntry updated) onAppUpdated,
    void Function(int done, int total)? onProgress,
    UpdateCheckCancel? cancel,
  }) async {
    final enabled = apps.where((a) => !a.disabled).toList();
    final total = enabled.length;
    if (total == 0) {
      return UpdateCheckReport(
        total: apps.length,
        checked: 0,
        hasUpdate: 0,
        noUpdate: 0,
        failed: 0,
        skipped: apps.length,
        cancelled: false,
      );
    }

    var done = 0;
    var hasUpdate = 0;
    var noUpdate = 0;
    var failed = 0;
    var cancelled = false;

    final queue = List<AppEntry>.of(enabled);
    final concurrency = settings.checkConcurrency.clamp(1, 10);

    Future<void> worker() async {
      while (true) {
        if (cancel?.cancelled == true) {
          cancelled = true;
          return;
        }
        if (queue.isEmpty) return;
        final app = queue.removeAt(0);
        if (cancel?.cancelled == true) {
          cancelled = true;
          return;
        }

        await _checkOne(
          app: app,
          settings: settings,
          onAppUpdated: onAppUpdated,
        );

        switch (app.status) {
          case AppRunStatus.hasUpdate:
            hasUpdate++;
            break;
          case AppRunStatus.noUpdate:
            noUpdate++;
            break;
          case AppRunStatus.failed:
            failed++;
            break;
          default:
            break;
        }
        done++;
        onProgress?.call(done, total);
      }
    }

    final workers = <Future<void>>[];
    for (var i = 0; i < concurrency; i++) {
      workers.add(worker());
    }
    await Future.wait(workers);

    // 批量检查完成后发通知（条件由 NotificationService 内部判断）。
    NotificationService.instance.notifyCheckFinished(
      settings: settings,
      total: total,
      hasUpdate: hasUpdate,
      failed: failed,
      cancelled: cancelled,
    );

    return UpdateCheckReport(
      total: apps.length,
      checked: done,
      hasUpdate: hasUpdate,
      noUpdate: noUpdate,
      failed: failed,
      skipped: apps.length - total,
      cancelled: cancelled,
    );
  }

  /// 检查单个应用，直接改写 app.status 等字段，并回调。
  static Future<void> _checkOne({
    required AppEntry app,
    required AppSettings settings,
    required void Function(AppEntry updated) onAppUpdated,
  }) async {
    final logger = AppLogger.instance;

    app.status = AppRunStatus.checking;
    app.lastError = null;
    onAppUpdated(app);
    logger.info('开始检查：${app.name}', appId: app.id);

    // 1. 读本机版本（失败不阻断，按未知处理）。
    var installedStr = '';
    try {
      final r = await readInstalledVersion(app);
      if (r.success) {
        installedStr = r.value!;
      } else if (r.error != null) {
        logger.warning(
          '${app.name} 读取本机版本失败：${r.error}',
          appId: app.id,
        );
      }
    } catch (e) {
      logger.warning('${app.name} 读取本机版本异常：$e', appId: app.id);
    }

    // 2. 抓取官网版本。
    ScrapeResult scrape;
    try {
      scrape = await ScraperService.scrapeWithBestStrategy(
        rule: app.rule,
        settings: settings,
        useGlobalProxy: app.useGlobalProxy,
        ownProxyUrl: app.ownProxyUrl,
        appId: app.id,
      );
    } catch (e) {
      scrape = ScrapeResult(success: false, errors: ['抓取异常：$e']);
    }

    if (!scrape.success) {
      app.status = AppRunStatus.failed;
      app.lastError = scrape.errors.join('；');
      app.cachedInstalledVersion = installedStr;
      app.lastCheckedAt = DateTime.now();
      app.consecutiveCheckFailures = app.consecutiveCheckFailures + 1;
      NotificationService.instance.notifyRuleBroken(
        settings: settings,
        appName: app.name,
        consecutiveFailures: app.consecutiveCheckFailures,
      );
      logger.error(
        '${app.name} 检查失败：${app.lastError}',
        appId: app.id,
      );
      onAppUpdated(app);
      return;
    }

    // 3. 判断是否有新版。
    final siteVer = scrape.version ?? '';
    final hasUpdate = isSiteNewer(
      siteRaw: siteVer,
      installed: installedStr,
      mode: app.compareMode,
      regexPattern: app.compareRegex,
    );

    app.cachedSiteVersion = siteVer;
    app.cachedUpdateDate = scrape.updateDate ?? '';
    app.cachedInstalledVersion = installedStr;
    app.lastCheckedAt = DateTime.now();
    app.status = hasUpdate ? AppRunStatus.hasUpdate : AppRunStatus.noUpdate;
    app.lastError = null;
    app.consecutiveCheckFailures = 0;

    if (hasUpdate) {
      logger.success(
        '${app.name} 有新版本：$siteVer'
        '（本机：${installedStr.isEmpty ? '未知' : installedStr}）',
        appId: app.id,
      );
    } else {
      logger.info('${app.name} 已是最新：$siteVer', appId: app.id);
    }

    for (final w in scrape.warnings) {
      logger.warning('${app.name}：$w', appId: app.id);
    }

    onAppUpdated(app);
  }
}
