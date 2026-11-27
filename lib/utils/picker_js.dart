import 'dart:convert';

/// 元素拾取所需注入到网页的脚本。
///
/// 设计：
/// - [install] 在页面加载完成后注入一次，挂载一组 `window.ucXxx` 函数
/// - 拾取流程中调用 `window.ucStart()` 开启监听；用户点击网页元素后，
///   脚本自动高亮该元素
/// - 方向键 / 确认由 Dart 端调用 `window.ucUp()` / `ucDown()` / `ucPrev()` /
///   `ucNext()` / `ucInfo()`；失败返回空字符串，成功返回 JSON 字符串
/// - JSON 结构：`{selector, nth, text, tag, anchors}`
///   - `selector`：从当前元素向上构建的 CSS 路径
///   - `nth`：该 selector 在页面里匹配到列表中当前元素的索引
///   - `text`：元素内全部文本（折叠空白）
///   - `tag`：元素标签名（小写）
///   - `anchors`：当前元素及其子孙里的 a 标签候选列表 `[{url, text}]`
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
})();
''';

  /// 解析 `window.ucInfo()` / `ucUp()` / `ucDown()` / `ucPrev()` / `ucNext()`
  /// 的返回值。
  ///
  /// 返回 null 表示失败（空字符串 / 非字符串 / JSON 解析失败）。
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
}

/// 一次拾取到的元素信息。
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

/// a 标签候选。
class PickerAnchor {
  final String url;
  final String text;
  const PickerAnchor({required this.url, required this.text});
}
