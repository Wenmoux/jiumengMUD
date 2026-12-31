// [INPUT]: 同模块内的入口、列表取值和带上界判断的递增回执。
// [OUTPUT]: 把先索引后判界的旧循环规范成先判界、再取值的一基循环。
// [POS]: 导入阶段的列表语义转换，仅使用原脚本已有的变量和动作。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'legacy_triggers.dart';

final _listRead = RegExp(
  r'^#var\s+([\w.\u3400-\u9fff]+)\s+%word\(@([\w.\u3400-\u9fff]+),@([\w.\u3400-\u9fff]+),\|\)$',
  caseSensitive: false,
);

void _normalizeListLoops(List<AutomationTrigger> rules, List<String> notes) {
  for (final (i, start) in rules.indexed) {
    if (!start.manual || !start.scriptButton) continue;
    final entry = scriptStatements(start.script);
    if (entry.length < 2) continue;
    final read = _listRead.firstMatch(entry.last);
    if (read == null) continue;
    final list = read[2]!, index = read[3]!;
    if (entry[entry.length - 2].replaceAll(' ', '') != '$index=0') continue;
    final related = {
      for (final step in start.program!.operations)
        if (step.op == ScriptOp.toggle && step.value.contains('+'))
          ...start.targets(step, rules),
    };
    final advances = related
        .where(
          (r) =>
              r.scriptModule == start.scriptModule &&
              r.program!.steps.firstOrNull?.op == ScriptOp.add &&
              r.program!.steps.first.name.endsWith('::$index'),
        )
        .toList();
    if (advances.length != 1) continue;
    final next = advances.single;
    final lines = scriptStatements(next.script);
    if (lines.length != 3 ||
        lines[0] != '#add $index 1' ||
        lines[1] != entry.last) {
      continue;
    }
    final branch = lines.last;
    final braces = branch.indexOf('{');
    if (braces < 0 ||
        branch.substring(0, braces).replaceAll(RegExp(r'[\s()]'), '') !=
            '#if@$index>%numwords@$list,|') {
      continue;
    }
    final actions = _lsuBodies(branch.substring(braces));
    if (actions.length != 2 ||
        actions.first.replaceAll(' ', '') != '#var${index}1') {
      continue;
    }
    // 下标归一只在回执明确声明首项为 1 时成立，普通 %word 的零下标仍报错。
    final init = entry.take(entry.length - 2).toList()
      ..addAll(['$index=1', entry.last]);
    final update = [
      lines.first,
      '#if @$index>%numwords(@$list,|) {#var $index 1;${entry.last}} {${entry.last};${actions.last}}',
    ];
    try {
      final adjusted = start.edited(script: init.join(';\n'));
      final advance = next.edited(script: update.join(';\n'));
      rules[rules.indexOf(next)] = advance;
      rules[i] = adjusted;
      notes.add('${start.name} · 原循环从第 1 项开始，下标到末尾后回到首项');
    } on FormatException {
      notes.add('${start.name} · 无法规范列表循环，请核对下标');
    }
  }
}
