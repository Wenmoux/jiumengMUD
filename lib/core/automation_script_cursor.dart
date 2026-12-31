// [INPUT]: 入口变量、定时发令模板和同包回执的计数与列表边界。
// [OUTPUT]: 识别计时模板和有序选项的一基游标，列表结束时撤销剩余发令。
// [POS]: 临时脚本任务的列表推进器。只求值纯赋值段，发令仍走原计时队列。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation.dart';

class _ScriptCursor {
  _ScriptCursor(this.index, this.list, this.command, this.writer);
  final String index, list, command;
  final ScriptProgram writer;
  static final _range = RegExp(
    r'^@([\w.:\u3400-\u9fff]+)\s*<=\s*%numwords\(\s*@([\w.:\u3400-\u9fff]+)\s*,\s*\|\s*\)$',
    caseSensitive: false,
  );

  static final _pickRange = RegExp(
    r'^@([\w.:\u3400-\u9fff]+)\s*<=\s*%numitems\(\s*@([\w.:\u3400-\u9fff]+)\s*\)$',
    caseSensitive: false,
  );

  static _ScriptCursor? read(ScriptProgram program) {
    final steps = program.steps.skipWhile((step) {
      if (step.op != ScriptOp.branch ||
          step.no.isNotEmpty ||
          step.yes.isEmpty) {
        return false;
      }
      final key = RegExp(r'^%null\(@([\w.:\u3400-\u9fff]+)\)$')
          .firstMatch(step.value)?[1];
      return key != null &&
          step.yes.every(
            (assignment) =>
                assignment.op == ScriptOp.set &&
                assignment.name == key &&
                !assignment.value.contains(RegExp(r'[@%]')),
          );
    }).toList();
    if (steps.length != 2) return null;
    final increment = steps.first, branch = steps.last;
    if (increment.op != ScriptOp.add ||
        increment.value != '1' ||
        branch.op != ScriptOp.branch ||
        branch.yes.isEmpty ||
        branch.no.isNotEmpty) {
      return null;
    }
    final pick = _pickRange.firstMatch(branch.value);
    if (pick != null && pick[1] == increment.name) {
      return _ScriptCursor(increment.name, pick[2]!, '', program);
    }
    if (branch.yes.length != 1) return null;
    final match = _range.firstMatch(branch.value);
    if (match == null || match[1] != increment.name) return null;
    final order = branch.yes.single;
    if (!order.declaresOrder ||
        !order.value.contains('%word(@${match[2]},@${match[1]},|)') ||
        RegExp(r'%(?!word\()').hasMatch(order.value)) {
      return null;
    }
    return _ScriptCursor(increment.name, match[2]!, order.name, program);
  }

  int length(AutomationData data) =>
      (data.variables[list] ?? '').split('|').where((s) => s.isNotEmpty).length;
  bool exhausted(AutomationData data) =>
      (int.tryParse(data.variables[index] ?? '') ?? 0) > length(data);

  // 旧入口会先用一条固定示例命令探路。仅当末令与同一计时模板结构一致时绑定本次参数。
  bool matchesExample(String order) {
    if (command.isEmpty) return false;
    final source = writer.steps.last.yes.single.value;
    final token = '%word(@$list,@$index,|)';
    final parts = source.split(token);
    if (parts.length != 2 ||
        !RegExp(r'^[a-zA-Z][\w-]* $').hasMatch(parts.first)) {
      return false;
    }
    final tail = RegExp(r'^ (\w+) @[\w.:\u3400-\u9fff]+$')
        .firstMatch(parts.last);
    if (tail == null) return false;
    return RegExp(
      '^${RegExp.escape(parts.first)}'
      r'[\w-]+ '
      '${RegExp.escape(tail[1]!)}'
      r' [\w-]+(?: [\w-]+)*$',
    ).hasMatch(order);
  }
}

extension _ScriptCursors on SessionAutomation {
  String _boundStartOrder(
    _TriggerGeneration generation,
    AutomationTrigger rule,
    String order,
  ) {
    if (!rule.manual ||
        _scriptCursors.isEmpty ||
        rule.program!.steps.last.value != order) {
      return order;
    }
    final matches = _scriptCursors.entries.where(
      (e) => e.key.$1 == rule.scriptScope && e.value.matchesExample(order),
    );
    final cursor = matches.singleOrNull?.value;
    if (cursor == null) return order;
    final timer = _rules
        .where(
          (r) =>
              r.scriptScope == rule.scriptScope &&
              r.intervalMs > 0 &&
              !generation.muted.contains(r.id) &&
              r.program!.requiredOrders.any((s) => s.name == cursor.command),
        )
        .singleOrNull;
    if (timer == null) return order;
    if (!_timerReady(generation, timer)) {
      throw const FormatException('启动指令缺少列表初值');
    }
    final data = generation.packages[rule.scriptScope] ?? _triggerData;
    timer.program!.checkVariableOrders(
      data.variables,
      generation.orders[rule.scriptScope] ?? const {},
      timer.blockedScriptOrders,
    );
    final resolved = data.variables[cursor.command];
    if (resolved == null) throw const FormatException('列表动作尚未就绪');
    return resolved;
  }

  void _refreshCursorTimers(
    _TriggerGeneration generation,
    AutomationTrigger rule,
  ) {
    if (_scriptCursors.isEmpty || rule.program == null) return;
    final cursor = _ScriptCursor.read(rule.program!);
    if (cursor == null) return;
    final bound = _scriptCursors[(rule.scriptScope, cursor.command)];
    if (bound == null ||
        bound.index != cursor.index ||
        bound.list != cursor.list) {
      return;
    }
    final data = generation.packages[rule.scriptScope] ?? _triggerData;
    if (cursor.exhausted(data)) {
      _scriptNote = '列表已全部处理，任务已停止';
      _record(_scriptNote);
      _finishScriptTask?.call('complete');
      return;
    }
    if (cursor.command.isEmpty) return;
    // 上一项的批次可能还在限速队列中，切换时先撤销未发部分。
    for (final timer in _rules) {
      if (timer.intervalMs == 0 ||
          timer.scriptScope != rule.scriptScope ||
          generation.muted.contains(timer.id) ||
          !timer.program!.operations.any(
            (s) => s.op == ScriptOp.variableOrder && s.name == cursor.command,
          )) {
        continue;
      }
      final previous = generation.runs.remove(timer.id);
      if (previous == null) continue;
      previous.cancel();
      _startTrigger(generation, timer);
    }
  }

  void _bindScriptCursors(List<AutomationTrigger> rules) {
    final advancing = [
      for (final rule in rules.where((r) => !r.manual && r.intervalMs == 0))
        if (_ScriptCursor.read(rule.program!) case final cursor?
            when cursor.command.isEmpty)
          if (rules.any(
            (start) =>
                start.manual &&
                start.scriptScope == rule.scriptScope &&
                start.scriptPicks.containsKey(cursor.list) &&
                start.program!.operations.any(
                  (op) =>
                      op.op == ScriptOp.set &&
                      op.name == cursor.index &&
                      op.value == '1',
                ),
          ))
            (rule.scriptScope, cursor),
    ];
    if (advancing.length == 1) {
      final (scope, cursor) = advancing.single;
      _scriptCursors[(scope, '')] = cursor;
    }
    final keys = {
      for (final timer in rules.where((r) => r.intervalMs > 0))
        for (final step in timer.program!.operations.where(
          (s) => s.op == ScriptOp.variableOrder,
        ))
          (timer.scriptScope, step.name),
    };
    for (final (scope, key) in keys) {
      final writers = rules.where(
        (r) =>
            r.scriptScope == scope &&
            !r.manual &&
            r.intervalMs == 0 &&
            r.program!.operations.any(
              (op) => op.name == key && op.op == ScriptOp.set,
            ),
      );
      final sources = {
        for (final r in writers) (r.scriptModule, r.script): r.program!,
      };
      if (sources.length != 1) continue;
      final cursor = _ScriptCursor.read(sources.values.single);
      if (cursor != null) _scriptCursors[(scope, key)] = cursor;
    }
  }

  bool _timerReady(_TriggerGeneration generation, AutomationTrigger timer) {
    final scope = timer.scriptScope;
    final data = generation.packages[scope] ?? _triggerData;
    final program = timer.program!;
    for (final op in program.requiredOrders) {
      if (data.variables.containsKey(op.name)) continue;
      final cursor = _scriptCursors[(scope, op.name)];
      if (cursor != null &&
          data.variables[cursor.index] == '0' &&
          cursor.length(data) > 0) {
        final variables = {...data.variables};
        for (final effect in cursor.writer.evaluate(variables, const [], '')) {
          if (effect.op != ScriptOp.set) {
            throw const FormatException('列表初始动作不是赋值');
          }
          variables[effect.name] = effect.value;
        }
        final command = variables[op.name];
        if (command != null) {
          final allowed = {...?generation.orders[scope], op.name};
          program.checkVariableOrders(
            variables,
            allowed,
            timer.blockedScriptOrders,
          );
          data.set(cursor.index, variables[cursor.index]!);
          data.set(op.name, command);
          generation.orders[scope] = allowed;
          continue;
        }
      }
      final run = generation.runs[timer.id];
      if (run != null && !run.awaitingOrder) {
        run.awaitingOrder = true;
        _scriptNote = '${timer.name}：等待回执提供下一步指令';
        _record(_scriptNote);
      }
      return false;
    }
    if (generation.runs[timer.id] case final run? when run.awaitingOrder) {
      run.awaitingOrder = false;
      _scriptNote = '${timer.name}：指令已就绪';
    }
    return true;
  }
}
