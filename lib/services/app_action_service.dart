import 'package:path/path.dart' as p;

import '../models/app_entry.dart';
import '../models/download_record.dart';
import '../models/settings.dart';
import '../utils/hashing.dart';
import 'archive_service.dart';
import 'download_service.dart';
import 'installer_service.dart';
import 'logger.dart';
import 'notification_service.dart';
import 'scraper_service.dart';

/// 下载结果。
class DownloadOutcome {
  final bool success;
  final bool cancelled;
  final String? filePath;
  final String? error;
  final DownloadRecord? record;

  const DownloadOutcome._({
    required this.success,
    required this.cancelled,
    this.filePath,
    this.error,
    this.record,
  });

  factory DownloadOutcome.ok(DownloadRecord record) => DownloadOutcome._(
        success: true,
        cancelled: false,
        filePath: record.filePath,
        record: record,
      );

  factory DownloadOutcome.cancelled() =>
      const DownloadOutcome._(success: false, cancelled: true);

  factory DownloadOutcome.fail(String error) => DownloadOutcome._(
        success: false,
        cancelled: false,
        error: error,
      );
}

/// 安装/解压准备结果。
///
/// UI 收到后需要根据类型做出进一步决策：
/// - [installer]：直接调用 [AppActionService.runInstall]
/// - [archive]：若 [archivePrep.detectedInstallers] 非空，先询问用户；
///   否则询问或默认走 [AppActionService.extractAndMove]
/// - [other]：只提供「打开所在目录」
class InstallPrepOutcome {
  final bool success;
  final DownloadedFileKind? kind;
  final DownloadRecord? record;
  final ArchivePrepareResult? archivePrep;
  final String? error;

  const InstallPrepOutcome._({
    required this.success,
    this.kind,
    this.record,
    this.archivePrep,
    this.error,
  });

  factory InstallPrepOutcome.installer(DownloadRecord record) =>
      InstallPrepOutcome._(
        success: true,
        kind: DownloadedFileKind.installer,
        record: record,
      );

  factory InstallPrepOutcome.archive(
    DownloadRecord record,
    ArchivePrepareResult prep,
  ) =>
      InstallPrepOutcome._(
        success: true,
        kind: DownloadedFileKind.archive,
        record: record,
        archivePrep: prep,
      );

  factory InstallPrepOutcome.other(DownloadRecord record) =>
      InstallPrepOutcome._(
        success: true,
        kind: DownloadedFileKind.other,
        record: record,
      );

  factory InstallPrepOutcome.fail(String error) => InstallPrepOutcome._(
        success: false,
        error: error,
      );
}

/// 应用动作编排服务。
///
/// 一次下载的完整流程：
/// 1. 重新抓取页面拿下载直链（使用最新页面状态）
/// 2. 状态切到 downloading，开始流式下载并回调进度
/// 3. 下载完成 → 若配置了 SHA256 规则，抓一次页面获取官方哈希并比对
/// 4. 生成 [DownloadRecord] 写入 app.lastDownload，状态切到 downloaded
///
/// 安装阶段分两步（UI 需插入用户决策）：
/// - [prepareInstall]：识别文件类型、压缩包解压扫描、检测安装程序
/// - [runInstall] / [extractAndMove]：执行实际动作
class AppActionService {
  /// 下载单个应用的最新版本。
  ///
  /// 会主动重新抓取页面获取下载链接（复用上次检查的规则）。
  static Future<DownloadOutcome> download({
    required AppEntry app,
    required AppSettings settings,
    required String downloadDir,
    required void Function(AppEntry updated) onUpdated,
    DownloadCancelToken? cancelToken,
  }) async {
    final logger = AppLogger.instance;

    if (app.isDownloading) {
      return DownloadOutcome.fail('该应用正在下载中');
    }

    // 重新抓一次页面拿下载链接（页面可能有动态地址）。
    app.lastError = null;
    final scrape = await ScraperService.scrapeWithBestStrategy(
      rule: app.rule,
      settings: settings,
      useGlobalProxy: app.useGlobalProxy,
      ownProxyUrl: app.ownProxyUrl,
      appId: app.id,
    );

    if (!scrape.success || scrape.downloadUrl == null) {
      final msg = scrape.errors.isEmpty
          ? '无法获取下载链接'
          : scrape.errors.join('；');
      app.status = AppRunStatus.failed;
      app.lastError = msg;
      onUpdated(app);
      logger.error('${app.name} 获取下载链接失败：$msg', appId: app.id);
      NotificationService.instance.notifyDownloadFinished(
        settings: settings,
        appName: app.name,
        success: false,
        error: msg,
      );
      return DownloadOutcome.fail(msg);
    }

    final url = scrape.downloadUrl!;
    final versionForRecord =
        scrape.version ?? app.cachedSiteVersion;
    final fileName = DownloadService.guessFileName(
      url,
      fallback: _safeFileName(app.name),
    );
    final targetPath = p.join(downloadDir, fileName);

    app.status = AppRunStatus.downloading;
    app.downloadProgress = 0;
    onUpdated(app);
    logger.info('开始下载：${app.name}（$fileName）', appId: app.id);

    final result = await DownloadService.download(
      url: url,
      targetPath: targetPath,
      settings: settings,
      useGlobalProxy: app.useGlobalProxy,
      ownProxyUrl: app.ownProxyUrl,
      cancelToken: cancelToken,
      onProgress: (received, total, progress) {
        app.downloadProgress = progress;
        onUpdated(app);
      },
    );

    if (result.cancelled) {
      app.status = AppRunStatus.hasUpdate;
      app.downloadProgress = -1;
      onUpdated(app);
      logger.warning('${app.name} 下载已取消', appId: app.id);
      return DownloadOutcome.cancelled();
    }

    if (!result.success) {
      final msg = result.error ?? '下载失败';
      app.status = AppRunStatus.failed;
      app.lastError = msg;
      app.downloadProgress = -1;
      onUpdated(app);
      logger.error('${app.name} 下载失败：$msg', appId: app.id);
      NotificationService.instance.notifyDownloadFinished(
        settings: settings,
        appName: app.name,
        success: false,
        error: msg,
      );
      return DownloadOutcome.fail(msg);
    }

    // SHA256 校验（配了规则才做；失败只警告不阻断）。
    var hashStatus = HashCheckStatus.notConfigured;
    var expectedSha = '';
    if (app.rule.sha256.configured) {
      try {
        final shaScrape = await ScraperService.scrapeWithBestStrategy(
          rule: app.rule,
          settings: settings,
          useGlobalProxy: app.useGlobalProxy,
          ownProxyUrl: app.ownProxyUrl,
          appId: app.id,
        );
        final raw = shaScrape.sha256 ?? '';
        expectedSha = HashingUtil.extractSha256FromText(raw);
        if (expectedSha.isEmpty) expectedSha = raw.trim().toLowerCase();
        if (expectedSha.isEmpty) {
          hashStatus = HashCheckStatus.error;
        } else {
          final actual = result.sha256 ?? '';
          hashStatus = HashingUtil.sha256Matches(actual, expectedSha)
              ? HashCheckStatus.passed
              : HashCheckStatus.failed;
        }
      } catch (e) {
        hashStatus = HashCheckStatus.error;
        logger.warning(
          '${app.name} SHA256 抓取失败：$e',
          appId: app.id,
        );
      }
    }

    final record = DownloadRecord(
      version: versionForRecord,
      downloadedAt: DateTime.now(),
      fileName: p.basename(targetPath),
      filePath: targetPath,
      fileSizeBytes: result.fileSizeBytes,
      actualSha256: result.sha256 ?? '',
      expectedSha256: expectedSha,
      hashStatus: hashStatus,
      kind: inferFileKind(fileName),
    );

    app.lastDownload = record;
    app.status = AppRunStatus.downloaded;
    app.downloadProgress = -1;
    app.lastError = null;
    onUpdated(app);

    final sizeText = HashingUtil.formatBytes(result.fileSizeBytes);
    switch (hashStatus) {
      case HashCheckStatus.passed:
        logger.success(
          '${app.name} 下载完成（$sizeText），SHA256 校验通过',
          appId: app.id,
        );
        break;
      case HashCheckStatus.failed:
        logger.warning(
          '${app.name} 下载完成（$sizeText），SHA256 校验失败。'
          '期望 $expectedSha，实际 ${result.sha256 ?? '未知'}',
          appId: app.id,
        );
        break;
      case HashCheckStatus.error:
        logger.warning(
          '${app.name} 下载完成（$sizeText），SHA256 未能校验',
          appId: app.id,
        );
        break;
      case HashCheckStatus.notConfigured:
        logger.success('${app.name} 下载完成（$sizeText）', appId: app.id);
        break;
    }

    NotificationService.instance.notifyDownloadFinished(
      settings: settings,
      appName: app.name,
      success: true,
    );

    return DownloadOutcome.ok(record);
  }

  /// 准备安装：识别文件类型、压缩包解压扫描、检测安装程序。
  static Future<InstallPrepOutcome> prepareInstall({
    required AppEntry app,
    ArchiveExtractMode? overrideMode,
  }) async {
    final record = app.lastDownload;
    if (record == null) return InstallPrepOutcome.fail('尚未下载');

    if (record.kind == DownloadedFileKind.installer) {
      return InstallPrepOutcome.installer(record);
    }

    if (record.kind == DownloadedFileKind.other) {
      return InstallPrepOutcome.other(record);
    }

    // archive
    final prep = await ArchiveService.prepare(
      archivePath: record.filePath,
      mode: overrideMode ?? app.archiveMode,
    );
    if (!prep.success) {
      AppLogger.instance.error(
        '${app.name} 解压失败：${prep.error}',
        appId: app.id,
      );
      return InstallPrepOutcome.fail(prep.error ?? '解压失败');
    }
    return InstallPrepOutcome.archive(record, prep);
  }

  /// 执行安装（仅 installer 类型）。
  static Future<InstallResult> runInstall({
    required AppEntry app,
    required void Function(AppEntry updated) onUpdated,
  }) async {
    final record = app.lastDownload;
    if (record == null) return InstallResult.fail('尚未下载');

    app.status = AppRunStatus.installing;
    app.lastError = null;
    onUpdated(app);

    final silentArgs = app.installMethod == InstallMethod.commandLine
        ? app.silentArgs
        : '';
    final r = await runInstaller(record.filePath, silentArgs: silentArgs);

    if (r.success) {
      app.status = AppRunStatus.installed;
    } else {
      app.status = AppRunStatus.downloaded;
      app.lastError = r.error;
    }
    onUpdated(app);

    AppLogger.instance.info('${app.name} 安装：$r', appId: app.id);
    return r;
  }

  /// 把已解压的目录内容移动到目标位置。
  static Future<ArchiveMoveResult> extractAndMove({
    required AppEntry app,
    required String srcRoot,
    required String targetDir,
    required ArchiveConflictPolicy policy,
    required void Function(AppEntry updated) onUpdated,
    String? tempDirToCleanup,
  }) async {
    app.status = AppRunStatus.installing;
    app.lastError = null;
    onUpdated(app);

    final r = await ArchiveService.moveTo(
      srcRoot: srcRoot,
      targetDir: targetDir,
      conflictPolicy: policy,
    );

    if (r.success) {
      app.status = AppRunStatus.installed;
      if (tempDirToCleanup != null) {
        await ArchiveService.cleanupTemp(tempDirToCleanup);
      }
    } else {
      app.status = AppRunStatus.downloaded;
      app.lastError = r.error;
    }
    onUpdated(app);

    if (r.success) {
      AppLogger.instance.success(
        '${app.name} 已解压到目标位置（移动 ${r.movedCount}，'
        '覆盖 ${r.overwrittenCount}，跳过 ${r.skippedCount}，'
        '重命名 ${r.renamedCount}）',
        appId: app.id,
      );
    } else {
      AppLogger.instance.error(
        '${app.name} 解压失败：${r.error}',
        appId: app.id,
      );
    }

    return r;
  }

  /// 定位上次下载的文件（📂 按钮）。
  static Future<void> revealLastDownload(AppEntry app) async {
    final rec = app.lastDownload;
    if (rec == null) {
      AppLogger.instance.warning(
        '${app.name} 还没有下载记录',
        appId: app.id,
      );
      return;
    }
    await revealFile(rec.filePath);
  }

  /// 把应用名转成可用于文件名的安全字符串。
  static String _safeFileName(String name) {
    final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    if (cleaned.isEmpty) return 'download';
    if (cleaned.length > 40) return cleaned.substring(0, 40);
    return cleaned;
  }
}
