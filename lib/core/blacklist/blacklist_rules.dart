import '../../features/posts/models/e621_post.dart';

/// One line is an AND rule; separate lines are OR rules, as on e621.
/// Supported syntax deliberately follows only fields present in [E621Post].
/// See e621ng's core/blacklist/Filter.ts and FilterToken.ts.
class BlacklistMatcher {
  final bool enabled;
  final List<_Rule> _rules;
  final List<BlacklistRuleIssue> issues;

  /// 只有一个普通正向标签的规则可以安全翻译成 API 查询里的 `-tag`。
  /// 复杂规则继续留给本地 matcher，不做不完整的服务端翻译。
  final List<String> serverExcludedTags;

  BlacklistMatcher._(
    this.enabled,
    this._rules,
    this.issues,
    this.serverExcludedTags,
  );

  factory BlacklistMatcher.fromRules(
    Iterable<String> rules, {
    bool enabled = true,
  }) {
    final parsed = <_Rule>[];
    final issues = <BlacklistRuleIssue>[];
    final serverTags = <String>[];
    for (final line in rules.expand((rule) => rule.split(RegExp(r'\r?\n')))) {
      final clean = normalizeBlacklistRule(line);
      if (clean.isEmpty) continue;
      try {
        parsed.add(_parseRule(clean));
        if (_isSimpleServerTag(clean) && !serverTags.contains(clean)) {
          serverTags.add(clean);
        }
      } on FormatException catch (error) {
        issues.add(BlacklistRuleIssue(line, error.message));
      }
    }
    return BlacklistMatcher._(
      enabled,
      List.unmodifiable(parsed),
      List.unmodifiable(issues),
      List.unmodifiable(serverTags),
    );
  }

  bool isBlocked(E621Post post) {
    if (!enabled) return false;
    // 无法解析的旧规则在 [issues] 里提示修复，但不能连坐其他有效规则和整个列表。
    final facts = _PostFacts(post);
    return _rules.any((rule) => rule.matches(facts));
  }
}

class BlacklistRuleIssue {
  final String rule;
  final String message;

  const BlacklistRuleIssue(this.rule, this.message);
}

String normalizeBlacklistRule(String line) {
  final trimmed = line.trim().toLowerCase();
  if (trimmed.startsWith('#')) return '';
  return trimmed
      .replaceFirst(RegExp(r'\s+#.*$'), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
}

const _metaKeys = {
  'tag',
  'rating',
  'type',
  'id',
  'score',
  'width',
  'height',
  'favcount',
  'tagcount',
  'status',
  'filesize',
  'fav',
  'uploader',
  'user',
  'userid',
  'username',
  'pool',
};

bool _isSimpleServerTag(String clean) {
  if (RegExp(r'[\s~\-*()]').hasMatch(clean)) return false;
  final colon = clean.indexOf(':');
  if (colon >= 0 && _metaKeys.contains(clean.substring(0, colon))) {
    return false;
  }
  return true;
}

/// Null means valid (including an empty/comment line).
String? validateBlacklistRule(String line) {
  if (line.contains('\n') || line.contains('\r')) return '每行只能填写一条规则';
  final clean = normalizeBlacklistRule(line);
  if (clean.isEmpty) return null;
  try {
    _parseRule(clean);
    return null;
  } on FormatException catch (error) {
    return error.message;
  }
}

typedef _Test = bool Function(_PostFacts facts);

class _Rule {
  final List<_Test> required;
  final List<_Test> optional;

  const _Rule(this.required, this.optional);

  bool matches(_PostFacts facts) =>
      required.every((test) => test(facts)) &&
      (optional.isEmpty || optional.any((test) => test(facts)));
}

class _PostFacts {
  final E621Post post;
  late final Set<String> tags = {
    ...post.tags.general,
    ...post.tags.artist,
    ...post.tags.copyright,
    ...post.tags.character,
    ...post.tags.species,
    ...post.tags.invalid,
    ...post.tags.meta,
    ...post.tags.lore,
  }.map((tag) => tag.toLowerCase()).toSet();

  _PostFacts(this.post);
}

_Rule _parseRule(String line) {
  final required = <_Test>[];
  final optional = <_Test>[];
  for (final raw in line.split(' ').toSet()) {
    final prefix = RegExp(r'^[~-]+').stringMatch(raw) ?? '';
    final token = raw.substring(prefix.length);
    if (token.isEmpty) throw const FormatException('标签前缀后缺少内容');
    final test = _parseToken(token);
    final _Test withInversion = prefix.contains('-')
        ? (facts) => !test(facts)
        : test;
    (prefix.contains('~') ? optional : required).add(withInversion);
  }
  return _Rule(required, optional);
}

_Test _parseToken(String token) {
  if (token.contains(',') ||
      token.contains('，') ||
      token.contains('|') ||
      const {'(', ')', 'or', 'and', 'not'}.contains(token) ||
      token.contains('{') ||
      token.contains('}')) {
    throw FormatException('不支持的表达式 "$token"；不同规则请换行填写');
  }
  final colon = token.indexOf(':');
  if (colon < 0) return _tagTest(token);
  final key = token.substring(0, colon);
  final value = token.substring(colon + 1);
  switch (key) {
    case 'tag':
      if (value.isEmpty) throw const FormatException('tag: 缺少值');
      return _tagTest(value);
    case 'rating':
      final rating = switch (value) {
        's' || 'safe' => 's',
        'q' || 'questionable' => 'q',
        'e' || 'explicit' => 'e',
        _ => null,
      };
      if (rating == null) {
        throw const FormatException('rating 仅支持 s/q/e 或完整英文名');
      }
      return (facts) => facts.post.rating.toLowerCase() == rating;
    case 'type':
      if (!const {
        'jpg',
        'png',
        'gif',
        'webm',
        'mp4',
        'swf',
        'avif',
        'webp',
      }.contains(value)) {
        throw const FormatException('type 需要明确的文件扩展名，例如 jpg、png、gif、webm');
      }
      return (facts) => facts.post.file.ext.toLowerCase() == value;
    case 'id':
      return _numberTest(value, (facts) => facts.post.id);
    case 'score':
      return _numberTest(value, (facts) => facts.post.score.total);
    case 'width':
      return _numberTest(value, (facts) => facts.post.file.width);
    case 'height':
      return _numberTest(value, (facts) => facts.post.file.height);
    case 'favcount':
      return _numberTest(value, (facts) => facts.post.favCount);
    case 'tagcount':
      return _numberTest(value, (facts) => facts.tags.length);
    case 'status' ||
        'filesize' ||
        'fav' ||
        'uploader' ||
        'user' ||
        'userid' ||
        'username' ||
        'pool':
      throw FormatException('当前不支持元标签 "$key:"，请改用支持的规则');
    default:
      // 官网同样只把已知前缀视为元标签，16:9、re:zero 等须按完整标签匹配。
      return _tagTest(token);
  }
}

_Test _tagTest(String value) {
  if (!value.contains('*')) return (facts) => facts.tags.contains(value);
  final pattern = RegExp(
    '^${value.split('*').map(RegExp.escape).join('.*')}\$',
  );
  return (facts) => facts.tags.any(pattern.hasMatch);
}

_Test _numberTest(String value, int Function(_PostFacts) read) {
  final range = RegExp(r'^(-?\d+)?\.\.(-?\d+)?$').firstMatch(value);
  if (range != null && (range[1] != null || range[2] != null)) {
    final lower = range[1] == null ? null : int.parse(range[1]!);
    final upper = range[2] == null ? null : int.parse(range[2]!);
    if (lower != null && upper != null && lower > upper) {
      throw const FormatException('数值范围下限不能大于上限');
    }
    return (facts) =>
        (lower == null || read(facts) >= lower) &&
        (upper == null || read(facts) <= upper);
  }
  final comparison = RegExp(r'^(<=|>=|=<|=>|<|>|=)?(-?\d+)$').firstMatch(value);
  if (comparison == null) {
    throw FormatException('无效数值 "$value"，可用 >=100 或 10..20');
  }
  final expected = int.parse(comparison[2]!);
  return (facts) => switch (comparison[1] ?? '=') {
    '<' => read(facts) < expected,
    '<=' || '=<' => read(facts) <= expected,
    '>' => read(facts) > expected,
    '>=' || '=>' => read(facts) >= expected,
    _ => read(facts) == expected,
  };
}
