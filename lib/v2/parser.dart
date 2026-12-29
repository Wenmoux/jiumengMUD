import 'protocol.dart';
import 'events.dart';

class MudParser {
  const MudParser(this.rules);

  final List<MudParserRule> rules;

  List<MudEvent> parse(String text, {DateTime? receivedAt}) {
    final events = <MudEvent>[];
    for (final rule in rules) {
      final match = _match(rule, text);
      if (match == null && rule.rowPattern == null) continue;
      if (rule.rowPattern != null) {
        events.addAll(_parseRows(rule, text, receivedAt));
        continue;
      }
      final fields = _readFields(rule, match!, text);
      events.add(
        MudEvent(
          kind: rule.kind,
          source: rule.id,
          text: match.group(0) ?? text,
          fields: fields,
          data: rule.metadata,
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

  RegExpMatch? _match(MudParserRule rule, String text) {
    final pattern = rule.pattern;
    if (pattern == null || pattern.isEmpty) return null;
    return RegExp(
      pattern,
      multiLine: true,
      caseSensitive: rule.caseSensitive,
    ).firstMatch(text);
  }

  List<MudEvent> _parseRows(
    MudParserRule rule,
    String text,
    DateTime? receivedAt,
  ) {
    final pattern = rule.rowPattern;
    if (pattern == null || pattern.isEmpty) return const [];
    final expression = RegExp(
      pattern,
      multiLine: true,
      caseSensitive: rule.caseSensitive,
    );
    return [
      for (final match in expression.allMatches(text))
        MudEvent(
          kind: rule.kind,
          source: rule.id,
          text: match.group(0) ?? '',
          fields: _readFields(rule, match, match.group(0) ?? ''),
          data: rule.metadata,
          receivedAt: receivedAt,
        ),
    ];
  }

  Map<String, String> _readFields(
    MudParserRule rule,
    RegExpMatch match,
    String source,
  ) {
    final fields = <String, String>{};
    for (final entry in rule.fields.entries) {
      final fieldMatch = RegExp(
        entry.value.pattern,
        multiLine: true,
        caseSensitive: rule.caseSensitive,
      ).firstMatch(source);
      final raw =
          fieldMatch?.group(entry.value.group) ??
          match.group(entry.value.group);
      if (raw == null) continue;
      fields[entry.key] = _transform(raw, entry.value.transform);
    }
    return fields;
  }

  String _transform(String value, String? transform) {
    return switch (transform) {
      'trim' => value.trim(),
      'lower' => value.toLowerCase(),
      'collapseSpaces' => value.trim().replaceAll(RegExp(r'\s+'), ' '),
      _ => value,
    };
  }
}
