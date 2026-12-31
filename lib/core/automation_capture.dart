// [INPUT]: 捕获配置、文字回包、目录项与结构化事件标量。
// [OUTPUT]: 带来源的变量、数据表、结构回执与安全动态匹配展开。
// [POS]: 触发器与机器人共用的数据层；不包含游戏命令或技能知识。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation_models.dart';

final _variableName = RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,31}$');
const _readOnlyVariables = {'line', 'room', 'player', 'key', 'value', 'score'};
final _eventTopic = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$');

bool validAutomationEventTopic(String topic) => _eventTopic.hasMatch(topic);

Map<String, String> automationEventFields(
  String topic,
  Map<String, Object?> values,
) {
  final fields = {'event_topic': topic};
  for (final entry in values.entries.take(64)) {
    if (entry.key == 'topic' || !_variableName.hasMatch(entry.key)) continue;
    final text = switch (entry.value) {
      final String value
          when value.length <= 2048 && !_control.hasMatch(value) =>
        value,
      final num value when value.isFinite => value.toString(),
      final bool value => value.toString(),
      _ => null,
    };
    if (text != null) fields['event_${entry.key}'] = text;
  }
  return Map.unmodifiable(fields);
}

Map<String, String> _variableMap(Object? raw) {
  final map = _obj(raw ?? <String, dynamic>{});
  _check(map.length <= 64, '变量最多 64 项');
  return Map.unmodifiable(
    map.map((name, value) {
      _check(
        _variableName.hasMatch(name) && !_readOnlyVariables.contains(name),
        '变量名无效或为只读变量：$name',
      );
      return MapEntry(name, _str(value, 2048, '变量值'));
    }),
  );
}

class AutomationCapture {
  AutomationCapture._(Map<String, dynamic> raw)
    : catalog = raw['source'] == 'catalog',
      structured = raw['source'] == 'structured',
      choices = _str(raw['choices'] ?? '', 32, '候选参数名'),
      pattern = _pattern(raw['pattern']),
      set = _variableMap(raw['set']),
      table = _str(raw['table'] ?? '', 32, '数据表'),
      key = _str(raw['key'] ?? '', 256, '表键'),
      value = _str(raw['value'] ?? '', 2048, '抓取值'),
      max = _str(raw['max'] ?? '', 512, '比较数值'),
      when = raw['when'] == null ? null : _readCondition(raw['when']),
      optional = raw['optional'] == true,
      _raw = Map.unmodifiable(raw) {
    _check(
      const ['text', 'catalog', 'structured'].contains(raw['source'] ?? 'text'),
      '抓取source须为text、catalog或structured',
    );
    _check(
      catalog || structured ? pattern.isEmpty : pattern.isNotEmpty,
      '文字抓取须配置pattern，目录及结构化抓取直接读取字段',
    );
    _check(choices.isEmpty || catalog, 'choices须与source:catalog一起使用');
    _check(set.isNotEmpty || table.isNotEmpty, '抓取须设置变量或数据表');
    _check(table.isEmpty || _variableName.hasMatch(table), '数据表名无效');
    _check(table.isEmpty || key.isNotEmpty && value.isNotEmpty, '数据表须指定键和值');
    _check(table.isNotEmpty || max.isEmpty, '数值择优须指定数据表');
    _check(raw['optional'] == null || raw['optional'] is bool, 'optional须为布尔值');
  }

  final String pattern, table, key, value, max, choices;
  final Map<String, String> set;
  final bool optional, catalog, structured;
  final ({String left, String op, String right})? when;
  final Map<String, dynamic> _raw;

  static ({String left, String op, String right}) _readCondition(Object? raw) {
    final fields = _obj(raw);
    final op = _str(fields['op'], 7, '比较符', required: true);
    _check(
      const {
        'lt',
        'le',
        'eq',
        'ne',
        'ge',
        'gt',
        'missing',
        'exists',
        'is',
        'isnot',
      }.contains(op),
      'when.op须为数值比较符、missing、exists、is或isnot',
    );
    return (
      left: _str(fields['left'], 512, '比较左值', required: true),
      op: op,
      right: _str(
        fields['right'] ?? '',
        512,
        '比较右值',
        required: op != 'missing' && op != 'exists',
      ),
    );
  }

  static List<AutomationCapture> read(Object? value) {
    final list = value ?? const [];
    _check(list is List && list.length <= 16, '每处最多 16 条抓取规则');
    return List.unmodifiable(
      (list as List).map((entry) => AutomationCapture._(_obj(entry))),
    );
  }

  Future<void> apply(
    AutomationData data,
    String line,
    Map<String, String> context, {
    void Function()? check,
    Iterable<bool Function()> sources = const [],
  }) async {
    _check(!catalog && !structured, '当前抓取不接受文字回包');
    final resolved = data.resolve(pattern, context, pattern: true);
    final groups = await matchMessageRegex(resolved.value, line);
    check?.call();
    _check(resolved.origin.current(), '抓取表达式的目录来源已刷新或失效');
    if (groups == null) return;
    data._capture(() => _apply(data, groups, {...context, 'line': line}), [
      ...sources,
      ...resolved.origin.checks,
    ]);
  }

  void applyStructured(
    AutomationData data,
    Map<String, String> context, {
    Iterable<bool Function()> sources = const [],
  }) {
    _check(structured, '当前抓取不接受结构化事件');
    data._capture(() => _apply(data, const [], context), sources);
  }

  void applyEntry(
    AutomationData data,
    CatalogEntry entry,
    Map<String, String> context, {
    Iterable<bool Function()> sources = const [],
  }) {
    _check(catalog, '文字抓取不能读取目录字段');
    if (entry.id == null) return;
    final fields = {
      ...context,
      'entry_id': entry.id!,
      'entry_name': entry.name,
      'entry_type': entry.type,
      'entry_status': entry.status,
      'entry_price': entry.price,
      if (entry.level != null) 'entry_level': '${entry.level}',
      if (entry.count != null) 'entry_count': '${entry.count}',
    };
    if (choices.isEmpty) {
      data._capture(() => _apply(data, const [], fields), sources);
      return;
    }
    var found = false;
    for (final op in entry.operations) {
      for (final parameter in op.parameters) {
        if (parameter.name != choices ||
            parameter.source != CatalogSource.server) {
          continue;
        }
        _check(!found, '目录项 ${entry.id} 含多个名为 $choices 的服务器参数，无法唯一选择');
        found = true;
        for (final choice in parameter.choices) {
          data._capture(
            () => _apply(data, const [], {
              ...fields,
              'choice_id': choice.id!,
              'choice_name': choice.name,
            }),
            sources,
          );
        }
      }
    }
  }

  void _apply(
    AutomationData data,
    List<String?> groups,
    Map<String, String> fields,
  ) {
    try {
      String expand(String template) {
        if (structured) return _expandEvent(data, template, groups, fields);
        if (catalog) {
          for (final match in RegExp(
            r'\$\{(entry_(?:id|name|level|type|status|price|count)|choice_(?:id|name))\}',
          ).allMatches(template)) {
            if (!fields.containsKey(match[1])) {
              throw AutomationMissingValue(match[1]!);
            }
          }
        }
        return data.expand(template, groups, fields);
      }

      if (when case final condition?
          when !_matchesCondition(condition, expand)) {
        return;
      }
      final values = set.map(
        (name, template) => MapEntry(name, expand(template)),
      );
      final index = table.isEmpty ? '' : expand(key);
      final found = table.isEmpty ? '' : expand(value);
      final scoreText = max.isEmpty ? '' : expand(max);
      final score = max.isEmpty ? null : num.tryParse(scoreText);
      if (max.isNotEmpty && (score == null || !score.isFinite)) {
        throw const FormatException('抓取的比较值不是有限数值');
      }
      for (final entry in values.entries) {
        data.set(entry.key, entry.value);
      }
      if (table.isNotEmpty) data.store(table, index, found, score: score);
    } on AutomationMissingValue {
      // 可选关联缺少键时跳过；格式错误仍报告，避免悄悄执行错误指令。
      if (!optional) rethrow;
    }
  }
}

String _expandEvent(
  AutomationData data,
  String template,
  List<String?> groups,
  Map<String, String> fields,
) {
  for (final match in _template.allMatches(template)) {
    final name = match[1];
    if (name != null &&
        name.startsWith('event_') &&
        !fields.containsKey(name)) {
      throw AutomationMissingValue(name);
    }
  }
  return data.expand(template, groups, fields);
}

bool _matchesCondition(
  ({String left, String op, String right}) condition,
  String Function(String) expand,
) {
  final op = condition.op;
  if (op == 'missing' || op == 'exists') {
    try {
      expand(condition.left);
    } on AutomationMissingValue {
      return op == 'missing';
    }
    return op == 'exists';
  }
  if (op == 'is' || op == 'isnot') {
    return (expand(condition.left) == expand(condition.right)) == (op == 'is');
  }
  num number(String template) {
    final value = num.tryParse(expand(template));
    _check(value != null && value.isFinite, '抓取条件须为有限数值');
    return value!;
  }

  final left = number(condition.left), right = number(condition.right);
  return switch (op) {
    'lt' => left < right,
    'le' => left <= right,
    'eq' => left == right,
    'ne' => left != right,
    'ge' => left >= right,
    'gt' => left > right,
    _ => throw StateError('未校验的数值比较符'),
  };
}

class AutomationEventFilter {
  AutomationEventFilter._(Map<String, dynamic> raw)
    : topic = _str(raw['topic'], 128, '结构化回执主题', required: true),
      _when = raw['when'] == null
          ? null
          : AutomationCapture._readCondition(raw['when']) {
    _check(validAutomationEventTopic(topic), '结构化回执主题无效');
  }

  final String topic;
  final ({String left, String op, String right})? _when;

  bool matches(AutomationData data, Map<String, String> fields) {
    final condition = _when;
    if (condition == null) return true;
    try {
      return _matchesCondition(
        condition,
        (text) => _expandEvent(data, text, const [], fields),
      );
    } on AutomationMissingValue {
      return false;
    }
  }
}

typedef AutomationCell = ({String value, num? score});

final _scriptPatternVariable = RegExp(r'\\Q@\{([^{}\r\n]{1,138})\}\\E');

String resolveScriptPattern(String pattern, Map<String, String> variables) =>
    pattern.replaceAllMapped(_scriptPatternVariable, (match) {
      final key = match[1]!;
      final value = variables[key];
      if (value == null || value.isEmpty) {
        throw AutomationMissingValue(key);
      }
      if (value.length > 128 || _control.hasMatch(value)) {
        throw FormatException('动态匹配变量 $key 超过单行安全范围');
      }
      return RegExp.escape(value);
    });

class AutomationSources {
  AutomationSources(Iterable<bool Function()> checks)
    : checks = Set.unmodifiable(checks);
  final Set<bool Function()> checks;
  bool current() => checks.every((check) => check());
}

class AutomationMissingValue extends FormatException {
  AutomationMissingValue(String name) : super('变量或表键未设置：$name');
}

class AutomationData {
  AutomationData([Map<String, String> initial = const {}])
    : variables = Map.of(initial);
  final Map<String, String> variables;
  final _tables = <String, Map<String, AutomationCell>>{};
  final _sources = <String, List<bool Function()>>{};
  Set<bool Function()> get sources => {
    for (final group in _sources.values) ...group,
  };
  Set<bool Function()>? _reading;

  void _capture(void Function() write, Iterable<bool Function()> sources) {
    final previous = _reading;
    _reading = sources.toSet();
    try {
      write();
    } finally {
      _reading = previous;
    }
  }

  void _readSource(String key, {bool inherit = true}) {
    final sources = _sources[key] ?? const <bool Function()>[];
    _check(
      sources.every((current) => current()),
      '抓取数据「$key」的目录来源已刷新或失效，请重新读取',
    );
    if (inherit) _reading?.addAll(sources);
  }

  AutomationSources rowSources(String name, String key) => AutomationSources([
    ...?_sources['t:$name'],
    ...?_sources['t:$name:$key'],
  ]);

  void bindTable(String name, Iterable<bool Function()> sources) {
    _check(_tables.containsKey(name) || _tables.length < 8, '数据表最多 8 张');
    _tables.putIfAbsent(name, () => {});
    _sources['t:$name'] = List.unmodifiable(sources.toSet());
  }

  void _writeSource(String key) {
    if (_reading?.isNotEmpty ?? false) {
      _sources[key] = List.unmodifiable(_reading!);
    } else {
      _sources.remove(key);
    }
  }

  AutomationData copy() {
    final copy = AutomationData(variables);
    for (final entry in _tables.entries) {
      copy._tables[entry.key] = Map.of(entry.value);
    }
    copy._sources.addAll(_sources);
    return copy;
  }

  void clear() {
    variables.clear();
    _tables.clear();
    _sources.clear();
  }

  void clearTable(String name) {
    _tables.remove(name);
    _sources.remove('t:$name');
    _sources.removeWhere((key, _) => key.startsWith('t:$name:'));
  }

  void clearVariable(String name) {
    variables.remove(name);
    _sources.remove('v:$name');
  }

  Map<String, AutomationCell> table(String name) {
    _readSource('t:$name');
    final rows = _tables[name] ?? const <String, AutomationCell>{};
    for (final key in rows.keys) {
      _readSource('t:$name:$key');
    }
    return Map.unmodifiable(rows);
  }

  void set(String name, String value) {
    _check(
      value.length <= 2048 &&
          (variables.containsKey(name) || variables.length < 64),
      '变量超过 64 项或 2048 字',
    );
    variables[name] = value;
    _writeSource('v:$name');
  }

  void store(String name, String key, String value, {num? score}) {
    _check(
      key.isNotEmpty && key.length <= 256 && value.length <= 2048,
      '表键须为 1 至 256 字，值最多 2048 字',
    );
    _check(_tables.containsKey(name) || _tables.length < 8, '数据表最多 8 张');
    final rows = _tables.putIfAbsent(name, () => {});
    _check(rows.containsKey(key) || rows.length < 512, '每张数据表最多 512 项');
    final previous = rows[key];
    _readSource('t:$name:$key', inherit: false);
    if (score == null || previous?.score == null || score > previous!.score!) {
      rows[key] = (value: value, score: score);
      _writeSource('t:$name:$key');
    }
  }

  ({String value, AutomationSources origin}) resolve(
    String template,
    Map<String, String> context, {
    bool pattern = false,
  }) {
    final previous = _reading;
    _reading = {};
    try {
      final value = pattern
          ? expandPattern(template, context)
          : expand(template, const [], context);
      return (value: value, origin: AutomationSources(_reading!));
    } finally {
      _reading = previous;
    }
  }

  // 先识别方案中的引号，再插入来源文字。回包中的反斜杠不能跳出字面量。
  String expandPattern(String template, Map<String, String> context) {
    String part(String s) => expand(s, const [], context);
    if (!template.contains(r'\Q')) return part(template);
    final result = StringBuffer();
    var end = 0;
    for (final quote in RegExp(
      r'\\Q(.*?)\\E',
      dotAll: true,
    ).allMatches(template)) {
      result.write(part(template.substring(end, quote.start)));
      result.write(RegExp.escape(part(quote[1]!)));
      end = quote.end;
    }
    return (result..write(part(template.substring(end)))).toString();
  }

  String expandEvent(
    String template,
    List<String?> groups,
    Map<String, String> fields,
  ) => _expandEvent(this, template, groups, fields);

  String expand(
    String template,
    List<String?> groups, [
    Map<String, String> context = const {},
  ]) {
    if (!template.contains(r'$') && !template.contains('%')) return template;
    final all = {...variables, ...context};
    return template.replaceAllMapped(
      RegExp(
        r'\$\{([A-Za-z_][A-Za-z0-9_]*)(?:\[([^\]\r\n]{1,256})\])?\}|\$(\d{1,2})|%(\d{1,2})',
      ),
      (m) {
        if (m[1] case final name?) {
          if (m[2] case final index?) {
            for (final match in _template.allMatches(index)) {
              final variable = match[1];
              if (variable != null && !context.containsKey(variable)) {
                _readSource('v:$variable');
              }
            }
            final key = expandAutomation(index, groups, all);
            _readSource('t:$name');
            _readSource('t:$name:$key');
            return _tables[name]?[key]?.value ??
                (throw AutomationMissingValue('$name[$key]'));
          }
          if (!context.containsKey(name)) _readSource('v:$name');
          return all[name] ?? (throw AutomationMissingValue(name));
        }
        final index = int.parse(m[3] ?? m[4]!);
        _check(index < groups.length, '捕获组不存在：$index');
        return groups[index] ?? '';
      },
    );
  }
}
