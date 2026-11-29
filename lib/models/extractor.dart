import 'dart:convert';

/// 匹配模式。
enum ExtractMode { simple, regex }

String extractModeToString(ExtractMode m) =>
    m == ExtractMode.regex ? 'regex' : 'simple';

ExtractMode extractModeFromString(String? s) =>
    s == 'regex' ? ExtractMode.regex : ExtractMode.simple;

/// 匹配方向。
enum MatchDirection { leftToRight, rightToLeft }

String matchDirectionToString(MatchDirection d) =>
    d == MatchDirection.rightToLeft ? 'rtl' : 'ltr';

MatchDirection matchDirectionFromString(String? s) =>
    s == 'rtl' ? MatchDirection.rightToLeft : MatchDirection.leftToRight;

/// 保留哪一侧。
enum KeepSide { left, right }

String keepSideToString(KeepSide s) => s == KeepSide.right ? 'right' : 'left';

KeepSide keepSideFromString(String? s) =>
    s == 'right' ? KeepSide.right : KeepSide.left;

/// 单条裁剪规则。
///
/// [pattern] 支持两个通配符：
/// - `*` 匹配任意多个字符（含 0 个）
/// - `?` 匹配单个字符
/// 不含通配符时按精确文本匹配（与旧行为一致）。
class TrimRule {
  MatchDirection direction;
  bool containsMatch;
  KeepSide keepSide;
  String pattern;

  TrimRule({
    this.direction = MatchDirection.leftToRight,
    this.containsMatch = false,
    this.keepSide = KeepSide.right,
    this.pattern = '',
  });

  Map<String, dynamic> toJson() => {
        'direction': matchDirectionToString(direction),
        'containsMatch': containsMatch,
        'keepSide': keepSideToString(keepSide),
        'pattern': pattern,
      };

  factory TrimRule.fromJson(Map<String, dynamic> j) => TrimRule(
        direction: matchDirectionFromString(j['direction'] as String?),
        containsMatch: (j['containsMatch'] as bool?) ?? false,
        keepSide: keepSideFromString(j['keepSide'] as String?),
        pattern: (j['pattern'] as String?) ?? '',
      );

  TrimRule copy() => TrimRule(
        direction: direction,
        containsMatch: containsMatch,
        keepSide: keepSide,
        pattern: pattern,
      );

  bool get _hasWildcard => pattern.contains('*') || pattern.contains('?');

  static String _escapeChar(String ch) {
    const specials = r'\^$.|+()[]{}';
    if (specials.contains(ch)) return '\\$ch';
    return ch;
  }

  static RegExp _wildcardToRegex(String pattern) {
    final buf = StringBuffer();
    for (var i = 0; i < pattern.length; i++) {
      final ch = pattern[i];
      if (ch == '*') {
        buf.write('.*');
      } else if (ch == '?') {
        buf.write('.');
      } else {
        buf.write(_escapeChar(ch));
      }
    }
    return RegExp(buf.toString());
  }

  /// 对输入应用本规则。
  ///
  /// - [pattern] 为空时视为「不做裁剪」，原样返回输入。
  /// - 未匹配到时返回失败。
  ExtractResult apply(String input) {
    if (pattern.isEmpty) return ExtractResult.ok(input);

    int start;
    int end;

    if (!_hasWildcard) {
      final idx = direction == MatchDirection.leftToRight
          ? input.indexOf(pattern)
          : input.lastIndexOf(pattern);
      if (idx < 0) return const ExtractResult.fail('未匹配到输入文本');
      start = idx;
      end = idx + pattern.length;
    } else {
      final re = _wildcardToRegex(pattern);
      final matches = re.allMatches(input).toList();
      if (matches.isEmpty) return const ExtractResult.fail('未匹配到输入文本');
      final m = direction == MatchDirection.leftToRight
          ? matches.first
          : matches.last;
      start = m.start;
      end = m.end;
    }

    if (keepSide == KeepSide.left) {
      return ExtractResult.ok(
        containsMatch ? input.substring(0, end) : input.substring(0, start),
      );
    } else {
      return ExtractResult.ok(
        containsMatch ? input.substring(start) : input.substring(end),
      );
    }
  }
}

/// 提取结果。
class ExtractResult {
  final bool ok;
  final String value;
  final String? error;

  const ExtractResult.ok(this.value)
      : ok = true,
        error = null;

  const ExtractResult.fail(this.error)
      : ok = false,
        value = '';
}

/// 通用匹配器。
class Extractor {
  ExtractMode mode;
  String regexPattern;
  List<TrimRule> trimRules;

  Extractor({
    this.mode = ExtractMode.simple,
    this.regexPattern = '',
    List<TrimRule>? trimRules,
  }) : trimRules = trimRules ?? <TrimRule>[];

  Map<String, dynamic> toJson() => {
        'mode': extractModeToString(mode),
        'regexPattern': regexPattern,
        'trimRules': trimRules.map((e) => e.toJson()).toList(),
      };

  factory Extractor.fromJson(Map<String, dynamic>? j) {
    if (j == null) return Extractor();
    return Extractor(
      mode: extractModeFromString(j['mode'] as String?),
      regexPattern: (j['regexPattern'] as String?) ?? '',
      trimRules: ((j['trimRules'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => TrimRule.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  Extractor copy() => Extractor(
        mode: mode,
        regexPattern: regexPattern,
        trimRules: trimRules.map((e) => e.copy()).toList(),
      );

  /// 简易模式下是否配置了任何裁剪规则。
  bool get hasTrimRules => trimRules.isNotEmpty;

  /// 对原始输入应用当前匹配器。
  ///
  /// 简易模式下若没有任何裁剪规则，视为「匹配全部内容」，原样返回。
  ExtractResult extract(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return const ExtractResult.fail('输入内容为空');
    }

    if (mode == ExtractMode.regex) {
      if (regexPattern.isEmpty) {
        return const ExtractResult.fail('正则表达式为空');
      }
      try {
        final re = RegExp(regexPattern, multiLine: true, caseSensitive: false);
        final m = re.firstMatch(trimmed);
        if (m == null) return const ExtractResult.fail('正则未匹配到内容');
        final group1 = m.groupCount >= 1 ? m.group(1) : null;
        final out = (group1 ?? m.group(0) ?? '').trim();
        if (out.isEmpty) return const ExtractResult.fail('正则匹配结果为空');
        return ExtractResult.ok(out);
      } catch (e) {
        return ExtractResult.fail('正则语法错误：$e');
      }
    }

    // 简易模式：无规则 -> 匹配全部
    if (trimRules.isEmpty) {
      return ExtractResult.ok(trimmed);
    }

    var current = trimmed;
    for (var i = 0; i < trimRules.length; i++) {
      final r = trimRules[i].apply(current);
      if (!r.ok) {
        return ExtractResult.fail('第 ${i + 1} 条裁剪规则失败：${r.error}');
      }
      current = r.value;
    }
    return ExtractResult.ok(current.trim());
  }

  /// 调试用：返回每一步的中间结果，便于 UI 里显示。
  List<String> debugTrace(String raw) {
    final steps = <String>[];
    var current = raw.trim();
    steps.add('原始：$current');
    if (mode == ExtractMode.regex) {
      final r = extract(raw);
      steps.add(r.ok ? '正则结果：${r.value}' : '正则失败：${r.error}');
      return steps;
    }
    if (trimRules.isEmpty) {
      steps.add('无裁剪规则，原样返回');
      return steps;
    }
    for (var i = 0; i < trimRules.length; i++) {
      final r = trimRules[i].apply(current);
      if (!r.ok) {
        steps.add('第 ${i + 1} 条失败：${r.error}');
        break;
      }
      current = r.value;
      steps.add('第 ${i + 1} 条后：$current');
    }
    return steps;
  }
}

/// 判断一个 Extractor 是否可用于确认。
///
/// - 正则模式：必须有非空表达式
/// - 简易模式：始终可用（无规则 = 原样返回）
bool extractorIsUsable(Extractor e) {
  if (e.mode == ExtractMode.regex) {
    return e.regexPattern.isNotEmpty;
  }
  return true;
}

/// 简单 FNV-1a 字符串哈希，供规则兜底校验用。
String fnv1aHash(String s) {
  var hash = 0x811c9dc5;
  for (final b in utf8.encode(s)) {
    hash ^= b;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}
