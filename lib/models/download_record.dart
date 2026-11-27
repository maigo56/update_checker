/// 下载文件类型。
enum DownloadedFileKind {
  /// 安装包：exe / msi / apk 等。
  installer,

  /// 压缩包：zip / 7z / tar.gz / rar 等。
  archive,

  /// 其它（例如直接下载的 .jar / .bin 等），按原样保留。
  other,
}

String downloadedFileKindToString(DownloadedFileKind k) {
  switch (k) {
    case DownloadedFileKind.installer:
      return 'installer';
    case DownloadedFileKind.archive:
      return 'archive';
    case DownloadedFileKind.other:
      return 'other';
  }
}

DownloadedFileKind downloadedFileKindFromString(String? s) {
  switch (s) {
    case 'archive':
      return DownloadedFileKind.archive;
    case 'other':
      return DownloadedFileKind.other;
    case 'installer':
    default:
      return DownloadedFileKind.installer;
  }
}

/// 根据扩展名推断文件类型。
DownloadedFileKind inferFileKind(String fileName) {
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.zip') ||
      lower.endsWith('.7z') ||
      lower.endsWith('.rar') ||
      lower.endsWith('.tar') ||
      lower.endsWith('.tar.gz') ||
      lower.endsWith('.tgz') ||
      lower.endsWith('.gz')) {
    return DownloadedFileKind.archive;
  }
  if (lower.endsWith('.exe') ||
      lower.endsWith('.msi') ||
      lower.endsWith('.apk') ||
      lower.endsWith('.dmg') ||
      lower.endsWith('.pkg') ||
      lower.endsWith('.deb')) {
    return DownloadedFileKind.installer;
  }
  return DownloadedFileKind.other;
}

/// SHA256 校验状态。
enum HashCheckStatus {
  /// 未配置 SHA256 规则，未做校验。
  notConfigured,

  /// 已校验，结果一致。
  passed,

  /// 已校验，结果不一致。
  failed,

  /// 校验过程中发生错误（例如网络问题拿不到官方哈希）。
  error,
}

String hashCheckStatusToString(HashCheckStatus s) {
  switch (s) {
    case HashCheckStatus.passed:
      return 'passed';
    case HashCheckStatus.failed:
      return 'failed';
    case HashCheckStatus.error:
      return 'error';
    case HashCheckStatus.notConfigured:
      return 'notConfigured';
  }
}

HashCheckStatus hashCheckStatusFromString(String? s) {
  switch (s) {
    case 'passed':
      return HashCheckStatus.passed;
    case 'failed':
      return HashCheckStatus.failed;
    case 'error':
      return HashCheckStatus.error;
    case 'notConfigured':
    default:
      return HashCheckStatus.notConfigured;
  }
}

/// 一次下载记录。
class DownloadRecord {
  /// 下载时的官网版本号（原样保存，可能是 '3.2.1' 或 'v3.2.1 发布'）。
  final String version;

  /// 下载完成时间。
  final DateTime downloadedAt;

  /// 文件名（不含目录）。
  final String fileName;

  /// 完整路径（绝对路径）。
  final String filePath;

  /// 文件大小（字节）。
  final int fileSizeBytes;

  /// 计算出的实际 SHA256（小写十六进制）。
  final String actualSha256;

  /// 网页上抓到的官方 SHA256（可能为空）。
  final String expectedSha256;

  /// 校验状态。
  final HashCheckStatus hashStatus;

  /// 文件类型。
  final DownloadedFileKind kind;

  DownloadRecord({
    required this.version,
    required this.downloadedAt,
    required this.fileName,
    required this.filePath,
    required this.fileSizeBytes,
    required this.actualSha256,
    required this.expectedSha256,
    required this.hashStatus,
    required this.kind,
  });

  Map<String, dynamic> toJson() => {
        'version': version,
        'downloadedAt': downloadedAt.toIso8601String(),
        'fileName': fileName,
        'filePath': filePath,
        'fileSizeBytes': fileSizeBytes,
        'actualSha256': actualSha256,
        'expectedSha256': expectedSha256,
        'hashStatus': hashCheckStatusToString(hashStatus),
        'kind': downloadedFileKindToString(kind),
      };

  factory DownloadRecord.fromJson(Map<String, dynamic> j) => DownloadRecord(
        version: (j['version'] as String?) ?? '',
        downloadedAt:
            DateTime.tryParse((j['downloadedAt'] as String?) ?? '') ??
                DateTime.now(),
        fileName: (j['fileName'] as String?) ?? '',
        filePath: (j['filePath'] as String?) ?? '',
        fileSizeBytes: (j['fileSizeBytes'] as num?)?.toInt() ?? 0,
        actualSha256: (j['actualSha256'] as String?) ?? '',
        expectedSha256: (j['expectedSha256'] as String?) ?? '',
        hashStatus: hashCheckStatusFromString(j['hashStatus'] as String?),
        kind: downloadedFileKindFromString(j['kind'] as String?),
      );

  /// 简短展示用：`3.2.1`
  String get shortVersion => version.trim();

  /// 简短展示用：`2024-11-20 14:35`
  String get shortDate {
    String two(int v) => v.toString().padLeft(2, '0');
    final d = downloadedAt;
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }
}
