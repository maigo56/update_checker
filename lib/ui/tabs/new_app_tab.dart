import 'dart:async';

import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../models/app_entry.dart';
import '../../models/extractor.dart';
import '../../models/scrape_rule.dart';
import '../../services/logger.dart';
import '../../services/storage_service.dart';
import '../../utils/picker_js.dart';
import '../platform/webview_box.dart';
import '../theme.dart';
import '../widgets/element_picker.dart';
import '../widgets/side_filter_panel.dart';

enum NewAppField {
  appName('应用名'),
  version('版本号'),
  updateDate('更新日期'),
  downloadLink('下载链接'),
  sha256('SHA256'),
  fileSize('文件大小');

  const NewAppField(this.label);
  final String label;
}

enum _ConfirmAction { save, back }

class _MatchPickerDialog extends StatefulWidget {
  final String fieldLabel;
  final PickerMatches matches;
  final int initialIndex;

  const _MatchPickerDialog({
    required this.fieldLabel,
    required this.matches,
    required this.initialIndex,
  });

  @override
  State<_MatchPickerDialog> createState() => _MatchPickerDialogState();
}

class _MatchPickerDialogState extends State<_MatchPickerDialog> {
  late int _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialIndex;
    if (_selected < 0 || _selected >= widget.matches.items.length) {
      _selected = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '选择目标元素：${widget.fieldLabel}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                '该选择器在页面上匹配到 ${widget.matches.count} 个元素，'
                '请选择你要提取的是第几个：',
                style: TextStyle(
                  fontSize: 12,
                  color: theme.textTheme.bodyMedium?.color,
                ),
              ),
            ),
            const SizedBox(height: 8),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                itemCount: widget.matches.items.length,
                itemBuilder: (ctx, i) {
                  final item = widget.matches.items[i];
                  final sel = _selected == i;
                  return InkWell(
                    onTap: () => setState(() => _selected = i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: sel
                            ? theme.colorScheme.primary.withAlpha(20)
                            : null,
                        border: Border(
                          bottom: BorderSide(color: theme.dividerColor),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 30,
                            child: Text(
                              '#${i + 1}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: sel
                                    ? theme.colorScheme.primary
                                    : theme.disabledColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.text.isEmpty
                                      ? '（无文本）'
                                      : item.text,
                                  style: const TextStyle(fontSize: 12),
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '<${item.tag}>',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: theme.disabledColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, _selected),
                    child: const Text('选这个'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class NewAppTab extends StatefulWidget {
  final int tabId;
  final VoidCallback onFinished;

  const NewAppTab({
    super.key,
    required this.tabId,
    required this.onFinished,
  });

  @override
  State<NewAppTab> createState() => _NewAppTabState();
}

class _NewAppTabState extends State<NewAppTab> {
  final _urlCtrl = TextEditingController();
  final _nameOverrideCtrl = TextEditingController();
  final _groupCtrl = TextEditingController();
  final _overlayKey = GlobalKey<ElementPickerOverlayState>();

  WebViewBoxController? _browser;
  bool _pageReady = false;
  bool _hasContent = false;
  int _loadingProgress = 0;
  bool _loading = false;
  bool _locateExpanded = false;
  bool _busy = false;
  String _currentUrl = '';

  NewAppField? _pickingField;
  PickerSelection? _selection;
  Timer? _pollTimer;

  final ScrapeRule _rule = ScrapeRule();

  String? _previewAppName;
  String? _previewVersion;
  String? _previewUpdateDate;
  String? _previewDownloadUrl;
  String? _previewSha256;
  String? _previewFileSize;

  @override
  void initState() {
    super.initState();
    _urlCtrl.text = 'https://';
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _urlCtrl.dispose();
    _nameOverrideCtrl.dispose();
    _groupCtrl.dispose();
    super.dispose();
  }

  // ============ 加载 / 刷新 ============

  String _normalizeUrl(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return '';
    if (t.startsWith('http://') || t.startsWith('https://')) return t;
    return 'https://$t';
  }

  Future<void> _loadUrl() async {
    final url = _normalizeUrl(_urlCtrl.text);
    if (url.isEmpty) {
      _snack('请输入网址');
      return;
    }
    setState(() {
      _hasContent = false;
      _currentUrl = url;
      _loading = true;
      _loadingProgress = 0;
    });
    await _browser?.load(url);
  }

  Future<void> _refresh() async {
    await _browser?.reload();
  }

  void _onLoadStop(String url) {
    if (!mounted) return;
    final isBlank = url.isEmpty || url == 'about:blank';
    setState(() {
      _loading = false;
      _loadingProgress = 100;
      if (!isBlank) {
        _pageReady = true;
        _hasContent = true;
        _currentUrl = url;
        final text = _urlCtrl.text.trim();
        if (text.isEmpty || text == 'https://' || text == 'about:blank') {
          _urlCtrl.text = url;
        }
      }
    });
    _browser?.evalJs(PickerJs.install);
  }

  // ============ 拾取流程 ============

  Future<void> _startPicking(NewAppField field) async {
    if (_browser == null) {
      _snack('浏览器尚未就绪，请稍候');
      return;
    }
    if (!_hasContent) {
      _snack('请先在上方地址栏输入网址并点击加载');
      return;
    }
    await _browser!.evalJs(PickerJs.install);
    await _browser!.evalJs('window.ucStart();');
    setState(() {
      _pickingField = field;
      _selection = null;
    });
    _startPolling();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 200), (_) async {
      if (_pickingField == null) return;
      final raw = await _browser?.evalJs('window.ucInfo();');
      final sel = PickerJs.parseSelection(raw);
      if (sel == null || !mounted) return;
      if (_selection == null || _selection!.selector != sel.selector) {
        setState(() => _selection = sel);
      }
    });
  }

  Future<void> _stopPicking() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    await _browser?.evalJs('window.ucStop();');
    if (mounted) {
      setState(() {
        _pickingField = null;
        _selection = null;
      });
    }
  }

  Future<void> _navigate(String jsCall) async {
    final raw = await _browser?.evalJs(jsCall);
    final sel = PickerJs.parseSelection(raw);
    if (!mounted) return;
    if (sel == null) {
      _overlayKey.currentState?.flashInvalid();
      return;
    }
    setState(() => _selection = sel);
  }

  Future<void> _confirmPick() async {
    final field = _pickingField;
    final sel = _selection;
    if (field == null || sel == null) {
      _snack('请先在网页上点选一个元素');
      return;
    }

    final matchesRaw = await _browser?.evalJs(
      PickerJs.buildListMatchesScript(sel.selector),
    );
    final matches = PickerJs.parseMatches(matchesRaw);

    if (matches == null) {
      _snack('无法扫描页面上的匹配元素，请重试');
      return;
    }
    if (matches.count == 0) {
      _snack('当前选择器在页面上匹配不到元素，请重新拾取');
      return;
    }

    var effectiveSel = sel;
    if (matches.count > 1) {
      final picked = await showDialog<int>(
        context: context,
        builder: (ctx) => _MatchPickerDialog(
          fieldLabel: field.label,
          matches: matches,
          initialIndex: sel.nth,
        ),
      );
      if (picked == null) return;

      final newRaw = await _browser?.evalJs(
        PickerJs.buildSelectNthScript(sel.selector, picked),
      );
      final newSel = PickerJs.parseSelection(newRaw);
      if (newSel == null) {
        _snack('无法选中第 ${picked + 1} 个元素');
        return;
      }
      effectiveSel = newSel;
    }

    await _stopPicking();
    await _openSideFilter(field, effectiveSel);
  }

  Future<void> _openSideFilter(
    NewAppField field,
    PickerSelection sel,
  ) async {
    final isDownload = field == NewAppField.downloadLink;
    final existingExtractor = isDownload
        ? (_rule.downloadLink.base.extractor)
        : _fieldLocatorFor(field)?.extractor;
    final initialIdx = isDownload ? _rule.downloadLink.selectedAnchorIndex : 0;

    final result = await showDialog<SideFilterResult>(
      context: context,
      builder: (ctx) => SideFilterPanel(
        fieldLabel: field.label,
        sourceText: sel.text,
        isDownloadLink: isDownload,
        anchors: sel.anchors
            .map((a) => AnchorItemView(absoluteUrl: a.url, text: a.text))
            .toList(),
        initialExtractor: existingExtractor,
        initialAnchorIndex: initialIdx,
      ),
    );

    if (result == null) return;

    // 确认后才写入，避免中途取消导致按钮错误显示为已配置。
    if (isDownload) {
      _rule.downloadLink.base.cssSelector = sel.selector;
      _rule.downloadLink.base.nth = sel.nth;
      _rule.downloadLink.base.textHash = fnv1aHash(sel.text);
      _rule.downloadLink.mode = result.mode;
      _rule.downloadLink.selectedAnchorIndex = result.selectedAnchorIndex;
      if (result.mode == DownloadLinkMode.generic) {
        _rule.downloadLink.base.extractor = result.extractor;
      }
    } else {
      final loc = _fieldLocatorFor(field);
      if (loc != null) {
        loc.cssSelector = sel.selector;
        loc.nth = sel.nth;
        loc.textHash = fnv1aHash(sel.text);
        loc.extractor = result.extractor;
      }
    }

    await _recomputePreviews();
  }

  FieldLocator? _fieldLocatorFor(NewAppField field) {
    switch (field) {
      case NewAppField.appName:
        return _rule.appName;
      case NewAppField.version:
        return _rule.version;
      case NewAppField.updateDate:
        return _rule.updateDate;
      case NewAppField.downloadLink:
        return _rule.downloadLink.base;
      case NewAppField.sha256:
        return _rule.sha256;
      case NewAppField.fileSize:
        return _rule.fileSize;
    }
  }

  // ============ 预览 ============

  Future<void> _recomputePreviews() async {
    final html = await _browser?.getHtml() ?? '';
    if (html.isEmpty) return;
    dom.Document doc;
    try {
      doc = html_parser.parse(html);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _previewAppName = _extract(_rule.appName, doc);
      _previewVersion = _extract(_rule.version, doc);
      _previewUpdateDate = _extract(_rule.updateDate, doc);
      _previewSha256 = _extract(_rule.sha256, doc);
      _previewFileSize = _extract(_rule.fileSize, doc);
      _previewDownloadUrl = _extractDownloadUrl(_rule.downloadLink, doc);
    });
  }

  String? _extract(FieldLocator loc, dom.Document doc) {
    if (!loc.configured) return null;
    try {
      final els = doc.querySelectorAll(loc.cssSelector);
      if (els.isEmpty || loc.nth < 0 || loc.nth >= els.length) return null;
      final raw = els[loc.nth].text.replaceAll(RegExp(r'\s+'), ' ').trim();
      final r = loc.extractor.extract(raw);
      return r.ok ? r.value : null;
    } catch (_) {
      return null;
    }
  }

  String? _extractDownloadUrl(DownloadLinkLocator dl, dom.Document doc) {
    if (!dl.base.configured) return null;
    try {
      final list = doc.querySelectorAll(dl.base.cssSelector);
      if (list.isEmpty || dl.base.nth < 0 || dl.base.nth >= list.length) {
        return null;
      }
      final root = list[dl.base.nth];
      if (dl.mode == DownloadLinkMode.generic) {
        final raw = root.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        final r = dl.base.extractor.extract(raw);
        if (!r.ok) return null;
        return _resolveUrl(_currentUrl, r.value);
      }
      final anchors = <dom.Element>[
        if (root.localName == 'a') root,
        ...root.querySelectorAll('a'),
      ];
      final seen = <String>{};
      final candidates = <String>[];
      for (final a in anchors) {
        final href = (a.attributes['href'] ?? '').trim();
        if (href.isEmpty) continue;
        final lower = href.toLowerCase();
        if (lower.startsWith('#') ||
            lower.startsWith('javascript:') ||
            lower.startsWith('mailto:') ||
            lower.startsWith('tel:')) {
          continue;
        }
        final abs = _resolveUrl(_currentUrl, href);
        if (seen.add(abs)) candidates.add(abs);
      }
      if (dl.selectedAnchorIndex < 0 ||
          dl.selectedAnchorIndex >= candidates.length) {
        return null;
      }
      return candidates[dl.selectedAnchorIndex];
    } catch (_) {
      return null;
    }
  }

  String _resolveUrl(String base, String relative) {
    final r = relative.trim();
    if (r.isEmpty) return '';
    final lower = r.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('ftp://')) {
      return r;
    }
    try {
      return Uri.parse(base).resolve(r).toString();
    } catch (_) {
      return r;
    }
  }

  // ============ 完成 ============

  Future<void> _finish() async {
    if (_busy) return;
    final missing = <String>[];
    if (!_rule.appName.configured) missing.add('应用名');
    if (!_rule.version.configured) missing.add('版本号');
    if (!_rule.downloadLink.base.configured) missing.add('下载链接');
    if (missing.isNotEmpty) {
      _snack('请先定位：${missing.join('、')}');
      return;
    }

    setState(() => _busy = true);
    try {
      final html = await _browser?.getHtml() ?? '';
      if (html.length < 100) {
        _snack(
          '页面 HTML 几乎为空（${html.length} 字符），'
          '请确认网页已完全加载后再点完成',
        );
        return;
      }
      await _recomputePreviews();

      final version = _previewVersion;
      final url = _previewDownloadUrl;
      final defaultName = _previewAppName?.trim().isNotEmpty == true
          ? _previewAppName!.trim()
          : '未命名应用';

      final action = await _showConfirmDialog(defaultName, version, url);
      if (action != _ConfirmAction.save) return;

      if (version == null || version.trim().isEmpty) {
        _snack('版本号提取失败，无法保存');
        return;
      }
      if (url == null || url.trim().isEmpty) {
        _snack('下载链接提取失败，无法保存');
        return;
      }

      final storage = context.read<StorageService>();
      final displayName = _nameOverrideCtrl.text.trim().isNotEmpty
          ? _nameOverrideCtrl.text.trim()
          : defaultName;
      final entry = AppEntry(
        id: const Uuid().v4(),
        name: displayName,
        group: _groupCtrl.text.trim(),
        rule: _rule,
      );
      storage.addApp(entry);
      await storage.saveNow(summary: '新增应用：${entry.name}');
      AppLogger.instance.success('新增应用：${entry.name}');

      widget.onFinished();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<_ConfirmAction?> _showConfirmDialog(
    String defaultName,
    String? version,
    String? url,
  ) {
    _nameOverrideCtrl.text = defaultName;
    final versionOk = version != null && version.trim().isNotEmpty;
    final urlOk = url != null && url.trim().isNotEmpty;
    return showDialog<_ConfirmAction>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认保存'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!versionOk) _warningLine('版本号未能提取，请返回修改规则'),
                if (!urlOk) _warningLine('下载链接未能提取，请返回修改规则'),
                _previewRow(
                  '应用名',
                  _previewAppName ?? '（未匹配）',
                  ok: _previewAppName?.trim().isNotEmpty == true,
                ),
                _previewRow('版本号', version ?? '（未匹配）', ok: versionOk),
                _previewRow(
                  '更新日期',
                  _previewUpdateDate ?? '（未配置或未匹配）',
                  ok: _previewUpdateDate != null &&
                      _previewUpdateDate!.trim().isNotEmpty,
                ),
                _previewRow('下载链接', url ?? '（未匹配）', ok: urlOk),
                _previewRow(
                  'SHA256',
                  _previewSha256 ?? '（未配置）',
                  ok: _previewSha256 != null &&
                      _previewSha256!.trim().isNotEmpty,
                ),
                _previewRow(
                  '文件大小',
                  _previewFileSize ?? '（未配置）',
                  ok: _previewFileSize != null &&
                      _previewFileSize!.trim().isNotEmpty,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _nameOverrideCtrl,
                  decoration: const InputDecoration(
                    labelText: '应用显示名称',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _groupCtrl,
                  decoration: const InputDecoration(
                    labelText: '分组标签（可选）',
                    hintText: '例如：开发工具、浏览器',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _ConfirmAction.back),
            child: const Text('返回修改'),
          ),
          FilledButton(
            onPressed: (versionOk && urlOk)
                ? () => Navigator.pop(ctx, _ConfirmAction.save)
                : null,
            child: const Text('确认保存'),
          ),
        ],
      ),
    );
  }

  Widget _previewRow(String label, String value, {bool ok = true}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                fontSize: 12,
                color: ok ? null : AppTheme.warning,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _warningLine(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          const Icon(AppIcons.warning, size: 14, color: AppTheme.warning),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.warning,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  // ============ UI ============

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildAddressBar(context),
        _buildLocateBar(context),
        Expanded(child: _buildWebArea(context)),
      ],
    );
  }

  Widget _buildAddressBar(BuildContext context) {
    final theme = Theme.of(context);
    final bar = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _urlCtrl,
              style: const TextStyle(fontSize: 13),
              decoration: const InputDecoration(
                hintText: '输入网页地址',
                isDense: true,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              ),
              onSubmitted: (_) => _loadUrl(),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: '加载 / 刷新',
            iconSize: 20,
            onPressed: _hasContent ? _refresh : _loadUrl,
            icon: const Icon(AppIcons.refresh),
          ),
          const SizedBox(width: 6),
          FilledButton.icon(
            onPressed: _busy ? null : _finish,
            icon: const Icon(AppIcons.check, size: 16),
            label: const Text('完成', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        bar,
        if (_loading)
          LinearProgressIndicator(
            value: _loadingProgress > 0 && _loadingProgress < 100
                ? _loadingProgress / 100
                : null,
            minHeight: 2,
          ),
      ],
    );
  }

  Widget _buildLocateBar(BuildContext context) {
    final theme = Theme.of(context);

    final requiredButtons = <Widget>[
      _locateButton(NewAppField.appName, required: true),
      _locateButton(NewAppField.version, required: true),
      _locateButton(NewAppField.downloadLink, required: true),
    ];
    final optionalButtons = <Widget>[
      _locateButton(NewAppField.updateDate),
      _locateButton(NewAppField.sha256),
      _locateButton(NewAppField.fileSize),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: LayoutBuilder(builder: (ctx, c) {
        if (c.maxWidth >= 700) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ...requiredButtons,
                const SizedBox(width: 4),
                ...optionalButtons,
                if (_pickingField != null) ...[
                  const SizedBox(width: 8),
                  _buildCancelButton(),
                ],
              ],
            ),
          );
        }

        return Wrap(
          spacing: 4,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ...requiredButtons,
            if (_locateExpanded) ...optionalButtons,
            if (_pickingField != null) _buildCancelButton(),
            InkWell(
              onTap: () =>
                  setState(() => _locateExpanded = !_locateExpanded),
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _locateExpanded
                          ? Icons.expand_less
                          : Icons.expand_more,
                      size: 14,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      _locateExpanded ? '收起高级' : '展开高级',
                      style: TextStyle(
                        fontSize: 11,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      }),
    );
  }

  Widget _buildCancelButton() {
    return TextButton.icon(
      onPressed: _stopPicking,
      icon: const Icon(AppIcons.close, size: 16),
      label: const Text('取消定位', style: TextStyle(fontSize: 12)),
    );
  }

  Widget _locateButton(NewAppField field, {bool required = false}) {
    final loc = _fieldLocatorFor(field);
    final configured = loc?.configured == true;
    final picking = _pickingField == field;
    final theme = Theme.of(context);
    final label = required ? '${field.label}*' : field.label;

    Color bg = Colors.transparent;
    Color border = theme.dividerColor;
    Color fg = theme.textTheme.bodyMedium?.color ?? Colors.black;
    if (configured) {
      bg = AppTheme.success.withAlpha(22);
      border = AppTheme.success.withAlpha(120);
      fg = AppTheme.success;
    }
    if (picking) {
      bg = theme.colorScheme.primary.withAlpha(30);
      border = theme.colorScheme.primary;
      fg = theme.colorScheme.primary;
    }

    return InkWell(
      onTap: _hasContent && !_busy ? () => _startPicking(field) : null,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              configured ? AppIcons.check : AppIcons.search,
              size: 13,
              color: fg,
            ),
            const SizedBox(width: 4),
            Text(
              picking ? '定位中…' : label,
              style: TextStyle(fontSize: 12, color: fg),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWebArea(BuildContext context) {
    return LayoutBuilder(builder: (ctx, c) {
      return Stack(
        fit: StackFit.expand,
        children: [
          WebViewBox(
            initialUrl: '',
            onCreated: (ctrl) {
              _browser = ctrl;
              if (mounted) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() => _pageReady = true);
                });
              }
            },
            onLoadStop: _onLoadStop,
            onProgressChanged: (p) {
              if (!mounted) return;
              setState(() {
                _loadingProgress = p;
                if (p >= 100) {
                  _loading = false;
                } else if (p > 0) {
                  _loading = true;
                }
              });
            },
          ),
          if (_pickingField != null)
            ElementPickerOverlay(
              key: _overlayKey,
              visible: true,
              fieldLabel: _pickingField?.label ?? '',
              currentSelector: _selection?.selector,
              onParent: () => _navigate('window.ucUp();'),
              onFirstChild: () => _navigate('window.ucDown();'),
              onPrev: () => _navigate('window.ucPrev();'),
              onNext: () => _navigate('window.ucNext();'),
              onConfirm: _confirmPick,
              onCancel: _stopPicking,
            ),
        ],
      );
    });
  }
}
