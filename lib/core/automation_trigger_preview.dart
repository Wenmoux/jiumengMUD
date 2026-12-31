// [INPUT]: 触发规则、可见与带色逻辑行、结构化字段和当前变量。
// [OUTPUT]: 有序预演与脚本步骤，原行和历史快照供表达式及Lua读取。
// [POS]: 自动化预演分部；匹配与执行复用生产运行器。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation.dart';

extension AutomationTriggerPreview on SessionAutomation {
  Future<List<String>?> preview(
    AutomationTrigger rule,
    String text,
    AutomationSource source,
  ) async => (await previewTrigger(rule, text, source)).steps;

  Future<TriggerPreview> previewTrigger(
    AutomationTrigger rule,
    String text,
    AutomationSource source, {
    Map<String, Object?> fields = const {},
  }) async {
    checkMessageLength(text);
    if (rule.manual || rule.intervalMs > 0) {
      return (
        hits: const <({int number, String text})>[],
        captures: const <String?>[],
        steps: await _previewHit(
          rule,
          visibleText(text).trim(),
          const [],
          rawText: text,
        ),
      );
    }
    final visible = visibleText(text);
    if (source == AutomationSource.structured) {
      final line = visible.trim();
      if (!validAutomationEventTopic(line)) {
        throw const FormatException('结构化事件主题无效');
      }
      return _previewLines(
        rule,
        [line],
        source,
        fields: fields,
        variables:
            _triggers?.packages[rule.scriptScope]?.variables ??
            _triggerData.variables,
      );
    }
    return _previewLines(
      rule,
      text.replaceAll(r'$br#', '\n').split('\n'),
      source,
      variables:
          _triggers?.packages[rule.scriptScope]?.variables ??
          _triggerData.variables,
    );
  }

  Future<List<String>?> previewSequence(
    AutomationTrigger rule,
    List<String> lines,
    AutomationSource source,
  ) async => (await _previewLines(rule, lines, source)).steps;

  Future<TriggerPreview> _previewLines(
    AutomationTrigger rule,
    List<String> lines,
    AutomationSource source, {
    Map<String, Object?> fields = const {},
    Map<String, String> variables = const {},
  }) async {
    if (lines.length > _sequenceLineLimit) {
      throw const FormatException('一次预演最多 32 行');
    }
    final run = _TriggerRun();
    final hits = <({int number, String text})>[];
    for (final (index, raw) in lines.indexed) {
      final line = visibleText(raw).trim();
      if (line.isEmpty || line.startsWith('› ')) continue;
      checkMessageLength(line);
      final before = run.progress[source];
      final groups = await _matchTrigger(
        rule,
        source,
        line,
        (index: index, epoch: 0, time: 0),
        run,
        variables,
      );
      final hit = (number: index + 1, text: line);
      if (groups != null) {
        return (
          hits: [...hits, hit],
          captures: groups.skip(1).toList(),
          steps: await _previewHit(
            rule,
            line,
            groups,
            rawText: raw,
            rawHistory: lines.take(index + 1).toList(),
            fields: source == AutomationSource.structured
                ? automationEventFields(line, fields)
                : const {},
          ),
        );
      }
      final after = run.progress[source];
      if (before == after) continue;
      if (after == null || after.first.index == index) hits.clear();
      if (after != null) hits.add(hit);
    }
    return (
      hits: hits,
      captures: run.progress[source]?.captures ?? const [],
      steps: null,
    );
  }

  Future<List<String>?> previewStructured(
    AutomationTrigger rule,
    String topic,
    Map<String, Object?> values,
  ) async => (await previewTrigger(
    rule,
    topic,
    AutomationSource.structured,
    fields: values,
  )).steps;

  Future<List<String>> _previewHit(
    AutomationTrigger rule,
    String line,
    List<String?> groups, {
    Map<String, String> fields = const {},
    String? rawText,
    List<String>? rawHistory,
  }) async {
    final context = {
      'line': line,
      'room': room().name,
      'player': player(),
      ...fields,
      'rawline': rawText ?? line,
      if (rawHistory != null) '__rawHistory': jsonEncode(rawHistory),
    };
    final data = (_triggers?.packages[rule.scriptScope] ?? _triggerData).copy();
    await _capture(rule, context, data, null);
    return _script(rule, groups, context, data);
  }
}
