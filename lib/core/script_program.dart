// [INPUT]: 脚本正文、方向与宏、所属模块、会话变量、匹配捕获与原行。
// [OUTPUT]: 启动参数、扩展调用、指令、条件循环、延时与轮次结果。
// [POS]: 脚本模型与分析入口。编译与执行委派给各自分部。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

import 'ansi_command_macro.dart';
import 'protocol/ansi_room.dart' show ansiDirectionLabels;
import 'script_expression.dart';
import 'script_pick.dart';
import 'script_directions.dart';

import 'dart:convert';

import 'script_lua_call.dart';

part 'script_statements.dart';
part 'script_execution.dart';
part 'script_compiler.dart';

enum ScriptOp {
  send,
  luaCall,
  javascript,
  wait,
  set,
  math,
  add,
  append,
  clear,
  branch,
  select,
  repeat,
  whileLoop,
  untilLoop,
  breakLoop,
  each,
  direction,
  stop,
  finish,
  note,
  toggle,
  timerInterval,
  timerReset,
  countdown,
  input,
  variableOrder,
}

class ScriptStep {
  const ScriptStep(
    this.op,
    this.value, {
    this.name = '',
    this.pick,
    this.literalOrder = false,
    this.yes = const [],
    this.no = const [],
  });
  final ScriptOp op;
  final ScriptPick? pick;
  bool get adjustsTimer =>
      op == ScriptOp.timerInterval || op == ScriptOp.timerReset;
  bool get conditionalLoop =>
      op == ScriptOp.whileLoop || op == ScriptOp.untilLoop;
  final bool literalOrder;
  List<String>? get route {
    if (op != ScriptOp.set || value.contains(RegExp(r'[@%]'))) {
      return null;
    }
    try {
      return parseScriptRoute(
        const ScriptExpression({}, [], '').text(value).replaceAll('|', ';'),
      );
    } on FormatException {
      return null;
    }
  }

  bool get declaresOrder {
    if (op != ScriptOp.set) return false;
    if (ScriptProgram._ordinary.hasMatch(value) &&
        !value.contains(';') &&
        !value.contains('#')) {
      return true;
    }
    try {
      ScriptProgram.staticOrders(
        value.replaceAllMapped(
          RegExp(r'\$\{([\w.:\u3400-\u9fff]+)\}'),
          (match) => '@${match[1]}',
        ),
      );
      return true;
    } on FormatException {
      return false;
    }
  }

  final String value, name;
  final List<ScriptStep> yes, no;
}

class ScriptProgram {
  ScriptProgram._(this.module, this.steps);
  final String module;
  final List<ScriptStep> steps;

  ScriptProgram onExpiry(ScriptStep step) => ScriptProgram._(module, step.yes);

  Iterable<ScriptStep> get operations sync* {
    Iterable<ScriptStep> walk(List<ScriptStep> nodes) sync* {
      for (final step in nodes) {
        yield step;
        if (step.yes.isNotEmpty) yield* walk(step.yes);
        if (step.no.isNotEmpty) yield* walk(step.no);
      }
    }

    yield* walk(steps);
  }

  static bool usesDynamicOrder(String source) => RegExp(
    r'(?:^|[;{}\r\n])\s*(?:#(?:run|\d+)\s+)*(?:@|%i\b)',
    caseSensitive: false,
  ).hasMatch(source);

  Iterable<ScriptStep> get requiredOrders {
    Iterable<ScriptStep> walk(List<ScriptStep> nodes) sync* {
      for (final step in nodes) {
        if (step.op == ScriptOp.repeat || step.op == ScriptOp.untilLoop)
          yield* walk(step.yes);
        if (step.op == ScriptOp.variableOrder) yield step;
      }
    }

    return walk(steps);
  }

  void checkVariableOrders(
    Map<String, String> variables,
    Set<String> allowed,
    Set<String> blocked,
  ) {
    for (final step in requiredOrders) {
      _checkOrder(
        step.name,
        variables[step.name]?.trim() ?? '',
        allowed,
        blocked,
      );
    }
  }

  static List<String>? _checkOrder(
    String name,
    String order,
    Set<String> allowed,
    Set<String> blocked,
  ) {
    if (!allowed.contains(name)) {
      throw FormatException('变量 $name 不是本地声明的单条游戏指令');
    }
    return staticOrders(order, blockedOrders: blocked);
  }

  static List<String> staticOrders(
    String source, {
    Set<String> blockedOrders = const {},
  }) => _staticScriptOrders(source, blockedOrders: blockedOrders);

  static Set<String> inputs(Iterable<ScriptProgram> programs) {
    final reads = <String>{}, writes = <String>{};
    final required = <String>{};
    for (final program in programs) {
      for (final step in program.operations) {
        if (step.op == ScriptOp.toggle || step.op == ScriptOp.timerReset) {
          continue;
        }
        if (step.op == ScriptOp.input) {
          required.add(step.name);
          continue;
        }
        if (step.name.isNotEmpty &&
            step.op != ScriptOp.note &&
            !step.adjustsTimer &&
            step.op != ScriptOp.countdown &&
            step.op != ScriptOp.clear &&
            step.op != ScriptOp.variableOrder &&
            step.op != ScriptOp.luaCall) {
          writes.add(step.name);
        }
        if (step.op != ScriptOp.note) {
          reads.addAll(ScriptExpression.references(step.value, program.module));
        }
      }
    }
    return reads.difference(writes)..addAll(required);
  }

  Set<String> get referenced => {
    for (final step in operations)
      if (step.op != ScriptOp.input && step.op != ScriptOp.toggle)
        ...ScriptExpression.references(step.value, module),
  };
  Set<String> get conditionReferences => {
    for (final step in operations)
      if (step.op == ScriptOp.branch ||
          step.op == ScriptOp.select ||
          step.conditionalLoop)
        ...ScriptExpression.references(step.value, module),
  };

  Set<String> get orderInputs => {
    for (final step in operations)
      if (step.op == ScriptOp.send || step.declaresOrder)
        ...ScriptExpression.references(step.value, module, guarded: false),
  };

  // 启动时必须给出的变量只来自无条件执行路径。
  // 条件分支里的读取等命中后再取值，缺值时该次回执安全跳过。
  Set<String> get startupOrderInputs {
    final out = <String>{};
    void walk(List<ScriptStep> steps) {
      for (final step in steps) {
        if (step.op == ScriptOp.send ||
            step.op == ScriptOp.variableOrder ||
            step.declaresOrder) {
          out.addAll(
            ScriptExpression.references(step.value, module, guarded: false),
          );
        }
        if (step.op == ScriptOp.repeat ||
            step.op == ScriptOp.each ||
            step.op == ScriptOp.untilLoop) {
          walk(step.yes);
        }
      }
    }

    walk(steps);
    return out;
  }

  // 只被赋值、从不流向发令的变量是显示或统计用途。
  // 从发令反向传播，确定哪些赋值目标真正影响指令。
  static Set<String> liveVariables(Iterable<ScriptProgram> programs) {
    final live = <String>{};
    final writes = <(String, ScriptStep)>[];
    for (final program in programs) {
      for (final step in program.operations) {
        if (step.op == ScriptOp.send ||
            step.op == ScriptOp.variableOrder ||
            step.declaresOrder ||
            step.adjustsTimer ||
            step.op == ScriptOp.countdown) {
          live.addAll(
            ScriptExpression.references(
              step.value,
              program.module,
              guarded: false,
            ),
          );
        }
        if (const {
          ScriptOp.set,
          ScriptOp.math,
          ScriptOp.add,
          ScriptOp.append,
        }.contains(step.op)) {
          writes.add((program.module, step));
        }
      }
    }
    for (var changed = true; changed;) {
      changed = false;
      for (final (module, step) in writes) {
        if (!live.contains(step.name)) continue;
        for (final key in ScriptExpression.references(
          step.value,
          module,
          guarded: false,
        )) {
          if (live.add(key)) changed = true;
        }
      }
    }
    return live;
  }

  // 回执中即将写入的值不能满足启动按钮先前的读取。条件分支只保留两边均已赋值的键。
  late final Set<String> startupInputs = _beforeWrite();
  // 只在无条件路径上读取的输入。条件分支的读取命中后再取值，缺值安全跳过。
  late final Set<String> startupPathInputs = _beforeWrite(conditional: false);
  Set<String> _beforeWrite({bool conditional = true}) {
    final needed = <String>{};
    void visit(List<ScriptStep> body, Set<String> assigned) {
      for (final step in body) {
        if (step.op == ScriptOp.stop || step.op == ScriptOp.finish) break;
        if (step.op == ScriptOp.input) {
          needed.add(step.name);
          assigned.add(step.name);
          continue;
        }
        if (step.op == ScriptOp.clear) {
          assigned.removeWhere(
            (k) => k == step.name || k.startsWith('${step.name}.'),
          );
          continue;
        }
        if (const {
          ScriptOp.toggle,
          ScriptOp.note,
          ScriptOp.timerReset,
          ScriptOp.variableOrder,
        }.contains(step.op)) {
          continue;
        }
        if (step.op == ScriptOp.untilLoop) {
          visit(step.yes, assigned);
          needed.addAll(
            ScriptExpression.references(
              step.value,
              module,
              guarded: false,
            ).where((k) => !assigned.contains(k)),
          );
          continue;
        }
        // 入口用短路条件检查上次运行状态时，后半段可能根本不读取。
        final expression =
            step.op == ScriptOp.branch ||
                step.op == ScriptOp.select ||
                step.conditionalLoop
            ? step.value.split(RegExp(r'[&|]')).first
            : step.value;
        if (!(step.op == ScriptOp.branch || step.conditionalLoop) ||
            !expression.contains('%null(')) {
          final refs = ScriptExpression.references(
            step.value,
            module,
            guarded: false,
          );
          needed.addAll(refs.where((k) => !assigned.contains(k)));
        }
        if (step.op == ScriptOp.branch) {
          final guard = RegExp(r'^%null\(@([\w.:\u3400-\u9fff]+)\)$')
              .firstMatch(step.value)?[1];
          if (!conditional) {
            if (guard != null &&
                step.yes.any(
                  (op) => op.op == ScriptOp.set && op.name == guard,
                )) {
              assigned.add(guard);
            }
            continue;
          }
          final yes = {...assigned}, no = {...assigned};
          if (guard != null) no.add(guard);
          visit(step.yes, yes);
          visit(step.no, no);
          assigned
            ..clear()
            ..addAll(yes.intersection(no));
        } else if (step.op == ScriptOp.each ||
            step.op == ScriptOp.select ||
            step.conditionalLoop) {
          if (conditional) visit(step.yes, {...assigned});
        } else if (step.op == ScriptOp.repeat) {
          visit(step.yes, assigned);
        } else if (const {
          ScriptOp.set,
          ScriptOp.math,
          ScriptOp.add,
          ScriptOp.append,
        }.contains(step.op)) {
          assigned.add(step.name);
        }
      }
    }

    visit(steps, <String>{});
    return Set.unmodifiable(needed);
  }

  static final _module = RegExp(r'^[\w\u3400-\u9fff]{1,40}$');
  static final _var = RegExp(
    r'^[\w\u3400-\u9fff]+(?:::[\w\u3400-\u9fff]+)?(?:\.[\w\u3400-\u9fff]+)*$',
  );
  static final _assignment = RegExp(r'^([^\s=]+)\s*=\s*(.*)$');
  static final _command = RegExp(r'^#([\w+-]+)\s*(.*)$', dotAll: true);
  static final _ordinary = RegExp(r'^[a-zA-Z][a-zA-Z0-9_-]*(?:\s|$)');

  static const minTimerMs = 100;
  static const maxTimerMs = 86400000;
  static final _seconds = RegExp(r'^(\d{1,5})(?:\.(\d{1,3}))?$');
  static int _timerMs(String seconds) {
    final value = _seconds.firstMatch(seconds);
    if (value == null) throw const FormatException('计时须为秒数，最多三位小数');
    final ms =
        int.parse(value[1]!) * 1000 +
        int.parse((value[2] ?? '').padRight(3, '0'));
    if (ms < minTimerMs || ms > maxTimerMs) {
      throw const FormatException('计时范围为 0.1 至 86400 秒');
    }
    return ms;
  }

  static bool validOrder(String text) =>
      _ordinary.hasMatch(text) &&
      !RegExp(r'[\x00-\x1f\x7f;{}@#]|::|%\w|\$\w+\$').hasMatch(text);

  static ScriptProgram compile(String module, String source) {
    if (!_module.hasMatch(module) || source.length > 12000) {
      throw const FormatException('脚本分组无效或内容过长');
    }
    final compiler = _Compiler(module.toLowerCase());
    final steps = compiler.block(source, 0);
    if (steps.isEmpty) throw const FormatException('没有可执行的步骤');
    return ScriptProgram._(compiler.module, steps);
  }

  Iterable<ScriptStep> evaluate(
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
  }) => _executeScriptProgram(
    this,
    variables,
    captures,
    line,
    allowedVariables: allowedVariables,
    blockedOrders: blockedOrders,
    waitForVariables: waitForVariables,
    legacyValues: legacyValues,
    rawLine: rawLine,
    luaValues: luaValues,
    rawHistory: rawHistory,
  );
}
