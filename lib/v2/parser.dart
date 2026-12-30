/*
 * [INPUT]: MudParserRule 配置与已解码的纯文本帧。
 * [OUTPUT]: 按规则生成统一 MudEvent，复用每条规则的编译正则。
 * [POS]: 文本协议解析层。ANSI 文本进入这里，ZJ/GMCP 结构化帧由 wire mapper 直接映射。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import 'events.dart';
import 'protocol.dart';
import 'regex.dart';

class _CompiledMudParserRule {
  _CompiledMudParserRule(this.rule)
    : pattern = _compile(rule.pattern, rule.caseSensitive),
      rowPattern = _compile(rule.rowPattern, rule.caseSensitive),
      requirePattern = _compile(rule.requirePattern, rule.caseSensitive),
      emptyPattern = _compile(rule.emptyPattern, rule.caseSensitive),
      fieldPatterns = {
        for (final entry in rule.fields.entries)
          entry.key: _compile(entry.value.pattern, rule.caseSensitive),
      };

  final MudParserRule rule;
  final RegExp? pattern;
  final RegExp? rowPattern;
  final RegExp? requirePattern;
  final RegExp? emptyPattern;
  final Map<String, RegExp?> fieldPatterns;
}

class MudParseResult {
  const MudParseResult({
    required this.events,
    required this.matchedRules,
    required this.failedRules,
  });

  final List<MudEvent> events;
  final List<String> matchedRules;
  final List<String> failedRules;
}

class MudParser {
  MudParser(this.rules)
    : _compiledRules = [for (final rule in rules) _CompiledMudParserRule(rule)];

  final List<MudParserRule> rules;
  final List<_CompiledMudParserRule> _compiledRules;

  List<MudEvent> parse(String text, {DateTime? receivedAt}) {
    return parseWithTrace(text, receivedAt: receivedAt).events;
  }

  MudParseResult parseWithTrace(String text, {DateTime? receivedAt}) {
    if (text.isEmpty) {
      return const MudParseResult(
        events: [],
        matchedRules: [],
        failedRules: [],
      );
    }
    final events = <MudEvent>[];
    final matchedRules = <String>{};
    final failedRules = <String>{};
    for (final compiled in _compiledRules) {
      final rule = compiled.rule;
      if ((rule.pattern != null && compiled.pattern == null) ||
          (rule.rowPattern != null && compiled.rowPattern == null) ||
          (rule.requirePattern != null && compiled.requirePattern == null) ||
          (rule.emptyPattern != null && compiled.emptyPattern == null)) {
        failedRules.add('${rule.id}:invalid_pattern');
        continue;
      }
      if (!_requiredTextMatches(compiled, text)) {
        failedRules.add('${rule.id}:require');
        continue;
      }
      if (compiled.rowPattern != null) {
        final rows = _parseRows(compiled, text, receivedAt);
        if (rows.isEmpty) {
          failedRules.add('${rule.id}:row');
        } else {
          matchedRules.add(rule.id);
          events.addAll(rows);
        }
        continue;
      }
      final match = compiled.pattern?.firstMatch(text);
      if (match == null) {
        if (compiled.emptyPattern?.hasMatch(text) == true) {
          matchedRules.add(rule.id);
          events.add(
            MudEvent(
              kind: rule.kind,
              source: rule.id,
              text: text,
              data: {...rule.metadata, 'empty': true},
              receivedAt: receivedAt,
            ),
          );
        } else {
          failedRules.add('${rule.id}:pattern');
        }
        continue;
      }
      matchedRules.add(rule.id);
      events.add(
        MudEvent(
          kind: rule.kind,
          source: rule.id,
          text: match.group(0) ?? text,
          fields: _readFields(compiled, match, text),
          data: {...rule.metadata, 'replace': rule.replace},
          receivedAt: receivedAt,
        ),
      );
    }
    if (events.isEmpty && text.isNotEmpty) {
      events.add(
        MudEvent(
          kind: MudEventKind.text,
          source: 'raw',
          text: text,
          receivedAt: receivedAt,
        ),
      );
    }
    return MudParseResult(
      events: List.unmodifiable(events),
      matchedRules: List.unmodifiable(matchedRules),
      failedRules: List.unmodifiable(failedRules),
    );
  }

  List<MudEvent> _parseRows(
    _CompiledMudParserRule compiled,
    String text,
    DateTime? receivedAt,
  ) {
    final expression = compiled.rowPattern;
    if (expression == null) return const [];
    final events = <MudEvent>[];
    for (final match in expression.allMatches(text)) {
      final row = match.group(0) ?? '';
      events.add(
        MudEvent(
          kind: compiled.rule.kind,
          source: compiled.rule.id,
          text: row,
          fields: _readFields(compiled, match, row),
          data: {...compiled.rule.metadata, 'replace': compiled.rule.replace},
          receivedAt: receivedAt,
        ),
      );
    }
    return events;
  }

  Map<String, String> _readFields(
    _CompiledMudParserRule compiled,
    RegExpMatch match,
    String source,
  ) {
    final fields = <String, String>{};
    for (final entry in compiled.rule.fields.entries) {
      final fieldMatch = compiled.fieldPatterns[entry.key]?.firstMatch(source);
      final raw =
          fieldMatch?.group(entry.value.group) ??
          _safeGroup(match, entry.value.group);
      if (raw == null) continue;
      fields[entry.key] = _transform(raw, entry.value.transform);
    }
    return fields;
  }

  bool _requiredTextMatches(_CompiledMudParserRule compiled, String text) {
    final pattern = compiled.rule.requirePattern;
    return pattern == null || compiled.requirePattern?.hasMatch(text) == true;
  }

  String? _safeGroup(RegExpMatch match, int group) {
    try {
      return match.group(group);
    } on RangeError {
      return null;
    }
  }

  String _transform(String value, String? transform) {
    return switch (transform) {
      'trim' => value.trim(),
      'lower' || 'lowerAscii' => value.toLowerCase(),
      'upper' => value.toUpperCase(),
      'integer' => value.replaceAll(',', '').trim(),
      'collapseSpaces' => value.trim().replaceAll(RegExp(r'\s+'), ' '),
      _ => value,
    };
  }
}

RegExp? _compile(String? pattern, bool caseSensitive) {
  if (pattern == null || pattern.isEmpty) return null;
  try {
    return compileMudRegExp(
      pattern,
      multiLine: true,
      caseSensitive: caseSensitive,
    );
  } on FormatException {
    return null;
  }
}
