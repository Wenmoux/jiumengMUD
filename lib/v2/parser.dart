import 'events.dart';
import 'protocol.dart';

class MudParser {
  const MudParser(this.rules);

  final List<MudParserRule> rules;

  List<MudEvent> parse(String text, {DateTime? receivedAt}) {
    if (text.isEmpty) return const [];
    final events = <MudEvent>[];
    for (final rule in rules) {
      if (!_requiredTextMatches(rule, text)) continue;
      final rowPattern = rule.rowPattern;
      if (rowPattern != null) {
        events.addAll(_parseRows(rule, text, receivedAt));
        continue;
      }
      final match = _match(rule.pattern, rule.caseSensitive, text);
      if (match == null) {
        if (rule.emptyPattern != null &&
            _match(rule.emptyPattern, rule.caseSensitive, text) != null) {
          events.add(
            MudEvent(
              kind: rule.kind,
              source: rule.id,
              text: text,
              data: {...rule.metadata, 'empty': true},
              receivedAt: receivedAt,
            ),
          );
        }
        continue;
      }
      events.add(
        MudEvent(
          kind: rule.kind,
          source: rule.id,
          text: match.group(0) ?? text,
          fields: _readFields(rule, match, text),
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
    return List.unmodifiable(events);
  }

  List<MudEvent> _parseRows(
    MudParserRule rule,
    String text,
    DateTime? receivedAt,
  ) {
    final expression = _expression(rule.rowPattern, rule.caseSensitive);
    if (expression == null) return const [];
    final events = <MudEvent>[];
    for (final match in expression.allMatches(text)) {
      final row = match.group(0) ?? '';
      events.add(
        MudEvent(
          kind: rule.kind,
          source: rule.id,
          text: row,
          fields: _readFields(rule, match, row),
          data: {...rule.metadata, 'replace': rule.replace},
          receivedAt: receivedAt,
        ),
      );
    }
    return events;
  }

  Map<String, String> _readFields(
    MudParserRule rule,
    RegExpMatch match,
    String source,
  ) {
    final fields = <String, String>{};
    for (final entry in rule.fields.entries) {
      final fieldMatch = _match(
        entry.value.pattern,
        rule.caseSensitive,
        source,
      );
      final raw = fieldMatch?.group(entry.value.group) ??
          _safeGroup(match, entry.value.group);
      if (raw == null) continue;
      fields[entry.key] = _transform(raw, entry.value.transform);
    }
    return fields;
  }

  bool _requiredTextMatches(MudParserRule rule, String text) {
    final pattern = rule.requirePattern;
    return pattern == null || _match(pattern, rule.caseSensitive, text) != null;
  }

  RegExpMatch? _match(String? pattern, bool caseSensitive, String text) {
    final expression = _expression(pattern, caseSensitive);
    return expression?.firstMatch(text);
  }

  RegExp? _expression(String? pattern, bool caseSensitive) {
    if (pattern == null || pattern.isEmpty) return null;
    try {
      return RegExp(
        pattern,
        multiLine: true,
        caseSensitive: caseSensitive,
      );
    } on FormatException {
      return null;
    }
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
