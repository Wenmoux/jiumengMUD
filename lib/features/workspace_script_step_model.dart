// [INPUT]: 步骤原文、共享步骤类型、扩展调用词法、语句边界和路线解析。
// [OUTPUT]: 步骤分类、可读摘要和保留原语法的字段序列化。
// [POS]: 脚本编辑器的步骤模型。步骤表单与流程概览共用，不执行脚本。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

IconData _stepIcon(_StepKind kind) => switch (kind) {
  _StepKind.order => Icons.send_outlined,
  _StepKind.luaCall => Icons.functions,
  _StepKind.route || _StepKind.invoke => Icons.route_outlined,
  _StepKind.wait ||
  _StepKind.interval ||
  _StepKind.reset ||
  _StepKind.delay => Icons.timer_outlined,
  _StepKind.condition || _StepKind.cases => Icons.call_split,
  _StepKind.repeat ||
  _StepKind.whileLoop ||
  _StepKind.untilLoop ||
  _StepKind.each => Icons.loop,
  _StepKind.breakLoop => Icons.subdirectory_arrow_right,
  _StepKind.input || _StepKind.pick => Icons.tune,
  _StepKind.assign ||
  _StepKind.add ||
  _StepKind.math ||
  _StepKind.append ||
  _StepKind.clear => Icons.data_object,
  _StepKind.toggle => Icons.toggle_on_outlined,
  _StepKind.note => Icons.chat_bubble_outline,
  _StepKind.complete => Icons.flag_outlined,
  _StepKind.timeout => Icons.hourglass_bottom,
  _StepKind.stop || _StepKind.finish => Icons.stop_circle_outlined,
  _StepKind.raw => Icons.code,
};

class _StepDraft {
  _StepDraft(this.kind, this.values, {this.tag = '', this.multiple = false});
  final _StepKind kind;
  final List<String> values;
  final String tag;
  final bool multiple;
  static String _body(String source) {
    if (source.trim().isEmpty) return '无动作';
    try {
      final count = scriptStatements(source).length;
      return '$count 个步骤';
    } on FormatException {
      return '保留原文';
    }
  }

  String get summary => switch (kind) {
    _StepKind.luaCall => _luaSummary(values.first),
    _StepKind.wait =>
      '${values.first} 毫秒${values[1].isEmpty ? '' : '，满足 ${values[1]} 时继续'}',
    _StepKind.condition =>
      '如果 ${values.first}\n成立：${_body(values[1])}${values[2].isEmpty ? '' : ' · 否则：${_body(values[2])}'}',
    _StepKind.cases => '按 ${values.first} 选择 ${(values.length - 1) ~/ 2} 个分支之一',
    _StepKind.repeat => '重复 ${values.first} 次 · 每次 ${_body(values[1])}',
    _StepKind.whileLoop => '当 ${values.first} 时继续 · 每次 ${_body(values[1])}',
    _StepKind.untilLoop => '执行到 ${values.first} 成立 · 每次 ${_body(values[1])}',
    _StepKind.each => '遍历 ${values.first} · 每项 ${_body(values[1])}',
    _StepKind.breakLoop => '结束循环，执行完本次动作',
    _StepKind.assign => '${values.first} ← ${values[1]}',
    _StepKind.add => '${values.first} 增加 ${values[1]}',
    _StepKind.math => '${values.first} ← ${values[1]}',
    _StepKind.append => '向 ${values.first} 追加 ${values[1]}',
    _StepKind.clear => '清空 ${values.first}',
    _StepKind.input => '启程时填写 ${values[1]}',
    _StepKind.toggle => '${controls[tag]} ${values.first}',
    _StepKind.route => '${values.first}\n${values[1].replaceAll(';', ' → ')}',
    _StepKind.pick => '${values[1]} · ${multiple ? '多选' : '单选'}',
    _StepKind.complete when values.first.isEmpty => '计入完成次数',
    _StepKind.timeout when values.first.isEmpty => '按超时设置决定是否重跑',
    _StepKind.stop => '结束当前步骤组',
    _StepKind.finish when values.first.isEmpty => '停止运行',
    _ => values.join(' · '),
  };
  static String _luaSummary(String source) {
    try {
      final call = ScriptLuaCall.parse(source, 'main');
      return '${call.target} · ${call.arguments.length} 个参数';
    } on FormatException {
      return '保留函数调用原文';
    }
  }

  static const controls = {
    't+': '开启触发组',
    't-': '暂停触发组',
    't+id': '开启指定触发',
    't-id': '暂停指定触发',
    'ti+': '开启计时器',
    'ti-': '暂停计时器',
    't++': '开启模块触发',
    't--': '暂停模块触发',
    'ti++': '开启模块计时',
    'ti--': '暂停模块计时',
    'p+': '开启模块',
    'p-': '暂停模块',
    'p++': '开启全部模块',
    'p--': '暂停全部模块',
  };

  static _StepDraft parse(String source) {
    final raw = _StepDraft(_StepKind.raw, [source]);
    if (source.trim().startsWith('%%')) {
      try {
        ScriptLuaCall.parse(source, 'main');
        return _StepDraft(_StepKind.luaCall, [source]);
      } on FormatException {
        return raw;
      }
    }
    if (source.isEmpty || source.contains('//') || source.contains('/*')) {
      return raw;
    }
    final command = RegExp(
      r'^#([\w+-]+)\s*(.*)$',
      dotAll: true,
    ).firstMatch(source);
    final action = command?[1]?.toLowerCase() ?? '';
    final arg = (command?[2] ?? source).trim();
    _StepDraft single(_StepKind kind) => _StepDraft(kind, [arg], tag: action);
    final assignment = RegExp(
      r'^([^\s=]+)\s*=\s*(.*)$',
      dotAll: true,
    ).firstMatch(source);
    final pair = RegExp(r'^(\S+)\s+(.+)$', dotAll: true).firstMatch(arg);
    if (assignment != null ||
        const {'var', 'set', 'math', 'add', 'additem', 'pr'}.contains(action)) {
      final fields = assignment ?? pair;
      if (fields == null) return raw;
      final value = fields[2]!.trim();
      if (assignment != null || action == 'var' || action == 'set') {
        final literal = ScriptStep(
          ScriptOp.set,
          value.startsWith('{') && value.endsWith('}')
              ? value.substring(1, value.length - 1)
              : value,
        );
        if (literal.route case final path?) {
          return _StepDraft(_StepKind.route, [fields[1]!, path.join(';')]);
        }
      }
      try {
        final pick = ScriptPick.parse(value);
        if (pick != null) {
          return _StepDraft(_StepKind.pick, [
            fields[1]!,
            pick.title,
            for (final e in pick.choices.entries) ...[e.key, e.value],
          ], multiple: pick.multiple);
        }
      } on FormatException {
        return raw;
      }
      final kind = switch (action) {
        'pr' => _StepKind.input,
        'add' => _StepKind.add,
        'math' => _StepKind.math,
        'additem' => _StepKind.append,
        _ => _StepKind.assign,
      };
      return _StepDraft(kind, [fields[1]!, value], tag: action);
    }
    if (controls.containsKey(action)) return single(_StepKind.toggle);
    if (action == 'ts') {
      return _StepDraft(_StepKind.interval, [pair?[1] ?? arg, pair?[2] ?? '']);
    }
    if (action == 'tz') return single(_StepKind.reset);
    if (action == 'unvar') return single(_StepKind.clear);
    if (action == 'break') return single(_StepKind.breakLoop);
    if (action == 'wait' || action == 'wa') {
      try {
        final wait = scriptWaitParts(arg);
        return _StepDraft(_StepKind.wait, [
          wait.duration,
          wait.condition,
        ], tag: action);
      } on FormatException {
        return raw;
      }
    }
    if (action == 'complete') return single(_StepKind.complete);
    if (action == 'timeout') return single(_StepKind.timeout);
    if (action == 'finish') return single(_StepKind.finish);
    if (const {'stop', 'ab', 'abort'}.contains(action)) {
      return single(_StepKind.stop);
    }
    if (const {'sh', 'show', 'say', 'echo', 'mess', 'print'}.contains(action)) {
      return single(_StepKind.note);
    }
    if (action.isEmpty || action == 'send' || action == 'run') {
      if (RegExp(r'^@[\w.:\u3400-\u9fff]+$').hasMatch(arg)) {
        return _StepDraft(_StepKind.invoke, [arg.substring(1)], tag: action);
      }
      return single(_StepKind.order);
    }
    final blocks = _splitBlocks(arg);
    if (blocks == null) return raw;
    final (head, bodies) = blocks;
    if (action == 'if' && bodies.isNotEmpty && bodies.length <= 2) {
      return _StepDraft(_StepKind.condition, [
        head,
        bodies.first,
        bodies.length == 2 ? bodies.last : '',
      ]);
    }
    if (action == 'casedo' && bodies.isNotEmpty) {
      final values = [head];
      for (final body in bodies) {
        final label = RegExp(
          r'''^("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[^:'"{}]*)\s*:''',
        ).firstMatch(body);
        if (label == null) return raw;
        values.addAll([label[1]!.trim(), body.substring(label.end).trim()]);
      }
      return _StepDraft(_StepKind.cases, values);
    }
    if (action == 'forall' && bodies.length == 1) {
      return _StepDraft(_StepKind.each, [head, bodies.first]);
    }
    if (action == 'buff' && bodies.length <= 1) {
      final match = RegExp(r'^(.+)\s+(\S+)$').firstMatch(head);
      if (match != null) {
        return _StepDraft(_StepKind.delay, [
          match[1]!,
          match[2]!,
          bodies.firstOrNull ?? '',
        ]);
      }
    }
    if (action == 'loop' && bodies.length == 1) {
      return _StepDraft(_StepKind.repeat, [head, bodies.first], tag: action);
    }
    if ((action == 'while' || action == 'until') && bodies.length == 1) {
      return _StepDraft(
        action == 'while' ? _StepKind.whileLoop : _StepKind.untilLoop,
        [head, bodies.first],
      );
    }
    if (int.tryParse(action) != null && bodies.length == 1 && head.isEmpty) {
      return _StepDraft(_StepKind.repeat, [action, bodies.first]);
    }
    return raw;
  }

  static (String, List<String>)? _splitBlocks(String source) {
    final start = source.indexOf('{');
    if (start < 0) return (source, <String>[]);
    final bodies = <String>[];
    var depth = 0, begin = 0;
    for (var i = start; i < source.length; i++) {
      if (source[i] == '{') {
        if (depth++ == 0) begin = i + 1;
      } else if (source[i] == '}') {
        if (--depth < 0) return null;
        if (depth == 0) bodies.add(source.substring(begin, i).trim());
      } else if (depth == 0 && source[i].trim().isNotEmpty) {
        return null;
      }
    }
    return depth == 0 ? (source.substring(0, start).trim(), bodies) : null;
  }

  String write(List<String> v, String action, bool multi) {
    String wrapped(String value) => value.isEmpty ? '' : ' {$value}';
    String tagged(String args) =>
        action.isEmpty ? args : '#$action $args'.trimRight();
    return switch (kind) {
      _StepKind.raw => v.first,
      _StepKind.luaCall => v.first,
      _StepKind.route => '${v[0]}={"${parseApproach(v[1]).join(';')}"}',
      _StepKind.invoke => tagged('@${v.first}'),
      _StepKind.wait => tagged(
        '${v[0].trim().isEmpty ? '1000' : v[0].trim()}${wrapped(v[1].trim())}',
      ),
      _StepKind.pick =>
        '${v[0]} = %pick("${v[1]}", ${multi ? 0 : 1}, ${[for (var i = 2; i < v.length; i += 2) '${v[i]}:${v[i + 1]}'].join(', ')})',
      _StepKind.assign when action.isEmpty => '${v[0]} = ${v[1]}',
      _StepKind.assign ||
      _StepKind.input ||
      _StepKind.add ||
      _StepKind.append ||
      _StepKind.math => tagged('${v[0]} ${v[1]}'),
      _StepKind.condition => '#if ${v[0]} {${v[1]}}${wrapped(v[2])}',
      _StepKind.cases =>
        '#casedo ${v[0]} ${[for (var i = 1; i < v.length; i += 2) '{${v[i]}:${v[i + 1]}}'].join(' ')}',
      _StepKind.repeat => '${action.isEmpty ? '#' : '#loop '}${v[0]} {${v[1]}}',
      _StepKind.whileLoop => '#while ${v[0]} {${v[1]}}',
      _StepKind.untilLoop => '#until ${v[0]} {${v[1]}}',
      _StepKind.each => '#forall ${v[0]} {${v[1]}}',
      _StepKind.delay => '#buff ${v[0]} ${v[1]}${wrapped(v[2])}',
      _StepKind.interval => '#ts ${v[0]} ${v[1]}'.trimRight(),
      _ => tagged(v.first),
    };
  }
}
