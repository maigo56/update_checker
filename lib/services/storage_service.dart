import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../models/app_entry.dart';
import '../models/scrape_rule.dart';
import '../models/settings.dart';
import '../utils/path_util.dart';

/// 存储快照：data.json 的整体结构。
class StorageSnapshot {
  final List<AppEntry> apps;
  final List<RuleTemplate> templates;
  final AppSettings settings;

  StorageSnapshot({
    required this.apps,
    required this.templates,
    required this.settings,
  });

  Map<String, dynamic> toJson() => {
        'version': 1,
        'apps': apps.map((e) => e.toJson()).toList(),
        'templates': templates.map((e) => e.toJson()).toList(),
        'settings': settings.toJson(),
      };

  factory StorageSnapshot.fromJson(Map<String, dynamic> j) {
    final apps = ((j['apps'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => AppEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final templates = ((j['templates'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => RuleTemplate.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final settings = AppSettings.fromJson(
      j['settings'] is Map
          ? Map<String, dynamic>.from(j['settings'] as Map)
          : null,
    );
    return StorageSnapshot(
      apps: apps,
      templates: templates,
      settings: settings,
    );
  }
}

/// 全局存储服务。
///
/// 职责：
/// - 启动时加载 data.json（不存在则创建默认）
/// - 保存时先备份旧文件（带时间戳），再原子写入新文件
/// - 变更后通过 ChangeNotifier 通知 UI 刷新
/// - 提供导出/导入（单个 JSON）
class StorageService extends ChangeNotifier {
  List<AppEntry> _apps = [];
  List<RuleTemplate> _templates = [];
  AppSettings _settings = AppSettings();

  bool _initialized = false;
  bool _dirty = false;
  Timer? _debounce;
  Timer? _backupTimer;

  /// 上一次 apply 的 summary（用于备份文件名）。
  String _lastSummary = '';

  bool get initialized => _initialized;
  List<AppEntry> get apps => List.unmodifiable(_apps);
  List<RuleTemplate> get templates => List.unmodifiable(_templates);
  AppSettings get settings => _settings;

  /// 收集当前所有分组标签。
  /// 顺序规则：先按 settings.groupOrder 中出现的顺序；
  /// 未在 groupOrder 中的分组按首次出现顺序追加到末尾。
  List<String> get groups {
    final firstSeen = <String>[];
    final seenSet = <String>{};
    for (final a in _apps) {
      final g = a.group.trim();
      if (g.isNotEmpty && seenSet.add(g)) {
        firstSeen.add(g);
      }
    }
    if (firstSeen.isEmpty) return const [];
    final order = _settings.groupOrder;
    final result = <String>[];
    final picked = <String>{};
    for (final g in order) {
      if (seenSet.contains(g) && picked.add(g)) {
        result.add(g);
      }
    }
    for (final g in firstSeen) {
      if (picked.add(g)) result.add(g);
    }
    return result;
  }

  /// 把分组从 [from] 移到 [to]（索引基于当前 [groups] 顺序）。
  Future<void> moveGroup(int from, int to) async {
    final current = groups;
    if (from < 0 || from >= current.length) return;
    if (to < 0 || to >= current.length) return;
    if (from == to) return;
    final list = List<String>.of(current);
    final item = list.removeAt(from);
    list.insert(to, item);
    final next = _settings.copy()..groupOrder = list;
    _settings = next;
    await saveNow(summary: '调整分组顺序');
  }

  // ============ 生命周期 ============

  Future<void> init() async {
    if (_initialized) return;
    try {
      await PathUtil.ensureDir(await PathUtil.dataDir());
      await PathUtil.ensureDir(await PathUtil.backupDir());
      await PathUtil.ensureDir(await PathUtil.tempDir());
      await _load();
    } catch (e) {
      _apps = [];
      _templates = [];
      _settings = AppSettings();
      debugPrint('StorageService.init 失败：$e');
    }
    _initialized = true;
    // 首次启动立即落盘一次，确保目录结构完整。
    if (_dirty) {
      await _writeNow();
    }
    notifyListeners();
  }

  Future<void> _load() async {
    final filePath = await PathUtil.dataFile();
    final file = File(filePath);
    if (!await file.exists()) {
      _apps = [];
      _templates = [];
      _settings = AppSettings();
      _dirty = true;
      return;
    }
    final text = await file.readAsString();
    if (text.trim().isEmpty) {
      _apps = [];
      _templates = [];
      _settings = AppSettings();
      _dirty = true;
      return;
    }
    final decoded = jsonDecode(text);
    if (decoded is! Map) throw const FormatException('data.json 不是对象');
    final snap = StorageSnapshot.fromJson(Map<String, dynamic>.from(decoded));
    _apps = snap.apps;
    _templates = snap.templates;
    _settings = snap.settings;
  }

  // ============ 保存（防抖 + 备份 + 原子写） ============

  /// 设置本次保存的 summary（用于备份文件名）。
  void setSummary(String s) {
    _lastSummary = s.trim();
  }

  /// 标记有变化并安排一次保存（250ms 防抖）。
  void saveDebounced({String summary = ''}) {
    if (summary.isNotEmpty) _lastSummary = summary;
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      _writeNow();
    });
    notifyListeners();
  }

  /// 立刻保存（用于退出前或手动触发）。
  Future<void> saveNow({String summary = ''}) async {
    if (summary.isNotEmpty) _lastSummary = summary;
    _debounce?.cancel();
    _dirty = true;
    await _writeNow();
    notifyListeners();
  }

  Future<void> _writeNow() async {
    if (!_dirty) return;
    _dirty = false;
    final filePath = await PathUtil.dataFile();
    await PathUtil.ensureParentOf(filePath);
    try {
      await _backupOld(filePath);
      final snap = StorageSnapshot(
        apps: _apps,
        templates: _templates,
        settings: _settings,
      );
      final jsonStr = const JsonEncoder.withIndent('  ')
          .convert(snap.toJson());
      final tmpPath = '$filePath.tmp';
      await File(tmpPath).writeAsString(jsonStr, flush: true);
      await File(tmpPath).rename(filePath);
    } catch (e) {
      debugPrint('StorageService 写入失败：$e');
      _dirty = true;
    }
  }

  Future<void> _backupOld(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) return;
    try {
      final stat = await file.stat();
      if (stat.size == 0) return;
      final backupDir = await PathUtil.backupDir();
      await PathUtil.ensureDir(backupDir);
      final now = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final ts = '${now.year}${two(now.month)}${two(now.day)}_'
          '${two(now.hour)}${two(now.minute)}${two(now.second)}';
      final safeSummary = _sanitizeForFilename(_lastSummary);
      final name = safeSummary.isEmpty
          ? 'data_$ts.json'
          : 'data_${ts}_$safeSummary.json';
      await file.copy(p.join(backupDir, name));
      // 顺手清理旧备份（保留最近 30 天）。
      _backupTimer?.cancel();
      _backupTimer = Timer(const Duration(milliseconds: 50), () {
        PathUtil.cleanOldFiles(backupDir, 30);
      });
    } catch (e) {
      debugPrint('备份失败（不影响主流程）：$e');
    }
  }

  String _sanitizeForFilename(String s) {
    if (s.isEmpty) return '';
    final cleaned = s.replaceAll(RegExp(r'[\/\\:*?"<>|\[\]]'), '').trim();
    if (cleaned.length > 20) return cleaned.substring(0, 20);
    return cleaned;
  }

  // ============ 应用操作 ============

  void addApp(AppEntry entry, {bool save = true}) {
    _apps.add(entry);
    if (save) saveDebounced(summary: '添加应用：${entry.name}');
  }

  void updateApp(AppEntry entry, {bool save = true}) {
    final idx = _apps.indexWhere((e) => e.id == entry.id);
    if (idx < 0) return;
    entry.touch();
    _apps[idx] = entry;
    if (save) saveDebounced(summary: '更新应用：${entry.name}');
  }

  void replaceAppInPlace(AppEntry entry) {
    final idx = _apps.indexWhere((e) => e.id == entry.id);
    if (idx < 0) return;
    _apps[idx] = entry;
    notifyListeners();
  }

  void removeApp(String id, {bool save = true}) {
    _apps.removeWhere((e) => e.id == id);
    if (save) saveDebounced(summary: '删除应用');
  }

  void moveApp(int from, int to) {
    if (from < 0 || from >= _apps.length) return;
    if (to < 0 || to >= _apps.length) return;
    final entry = _apps.removeAt(from);
    _apps.insert(to, entry);
    saveDebounced(summary: '调整应用顺序');
  }

  /// 把属于 [oldName] 的所有应用改到 [newName] 分组。
  /// [newName] 为空表示把所有应用移出该分组（相当于删除分组）。
  /// 返回被改动的应用数量。
  Future<int> renameGroup(String oldName, String newName) async {
    final trimmedOld = oldName.trim();
    if (trimmedOld.isEmpty) return 0;
    final trimmedNew = newName.trim();
    var count = 0;
    for (var i = 0; i < _apps.length; i++) {
      if (_apps[i].group == trimmedOld) {
        _apps[i].group = trimmedNew;
        _apps[i].touch();
        count++;
      }
    }
    if (count > 0) {
      await saveNow(
        summary: trimmedNew.isEmpty
            ? '删除分组：$trimmedOld'
            : '重命名分组：$trimmedOld → $trimmedNew',
      );
    }
    return count;
  }

  /// 删除分组（把组内所有应用变为未分组）。
  Future<int> deleteGroup(String groupName) => renameGroup(groupName, '');

  AppEntry? findApp(String id) {
    for (final a in _apps) {
      if (a.id == id) return a;
    }
    return null;
  }

  // ============ 模板操作 ============

  void addTemplate(RuleTemplate tpl) {
    _templates.add(tpl);
    saveDebounced(summary: '保存模板：${tpl.name}');
  }

  void updateTemplate(RuleTemplate tpl) {
    final idx = _templates.indexWhere((t) => t.id == tpl.id);
    if (idx < 0) return;
    _templates[idx] = tpl;
    saveDebounced(summary: '更新模板：${tpl.name}');
  }

  void removeTemplate(String id) {
    _templates.removeWhere((t) => t.id == id);
    saveDebounced(summary: '删除模板');
  }

  RuleTemplate? findTemplate(String id) {
    for (final t in _templates) {
      if (t.id == id) return t;
    }
    return null;
  }

  // ============ 全局设置 ============

  void updateSettings(AppSettings s, {String summary = '更新全局设置'}) {
    _settings = s;
    saveDebounced(summary: summary);
  }

  // ============ 导出 / 导入 ============

  /// 导出为单个 JSON 字符串。
  String exportToJson() {
    final snap = StorageSnapshot(
      apps: _apps,
      templates: _templates,
      settings: _settings,
    );
    return const JsonEncoder.withIndent('  ').convert(snap.toJson());
  }

  /// 从 JSON 字符串导入。
  ///
  /// [replaceAll] 为 true 时整体替换，否则把 apps/templates 追加到现有列表。
  /// 返回错误信息，成功时返回 null。
  Future<String?> importFromJson(
    String text, {
    bool replaceAll = false,
  }) async {
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) return 'JSON 顶层不是对象';
      final snap = StorageSnapshot.fromJson(Map<String, dynamic>.from(decoded));
      if (replaceAll) {
        _apps = snap.apps;
        _templates = snap.templates;
        _settings = snap.settings;
      } else {
        final existingAppIds = _apps.map((e) => e.id).toSet();
        for (final a in snap.apps) {
          if (!existingAppIds.contains(a.id)) {
            _apps.add(a);
          }
        }
        final existingTplIds = _templates.map((t) => t.id).toSet();
        for (final t in snap.templates) {
          if (!existingTplIds.contains(t.id)) {
            _templates.add(t);
          }
        }
      }
      await saveNow(summary: '导入数据');
      return null;
    } catch (e) {
      return '导入失败：$e';
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _backupTimer?.cancel();
    super.dispose();
  }
}
