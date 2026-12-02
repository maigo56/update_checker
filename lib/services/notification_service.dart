import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/settings.dart';

/// 系统通知服务。
///
/// - Windows：使用 toast 通知（需要 GUID 固定，否则重启后不显示）
/// - Android：使用通知渠道（Android 8+）
///
/// 首次初始化失败（例如未授予通知权限）会降级为「静默无通知」，
/// 不影响程序其它功能。
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _available = false;
  int _nextId = 1;

  /// 初始化通知通道。通常在 `main()` 里调用一次。
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    try {
      if (Platform.isWindows) {
        const windows = WindowsInitializationSettings(
          appName: 'update_checker',
          appUserModelId: 'com.example.updatechecker',
          // 固定 GUID，保证重启后通知仍能正常显示；改动此值会让旧通知失效。
          guid: 'c2d9b4e8-3f2a-4f61-9e3b-8a1b5c7d4e02',
        );
        final ok = await _plugin.initialize(
          const InitializationSettings(windows: windows),
        );
        _available = ok ?? false;
        debugPrint('Windows 通知初始化：$_available');
      } else if (Platform.isAndroid) {
        const android = AndroidInitializationSettings('@mipmap/ic_launcher');
        final ok = await _plugin.initialize(
          const InitializationSettings(android: android),
        );
        _available = ok ?? false;

        if (_available) {
          // Android 13+ 需要运行时申请 POST_NOTIFICATIONS 权限。
          final androidImpl =
              _plugin.resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin>();
          try {
            await androidImpl?.requestNotificationsPermission();
          } catch (e) {
            debugPrint('申请通知权限失败：$e');
          }
        }
        debugPrint('Android 通知初始化：$_available');
      } else {
        _available = false;
      }
    } catch (e) {
      _available = false;
      debugPrint('通知初始化失败：$e');
    }
  }

  bool get available => _available;

  /// 发出「检查完成」通知。
  Future<void> notifyCheckFinished({
    required AppSettings settings,
    required int total,
    required int hasUpdate,
    required int failed,
    required bool cancelled,
  }) async {
    if (!settings.notifications.onCheckFinished) return;
    if (settings.notifications.onlyWhenHasUpdate && hasUpdate == 0) return;
    if (cancelled) return;

    final title = hasUpdate > 0
        ? '发现 $hasUpdate 个应用有新版本'
        : '所有应用已是最新';
    final body = failed > 0
        ? '共检查 $total 个应用，$failed 个检查失败。点击查看详情。'
        : '共检查 $total 个应用。';
    await _show(title, body);
  }

  /// 发出「下载完成」通知。
  Future<void> notifyDownloadFinished({
    required AppSettings settings,
    required String appName,
    required bool success,
    String? error,
  }) async {
    if (!settings.notifications.onDownloadFinished) return;

    final title = success ? '下载完成：$appName' : '下载失败：$appName';
    final body = success ? '文件已保存，可点击应用列表的安装按钮。' : (error ?? '未知错误');
    await _show(title, body);
  }

  /// 发出「规则失效」通知。
  Future<void> notifyRuleBroken({
    required AppSettings settings,
    required String appName,
    required int consecutiveFailures,
  }) async {
    if (!settings.notifications.onRuleBroken) return;
    if (consecutiveFailures < 3) return;
    await _show(
      '规则可能失效：$appName',
      '连续 $consecutiveFailures 次检查失败，建议到应用设置里检查抓取规则。',
    );
  }

  Future<void> _show(String title, String body) async {
    if (!_available) return;
    final id = _nextId++;
    try {
      if (Platform.isWindows) {
        await _plugin.show(
          id,
          title,
          body,
          const NotificationDetails(
            windows: WindowsNotificationDetails(),
          ),
        );
      } else if (Platform.isAndroid) {
        const details = NotificationDetails(
          android: AndroidNotificationDetails(
            'update_checker_default',
            '更新检查',
            channelDescription: '检查更新、下载完成、规则失效等通知',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
        );
        await _plugin.show(id, title, body, details);
      }
    } catch (e) {
      debugPrint('发送通知失败：$e');
    }
  }
}
