import 'dart:io';

import 'package:crypto/crypto.dart';

/// 文件哈希与大小工具。
class HashingUtil {
  /// 流式计算文件 SHA256，返回小写十六进制字符串。
  /// 读取失败时抛异常，由调用方处理。
  static Future<String> sha256OfFile(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('文件不存在', filePath);
    }
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  /// 读取文件大小（字节）。文件不存在时返回 -1。
  static Future<int> fileSizeBytes(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) return -1;
    final st = await file.stat();
    return st.size;
  }

  /// 比较实际 SHA256 与官方 SHA256 是否一致（忽略大小写、忽略空白）。
  /// 任一方为空时返回 false。
  static bool sha256Matches(String actual, String expected) {
    final a = _normalizeHex(actual);
    final e = _normalizeHex(expected);
    if (a.isEmpty || e.isEmpty) return false;
    return a == e;
  }

  /// 从一段文本里提取第一个 64 位十六进制哈希（有些页面会显示
  /// `SHA256: abc...`，调用方可以先提取再比对）。找不到返回空串。
  static String extractSha256FromText(String text) {
    final re = RegExp(r'[a-fA-F0-9]{64}');
    final m = re.firstMatch(text);
    return m?.group(0) ?? '';
  }

  static String _normalizeHex(String s) {
    final cleaned = s.replaceAll(RegExp(r'[^0-9a-fA-F]'), '').toLowerCase();
    return cleaned;
  }

  /// 把字节数格式化成易读形式：`1.2 MB`。
  static String formatBytes(int bytes) {
    if (bytes < 0) return '未知';
    if (bytes < 1024) return '$bytes B';
    const units = ['KB', 'MB', 'GB', 'TB'];
    var value = bytes / 1024.0;
    var unitIndex = 0;
    while (value >= 1024 && unitIndex < units.length - 1) {
      value /= 1024;
      unitIndex++;
    }
    final fixed = value >= 100 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
    return '$fixed ${units[unitIndex]}';
  }

  /// 解析人类可读的大小字符串（如 `1.2 MB` / `1024 KB`），返回字节数。
  /// 解析失败返回 -1。
  static int parseSizeText(String text) {
    final m = RegExp(
      r'([0-9]+(?:\.[0-9]+)?)\s*(B|KB|MB|GB|TB|K|M|G|T)?',
      caseSensitive: false,
    ).firstMatch(text.trim());
    if (m == null) return -1;
    final numPart = double.tryParse(m.group(1) ?? '');
    if (numPart == null) return -1;
    var unit = (m.group(2) ?? 'B').toUpperCase();
    if (unit == 'K') unit = 'KB';
    if (unit == 'M') unit = 'MB';
    if (unit == 'G') unit = 'GB';
    if (unit == 'T') unit = 'TB';
    const factors = <String, int>{
      'B': 1,
      'KB': 1024,
      'MB': 1024 * 1024,
      'GB': 1024 * 1024 * 1024,
      'TB': 1024 * 1024 * 1024 * 1024,
    };
    final factor = factors[unit];
    if (factor == null) return -1;
    return (numPart * factor).round();
  }

  /// 比较两个大小是否一致（允许 ±1% 误差，因为页面可能四舍五入）。
  static bool sizeMatches(int actualBytes, int expectedBytes) {
    if (actualBytes < 0 || expectedBytes <= 0) return false;
    final diff = (actualBytes - expectedBytes).abs();
    final allowed = (expectedBytes * 0.01).ceil();
    return diff <= allowed;
  }
}
