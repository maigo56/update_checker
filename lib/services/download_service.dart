import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/settings.dart';
import '../utils/hashing.dart';
import '../utils/path_util.dart';
import 'logger.dart';
import 'proxy_service.dart';

/// 下载进度回调。
/// [receivedBytes] 已接收字节；[totalBytes] 总字节（-1 表示未知）；
/// [progress] 0.0~1.0（总字节未知时为 0.0）。
typedef DownloadProgressCallback = void Function(
  int receivedBytes,
  int totalBytes,
  double progress,
);

/// 下载取消令牌。
class DownloadCancelToken {
  bool _cancelled = false;
  bool get cancelled => _cancelled;
  void cancel() => _cancelled = true;
}

/// 下载结果。
class DownloadResult {
  final bool success;
  final bool cancelled;
  final String? filePath;
  final int fileSizeBytes;
  final String? sha256;
  final String? error;

  const DownloadResult._({
    required this.success,
    required this.cancelled,
    this.filePath,
    this.fileSizeBytes = 0,
    this.sha256,
    this.error,
  });

  factory DownloadResult.ok({
    required String filePath,
    required int fileSizeBytes,
    required String sha256,
  }) =>
      DownloadResult._(
        success: true,
        cancelled: false,
        filePath: filePath,
        fileSizeBytes: fileSizeBytes,
        sha256: sha256,
      );

  factory DownloadResult.cancelled() => const DownloadResult._(
        success: false,
        cancelled: true,
      );

  factory DownloadResult.fail(String error) => DownloadResult._(
        success: false,
        cancelled: false,
        error: error,
      );
}

/// 下载服务：流式下载 + 断点续传 + 进度回调 + SHA256。
class DownloadService {
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/122.0.0.0 Safari/537.36';

  /// 下载 [url] 到 [targetPath]。
  ///
  /// 断点续传：若同目录存在 `$targetPath.part` 且非空，会尝试带 Range 续传。
  /// 失败时 `.part` 保留，下次调用可继续。
  static Future<DownloadResult> download({
    required String url,
    required String targetPath,
    required AppSettings settings,
    required bool useGlobalProxy,
    required String ownProxyUrl,
    DownloadProgressCallback? onProgress,
    DownloadCancelToken? cancelToken,
    int? timeoutSeconds,
    bool computeSha256 = true,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      return DownloadResult.fail('下载链接格式错误：$url');
    }

    final timeout = Duration(
      seconds: timeoutSeconds ?? settings.requestTimeoutSeconds,
    );

    final target = File(targetPath);
    await PathUtil.ensureParentOf(targetPath);

    final partPath = '$targetPath.part';
    final partFile = File(partPath);

    var existingSize = 0;
    if (await partFile.exists()) {
      existingSize = await partFile.length();
    }

    http.Client? client;
    IOSink? sink;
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

      final request = http.Request('GET', uri);
      request.headers['User-Agent'] = _userAgent;
      if (existingSize > 0) {
        request.headers['Range'] = 'bytes=$existingSize-';
      }

      final streamedResp = await client.send(request).timeout(timeout);

      if (streamedResp.statusCode == 416) {
        if (await partFile.exists()) {
          try {
            await partFile.delete();
          } catch (_) {}
        }
        return DownloadResult.fail('服务器拒绝断点续传，请重试');
      }

      final isPartial = streamedResp.statusCode == 206;
      if (streamedResp.statusCode != 200 && !isPartial) {
        return DownloadResult.fail('HTTP ${streamedResp.statusCode}');
      }

      // 服务器不支持 Range 但本地有 part：丢弃旧 part，从头开始。
      if (!isPartial && existingSize > 0) {
        existingSize = 0;
      }

      final contentLengthHeader = streamedResp.headers['content-length'];
      final contentLength = contentLengthHeader != null
          ? int.tryParse(contentLengthHeader) ?? -1
          : -1;
      final totalBytes =
          contentLength > 0 ? contentLength + existingSize : -1;

      final outSink = partFile.openWrite(
        mode: isPartial ? FileMode.append : FileMode.write,
      );
      sink = outSink;

      var received = existingSize;
      onProgress?.call(
        received,
        totalBytes,
        totalBytes > 0 ? received / totalBytes : 0.0,
      );

      await for (final chunk in streamedResp.stream) {
        if (cancelToken?.cancelled == true) {
          await outSink.flush();
          await outSink.close();
          sink = null;
          return DownloadResult.cancelled();
        }
        outSink.add(chunk);
        received += chunk.length;
        onProgress?.call(
          received,
          totalBytes,
          totalBytes > 0 ? received / totalBytes : 0.0,
        );
      }

      await outSink.flush();
      await outSink.close();
      sink = null;

      if (totalBytes > 0 && received < totalBytes) {
        return DownloadResult.fail(
          '下载不完整（$received / $totalBytes 字节），.part 已保留可续传',
        );
      }

      if (await target.exists()) {
        try {
          await target.delete();
        } catch (_) {}
      }
      await partFile.rename(targetPath);

      final size = await target.length();
      var sha = '';
      if (computeSha256) {
        try {
          sha = await HashingUtil.sha256OfFile(targetPath);
        } catch (e) {
          AppLogger.instance.warning('计算 SHA256 失败：$e');
        }
      }

      return DownloadResult.ok(
        filePath: targetPath,
        fileSizeBytes: size,
        sha256: sha,
      );
    } on TimeoutException {
      return DownloadResult.fail('下载超时（${timeout.inSeconds} 秒）');
    } on ProxyUnavailableException catch (e) {
      return DownloadResult.fail(e.message);
    } catch (e) {
      return DownloadResult.fail('下载失败：$e');
    } finally {
      if (sink != null) {
        try {
          await sink.flush();
          await sink.close();
        } catch (_) {}
      }
      client?.close();
    }
  }

  /// 清理某目标文件的未完成 `.part`。
  static Future<void> cleanupPartial(String targetPath) async {
    final partFile = File('$targetPath.part');
    if (await partFile.exists()) {
      try {
        await partFile.delete();
      } catch (_) {}
    }
  }

  /// 从 URL 推断保存文件名。找不到合适的就用 [fallback]。
  static String guessFileName(
    String url, {
    String fallback = 'download',
  }) {
    try {
      final uri = Uri.parse(url);
      final segments = uri.pathSegments;
      if (segments.isNotEmpty) {
        final last = Uri.decodeComponent(segments.last);
        if (last.trim().isNotEmpty && last.contains('.')) return last;
      }
    } catch (_) {}
    return fallback;
  }
}
