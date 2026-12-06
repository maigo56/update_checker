import 'dart:convert';

/// 元素拾取所需注入到网页的脚本。
class PickerJs {
  static const String install = r'''
(function(){
  if (window.__ucPicker) { return; }
  window.__ucPicker = {
    enabled: false,
    selected: null,
    onClick: null,
    raf: null
  };

  function ucCssPath(el) {
    if (!el || el.nodeType !== 1) { return ''; }
    if (el === document.documentElement) { return 'html'; }
    var path = [];
    while (el && el.nodeType === 1) {
      if (el === document.documentElement) {
        path.unshift('html');
        break;
      }
      var seg = el.nodeName.toLowerCase();
      if (el.id) {
        seg = '#' + el.id.replace(/([^\w-])/g, '\\$1');
        path.unshift(seg);
        break;
      }
      var cls = (el.className && typeof el.className === 'string')
        ? el.className.trim() : '';
      if (cls) {
        var classes = cls.split(/\s+/).filter(function(c) {
          return /^[a-zA-Z_-][a-zA-Z0-9_-]*$/.test(c);
        }).slice(0, 2);
        if (classes.length) { seg += '.' + classes.join('.'); }
      }
      var parent = el.parentElement;
      if (parent) {
        var same = Array.prototype.filter.call(
          parent.children,
          function(c) { return c.nodeName === el.nodeName; }
        );
        if (same.length > 1) {
          seg += ':nth-of-type(' + (same.indexOf(el) + 1) + ')';
        }
      }
      path.unshift(seg);
      el = el.parentElement;
    }
    return path.join(' > ');
  }

  function ucNthOf(el, selector) {
    try {
      var list = document.querySelectorAll(selector);
      for (var i = 0; i < list.length; i++) {
        if (list[i] === el) { return i; }
      }
    } catch (e) {}
    return 0;
  }

  function ucText(el) {
    if (!el) { return ''; }
    var t = el.innerText || el.textContent || '';
    return t.replace(/\s+/g, ' ').trim();
  }

  function ucCollectAnchors(el) {
    if (!el) { return []; }
    var out = [];
    var seen = {};
    function add(a) {
      var href = a.getAttribute('href');
      if (!href) { return; }
      href = href.trim();
      if (!href) { return; }
      var lower = href.toLowerCase();
      if (lower.indexOf('#') === 0 ||
          lower.indexOf('javascript:') === 0 ||
          lower.indexOf('mailto:') === 0 ||
          lower.indexOf('tel:') === 0) {
        return;
      }
      var abs;
      try { abs = new URL(href, document.baseURI).toString(); }
      catch (e) { return; }
      if (seen[abs]) { return; }
      seen[abs] = 1;
      out.push({
        url: abs,
        text: (a.innerText || a.textContent || '').trim()
      });
    }
    if (el.nodeName.toLowerCase() === 'a') { add(el); }
    var anchors = el.querySelectorAll ? el.querySelectorAll('a') : [];
    for (var i = 0; i < anchors.length; i++) { add(anchors[i]); }
    return out;
  }

  function ucHighlight(el) {
    var h = document.getElementById('__uc_highlight__');
    if (!h) {
      h = document.createElement('div');
      h.id = '__uc_highlight__';
      h.style.cssText = 'position:fixed;border:2px solid #3B6CF0;'
        + 'background:rgba(59,108,240,0.08);pointer-events:none;'
        + 'z-index:2147483647;box-sizing:border-box;display:none;';
      document.body.appendChild(h);
    }
    if (!el) { h.style.display = 'none'; return; }
    var r = el.getBoundingClientRect();
    h.style.display = 'block';
    h.style.top = r.top + 'px';
    h.style.left = r.left + 'px';
    h.style.width = r.width + 'px';
    h.style.height = r.height + 'px';
  }

  window.ucStart = function() {
    var p = window.__ucPicker;
    if (p.enabled) { window.ucStop(); }
    p.enabled = true;
    p.selected = null;
    p.onClick = function(e) {
      e.preventDefault();
      e.stopPropagation();
      var t = e.target;
      if (!t || t.nodeType !== 1) { return; }
      if (t.id === '__uc_highlight__') { return; }
      p.selected = t;
      ucHighlight(t);
    };
    document.addEventListener('click', p.onClick, true);
    var loop = function() {
      if (!p.enabled) { return; }
      if (p.selected) { ucHighlight(p.selected); }
      p.raf = requestAnimationFrame(loop);
    };
    p.raf = requestAnimationFrame(loop);
  };

  window.ucStop = function() {
    var p = window.__ucPicker;
    if (!p) { return; }
    p.enabled = false;
    if (p.onClick) {
      document.removeEventListener('click', p.onClick, true);
    }
    if (p.raf) { cancelAnimationFrame(p.raf); }
    var h = document.getElementById('__uc_highlight__');
    if (h) { h.style.display = 'none'; }
    p.selected = null;
  };

  window.ucInfo = function() {
    var p = window.__ucPicker;
    if (!p || !p.selected) { return ''; }
    var el = p.selected;
    var sel = ucCssPath(el);
    return JSON.stringify({
      selector: sel,
      nth: ucNthOf(el, sel),
      text: ucText(el),
      tag: el.nodeName.toLowerCase(),
      anchors: ucCollectAnchors(el)
    });
  };

  window.ucUp = function() {
    var p = window.__ucPicker;
    if (!p || !p.selected) { return ''; }
    var par = p.selected.parentElement;
    if (!par || par === document.documentElement) { return ''; }
    p.selected = par;
    return window.ucInfo();
  };

  window.ucDown = function() {
    var p = window.__ucPicker;
    if (!p || !p.selected) { return ''; }
    var c = p.selected.firstElementChild;
    if (!c) { return ''; }
    p.selected = c;
    return window.ucInfo();
  };

  window.ucPrev = function() {
    var p = window.__ucPicker;
    if (!p || !p.selected) { return ''; }
    var s = p.selected.previousElementSibling;
    if (!s) { return ''; }
    p.selected = s;
    return window.ucInfo();
  };

  window.ucNext = function() {
    var p = window.__ucPicker;
    if (!p || !p.selected) { return ''; }
    var s = p.selected.nextElementSibling;
    if (!s) { return ''; }
    p.selected = s;
    return window.ucInfo();
  };

  window.ucListMatches = function(sel) {
    try {
      var list = document.querySelectorAll(sel);
      var out = [];
      var limit = list.length < 200 ? list.length : 200;
      for (var i = 0; i < limit; i++) {
        var el = list[i];
        var t = (el.innerText || el.textContent || '')
          .replace(/\s+/g, ' ').trim();
        if (t.length > 200) { t = t.substring(0, 200) + '…'; }
        out.push({ idx: i, text: t, tag: el.nodeName.toLowerCase() });
      }
      return JSON.stringify({ count: list.length, items: out });
    } catch (e) {
      return JSON.stringify({ count: -1, error: String(e) });
    }
  };

  window.ucSelectNth = function(sel, n) {
    var p = window.__ucPicker;
    if (!p) { return ''; }
    try {
      var list = document.querySelectorAll(sel);
      if (n < 0 || n >= list.length) { return ''; }
      p.selected = list[n];
      return window.ucInfo();
    } catch (e) {
      return '';
    }
  };

  window.ucExtractFields = function(fieldsJson) {
    var fields;
    try { fields = JSON.parse(fieldsJson); } catch (e) {
      return JSON.stringify({ __error: 'JSON parse failed: ' + String(e) });
    }
    var out = {};
    function getEl(sel, nth) {
      if (!sel) { return null; }
      try {
        var list = document.querySelectorAll(sel);
        if (nth < 0 || nth >= list.length) { return null; }
        return list[nth];
      } catch (e) { return null; }
    }
    function matchedCount(sel) {
      if (!sel) { return 0; }
      try { return document.querySelectorAll(sel).length; }
      catch (e) { return -1; }
    }
    function normText(el) {
      if (!el) { return ''; }
      var t = el.innerText || el.textContent || '';
      return t.replace(/\s+/g, ' ').trim();
    }
    function collectAnchors(root) {
      if (!root) { return []; }
      var out = [];
      var seen = {};
      function add(a) {
        var href = a.getAttribute('href');
        if (!href) { return; }
        href = href.trim();
        if (!href) { return; }
        var lower = href.toLowerCase();
        if (lower.indexOf('#') === 0 ||
            lower.indexOf('javascript:') === 0 ||
            lower.indexOf('mailto:') === 0 ||
            lower.indexOf('tel:') === 0) { return; }
        var abs;
        try { abs = new URL(href, document.baseURI).toString(); }
        catch (e) { return; }
        if (seen[abs]) { return; }
        seen[abs] = 1;
        out.push({ url: abs, text: (a.innerText || a.textContent || '').trim() });
      }
      if (root.nodeName.toLowerCase() === 'a') { add(root); }
      var anchors = root.querySelectorAll ? root.querySelectorAll('a') : [];
      for (var i = 0; i < anchors.length; i++) { add(anchors[i]); }
      return out;
    }
    for (var key in fields) {
      if (!Object.prototype.hasOwnProperty.call(fields, key)) { continue; }
      var f = fields[key] || {};
      var sel = f.selector || '';
      var nth = f.nth || 0;
      var matched = matchedCount(sel);
      var el = getEl(sel, nth);
      if (!el) {
        out[key] = { ok: false, matched: matched, error: 'no match' };
        continue;
      }
      var res = { ok: true, matched: matched, text: normText(el) };
      if (f.mode === 'anchor') {
        res.anchors = collectAnchors(el);
      }
      out[key] = res;
    }
    return JSON.stringify(out);
  };

  window.ucTriggerEvent = function(payloadJson) {
    var p;
    try { p = JSON.parse(payloadJson); } catch (e) {
      return JSON.stringify({ ok: false, error: 'JSON parse failed' });
    }
    try {
      var type = p.type || 'click';
      if (type === 'custom') {
        var js = p.customJs || '';
        if (!js) {
          return JSON.stringify({ ok: false, error: 'customJs empty' });
        }
        var res = (new Function(js))();
        return JSON.stringify({
          ok: true,
          result: String(res == null ? '' : res)
        });
      }
      var sel = p.selector || '';
      var nth = p.nth || 0;
      var list = document.querySelectorAll(sel);
      if (nth < 0 || nth >= list.length) {
        return JSON.stringify({
          ok: false,
          error: 'no match: ' + list.length
        });
      }
      var el = list[nth];
      if (type === 'click') {
        el.click();
      } else if (type === 'mouseover') {
        el.dispatchEvent(new MouseEvent('mouseover', { bubbles: true }));
        el.dispatchEvent(new MouseEvent('mouseenter', { bubbles: true }));
      } else if (type === 'focus') {
        try { el.focus(); } catch (e2) {}
        el.dispatchEvent(new FocusEvent('focus', { bubbles: true }));
      } else {
        return JSON.stringify({ ok: false, error: 'unknown type: ' + type });
      }
      return JSON.stringify({ ok: true });
    } catch (e) {
      return JSON.stringify({ ok: false, error: String(e) });
    }
  };
})();
''';

  static PickerSelection? parseSelection(dynamic raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    try {
      final decodedRaw = jsonDecode(raw);
      if (decodedRaw is! Map) return null;
      final decoded = Map<String, dynamic>.from(decodedRaw);
      return PickerSelection(
        selector: (decoded['selector'] as String?) ?? '',
        nth: (decoded['nth'] as num?)?.toInt() ?? 0,
        text: (decoded['text'] as String?) ?? '',
        tag: (decoded['tag'] as String?) ?? '',
        anchors: ((decoded['anchors'] as List?) ?? [])
            .whereType<Map>()
            .map((e) => PickerAnchor(
                  url: (e['url'] as String?) ?? '',
                  text: (e['text'] as String?) ?? '',
                ))
            .where((a) => a.url.isNotEmpty)
            .toList(),
      );
    } catch (_) {
      return null;
    }
  }

  static String buildListMatchesScript(String selector) {
    final escaped = selector
        .replaceAll('\\', '\\\\')
        .replaceAll("'", "\\'");
    return "window.ucListMatches('$escaped');";
  }

  static String buildSelectNthScript(String selector, int nth) {
    final escaped = selector
        .replaceAll('\\', '\\\\')
        .replaceAll("'", "\\'");
    return "window.ucSelectNth('$escaped', $nth);";
  }

  static PickerMatches? parseMatches(dynamic raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final count = (decoded['count'] as num?)?.toInt() ?? -1;
      if (count < 0) return null;
      final items = ((decoded['items'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => PickerMatchItem(
                index: (e['idx'] as num?)?.toInt() ?? 0,
                text: (e['text'] as String?) ?? '',
                tag: (e['tag'] as String?) ?? '',
              ))
          .toList();
      return PickerMatches(count: count, items: items);
    } catch (_) {
      return null;
    }
  }

  /// 把字段规则打包成 `ucExtractFields` 的调用语句。
  ///
  /// [fields] 形如：
  /// ```
  /// {
  ///   'version': {'selector': '...', 'nth': 0},
  ///   'downloadLink': {'selector': '...', 'nth': 0, 'mode': 'anchor'}
  /// }
  /// ```
  static String buildExtractFieldsScript(Map<String, dynamic> fields) {
    final json = jsonEncode(fields);
    final argLiteral = jsonEncode(json);
    return "window.ucExtractFields($argLiteral);";
  }

  /// 构造「触发某个事件」的 JS 调用语句。
  ///
  /// [type] 取 `click` / `mouseover` / `focus` / `custom`；
  /// [customJs] 仅在 type == custom 时使用。
  static String buildTriggerEventScript({
    required String selector,
    required int nth,
    required String type,
    required String customJs,
  }) {
    final payload = jsonEncode({
      'selector': selector,
      'nth': nth,
      'type': type,
      'customJs': customJs,
    });
    return 'window.ucTriggerEvent(${jsonEncode(payload)});';
  }

  /// 解析 `ucExtractFields` 的返回值。
  static Map<String, FieldExtractResult>? parseExtractedFields(dynamic raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final out = <String, FieldExtractResult>{};
      decoded.forEach((key, value) {
        if (value is! Map) return;
        final m = Map<String, dynamic>.from(value);
        out[key.toString()] = FieldExtractResult(
          ok: (m['ok'] as bool?) ?? false,
          text: (m['text'] as String?) ?? '',
          matched: (m['matched'] as num?)?.toInt() ?? 0,
          error: m['error'] as String?,
          anchors: ((m['anchors'] as List?) ?? [])
              .whereType<Map>()
              .map((e) => PickerAnchor(
                    url: (e['url'] as String?) ?? '',
                    text: (e['text'] as String?) ?? '',
                  ))
              .where((a) => a.url.isNotEmpty)
              .toList(),
        );
      });
      return out;
    } catch (_) {
      return null;
    }
  }
}

class PickerMatches {
  final int count;
  final List<PickerMatchItem> items;
  const PickerMatches({required this.count, required this.items});
}

class PickerMatchItem {
  final int index;
  final String text;
  final String tag;
  const PickerMatchItem({
    required this.index,
    required this.text,
    required this.tag,
  });
}

class PickerSelection {
  final String selector;
  final int nth;
  final String text;
  final String tag;
  final List<PickerAnchor> anchors;

  const PickerSelection({
    required this.selector,
    required this.nth,
    required this.text,
    required this.tag,
    required this.anchors,
  });
}

class PickerAnchor {
  final String url;
  final String text;
  const PickerAnchor({required this.url, required this.text});
}

/// 单个字段在实时 DOM 上的定位结果。
class FieldExtractResult {
  final bool ok;

  /// 元素规范化文本（折叠空白）。
  final String text;

  /// 该选择器在页面上匹配到多少个元素（-1 表示选择器非法）。
  final int matched;

  final String? error;

  /// 仅 downloadLink anchor 模式下有值。
  final List<PickerAnchor> anchors;

  const FieldExtractResult({
    required this.ok,
    required this.text,
    required this.matched,
    this.error,
    this.anchors = const [],
  });
}
