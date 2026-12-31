// [INPUT]: ScriptProgram 的语句、表达式、条件、循环和模块命名。
// [OUTPUT]: 编译步骤树，验证指令、循环、计时和原Lua函数调用。
// [POS]: script_program 的编译分部；运行与编辑预检共用。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'script_program.dart';

class _Compiler {
  _Compiler(this.module);
  final String module;
  int count = 0;
  bool _inEach = false;
  int _indexedLoopDepth = 0;
  String name(String raw) {
    if (raw.length > 96 || !ScriptProgram._var.hasMatch(raw)) {
      throw const FormatException('变量名格式不支持');
    }
    final lower = raw.toLowerCase().replaceFirst(
      RegExp('^self::'),
      '$module::',
    );
    return lower.contains('::') ? lower : '$module::$lower';
  }

  String qualify(String raw) => raw.replaceAllMapped(
    ScriptExpression.variablePattern,
    (match) => '@${name(match[1]!)}',
  );

  String timerId(String raw) {
    final target = _unwrap(raw).replaceFirst(RegExp('^self::'), '');
    final id =
        target.startsWith('"') && target.endsWith('"') && target.length >= 2
        ? target.substring(1, target.length - 1)
        : target;
    if (!RegExp(r'^(?:[\w\u3400-\u9fff]{1,40}::)?[\w\u3400-\u9fff. -]{0,60}$')
            .hasMatch(id) ||
        (!target.startsWith('"') && !raw.startsWith('{') && id.contains(' '))) {
      throw const FormatException('计时器需要明确的本地编号');
    }
    return id.contains('::') ? id : '$module::$id';
  }

  List<ScriptStep> block(String source, int depth) {
    if (depth > 8) throw const FormatException('脚本嵌套超过 8 层');
    final steps = <ScriptStep>[];
    for (final statement in scriptStatements(source)) {
      if (++count > 160) throw const FormatException('脚本超过 160 条语句');
      final command = ScriptProgram._command.firstMatch(statement);
      final action = command?[1]?.toLowerCase();
      final arg = command?[2]?.trim() ?? '';
      final assignment = ScriptProgram._assignment.firstMatch(statement);
      if (statement.trim().toLowerCase() == '#javascript') {
        steps.add(const ScriptStep(ScriptOp.javascript, '#javascript'));
        continue;
      }
      if (!_inEach &&
          _indexedLoopDepth == 0 &&
          action != 'forall' &&
          action != 'loop' &&
          !statement.contains('{') &&
          RegExp(r'%i\b', caseSensitive: false).hasMatch(statement)) {
        throw const FormatException('逐项标记须在列表遍历中使用');
      }
      if (statement.startsWith('%%')) {
        final call = ScriptLuaCall.parse(statement, module);
        steps.add(
          ScriptStep(ScriptOp.luaCall, qualify(statement), name: call.target),
        );
      } else if (action == 'case') {
        final parts = _blocks(arg);
        if (parts.length < 2 || parts.first.isEmpty) {
          throw const FormatException('数值分支需要序号与动作块');
        }
        final selector = qualify(parts.first);
        ScriptExpression.validateMath(selector);
        steps.add(
          ScriptStep(
            ScriptOp.select,
            selector,
            yes: [
              for (var index = 1; index < parts.length; index++)
                ScriptStep(
                  ScriptOp.branch,
                  '$index',
                  yes: block(parts[index], depth + 1),
                ),
            ],
          ),
        );
      } else if (action == 'if' || action == 'casedo') {
        final parts = _blocks(arg);
        final test = qualify(parts.first);
        if (parts.length < 2 || test.isEmpty) {
          throw const FormatException('条件块不完整');
        }
        if (action == 'if') {
          if (parts.length > 3) throw const FormatException('条件分支过多');
          ScriptExpression.validateCondition(test);
          steps.add(
            ScriptStep(
              ScriptOp.branch,
              test,
              yes: block(parts[1], depth + 1),
              no: parts.length == 3 ? block(parts[2], depth + 1) : const [],
            ),
          );
        } else {
          List<ScriptStep> tail = const [];
          for (var index = parts.length - 1; index > 0; index--) {
            final part = parts[index];
            final colon = _caseColon(part);
            if (colon == 0 && index == parts.length - 1) {
              tail = block(part.substring(1), depth + 1);
              continue;
            }
            if (colon <= 0) throw const FormatException('分支缺少取值');
            final condition = '$test=${part.substring(0, colon).trim()}';
            ScriptExpression.validateCondition(condition);
            tail = [
              ScriptStep(
                ScriptOp.branch,
                condition,
                yes: block(part.substring(colon + 1), depth + 1),
                no: tail,
              ),
            ];
          }
          steps.addAll(tail);
        }
      } else if (action == 'while' || action == 'until') {
        final parts = _blocks(arg);
        if (parts.length != 2 || parts.first.isEmpty) {
          throw const FormatException('条件循环需要条件与一个动作块');
        }
        final condition = qualify(parts.first);
        ScriptExpression.validateCondition(condition);
        final body = block(parts.last, depth + 1);
        if (body.isEmpty) throw const FormatException('条件循环缺少执行步骤');
        steps.add(
          ScriptStep(
            action == 'while' ? ScriptOp.whileLoop : ScriptOp.untilLoop,
            condition,
            yes: body,
          ),
        );
      } else if (action == 'break' && arg.isEmpty) {
        steps.add(const ScriptStep(ScriptOp.breakLoop, ''));
      } else if (action == 'forall') {
        final parts = _blocks(arg);
        if (_inEach ||
            parts.length != 2 ||
            parts.first.isEmpty ||
            RegExp(
              r'%i\b|#(?:buff|loop)\b',
              caseSensitive: false,
            ).hasMatch(parts.first) ||
            RegExp(
              r'#(?:buff|loop)\b',
              caseSensitive: false,
            ).hasMatch(parts.last)) {
          throw const FormatException('列表遍历需要独立列表与单层动作');
        }
        final list = qualify(parts.first);
        ScriptExpression.validate(list);
        final body = <ScriptStep>[];
        _inEach = true;
        for (final line in scriptStatements(parts.last)) {
          if (RegExp(r'^#run\s+%i$', caseSensitive: false).hasMatch(line)) {
            body.add(const ScriptStep(ScriptOp.direction, '%i'));
          } else {
            body.addAll(block(line, depth + 1));
          }
        }
        _inEach = false;
        if (body.isEmpty || body.length > 80) {
          throw const FormatException('列表动作为空或过长');
        }
        steps.add(
          ScriptStep(ScriptOp.each, list, yes: List.unmodifiable(body)),
        );
      } else if (action == 'ts') {
        final parts = RegExp(r'^(\S+)(?:\s+(.+))?$').firstMatch(arg);
        if (parts == null) throw const FormatException('缺少计时秒数');
        final duration = qualify(parts[1]!);
        if (duration.contains('@') || duration.contains('%')) {
          ScriptExpression.validateMath(duration);
        } else {
          ScriptProgram._timerMs(duration);
        }
        steps.add(
          ScriptStep(
            ScriptOp.timerInterval,
            duration,
            name: timerId(parts[2] ?? ''),
          ),
        );
      } else if (action == 'tz') {
        steps.add(ScriptStep(ScriptOp.timerReset, '', name: timerId(arg)));
      } else if (action == 'ti+' || action == 'ti-') {
        steps.add(ScriptStep(ScriptOp.toggle, action!, name: timerId(arg)));
      } else if (action == 'buff') {
        final parts = RegExp(
          r'^(?:([\w\u3400-\u9fff]+)::)?(\d{1,5}|%addbuff\("[^";{}]{1,40}"\))\s+(\S+)(?:\s+\{(.+)\})?$',
          caseSensitive: false,
          dotAll: true,
        ).firstMatch(arg);
        if (parts == null) throw const FormatException('倒计时编号、秒数或到期动作无效');
        final duration = qualify(parts[3]!);
        final raw = duration.replaceFirst(RegExp('^-'), '');
        if (ScriptProgram._seconds.hasMatch(raw)) {
          if (double.parse(raw) != 0) ScriptProgram._timerMs(raw);
        } else {
          ScriptExpression.validateMath(duration);
        }
        final body = parts[4] == null
            ? const <ScriptStep>[]
            : block(parts[4]!, depth + 1);
        steps.add(
          ScriptStep(
            ScriptOp.countdown,
            duration,
            name: '${parts[1] ?? module}::${parts[2]}',
            yes: body,
          ),
        );
      } else if (action == 'pr') {
        final prompt = RegExp(r'^(\S+)\s+(.{1,128})$').firstMatch(arg);
        if (prompt == null) throw const FormatException('缺少输入项或名称');
        steps.add(
          ScriptStep(ScriptOp.input, prompt[2]!, name: name(prompt[1]!)),
        );
      } else if (const {
        't+',
        't-',
        't+id',
        't-id',
        't++',
        't--',
        'ti++',
        'ti--',
        'p+',
        'p-',
        'p--',
        'p++',
      }.contains(action)) {
        final all = action!.endsWith('++') || action.endsWith('--');
        if (all || action.startsWith('p')) {
          final scope = arg.isEmpty
              ? (action.startsWith('p') && all ? '*' : module)
              : _unwrap(arg);
          if (scope != '*' && !ScriptProgram._module.hasMatch(scope)) {
            throw const FormatException('模块名称无效');
          }
          steps.add(ScriptStep(ScriptOp.toggle, action, name: '$scope::*'));
          continue;
        }
        final target = _unwrap(arg)
            .replaceAll(RegExp(r'^"|"$'), '')
            .replaceFirst(RegExp('^self::'), '');
        if (target.isEmpty ||
            target.length > 60 ||
            RegExp(r'[@%#;{}\x00-\x1f]').hasMatch(target)) {
          throw const FormatException('需要明确的触发组或计时器名称');
        }
        final name = target.contains('::') ? target : '$module::$target';
        steps.add(ScriptStep(ScriptOp.toggle, action, name: name));
      } else if (action == 'loop') {
        final loop = RegExp(r'^(\d+)\s+(.+)$', dotAll: true).firstMatch(arg);
        final repeat = int.tryParse(loop?[1] ?? '') ?? 0;
        if (repeat < 1 || repeat > 50) {
          throw const FormatException('循环次数须为 1 至 50');
        }
        final body = _unwrap(loop![2]!);
        if (RegExp(r'#break\b', caseSensitive: false).hasMatch(body)) {
          _indexedLoopDepth++;
          try {
            steps.add(
              ScriptStep(
                ScriptOp.repeat,
                '$repeat',
                name: 'loop',
                yes: block(body, depth + 1),
              ),
            );
          } finally {
            _indexedLoopDepth--;
          }
          continue;
        }
        for (var iteration = 1; iteration <= repeat; iteration++) {
          steps.addAll(
            block(body.replaceAll(RegExp(r'%i\b'), '$iteration'), depth + 1),
          );
        }
      } else if (action != null && RegExp(r'^\d+$').hasMatch(action)) {
        final times = int.tryParse(action) ?? 0;
        if (times < 1 || times > 50 || arg.isEmpty) {
          throw const FormatException('重复语法无效');
        }
        steps.add(
          ScriptStep(
            ScriptOp.repeat,
            action,
            yes: block(_unwrap(arg), depth + 1),
          ),
        );
      } else if (action == 'wa' || action == 'wait') {
        final wait = scriptWaitParts(qualify(arg));
        steps.add(ScriptStep(ScriptOp.wait, wait.duration));
        if (wait.condition.isNotEmpty) {
          steps.add(
            ScriptStep(
              ScriptOp.branch,
              wait.condition,
              no: const [ScriptStep(ScriptOp.stop, '')],
            ),
          );
        }
      } else if (assignment != null ||
          const {'var', 'set', 'math', 'add', 'additem'}.contains(action)) {
        final fields = RegExp(r'^(\S+)\s+(.+)$').firstMatch(arg);
        final binding = assignment ?? fields;
        if (binding == null) throw const FormatException('赋值不完整');
        final variable = name(binding[1]!);
        final value = qualify(_unwrap(binding[2]!.trim()));
        final pick = ScriptPick.parse(value);
        if (pick != null) {
          if (!{null, 'var', 'set'}.contains(action)) {
            throw const FormatException('选择只适用于赋值');
          }
          steps.add(
            ScriptStep(ScriptOp.input, pick.title, name: variable, pick: pick),
          );
          continue;
        }
        final op = switch (action) {
          'add' => ScriptOp.add,
          'additem' => ScriptOp.append,
          'math' => ScriptOp.math,
          _ => ScriptOp.set,
        };
        if (op == ScriptOp.set || op == ScriptOp.append) {
          ScriptExpression.validate(value);
        } else {
          ScriptExpression.validateMath(value);
        }
        steps.add(ScriptStep(op, value, name: variable));
      } else if (action == 'unvar') {
        steps.add(ScriptStep(ScriptOp.clear, '', name: name(arg)));
      } else if (const {'finish', 'complete', 'timeout'}.contains(action)) {
        if (arg.length > 96 || RegExp(r'[@%{}#\x00-\x1f]').hasMatch(arg)) {
          throw const FormatException('结束原因须为 96 字以内的静态文字');
        }
        steps.add(ScriptStep(ScriptOp.finish, arg, name: action!));
      } else if (const {'stop', 'ab', 'abort'}.contains(action) &&
          arg.isEmpty) {
        steps.add(const ScriptStep(ScriptOp.stop, ''));
      } else if (const {
        'sh',
        'show',
        'say',
        'echo',
        'mess',
        'print',
      }.contains(action)) {
        final value = qualify(arg.replaceAll(RegExp(r'\$[A-Z]+\$'), ''));
        ScriptExpression.validate(value);
        steps.add(ScriptStep(ScriptOp.note, value, name: action!));
      } else {
        final order = action == 'send' || action == 'run' ? arg : statement;
        if (order.startsWith('@') &&
            ScriptProgram._var.hasMatch(order.substring(1))) {
          final key = name(order.substring(1));
          steps.add(ScriptStep(ScriptOp.variableOrder, '@$key', name: key));
          continue;
        }
        if (action == 'run') throw const FormatException('未解析的本地动作');
        if (!ScriptProgram._ordinary.hasMatch(order) ||
            RegExp(r'[{}#]|\$\w+\$').hasMatch(order)) {
          throw FormatException(
            action == null ? '依赖本地动作或动态命令' : '暂不支持 #$action',
          );
        }
        final value = qualify(order);
        ScriptExpression.validate(value);
        steps.add(ScriptStep(ScriptOp.send, value));
      }
    }
    return List.unmodifiable(steps);
  }
}
