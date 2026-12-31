// [INPUT]: 包内别名、存档指令串与路线、回执重定义、手选分支、原模块和位置参数。
// [OUTPUT]: 展开静态调用和重定义，按原值与静态候选绑定续接，可信指令串交由运行时校验。
// [POS]: 导入时编译全部候选动作。运行期以会话变量选择当前定义。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'legacy_triggers.dart';

final _position = RegExp(r'%(\d+)');

int _aliasArity(String source) {
  var highest = 0;
  for (final match in _position.allMatches(source)) {
    final index = int.tryParse(match[1]!) ?? 0;
    if (index < 1 || index > 9) throw const FormatException('别名参数须为 %1 至 %9');
    if (index > highest) highest = index;
  }
  return highest;
}

bool _plainAliasTemplate(String command) {
  final text = command.replaceAll(_position, 'item');
  return ScriptProgram.validOrder(text) &&
      !RegExp(r'''["'$%]''').hasMatch(text);
}

String _aliasInput(String key, int arity) =>
    '^${RegExp.escape(key)}${List.filled(arity, r'\s+([\w\u3400-\u9fff-]+)').join()}\$';

class _LsuSymbols {
  final aliases = <String, String>{};
  final overrides = <String, List<String>>{};
  static final definition = RegExp(
    r'^#alias\s+([\w\u3400-\u9fff.-]+)\s+\{(.+)\}$',
    caseSensitive: false,
    dotAll: true,
  );
  static String selector(String full) {
    final id = sha256.convert(utf8.encode(full)).toString().substring(0, 16);
    return '${full.split('::').first}::__alias_$id';
  }

  final _aliasOwners = <String, Set<String>>{};
  final _timerOwners = <String, Set<String>>{};
  final dormantTimers = <String>{};
  final _timerNames = <String>{};
  final savedOrders = <String, Set<String>>{};
  final savedLists = <String, Set<String>>{};

  _LsuSymbols(List<LsuRecord> records, RegExp sensitive) {
    String accepted(String value, {Set<String> blocked = const {}}) {
      if (sensitive.hasMatch(value)) return '';
      try {
        ScriptProgram.staticOrders(value, blockedOrders: blocked);
        return value;
      } on FormatException {
        return '';
      }
    }

    for (final r in records) {
      final module = r.package.isEmpty ? 'main' : r.package.toLowerCase();
      final source = r.fields[r.kind == 'Aliases' ? 'Value' : 'CMD'] ?? '';
      if (r.kind == 'Variables') {
        final key = (r.fields['Key'] ?? '').trim().toLowerCase();
        if (RegExp(r'^[a-z_][a-z0-9_.]{0,63}$').hasMatch(key) &&
            !sensitive.hasMatch(key)) {
          final value = r.fields['Value'] ?? '';
          (savedOrders['$module::$key'] ??= {}).add(accepted(value));
          (savedLists['$module::$key'] ??= {}).add(
            value.length <= 2048 &&
                    !sensitive.hasMatch(value) &&
                    RegExp(
                      r'^@(?:[\w\u3400-\u9fff]+::)?[\w\u3400-\u9fff.]+(?:\|@(?:[\w\u3400-\u9fff]+::)?[\w\u3400-\u9fff.]+){0,63}$',
                    ).hasMatch(value)
                ? value
                : '',
          );
        }
      }
      if (const {'Triggers', 'Timers', 'Buttons', 'Aliases'}.contains(r.kind) &&
          source.length <= 12000 &&
          source.toLowerCase().contains('#alias')) {
        List<String> lines;
        try {
          lines = scriptStatements(source);
        } on FormatException {
          lines = const [];
        }
        for (final line in lines) {
          final match = definition.firstMatch(line);
          if (match == null) continue;
          final key = match[1]!.toLowerCase();
          (_aliasOwners[key] ??= {}).add(module);
          final bodies = overrides['$module::$key'] ??= [];
          if (!bodies.contains(match[2]!)) bodies.add(match[2]!);
        }
      }
      if (r.kind == 'Timers') {
        final id = (r.fields['Name'] ?? '').trim();
        if (id.isNotEmpty) (_timerOwners[id] ??= {}).add(module);
        final name = '$module::$id';
        if (_timerNames.add(name) &&
            id.isNotEmpty &&
            r.fields['Enabled'] == '0') {
          dormantTimers.add(name);
        } else {
          dormantTimers.remove(name);
        }
      } else if (r.kind == 'Aliases') {
        final key = (r.fields['Key'] ?? '').trim().toLowerCase();
        if (key.isEmpty) continue;
        (_aliasOwners[key] ??= {}).add(module);
        final full = '$module::$key';
        aliases[full] =
            aliases.containsKey(full) || (r.fields['CD'] ?? '0') != '0'
            ? ''
            : r.fields['Value'] ?? '';
      }
    }
    final blocked = _aliasOwners.keys.toSet();
    for (final key in savedOrders.keys.toList()) {
      savedOrders[key] = {
        for (final value in savedOrders[key]!)
          if (ScriptProgram.validOrder(value) &&
              !value.contains(RegExp(r'[;|{}#]')) &&
              blocked.contains(value.split(RegExp(r'\s+')).first.toLowerCase()))
            value
          else
            accepted(value, blocked: blocked),
      };
    }
  }

  String? savedOrder(String key, {bool allowFallback = true}) =>
      _savedValue(savedOrders, key, allowFallback);

  String? savedList(String key, {bool allowFallback = true}) =>
      _savedValue(savedLists, key, allowFallback);

  String? _savedValue(
    Map<String, Set<String>> stored,
    String key,
    bool allowFallback,
  ) {
    final exact = stored[key];
    if (exact == null && !allowFallback) return null;
    final owners = exact == null
        ? stored.entries
              .where(
                (entry) => entry.key.split('::').last == key.split('::').last,
              )
              .map((entry) => entry.value)
              .toList()
        : [exact];
    if (owners.length != 1 || owners.single.length != 1) return null;
    final value = owners.single.single;
    return value.isEmpty ? null : value;
  }

  String resolve(String key, String module, {bool timer = false}) {
    if (key.startsWith('self::')) return '$module::${key.substring(6)}';
    if (key.contains('::')) return key;
    final owners = (timer ? _timerOwners : _aliasOwners)[key];
    if (owners == null || owners.contains(module)) return '$module::$key';
    if (owners.length != 1) throw FormatException('跨模块名称不唯一：$key');
    return '${owners.single}::$key';
  }
}

class _LsuAliases {
  _LsuAliases(this.symbols, this.sensitive, this.root, {this.choice});
  final _LsuSymbols symbols;
  final RegExp sensitive;
  final String root;
  final ({String alias, String body})? choice;
  final _stack = <String>{};
  int _steps = 0;
  bool omittedDisplay = false;
  final optionalPrompts = <String, String>{};
  static final _setupPrompt = RegExp(
    r'^#if\s+@([\w.]+)\s*=\s*""\s*\{\s*#pr\s+\1\s+([^{};]+);?\s*\}$',
    caseSensitive: false,
  );
  static final _index = RegExp(r'%i\b', caseSensitive: false);
  static final _loop = RegExp(r'^#loop\s+(\d+)$', caseSensitive: false);
  static final _variableToggle = RegExp(
    r'^#t[+-]\s+@([\w.\u3400-\u9fff]+)$',
    caseSensitive: false,
  );
  static final _literalAssignment = RegExp(
    r'^([\w.\u3400-\u9fff]+)\s*=\s*"?([\w.\u3400-\u9fff-]{1,60})"?$',
  );

  static final _run = RegExp(r'^#run\s+', caseSensitive: false);
  static final _call = RegExp(
    r'^([\w\u3400-\u9fff.-]+(?:::[\w\u3400-\u9fff.-]+)?)(?:\s+(.*))?$',
    dotAll: true,
  );
  static final _ref = ScriptExpression.variablePattern;
  static final _assign = RegExp(
    r'^(#(?:var|set|additem|math|add|unvar|pr)\s+)(\S+)|^([^\s=]+)(?=\s*=)',
    caseSensitive: false,
  );
  static final _toggle = RegExp(
    r'^(#ti?[+-](?:id|[+-])?)(?:\s+(.*))?$',
    caseSensitive: false,
  );
  static final _timer = RegExp(
    r'^(#ts\s+\S+|#tz|#ti[+-])(?:\s+(.+))?$',
    caseSensitive: false,
  );
  static final _condition = RegExp(
    r'^#(if|case|casedo|while|until)\b',
    caseSensitive: false,
  );
  static final _repeat = RegExp(
    r'^(#(?:loop\s+\d+|\d+)\s+)(.+)$',
    caseSensitive: false,
    dotAll: true,
  );
  static final _abort = RegExp(r'#(?:ab|abort|stop)\b', caseSensitive: false);
  static final _parameter = RegExp(
    r'''%[1-9](?!\d)|@[\w\u3400-\u9fff.]+(?:::[\w\u3400-\u9fff.]+)?|[\w\u3400-\u9fff.-]+|"[\w\u3400-\u9fff. -]+"|\{[\w\u3400-\u9fff. -]+\}''',
  );

  List<String> expand(String source) => _block(source, root, null, 0);

  String _resolve(String name, String module) {
    if (name.toLowerCase().startsWith('self::')) {
      return '$module::${name.substring(6)}';
    }
    return name.contains('::') ? name : '$module::$name';
  }

  String _substitute(String text, String module, List<String>? args) {
    if (module != root) {
      text = text.replaceAllMapped(
        _ref,
        (match) => '@${_resolve(match[1]!, module)}',
      );
    }
    if (args == null) return text;
    var length = text.length;
    return text.replaceAllMapped(_position, (match) {
      final index = int.tryParse(match[1]!) ?? 0;
      if (index < 1 || index > args.length) {
        throw const FormatException('别名缺少参数');
      }
      final value = args[index - 1];
      length += value.length - match[0]!.length;
      if (length > 12000) throw const FormatException('别名展开过长');
      return value;
    });
  }

  List<String> _arguments(String text, String module, List<String>? args) {
    final result = <String>[];
    var index = 0;
    while (index < text.length) {
      final match = _parameter.matchAsPrefix(text, index);
      if (match == null ||
          result.length >= 9 ||
          match.end < text.length && text[match.end].trim().isNotEmpty) {
        throw const FormatException('别名参数不是独立的文字、变量或捕获');
      }
      var value = match[0]!;
      if (value.startsWith('{')) {
        value = '"${value.substring(1, value.length - 1)}"';
      }
      if (value.startsWith('@')) {
        value = '@${_resolve(value.substring(1), module)}';
      }
      result.add(_substitute(value, module, args));
      index = match.end;
      while (index < text.length && text[index].trim().isEmpty) {
        index++;
      }
    }
    return result;
  }

  List<String> _block(
    String source,
    String module,
    List<String>? args,
    int depth, {
    bool conditional = false,
    Map<String, String> inherited = const {},
  }) {
    // 别名层数按真实调用栈计算；条件嵌套受解析边界和总语句数约束。
    if (_stack.length > 8 ||
        source.length > 12000 ||
        sensitive.hasMatch(source)) {
      throw const FormatException('别名依赖或嵌套层次不支持');
    }
    final output = <String>[];
    final known = {...inherited};
    var length = 0;
    for (var statement in _lsuStatements(source)) {
      if (++_steps > 160) throw const FormatException('展开超过 160 条语句');
      if (depth > 0 && _displayDirective.hasMatch(statement)) {
        omittedDisplay = true;
        continue;
      }
      // 共享队列每秒最多发四条，更高的上限和关闭额外限速均不改变发送时序。
      if (RegExp(
        r'^#cq\s+\d{1,3}$',
        caseSensitive: false,
      ).hasMatch(statement)) {
        final rate = int.parse(statement.split(RegExp(r'\s+')).last);
        if (rate == 0 || rate >= 4) continue;
      }
      final switchKey = _variableToggle
          .firstMatch(statement)?[1]
          ?.toLowerCase();
      if (switchKey != null && known.containsKey(switchKey)) {
        statement = '${statement.substring(0, 3)} ${known[switchKey]}';
      }
      final lines = _statement(
        statement,
        module,
        args,
        depth,
        conditional,
        known,
      );
      final assignment = _assign.hasMatch(statement)
          ? _literalAssignment.firstMatch(_substitute(statement, module, args))
          : null;
      if (assignment != null) {
        known[assignment[1]!.toLowerCase()] = assignment[2]!;
      } else if (_assign.hasMatch(statement)) {
        final assigned = _assign.firstMatch(statement)!;
        final name = (assigned[2] ?? assigned[3]!).toLowerCase();
        if (name.contains('::')) {
          known.clear();
        } else {
          known.removeWhere((k, v) => k == name || k.startsWith('$name.'));
        }
      } else if (!_toggle.hasMatch(statement)) {
        known.clear();
      }
      for (final line in lines) {
        length += line.length + 2;
        if (length > 12000) throw const FormatException('展开的步骤过长');
        output.add(line);
      }
    }
    return output;
  }

  List<String> _statement(
    String text,
    String module,
    List<String>? args,
    int depth,
    bool conditional,
    Map<String, String> known,
  ) {
    if (_lsuChoiceStart.hasMatch(text)) {
      throw const FormatException('选择须从独立的手动入口启动');
    }
    if (conditional && text.toLowerCase() == 'quit') return const ['#finish'];
    String data(String value) => _substitute(value, module, args);
    if (text.startsWith('%%')) {
      final call = ScriptLuaCall.parse(data(text), module);
      return ['%%${call.target}(${call.arguments.join(', ')})'];
    }
    String child(String body, {bool branch = false}) => _block(
      body,
      module,
      args,
      depth + 1,
      conditional: conditional || branch,
      inherited: branch ? known : const {},
    ).join(';');
    final branch = _condition.firstMatch(text);
    if (branch != null) {
      return [
        _lsuBranch(
          branch[1]!.toLowerCase(),
          text.substring(branch.end).trim(),
          data,
          (body) => child(body, branch: true),
        ),
      ];
    }
    final each = RegExp(
      r'^#forall\s+([^{]+)\{(.*)\}$',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(text);
    if (each != null) {
      final body = <String>[];
      for (final row in _lsuStatements(each[2]!)) {
        if (RegExp(r'^#run\s+%i$', caseSensitive: false).hasMatch(row)) {
          body.add('#run %i');
        } else {
          body.add(child(row));
        }
      }
      return ['#forall ${data(each[1]!.trim())} {${body.join(';')}}'];
    }
    final repeat = _repeat.firstMatch(text);
    if (repeat != null) {
      var body = repeat[2]!;
      if (body.startsWith('{') && body.endsWith('}')) {
        body = body.substring(1, body.length - 1);
      }
      final count = _loop.firstMatch(repeat[1]!.trim());
      if (count != null &&
          _index.hasMatch(body) &&
          !RegExp(r'#break\b', caseSensitive: false).hasMatch(body)) {
        final times = int.tryParse(count[1]!) ?? 0;
        if (times < 1 ||
            times > 64 ||
            RegExp(r'#loop\s', caseSensitive: false).hasMatch(body)) {
          throw const FormatException('索引循环须为 1 至 64 次且不嵌套');
        }
        return [
          for (var i = 1; i <= times; i++) child(body.replaceAll(_index, '$i')),
        ];
      }
      return ['${repeat[1]}{${child(body)}}'];
    }
    final countdown = RegExp(
      r'^#buff\s+(\d+|%addbuff\("[^";{}]+"\))\s+(\S+)(?:\s+(.+))?$',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(text);
    if (countdown != null) {
      final raw = countdown[3]?.trim();
      var target = countdown[1]!;
      if (module != root) target = '$module::$target';
      final head = '#buff $target ${data(countdown[2]!)}';
      if (raw == null) return [head];
      final body = raw.startsWith('{') && raw.endsWith('}')
          ? raw.substring(1, raw.length - 1)
          : raw;
      return ['$head {${child(body)}}'];
    }
    final assign = _assign.firstMatch(text);
    if (assign != null) {
      final name = assign[2] ?? assign[3]!;
      if (name.contains('%')) throw const FormatException('变量名不能来自别名参数');
      final target = module == root ? name : _resolve(name, module);
      return ['${assign[1] ?? ''}$target${data(text.substring(assign.end))}'];
    }
    final definition = _LsuSymbols.definition.firstMatch(text);
    if (definition != null) {
      final full = '$module::${definition[1]!.toLowerCase()}';
      final index = symbols.overrides[full]?.indexOf(definition[2]!) ?? -1;
      if (index < 0) throw const FormatException('别名重定义须为独立语句');
      return ['${_LsuSymbols.selector(full)}=${index + 1}'];
    }
    final timer = _timer.firstMatch(text);
    if (timer != null) {
      final action = data(timer[1]!);
      final raw = (timer[2] ?? '').trim();
      if (raw.contains('%') || raw.contains('@')) {
        throw const FormatException('不能动态指定计时目标');
      }
      final wrapped =
          raw.length >= 2 &&
          (raw.startsWith('{') && raw.endsWith('}') ||
              raw.startsWith('"') && raw.endsWith('"'));
      if (!wrapped && raw.contains(RegExp(r'\s'))) {
        throw const FormatException('计时目标含未分隔的文字');
      }
      final id = wrapped ? raw.substring(1, raw.length - 1) : raw;
      final full = symbols.resolve(id, module, timer: true);
      if (module == root && full == '$module::$id')
        return ['$action${raw.isEmpty ? '' : ' $raw'}'];
      return ['$action {$full}'];
    }
    final toggle = _toggle.firstMatch(text);
    if (toggle != null) {
      if (_position.hasMatch(text)) throw const FormatException('不能动态指定开关目标');
      if (module == root) return [text];
      final action = toggle[1]!;
      final target = (toggle[2] ?? '').replaceAll(RegExp(r'^[{"]|[}"]$'), '');
      if (action.endsWith('++') || action.endsWith('--')) {
        return [
          '$action ${target.isEmpty || target == 'self' ? module : target}',
        ];
      }
      if (target.isEmpty) throw const FormatException('开关缺少目标');
      return ['$action {${_resolve(target, module)}}'];
    }
    final command = text.replaceFirst(_run, '');
    final word = RegExp(
      r'^%word\(@((?:[\w\u3400-\u9fff]+::)?[\w\u3400-\u9fff.]+)\s*,\s*([^,;{}]+)\s*,\s*\|\)$',
      caseSensitive: false,
    ).firstMatch(data(command).trim());
    if (word != null) {
      final listKey = _resolve(word[1]!, module).toLowerCase();
      final list = symbols.savedList(
        listKey,
        allowFallback: !(_ref.firstMatch(command)?[1]?.contains('::') ?? false),
      );
      if (list != null) {
        final cases = <String>[];
        for (final item in list.split('|').toSet()) {
          if (symbols.savedOrder(
                _resolve(item.substring(1), module).toLowerCase(),
                allowFallback: !item.contains('::'),
              ) ==
              null)
            continue;
          final next = _block(
            item,
            module,
            args,
            depth + 1,
            conditional: true,
          ).join(';');
          cases.add('{"$item":$next}');
        }
        if (cases.isNotEmpty) {
          return [
            '#if %null(@$listKey) {#var $listKey "$list"};'
                '#casedo ${data(command)} ${cases.join(' ')} '
                '{:#finish 指令列表当前项未适配}',
          ];
        }
      }
      throw const FormatException('动态指令列表没有已校验的静态候选');
    }
    final variable = RegExp(
      r'^@((?:[\w\u3400-\u9fff]+::)?[\w\u3400-\u9fff]+(?:\.[\w\u3400-\u9fff]+)*)$',
    ).firstMatch(data(command).trim());
    if (variable != null) {
      final key = _resolve(variable[1]!, module).toLowerCase();
      final saved = symbols.savedOrder(
        key,
        allowFallback: !command.contains('::'),
      );
      if (saved != null) {
        final alias = symbols.resolve(
          saved.split(RegExp(r'\s+')).first.toLowerCase(),
          module,
        );
        final initial = '#if %null(@$key) {#var $key {$saved}}';
        if (symbols.aliases.containsKey(alias) ||
            symbols.overrides.containsKey(alias)) {
          final next = _block(
            saved,
            module,
            args,
            depth + 1,
            conditional: conditional,
          ).join(';');
          return [
            '$initial;#if @$key<>"$saved" '
                '{#finish 后续指令未适配，请调整参数};$next',
          ];
        }
        return ['$initial;#run @$key'];
      }
    }
    final call = _call.firstMatch(command);
    if (call != null) {
      final key = call[1]!.toLowerCase();
      final full = symbols.resolve(key, module);
      final body = depth == 0 && full == choice?.alias
          ? choice!.body
          : symbols.aliases[full];
      final variants = symbols.overrides[full];
      if (variants != null) {
        if (variants.length > 79 || sensitive.hasMatch(full)) {
          throw const FormatException('别名候选数过多或名称无效');
        }
        if (!_stack.add(full)) throw const FormatException('别名循环调用');
        final values = _arguments(call[2] ?? '', module, args);
        String expandBody(String source) {
          if (source.trim().isEmpty ||
              _abort.hasMatch(source) ||
              _aliasArity(source) != values.length) {
            throw const FormatException('别名候选动作或参数数量无效');
          }
          final rows = _block(
            source,
            full.split('::').first,
            values,
            depth + 1,
            conditional: conditional,
          );
          if (rows.isEmpty) throw const FormatException('别名没有执行步骤');
          return rows.join(';');
        }

        final fallback = body == null ? '#stop' : expandBody(body);
        final selector = _LsuSymbols.selector(full);
        final cases = [
          for (final (index, source) in variants.indexed)
            '{${index + 1}:${expandBody(source)}}',
        ];
        _stack.remove(full);
        return [
          '#if %null(@$selector) {$fallback} '
              '{#casedo @$selector ${cases.join()} {:#stop}}',
        ];
      }
      if (body != null) {
        if (body.trim().isEmpty ||
            sensitive.hasMatch(full) ||
            _abort.hasMatch(body)) {
          throw const FormatException('别名依赖冷却、重名或中止控制');
        }
        if (!_stack.add(full)) throw const FormatException('别名循环调用');
        final values = _arguments(call[2] ?? '', module, args);
        if (_aliasArity(body) != values.length) {
          throw const FormatException('别名参数数量不符');
        }
        var source = body;
        if (depth == 0 && values.isEmpty && sensitive.hasMatch(body)) {
          final rows = scriptStatements(body);
          final setup = rows.where((s) => _setupPrompt.hasMatch(s)).toList();
          if (setup.isNotEmpty &&
              rows.every(
                (s) =>
                    _setupPrompt.hasMatch(s) ||
                    RegExp(r'^set [a-z_]+ \d+$').hasMatch(s),
              )) {
            for (final row in setup) {
              if (sensitive.hasMatch(row)) continue;
              final m = _setupPrompt.firstMatch(row)!;
              optionalPrompts[_resolve(
                m[1]!.toLowerCase(),
                full.split('::').first,
              )] = m[2]!
                  .trim();
            }
            source = rows.where((s) => !_setupPrompt.hasMatch(s)).join(';');
          }
        }
        final result = _block(
          source,
          full.split('::').first,
          values,
          depth + 1,
          conditional: conditional,
        );
        _stack.remove(full);
        if (result.isEmpty) throw const FormatException('别名没有执行步骤');
        return result;
      }
      if (key.contains('::') || key.contains('.')) {
        throw const FormatException('找不到所引用的本地别名');
      }
    }
    if (command.startsWith('%') ||
        RegExp(r'^#send\s+%', caseSensitive: false).hasMatch(command)) {
      final value = data(text).trim();
      if (RegExp(
        r'^@(?:[\w\u3400-\u9fff]+::)?[\w\u3400-\u9fff]+(?:\.[\w\u3400-\u9fff]+)*$',
      ).hasMatch(value)) {
        return ['#run $value'];
      }
      throw const FormatException('别名参数不能用作指令名');
    }
    return [data(_run.hasMatch(text) ? command : text)];
  }
}
