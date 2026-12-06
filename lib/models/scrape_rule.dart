import 'dart:convert';

import 'extractor.dart';

/// 单个字段的定位信息。
///
/// 三层兜底：cssSelector 优先；cssSelector + nth 用于同选择器出现多次；
/// textHash 用于页面轻微变动时校验是否还是同一处。
class FieldLocator {
  String cssSelector;
  int nth;
  String textHash;
  Extractor extractor;

  FieldLocator({
    this.cssSelector = '',
    this.nth = 0,
    this.textHash = '',
    Extractor? extractor,
  }) : extractor = extractor ?? Extractor();

  bool get configured => cssSelector.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'cssSelector': cssSelector,
        'nth': nth,
        'textHash': textHash,
        'extractor': extractor.toJson(),
      };

  factory FieldLocator.fromJson(Map<String, dynamic>? j) {
    if (j == null) return FieldLocator();
    return FieldLocator(
      cssSelector: (j['cssSelector'] as String?) ?? '',
      nth: (j['nth'] as num?)?.toInt() ?? 0,
      textHash: (j['textHash'] as String?) ?? '',
      extractor: Extractor.fromJson(
        j['extractor'] is Map
            ? Map<String, dynamic>.from(j['extractor'] as Map)
            : null,
      ),
    );
  }

  FieldLocator copy() => FieldLocator(
        cssSelector: cssSelector,
        nth: nth,
        textHash: textHash,
        extractor: extractor.copy(),
      );
}

/// 下载链接的获取方式。
enum DownloadLinkMode {
  /// 从初筛 HTML 标签或其子孙里的 <a href> 中挑选一个。
  anchor,

  /// 使用通用匹配（简易/正则）从文本中抽取。
  generic,
}

String downloadLinkModeToString(DownloadLinkMode m) =>
    m == DownloadLinkMode.generic ? 'generic' : 'anchor';

DownloadLinkMode downloadLinkModeFromString(String? s) =>
    s == 'generic' ? DownloadLinkMode.generic : DownloadLinkMode.anchor;

/// 下载链接定位：在 FieldLocator 基础上额外区分 anchor / generic。
class DownloadLinkLocator {
  DownloadLinkMode mode;
  FieldLocator base;

  /// anchor 模式下，从候选 <a> 列表中选择的索引（默认 0）。
  int selectedAnchorIndex;

  DownloadLinkLocator({
    this.mode = DownloadLinkMode.anchor,
    FieldLocator? base,
    this.selectedAnchorIndex = 0,
  }) : base = base ?? FieldLocator();

  Map<String, dynamic> toJson() => {
        'mode': downloadLinkModeToString(mode),
        'base': base.toJson(),
        'selectedAnchorIndex': selectedAnchorIndex,
      };

  factory DownloadLinkLocator.fromJson(Map<String, dynamic>? j) {
    if (j == null) return DownloadLinkLocator();
    return DownloadLinkLocator(
      mode: downloadLinkModeFromString(j['mode'] as String?),
      base: FieldLocator.fromJson(
        j['base'] is Map
            ? Map<String, dynamic>.from(j['base'] as Map)
            : null,
      ),
      selectedAnchorIndex: (j['selectedAnchorIndex'] as num?)?.toInt() ?? 0,
    );
  }

  DownloadLinkLocator copy() => DownloadLinkLocator(
        mode: mode,
        base: base.copy(),
        selectedAnchorIndex: selectedAnchorIndex,
      );
}

/// 一个应用的完整抓取规则。
class ScrapeRule {
  /// 抓取的目标页面 URL（通常是下载页/发布页）。
  String pageUrl;

  FieldLocator appName;
  FieldLocator version;

  /// 更新日期为可选字段。
  FieldLocator updateDate;

  DownloadLinkLocator downloadLink;

  /// 可选：SHA256 与文件大小。
  FieldLocator sha256;
  FieldLocator fileSize;

  /// 可选：页面加载后等待毫秒数（SPA 用），默认 0。
  int waitAfterLoadMs;

  /// 抓取前需要依次执行的事件（例如点开「显示更多」按钮）。
  /// 为空表示直接抓取。
  List<TriggerEvent> triggerEvents;

  ScrapeRule({
    this.pageUrl = '',
    FieldLocator? appName,
    FieldLocator? version,
    FieldLocator? updateDate,
    DownloadLinkLocator? downloadLink,
    FieldLocator? sha256,
    FieldLocator? fileSize,
    this.waitAfterLoadMs = 0,
    List<TriggerEvent>? triggerEvents,
  })  : triggerEvents = triggerEvents ?? <TriggerEvent>[],
        appName = appName ?? FieldLocator(),
        version = version ?? FieldLocator(),
        updateDate = updateDate ?? FieldLocator(),
        downloadLink = downloadLink ?? DownloadLinkLocator(),
        sha256 = sha256 ?? FieldLocator(),
        fileSize = fileSize ?? FieldLocator();

  Map<String, dynamic> toJson() => {
        'pageUrl': pageUrl,
        'appName': appName.toJson(),
        'version': version.toJson(),
        'updateDate': updateDate.toJson(),
        'downloadLink': downloadLink.toJson(),
        'sha256': sha256.toJson(),
        'fileSize': fileSize.toJson(),
        'waitAfterLoadMs': waitAfterLoadMs,
        'triggerEvents': triggerEvents.map((e) => e.toJson()).toList(),
      };

  factory ScrapeRule.fromJson(Map<String, dynamic>? j) {
    if (j == null) return ScrapeRule();
    Map<String, dynamic>? m(Object? v) =>
        v is Map ? Map<String, dynamic>.from(v) : null;
    return ScrapeRule(
      pageUrl: (j['pageUrl'] as String?) ?? '',
      appName: FieldLocator.fromJson(m(j['appName'])),
      version: FieldLocator.fromJson(m(j['version'])),
      updateDate: FieldLocator.fromJson(m(j['updateDate'])),
      downloadLink: DownloadLinkLocator.fromJson(m(j['downloadLink'])),
      sha256: FieldLocator.fromJson(m(j['sha256'])),
      fileSize: FieldLocator.fromJson(m(j['fileSize'])),
      waitAfterLoadMs: (j['waitAfterLoadMs'] as num?)?.toInt() ?? 0,
      triggerEvents: ((j['triggerEvents'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => TriggerEvent.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  String encode() => jsonEncode(toJson());

  static ScrapeRule decode(String? s) {
    if (s == null || s.trim().isEmpty) return ScrapeRule();
    try {
      final j = jsonDecode(s);
      if (j is Map) return ScrapeRule.fromJson(Map<String, dynamic>.from(j));
      return ScrapeRule();
    } catch (_) {
      return ScrapeRule();
    }
  }

  ScrapeRule copy() => ScrapeRule(
        pageUrl: pageUrl,
        appName: appName.copy(),
        version: version.copy(),
        updateDate: updateDate.copy(),
        downloadLink: downloadLink.copy(),
        sha256: sha256.copy(),
        fileSize: fileSize.copy(),
        waitAfterLoadMs: waitAfterLoadMs,
        triggerEvents: triggerEvents.map((e) => e.copy()).toList(),
      );
}

/// 抓取前需要执行的一个事件。
enum TriggerEventType { click, mouseover, focus, custom }

String triggerEventTypeToString(TriggerEventType t) {
  switch (t) {
    case TriggerEventType.mouseover:
      return 'mouseover';
    case TriggerEventType.focus:
      return 'focus';
    case TriggerEventType.custom:
      return 'custom';
    case TriggerEventType.click:
    default:
      return 'click';
  }
}

TriggerEventType triggerEventTypeFromString(String? s) {
  switch (s) {
    case 'mouseover':
      return TriggerEventType.mouseover;
    case 'focus':
      return TriggerEventType.focus;
    case 'custom':
      return TriggerEventType.custom;
    case 'click':
    default:
      return TriggerEventType.click;
  }
}

class TriggerEvent {
  /// 目标元素的选择器。
  String selector;

  /// 该选择器匹配到多个元素时，选中第几个（从 0 开始）。
  int nth;

  /// 事件类型。
  TriggerEventType type;

  /// type == custom 时执行的 JS 片段。
  String customJs;

  /// 执行后等待多少毫秒再继续下一个事件。
  int waitAfterMs;

  TriggerEvent({
    this.selector = '',
    this.nth = 0,
    this.type = TriggerEventType.click,
    this.customJs = '',
    this.waitAfterMs = 300,
  });

  Map<String, dynamic> toJson() => {
        'selector': selector,
        'nth': nth,
        'type': triggerEventTypeToString(type),
        'customJs': customJs,
        'waitAfterMs': waitAfterMs,
      };

  factory TriggerEvent.fromJson(Map<String, dynamic> j) => TriggerEvent(
        selector: (j['selector'] as String?) ?? '',
        nth: (j['nth'] as num?)?.toInt() ?? 0,
        type: triggerEventTypeFromString(j['type'] as String?),
        customJs: (j['customJs'] as String?) ?? '',
        waitAfterMs: (j['waitAfterMs'] as num?)?.toInt() ?? 300,
      );

  TriggerEvent copy() => TriggerEvent(
        selector: selector,
        nth: nth,
        type: type,
        customJs: customJs,
        waitAfterMs: waitAfterMs,
      );
}

/// 规则模板。
class RuleTemplate {
  final String id;
  String name;
  ScrapeRule rule;
  final DateTime createdAt;

  RuleTemplate({
    required this.id,
    required this.name,
    required this.rule,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'rule': rule.toJson(),
        'createdAt': createdAt.toIso8601String(),
      };

  factory RuleTemplate.fromJson(Map<String, dynamic> j) => RuleTemplate(
        id: (j['id'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        rule: ScrapeRule.fromJson(
          j['rule'] is Map
              ? Map<String, dynamic>.from(j['rule'] as Map)
              : null,
        ),
        createdAt: DateTime.tryParse((j['createdAt'] as String?) ?? '') ??
            DateTime.now(),
      );

  RuleTemplate copy() => RuleTemplate(
        id: id,
        name: name,
        rule: rule.copy(),
        createdAt: createdAt,
      );
}
