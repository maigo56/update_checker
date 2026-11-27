import 'dart:convert';

/// 版本比较模式。
enum VersionCompareMode {
  /// 语义化比较：去前导 v，按 . 拆分逐段比较，非数字段按字符串比较。
  semantic,

  /// 字符串不等即视为新版（两边 trim 后不相等则有新版）。
  stringDiff,

  /// 先用正则从原始文本提取版本号，再做语义化比较。
  regexThenSemantic,
}

VersionCompareMode versionCompareModeFromString(String? s) {
  switch (s) {
    case 'stringDiff':
      return VersionCompareMode.stringDiff;
    case 'regexThenSemantic':
      return VersionCompareMode.regexThenSemantic;
    case 'semantic':
    default:
      return VersionCompareMode.semantic;
  }
}

String versionCompareModeToString(VersionCompareMode m) {
  switch (m) {
    case VersionCompareMode.stringDiff:
      return 'stringDiff';
    case VersionCompareMode.regexThenSemantic:
      return 'regexThenSemantic';
    case VersionCompareMode.semantic:
      return 'semantic';
  }
}

/// 从原始文本中按正则提取第一段版本号（优先取第一个 capture group）。
String extractByRegex(String raw, String pattern) {
  try {
    final re = RegExp(pattern, multiLine: true, caseSensitive: false);
    final m = re.firstMatch(raw);
    if (m == null) return '';
    if (m.groupCount >= 1 && m.group(1) != null) {
      return m.group(1)!.trim();
    }
    return m.group(0)!.trim();
  } catch (_) {
    return '';
  }
}

/// 规范化版本号字符串：去首尾空白、去前导 v/V。
String normalizeVersion(String s) {
  var t = s.trim();
  if (t.isEmpty) return t;
  if (t.length > 1 && (t[0] == 'v' || t[0] == 'V')) {
    t = t.substring(1);
  }
  return t.trim();
}

/// 语义化比较两个已规范化的版本号。
/// 返回 >0 表示 a 比 b 新；<0 表示 a 比 b 旧；0 表示相等。
int compareSemantic(String a, String b) {
  final pa = _splitParts(a);
  final pb = _splitParts(b);
  final n = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < n; i++) {
    final sa = i < pa.length ? pa[i] : '0';
    final sb = i < pb.length ? pb[i] : '0';
    final na = int.tryParse(sa);
    final nb = int.tryParse(sb);
    if (na != null && nb != null) {
      if (na != nb) return na.compareTo(nb);
    } else {
      final c = sa.compareTo(sb);
      if (c != 0) return c;
    }
  }
  return 0;
}

List<String> _splitParts(String s) {
  final cleaned = s.replaceAll(RegExp(r'[\s_\-\+]'), '.');
  return cleaned
      .split('.')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

/// 判断官网版本是否比已安装版本更新。
///
/// - [siteRaw] 为页面抓到的原始文本（未做任何加工）
/// - [installed] 为系统读到的已安装版本（可能为空字符串表示未知）
/// - [mode] 版本比较模式
/// - [regexPattern] 当 mode == regexThenSemantic 时使用的正则
///
/// 返回 true 表示「官网有比已安装更新的版本」。
/// 若 [installed] 为空（未安装 / 未知），一律返回 true（有可下载的版本即算有更新）。
bool isSiteNewer({
  required String siteRaw,
  required String installed,
  required VersionCompareMode mode,
  String regexPattern = '',
}) {
  final siteTrim = siteRaw.trim();
  if (siteTrim.isEmpty) return false;

  final installedTrim = installed.trim();
  if (installedTrim.isEmpty) return true;

  switch (mode) {
    case VersionCompareMode.stringDiff:
      return siteTrim != installedTrim;
    case VersionCompareMode.regexThenSemantic:
      final extracted = extractByRegex(siteTrim, regexPattern);
      if (extracted.isEmpty) return false;
      return compareSemantic(
            normalizeVersion(extracted),
            normalizeVersion(installedTrim),
          ) >
          0;
    case VersionCompareMode.semantic:
      return compareSemantic(
            normalizeVersion(siteTrim),
            normalizeVersion(installedTrim),
          ) >
          0;
  }
}

/// 便于存储到 JSON 的版本快照。
class VersionSnapshot {
  final String siteRaw;
  final String siteNormalized;
  final String installedRaw;
  final String installedNormalized;
  final bool hasUpdate;

  const VersionSnapshot({
    required this.siteRaw,
    required this.siteNormalized,
    required this.installedRaw,
    required this.installedNormalized,
    required this.hasUpdate,
  });

  Map<String, dynamic> toJson() => {
        'siteRaw': siteRaw,
        'siteNormalized': siteNormalized,
        'installedRaw': installedRaw,
        'installedNormalized': installedNormalized,
        'hasUpdate': hasUpdate,
      };

  static VersionSnapshot fromJson(Map<String, dynamic> j) => VersionSnapshot(
        siteRaw: (j['siteRaw'] as String?) ?? '',
        siteNormalized: (j['siteNormalized'] as String?) ?? '',
        installedRaw: (j['installedRaw'] as String?) ?? '',
        installedNormalized: (j['installedNormalized'] as String?) ?? '',
        hasUpdate: (j['hasUpdate'] as bool?) ?? false,
      );

  @override
  String toString() => jsonEncode(toJson());
}
