// [INPUT]: 步骤树、表达式、变量、捕获、原行、宏和路线校验器。
// [OUTPUT]: 指令、循环与扩展调用求值；异步返回续行，共用步数和等待上限。
// [POS]: script_program 的执行分部。类入口保持 API，发送仍由会话队列执行。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'script_program.dart';

List<String> _staticScriptOrders(
  String source, {
  Set<String> blockedOrders = const {},
}) {
  if (source.contains(RegExp(r'[@%]'))) {
    throw const FormatException('静态指令不能依赖变量、捕获或函数');
  }
  final value = const ScriptExpression({}, [], '').text(source).trim();
  List<String> commands;
  if (value.contains(';') || value.contains('|') || value.startsWith('#')) {
    try {
      commands = parseScriptRoute(value.replaceAll('|', ';'));
    } on FormatException {
      if (value.contains('|')) rethrow;
      commands = expandAnsiCommandMacro(value);
    }
  } else {
    commands = expandAnsiCommandMacro(value);
  }
  var delay = 0;
  for (final command in commands) {
    final wait = approachWaitMs(command);
    if (wait != null) {
      delay += wait;
      continue;
    }
    final verb = command.split(RegExp(r'\s+')).first.toLowerCase();
    if (!ScriptProgram.validOrder(command) ||
        blockedOrders.contains(verb) ||
        const {
          'y',
          'yes',
          'quit',
          'exit',
          'connect',
          'disconnect',
          'reconnect',
          'login',
        }.contains(verb)) {
      throw const FormatException('静态指令含本地别名、连接、确认或退出动作');
    }
  }
  if (commands.length > 80 || delay > 120000) {
    throw const FormatException('静态指令超过 80 条命令或 120 秒等待');
  }
  return commands;
}

Iterable<ScriptStep> _executeScriptProgram(
  ScriptProgram program,
  Map<String, String> variables,
  List<String?> captures,
  String line, {
  Set<String> allowedVariables = const {},
  Set<String> blockedOrders = const {},
  bool waitForVariables = false,
  bool legacyValues = false,
  String? rawLine,
  Map<String, String>? luaValues,
  List<String> rawHistory = const [],
}) sync* {
  var count = 0, delay = 0, orders = 0, loopDepth = 0;
  var breaking = false;
  Iterable<ScriptStep> visit(List<ScriptStep> steps, [String? item]) sync* {
    final expr = ScriptExpression(
      variables,
      captures,
      line,
      module: program.module,
      item: item,
      legacyValues: legacyValues,
      rawLine: rawLine,
      luaValues: luaValues,
      rawHistory: rawHistory,
    );
    for (final step in steps) {
      if (++count > 512) throw const FormatException('单次脚本超过 512 步');
      var loopTestPending = false;
      while (true) {
        try {
          switch (step.op) {
            case ScriptOp.javascript:
              yield step;
            case ScriptOp.luaCall:
              final call = ScriptLuaCall.parse(step.value, program.module);
              final arguments = [
                for (final (index, arg) in call.arguments.indexed)
                  expr.text(arg, path: 'call/$index'),
              ];
              yield ScriptStep(
                ScriptOp.luaCall,
                jsonEncode(arguments),
                name: call.target,
              );
            case ScriptOp.input:
              if ((variables[step.name] ?? '').trim().isEmpty) {
                throw FormatException('请填写：${step.value}');
              }
              final problem = step.pick?.validate(variables[step.name]);
              if (problem != null) {
                throw FormatException('${step.value}：$problem');
              }
            case ScriptOp.each:
              final items = expr
                  .text(step.value)
                  .split('|')
                  .where((s) => s.isNotEmpty)
                  .toList();
              if (items.length > 64)
                throw const FormatException('单次列表遍历超过 64 项');
              if (step.yes.any((op) => op.op == ScriptOp.direction)) {
                for (final move in items) {
                  if (!scriptOpposites.containsKey(move) ||
                      blockedOrders.contains(move)) {
                    throw const FormatException('逐项发令只接受明确的方向列表');
                  }
                }
              }
              loopDepth++;
              try {
                for (final value in items) {
                  yield* visit(step.yes, value);
                  if (breaking) break;
                }
              } finally {
                if (--loopDepth == 0) breaking = false;
              }
            case ScriptOp.direction:
              if (item == null ||
                  !scriptOpposites.containsKey(item) ||
                  blockedOrders.contains(item) ||
                  ++orders > 80) {
                throw const FormatException('逐项方向无效或超过发令上限');
              }
              yield ScriptStep(ScriptOp.send, item);
            case ScriptOp.variableOrder:
              final order = expr.text(step.value).trim();
              final path = ScriptProgram._checkOrder(
                step.name,
                order,
                allowedVariables,
                blockedOrders,
              );
              final actions = path ?? [order];
              final waits = actions
                  .map(approachWaitMs)
                  .whereType<int>()
                  .toList();
              orders += actions.length - waits.length;
              delay += waits.fold<int>(0, (sum, ms) => sum + ms);
              if (orders > 80) throw const FormatException('单次脚本超过 80 条命令');
              if (delay > 120000) throw const FormatException('等待时间超限');
              for (final command in actions) {
                final ms = approachWaitMs(command);
                yield ms == null
                    ? ScriptStep(ScriptOp.send, command)
                    : ScriptStep(ScriptOp.wait, '$ms');
              }
            case ScriptOp.branch:
              yield* visit(
                expr.condition(step.value) ? step.yes : step.no,
                item,
              );
            case ScriptOp.select:
              final selected = int.parse(expr.math(step.value));
              if (selected > 0 && selected <= step.yes.length) {
                yield* visit(step.yes[selected - 1].yes, item);
              }
            case ScriptOp.repeat:
              final times = int.parse(expr.math(step.value));
              if (times < 1 || times > 50) {
                throw const FormatException('重复次数须为 1 至 50');
              }
              loopDepth++;
              try {
                for (var index = 0; index < times; index++) {
                  yield* visit(
                    step.yes,
                    step.name == 'loop' ? '${index + 1}' : item,
                  );
                  if (breaking) break;
                }
              } finally {
                if (--loopDepth == 0) breaking = false;
              }
            case ScriptOp.whileLoop:
            case ScriptOp.untilLoop:
              loopDepth++;
              try {
                while (true) {
                  if (step.op == ScriptOp.untilLoop && !loopTestPending) {
                    if (++count > 512) {
                      throw const FormatException('单次脚本超过 512 步');
                    }
                    yield* visit(step.yes, item);
                    if (breaking) break;
                    loopTestPending = true;
                  }
                  if (expr.condition(step.value) !=
                      (step.op == ScriptOp.whileLoop))
                    break;
                  loopTestPending = false;
                  if (step.op == ScriptOp.untilLoop) continue;
                  if (++count > 512) {
                    throw const FormatException('单次脚本超过 512 步');
                  }
                  yield* visit(step.yes, item);
                  if (breaking) break;
                }
              } finally {
                if (--loopDepth == 0) breaking = false;
              }
            case ScriptOp.breakLoop:
              if (loopDepth == 0) {
                throw const FormatException('中断循环须在循环内执行');
              }
              breaking = true;
            case ScriptOp.stop:
            case ScriptOp.finish:
            case ScriptOp.toggle:
            case ScriptOp.timerReset:
            case ScriptOp.clear:
              yield step;
            case ScriptOp.timerInterval:
              final seconds = ScriptProgram._seconds.hasMatch(step.value)
                  ? step.value
                  : expr.math(step.value);
              yield ScriptStep(
                step.op,
                '${ScriptProgram._timerMs(seconds)}',
                name: step.name,
              );
            case ScriptOp.countdown:
              final raw = step.value.replaceFirst(RegExp(r'^-'), '');
              final seconds = ScriptProgram._seconds.hasMatch(raw)
                  ? raw
                  : expr.math(step.value).replaceFirst(RegExp('^-'), '');
              final ms = RegExp(r'^0+(?:\.0+)?$').hasMatch(seconds)
                  ? 0
                  : ScriptProgram._timerMs(seconds);
              yield ScriptStep(step.op, '$ms', name: step.name, yes: step.yes);
            case ScriptOp.wait:
              final ms = int.parse(expr.math(step.value));
              delay += ms;
              if (ms < 0 || ms > 60000 || delay > 120000) {
                throw const FormatException('等待时间超限');
              }
              yield ScriptStep(step.op, '$ms');
            case ScriptOp.set:
            case ScriptOp.math:
            case ScriptOp.add:
            case ScriptOp.append:
              final value = switch (step.op) {
                ScriptOp.append => [
                  if ((variables[step.name] ?? '').isNotEmpty)
                    variables[step.name]!,
                  expr.text(step.value),
                ].join('|'),
                ScriptOp.math => expr.math(step.value),
                ScriptOp.add => expr.math(
                  '${variables.containsKey(step.name) ? '@${step.name}' : '0'}+(${step.value})',
                ),
                _ => expr.text(step.value),
              };
              yield ScriptStep(
                ScriptOp.set,
                value,
                name: step.name,
                literalOrder:
                    step.declaresOrder &&
                    (ScriptProgram.validOrder(value) ||
                        step.route != null ||
                        !step.value.contains(RegExp(r'[@%]'))),
              );
            case ScriptOp.note:
              final note = expr.optionalText(step.value);
              if (note != null)
                yield ScriptStep(step.op, note, name: step.name);
            case ScriptOp.send:
              final order = expr.text(step.value).trim();
              if (++orders > 80 || !ScriptProgram.validOrder(order)) {
                throw const FormatException('展开后不是独立游戏命令或已超过 80 条');
              }
              yield ScriptStep(step.op, order);
          }
          luaValues?.clear();
          break;
        } on ScriptPendingLua catch (call) {
          if (luaValues == null) rethrow;
          yield ScriptStep(
            ScriptOp.luaCall,
            jsonEncode(call.arguments),
            name: '${call.module}::${call.function}',
            no: [ScriptStep(ScriptOp.note, call.key)],
          );
        } on ScriptMissingValue catch (error) {
          if (!waitForVariables) rethrow;
          delay += ScriptProgram.minTimerMs;
          if (delay > 120000) {
            yield const ScriptStep(
              ScriptOp.finish,
              '等待变量回执超时',
              name: 'timeout',
            );
            return;
          }
          yield ScriptStep(
            ScriptOp.wait,
            '${ScriptProgram.minTimerMs}',
            name: error.variable,
          );
        }
      }
    }
  }

  yield* visit(program.steps);
}
