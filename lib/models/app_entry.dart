import 'dart:convert';

import 'download_record.dart';
import 'scrape_rule.dart';
import 'version.dart';

/// 本机已安装版本的读取来源。
enum InstalledVersionSource {
  /// 读 Windows 注册表卸载分支（默认）。
  autoRegistry,

  /// 读指定 exe 的文件版本信息。
  autoFileVersion,

  /// 读 Android 已安装包（按包名）。
  autoPackageName,

  /// 手动填写，不自动读取。
  manual,
}

String installedVersionSourceToString(InstalledVersionSource s) {
  switch (s) {
    case InstalledVersionSource.autoFileVersion:
      return 'autoFileVersion';
    case InstalledVersionSource.autoPackageName:
      return 'autoPackageName';
    case InstalledVersionSource.manual:
      return 'manual';
    case InstalledVersionSource.autoRegistry:
    default:
      return 'autoRegistry';
  }
}

InstalledVersionSource installedVersionSourceFromString(String? s) {
  switch (s) {
    case 'autoFileVersion':
      return InstalledVersionSource.autoFileVersion;
    case 'autoPackageName':
      return InstalledVersionSource.autoPackageName;
    case 'manual':
      return InstalledVersionSource.manual;
    case 'autoRegistry':
    default:
      return InstalledVersionSource.autoRegistry;
  }
}

/// 下载完成后的处理方式。
enum InstallMethod {
  /// 直接运行安装包（Windows）/ 调用系统安装（Android）。
  runInstaller,

  /// 用自定义命令行静默安装（仅 Windows）。
  commandLine,

  /// 解压到指定位置（压缩包）。
  extractArchive,
}

String installMethodToString(InstallMethod m) {
  switch (m) {
    case InstallMethod.commandLine:
      return 'commandLine';
    case InstallMethod.extractArchive:
      return 'extractArchive';
    case InstallMethod.runInstaller:
    default:
      return 'runInstaller';
  }
}

InstallMethod installMethodFromString(String? s) {
  switch (s) {
    case 'commandLine':
      return InstallMethod.commandLine;
    case 'extractArchive':
      return InstallMethod.extractArchive;
    case 'runInstaller':
    default:
      return InstallMethod.runInstaller;
  }
}

/// 压缩包结构处理策略。
enum ArchiveExtractMode {
  /// 自动识别（推荐）。
  auto,

  /// 只移第一层。
  flat,

  /// 跳过 1 层文件夹。
  skip1,

  /// 跳过 2 层文件夹（谨慎）。
  skip2,

  /// 仅解压到临时目录，不移动。
  tempOnly,
}

String archiveExtractModeToString(ArchiveExtractMode m) {
  switch (m) {
    case ArchiveExtractMode.flat:
      return 'flat';
    case ArchiveExtractMode.skip1:
      return 'skip1';
    case ArchiveExtractMode.skip2:
      return 'skip2';
    case ArchiveExtractMode.tempOnly:
      return 'tempOnly';
    case ArchiveExtractMode.auto:
    default:
      return 'auto';
  }
}

ArchiveExtractMode archiveExtractModeFromString(String? s) {
  switch (s) {
    case 'flat':
      return ArchiveExtractMode.flat;
    case 'skip1':
      return ArchiveExtractMode.skip1;
    case 'skip2':
      return ArchiveExtractMode.skip2;
    case 'tempOnly':
      return ArchiveExtractMode.tempOnly;
    case 'auto':
    default:
      return ArchiveExtractMode.auto;
  }
}

/// 目标目录同名冲突策略。
enum ArchiveConflictPolicy { ask, overwrite, skip, rename }

String archiveConflictPolicyToString(ArchiveConflictPolicy p) {
  switch (p) {
    case ArchiveConflictPolicy.overwrite:
      return 'overwrite';
    case ArchiveConflictPolicy.skip:
      return 'skip';
    case ArchiveConflictPolicy.rename:
      return 'rename';
    case ArchiveConflictPolicy.ask:
    default:
      return 'ask';
  }
}

ArchiveConflictPolicy archiveConflictPolicyFromString(String? s) {
  switch (s) {
    case 'overwrite':
      return ArchiveConflictPolicy.overwrite;
    case 'skip':
      return ArchiveConflictPolicy.skip;
    case 'rename':
      return ArchiveConflictPolicy.rename;
    case 'ask':
    default:
      return ArchiveConflictPolicy.ask;
  }
}

/// 每条应用当前的运行状态。
enum AppRunStatus {
  /// 尚未检查（或已复位）。
  idle,

  /// 应用被禁用，不参与批量检查。
  disabled,

  /// 正在检查官网版本。
  checking,

  /// 已检查，无新版。
  noUpdate,

  /// 有新版，未下载。
  hasUpdate,

  /// 下载中。
  downloading,

  /// 下载完成，待安装。
  downloaded,

  /// 安装/解压执行中。
  installing,

  /// 用户已执行安装（乐观状态）。
  installed,

  /// 检查/下载/安装失败。
  failed,
}

String appRunStatusToString(AppRunStatus s) {
  switch (s) {
    case AppRunStatus.disabled:
      return 'disabled';
    case AppRunStatus.checking:
      return 'checking';
    case AppRunStatus.noUpdate:
      return 'noUpdate';
    case AppRunStatus.hasUpdate:
      return 'hasUpdate';
    case AppRunStatus.downloading:
      return 'downloading';
    case AppRunStatus.downloaded:
      return 'downloaded';
    case AppRunStatus.installing:
      return 'installing';
    case AppRunStatus.installed:
      return 'installed';
    case AppRunStatus.failed:
      return 'failed';
    case AppRunStatus.idle:
    default:
      return 'idle';
  }
}

AppRunStatus appRunStatusFromString(String? s) {
  switch (s) {
    case 'disabled':
      return AppRunStatus.disabled;
    case 'checking':
      return AppRunStatus.checking;
    case 'noUpdate':
      return AppRunStatus.noUpdate;
    case 'hasUpdate':
      return AppRunStatus.hasUpdate;
    case 'downloading':
      return AppRunStatus.downloading;
    case 'downloaded':
      return AppRunStatus.downloaded;
    case 'installing':
      return AppRunStatus.installing;
    case 'installed':
      return AppRunStatus.installed;
    case 'failed':
      return AppRunStatus.failed;
    case 'idle':
    default:
      return AppRunStatus.idle;
  }
}

/// 一条应用主记录。
///
/// 注意：运行态字段（status / progress / errorMessage 等）不参与持久化，
/// 重启后一律回到 idle（除非 disabled）。
class AppEntry {
  /// 唯一 ID（uuid）。
  final String id;

  /// 显示名称（可被抓到的应用名覆盖）。
  String name;

  /// 分组标签，空串表示未分组。
  String group;

  /// 应用图标 URL（可选）。
  String iconUrl;

  /// 抓取规则。
  ScrapeRule rule;

  /// 版本比较模式。
  VersionCompareMode compareMode;

  /// regexThenSemantic 模式下的正则。
  String compareRegex;

  /// 本机版本的读取来源。
  InstalledVersionSource installedSource;

  /// 当 installedSource == autoFileVersion 时使用：目标 exe 路径。
  String installedExePath;

  /// 当 installedSource == autoPackageName 时使用：包名。
  String installedPackageName;

  /// 当 installedSource == autoRegistry 时使用：注册表 DisplayName 模糊匹配关键字。
  /// 为空时使用 name 作为关键字。
  String registryMatchKey;

  /// 当 installedSource == manual 时使用：手动填写的本机版本。
  String manualInstalledVersion;

  /// 下载完成后的处理方式。
  InstallMethod installMethod;

  /// installMethod == commandLine 时使用：静默安装参数。
  String silentArgs;

  /// installMethod == extractArchive 时使用：解压目标目录。
  String extractTargetDir;

  /// 压缩包结构处理策略。
  ArchiveExtractMode archiveMode;

  /// 同名冲突策略。
  ArchiveConflictPolicy conflictPolicy;

  /// 是否使用全局代理（true 表示用全局代理配置）。
  bool useGlobalProxy;

  /// 当 useGlobalProxy == false 时使用：独立代理 URL（例如 socks5://1.2.3.4:1080）。
  String ownProxyUrl;

  /// 是否禁用（不参与定时/批量检查）。
  bool disabled;

  /// 上次成功下载记录（可为 null）。
  DownloadRecord? lastDownload;

  /// 上次检查时抓到的官网版本原始文本（缓存展示）。
  String cachedSiteVersion;

  /// 上次检查时抓到的更新日期原始文本（缓存展示）。
  String cachedUpdateDate;

  /// 上次检查时读到/算出的本机版本（缓存展示）。
  String cachedInstalledVersion;

  /// 上次检查时间。
  DateTime? lastCheckedAt;

  /// 连续检查失败次数（含「抓到了页面但字段没提出来」）。
  /// 连续 3 次及以上时，应用列表会红字提示规则可能失效。
  int consecutiveCheckFailures;

  final DateTime createdAt;
  DateTime updatedAt;

  /// ---- 运行态字段（不持久化）----
  AppRunStatus status;

  /// 下载进度 0~1；-1 表示非下载状态。
  double downloadProgress;

  /// 失败原因（用于列表红字与日志）。
  String? lastError;

  AppEntry({
    required this.id,
    required this.name,
    this.group = '',
    this.iconUrl = '',
    ScrapeRule? rule,
    this.compareMode = VersionCompareMode.semantic,
    this.compareRegex = '',
    this.installedSource = InstalledVersionSource.autoRegistry,
    this.installedExePath = '',
    this.installedPackageName = '',
    this.registryMatchKey = '',
    this.manualInstalledVersion = '',
    this.installMethod = InstallMethod.runInstaller,
    this.silentArgs = '',
    this.extractTargetDir = '',
    this.archiveMode = ArchiveExtractMode.auto,
    this.conflictPolicy = ArchiveConflictPolicy.ask,
    this.useGlobalProxy = true,
    this.ownProxyUrl = '',
    this.disabled = false,
    this.lastDownload,
    this.cachedSiteVersion = '',
    this.cachedUpdateDate = '',
    this.cachedInstalledVersion = '',
    this.lastCheckedAt,
    this.consecutiveCheckFailures = 0,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.status = AppRunStatus.idle,
    this.downloadProgress = -1,
    this.lastError,
  })  : rule = rule ?? ScrapeRule(),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  /// 本机版本展示文本：优先用最近的自动读取结果，其次用手动填写值。
  String get displayInstalledVersion {
    if (cachedInstalledVersion.isNotEmpty) return cachedInstalledVersion;
    if (installedSource == InstalledVersionSource.manual) {
      return manualInstalledVersion;
    }
    return '';
  }

  /// 是否有可下载的新版。
  bool get hasUpdateReady => status == AppRunStatus.hasUpdate;

  /// 是否处于下载中。
  bool get isDownloading => status == AppRunStatus.downloading;

  /// 是否可以点击安装。
  bool get canInstall => status == AppRunStatus.downloaded;

  /// 标记更新时间。
  void touch() {
    updatedAt = DateTime.now();
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'group': group,
        'iconUrl': iconUrl,
        'rule': rule.toJson(),
        'compareMode': versionCompareModeToString(compareMode),
        'compareRegex': compareRegex,
        'installedSource': installedVersionSourceToString(installedSource),
        'installedExePath': installedExePath,
        'installedPackageName': installedPackageName,
        'registryMatchKey': registryMatchKey,
        'manualInstalledVersion': manualInstalledVersion,
        'installMethod': installMethodToString(installMethod),
        'silentArgs': silentArgs,
        'extractTargetDir': extractTargetDir,
        'archiveMode': archiveExtractModeToString(archiveMode),
        'conflictPolicy': archiveConflictPolicyToString(conflictPolicy),
        'useGlobalProxy': useGlobalProxy,
        'ownProxyUrl': ownProxyUrl,
        'disabled': disabled,
        'lastDownload': lastDownload?.toJson(),
        'cachedSiteVersion': cachedSiteVersion,
        'cachedUpdateDate': cachedUpdateDate,
        'cachedInstalledVersion': cachedInstalledVersion,
        'lastCheckedAt': lastCheckedAt?.toIso8601String(),
        'consecutiveCheckFailures': consecutiveCheckFailures,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory AppEntry.fromJson(Map<String, dynamic> j) {
    Map<String, dynamic>? m(Object? v) =>
        v is Map ? Map<String, dynamic>.from(v) : null;
    return AppEntry(
      id: (j['id'] as String?) ?? '',
      name: (j['name'] as String?) ?? '',
      group: (j['group'] as String?) ?? '',
      iconUrl: (j['iconUrl'] as String?) ?? '',
      rule: ScrapeRule.fromJson(m(j['rule'])),
      compareMode:
          versionCompareModeFromString(j['compareMode'] as String?),
      compareRegex: (j['compareRegex'] as String?) ?? '',
      installedSource:
          installedVersionSourceFromString(j['installedSource'] as String?),
      installedExePath: (j['installedExePath'] as String?) ?? '',
      installedPackageName: (j['installedPackageName'] as String?) ?? '',
      registryMatchKey: (j['registryMatchKey'] as String?) ?? '',
      manualInstalledVersion:
          (j['manualInstalledVersion'] as String?) ?? '',
      installMethod: installMethodFromString(j['installMethod'] as String?),
      silentArgs: (j['silentArgs'] as String?) ?? '',
      extractTargetDir: (j['extractTargetDir'] as String?) ?? '',
      archiveMode:
          archiveExtractModeFromString(j['archiveMode'] as String?),
      conflictPolicy:
          archiveConflictPolicyFromString(j['conflictPolicy'] as String?),
      useGlobalProxy: (j['useGlobalProxy'] as bool?) ?? true,
      ownProxyUrl: (j['ownProxyUrl'] as String?) ?? '',
      disabled: (j['disabled'] as bool?) ?? false,
      lastDownload: j['lastDownload'] is Map
          ? DownloadRecord.fromJson(
              Map<String, dynamic>.from(j['lastDownload'] as Map),
            )
          : null,
      cachedSiteVersion: (j['cachedSiteVersion'] as String?) ?? '',
      cachedUpdateDate: (j['cachedUpdateDate'] as String?) ?? '',
      cachedInstalledVersion:
          (j['cachedInstalledVersion'] as String?) ?? '',
      lastCheckedAt: DateTime.tryParse((j['lastCheckedAt'] as String?) ?? ''),
      consecutiveCheckFailures:
          (j['consecutiveCheckFailures'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse((j['createdAt'] as String?) ?? ''),
      updatedAt: DateTime.tryParse((j['updatedAt'] as String?) ?? ''),
    );
  }

  AppEntry copy() => AppEntry.fromJson(
        jsonDecode(jsonEncode(toJson())) as Map<String, dynamic>,
      );
}
