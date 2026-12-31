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
    // ANSI 的文本规则只负责把原文投影到快照。属性、背包和聊天规则不会
    // 自动升级成服务端弹窗，只有 JSON 明确声明 kind=popup 的规则才会
    // 进入 MudSnapshot.popups。属性和背包舞台由已适配命令的 action 打开。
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
      if (rule.metadata['legacySections'] == true) {
        final sectionEvents = _parseLegacySections(rule, text, receivedAt);
        if (sectionEvents.isEmpty) {
          failedRules.add('${rule.id}:sections');
        } else {
          matchedRules.add(rule.id);
          events.addAll(sectionEvents);
        }
        continue;
      }
      if (compiled.rowPattern != null) {
        final rows =
            rule.kind == MudEventKind.shortcuts &&
                rule.metadata['commandRows'] == true
            ? _parseCommandRows(compiled, text, receivedAt)
            : _parseRows(compiled, text, receivedAt);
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
          final fields = <String, String>{};
          events.add(
            MudEvent(
              kind: _presentationKind(rule),
              source: rule.id,
              text: text,
              fields: fields,
              data: {..._ruleData(rule, fields), 'empty': true},
              receivedAt: receivedAt,
            ),
          );
        } else {
          failedRules.add('${rule.id}:pattern');
        }
        continue;
      }
      matchedRules.add(rule.id);
      final fields = _readFields(compiled, match, text);
      events.add(
        MudEvent(
          kind: _presentationKind(rule),
          source: rule.id,
          text: match.group(0) ?? text,
          fields: fields,
          data: _ruleData(rule, fields),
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

  List<MudEvent> _parseLegacySections(
    MudParserRule rule,
    String text,
    DateTime? receivedAt,
  ) {
    final headingPattern = '${rule.metadata['headingPattern'] ?? ''}'.trim();
    if (headingPattern.isEmpty) return const [];
    final titleGroup = int.tryParse('${rule.metadata['titleGroup'] ?? 1}') ?? 1;
    final sections = rule.metadata['sections'];
    if (sections is! Map) return const [];
    final heading = _compile(headingPattern, true);
    if (heading == null) return const [];
    final headings = heading.allMatches(text).toList(growable: false);
    if (headings.isEmpty) return const [];
    final events = <MudEvent>[];
    for (var index = 0; index < headings.length; index++) {
      final current = headings[index];
      final title = _safeGroup(current, titleGroup)?.trim() ?? '';
      final section = sections[title];
      if (section is! Map) continue;
      final start = current.end;
      final end = index + 1 < headings.length
          ? headings[index + 1].start
          : text.length;
      final body = text.substring(start, end);
      final declarationPattern = '${section['declarationPattern'] ?? ''}';
      final declaration = _compile(declarationPattern, true);
      if (declaration == null) continue;
      final syntaxGroup = int.tryParse('${section['syntaxGroup'] ?? 1}') ?? 1;
      final labelGroup = int.tryParse('${section['labelGroup'] ?? 2}') ?? 2;
      final allowed = {
        for (final item
            in section['allowedCommands'] is List
                ? section['allowedCommands'] as List
                : const [])
          '$item'.trim().toLowerCase(),
      };
      final definitions = section['commandDeclarations'] is Map
          ? section['commandDeclarations'] as Map
          : const {};
      final commands = <Map<String, Object?>>[];
      for (final match in declaration.allMatches(body)) {
        final syntax = _safeGroup(match, syntaxGroup)?.trim() ?? '';
        final label = _safeGroup(match, labelGroup)?.trim() ?? syntax;
        if (syntax.isEmpty ||
            (allowed.isNotEmpty && !allowed.contains(syntax.toLowerCase()))) {
          continue;
        }
        final rawDefinitions =
            definitions[syntax] ?? definitions[syntax.toLowerCase()];
        final items = rawDefinitions is List ? rawDefinitions : const [];
        final definition = items.isNotEmpty && items.first is Map
            ? items.first as Map
            : const {};
        final command = '${definition['template'] ?? syntax}'.trim();
        if (command.isEmpty) continue;
        final item = <String, Object?>{
          'id': '${rule.id}:$title:${commands.length}',
          'label': label.isEmpty ? syntax : label,
          'command': command,
          'group': title,
          if (definition['confirm'] == true) 'confirm': true,
        };
        if (definition['interactive'] == true) item['interactive'] = true;
        if (definition['popup'] is Map) {
          item['popup'] = Map<String, Object?>.from(
            (definition['popup'] as Map).map(
              (key, value) => MapEntry('$key', value),
            ),
          );
        }
        commands.add(item);
      }
      if (commands.isEmpty) continue;
      events.add(
        MudEvent(
          kind: MudEventKind.shortcuts,
          source: rule.id,
          text: title,
          fields: {'title': title},
          data: {'items': commands, 'replace': true},
          receivedAt: receivedAt,
        ),
      );
    }
    return events;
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
      final fields = _readFields(compiled, match, row);
      final data = _ruleData(compiled.rule, fields);
      if (compiled.rule.replace) data['replace'] = events.isEmpty;
      events.add(
        MudEvent(
          kind: _presentationKind(compiled.rule),
          source: compiled.rule.id,
          text: row,
          fields: fields,
          data: data,
          receivedAt: receivedAt,
        ),
      );
    }
    return events;
  }

  List<MudEvent> _parseCommandRows(
    _CompiledMudParserRule compiled,
    String text,
    DateTime? receivedAt,
  ) {
    final expression = compiled.rowPattern;
    if (expression == null) return const [];
    final rule = compiled.rule;
    final syntaxGroup = _metadataInt(rule, 'syntaxGroup', 1);
    final labelGroup = _metadataInt(rule, 'labelGroup', 2);
    final commandField = _metadataText(rule, 'commandField', 'command');
    final labelField = _metadataText(rule, 'labelField', 'label');
    final template = _metadataText(rule, 'commandTemplate', '');
    final group = _metadataText(rule, 'group', '');
    final items = <Map<String, Object?>>[];
    var index = 0;
    for (final match in expression.allMatches(text)) {
      final row = match.group(0) ?? '';
      final fields = _readFields(compiled, match, row);
      final syntax =
          (fields[commandField] ?? _safeGroup(match, syntaxGroup) ?? '').trim();
      if (syntax.isEmpty) continue;
      final label =
          (fields[labelField] ?? _safeGroup(match, labelGroup) ?? syntax)
              .trim();
      final values = <String, String>{
        ...fields,
        'syntax': syntax,
        'command': syntax,
        'label': label,
      };
      final command = _expandCommandTemplate(
        template.isEmpty ? syntax : template,
        values,
      ).trim();
      if (command.isEmpty) continue;
      final item = <String, Object?>{
        'id': '${rule.id}:$index',
        'label': label.isEmpty ? syntax : label,
        'command': command,
        if (group.isNotEmpty) 'group': group,
      };
      final popup = _expandPopupObject(rule.metadata['popup'], values);
      if (popup is Map && popup.isNotEmpty) {
        item['popup'] = popup;
        item['interactive'] = true;
      }
      if (rule.metadata['confirm'] == true) item['confirm'] = true;
      items.add(item);
      index++;
    }
    if (items.isEmpty) return const [];
    return [
      MudEvent(
        kind: MudEventKind.shortcuts,
        source: rule.id,
        text: _metadataText(rule, 'title', rule.id),
        fields: {'title': _metadataText(rule, 'title', rule.id)},
        data: {
          'items': items,
          'replace': rule.replace,
          if (_metadataText(rule, 'catalogKey', '').isNotEmpty)
            'catalogKey': _metadataText(rule, 'catalogKey', ''),
        },
        receivedAt: receivedAt,
      ),
    ];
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

  int _metadataInt(MudParserRule rule, String key, int fallback) {
    final value = rule.metadata[key];
    return value is num ? value.toInt() : int.tryParse('$value') ?? fallback;
  }

  String _metadataText(MudParserRule rule, String key, String fallback) {
    final value = '${rule.metadata[key] ?? ''}'.trim();
    return value.isEmpty ? fallback : value;
  }

  String _expandCommandTemplate(String template, Map<String, String> fields) {
    var result = template;
    for (final entry in fields.entries) {
      result = result
          .replaceAll('{${entry.key}}', entry.value)
          .replaceAll('{{${entry.key}}}', entry.value);
    }
    return result;
  }
}

MudEventKind _presentationKind(MudParserRule rule) {
  return rule.presentation == 'popup' || rule.kind == MudEventKind.popup
      ? MudEventKind.popup
      : rule.kind;
}

Map<String, Object?> _ruleData(MudParserRule rule, Map<String, String> fields) {
  final data = <String, Object?>{...rule.metadata, 'replace': rule.replace};
  if (rule.kind == MudEventKind.room && fields['exits'] != null) {
    final separator =
        '${rule.metadata['exitSeparator'] ?? r'\s*(?:、|，|,|/|\||\s+和\s+|\s+以及\s+)\s*'}';
    try {
      data['exits'] = fields['exits']!
          .split(RegExp(separator))
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList(growable: false);
    } on FormatException {
      data['exits'] = [fields['exits']!.trim()];
    }
  }
  if (rule.presentation != 'native') data['presentation'] = rule.presentation;
  if (_presentationKind(rule) != MudEventKind.popup) return data;

  final popup = rule.popup;
  final title = _expandPopupValue(
    popup['title'] ?? rule.metadata['title'],
    fields,
  );
  final type = _expandPopupValue(
    popup['type'] ?? rule.metadata['type'],
    fields,
  );
  if (title.isNotEmpty) fields['title'] = title;
  if (type.isNotEmpty) fields['type'] = type;

  for (final key in const ['actions', 'options', 'fields']) {
    final value = popup[key] ?? rule.metadata[key];
    final expanded = _expandPopupList(value, fields);
    if (expanded.isNotEmpty) data[key] = expanded;
  }
  for (final key in const [
    'confirmationOrders',
    'cancelCommand',
    'quantity',
    'quantityInitial',
  ]) {
    final value = popup[key] ?? rule.metadata[key];
    if (value != null) data[key] = _expandPopupObject(value, fields);
  }
  return data;
}

String _expandPopupValue(Object? value, Map<String, String> fields) {
  if (value == null) return '';
  var result = '$value';
  for (final entry in fields.entries) {
    result = result
        .replaceAll('{${entry.key}}', entry.value)
        .replaceAll('{{${entry.key}}}', entry.value);
  }
  return result;
}

Object? _expandPopupObject(Object? value, Map<String, String> fields) {
  if (value is String) return _expandPopupValue(value, fields);
  if (value is List) {
    return [for (final item in value) _expandPopupObject(item, fields)];
  }
  if (value is Map) {
    return {
      for (final entry in value.entries)
        '${entry.key}': _expandPopupObject(entry.value, fields),
    };
  }
  return value;
}

List<Object?> _expandPopupList(Object? value, Map<String, String> fields) {
  if (value is! List) return const [];
  return [for (final item in value) _expandPopupObject(item, fields)];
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
