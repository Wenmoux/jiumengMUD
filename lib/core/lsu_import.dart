// [INPUT]: 脚本包记录、文件级别名与计时器索引、匹配表达式和账号容量。
// [OUTPUT]: 绑定原包规则与Lua模块源码，保留独立动作并恢复存档初值。
// [POS]: 旧规则导入分部。解析与脚本编译在保存前完成。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'legacy_triggers.dart';

LegacyAutomation _importLsu(List<int> bytes, int available, int aliasLimit) =>
    importLsuBundle(bytes, available, aliasLimit).$1;

(LegacyAutomation, List<LsuRecord>) importLsuBundle(
  List<int> bytes,
  int available,
  int aliasLimit,
) {
  if (available < 0 || aliasLimit < 0) throw const FormatException('剩余容量无效');
  final records = decodeLsuArchive(bytes);
  final scope = sha256.convert(bytes).toString().substring(0, 16);
  return (_convertLsu(records, scope, available, aliasLimit), records);
}

LegacyAutomation _convertLsu(
  List<LsuRecord> records,
  String scope,
  int available,
  int aliasLimit,
) {
  final rules = <AutomationTrigger>[], aliases = <AutomationAlias>[];
  final skipped = <String>[];
  final sensitive = RegExp(
    r'登录|登陆|口令|密码|重连|连接|mima|passw(?:or)?d|pswd|pwd|\bpass\b|\.pass\b|login|reconnect|#file\b|#connect\b',
    caseSensitive: false,
  );
  final definitions = _LsuSymbols(records, sensitive);
  final keys = definitions._aliasOwners.keys.toSet();
  final aliasNames = <String>{};
  final flags = <String, String>{};
  final saved = <String, String>{};
  for (final record in records.where((r) => r.kind == 'Variables')) {
    final key = (record.fields['Key'] ?? '').trim().toLowerCase();
    if (!RegExp(r'^[a-z_][a-z0-9_.]{0,63}$').hasMatch(key) ||
        sensitive.hasMatch(key)) {
      continue;
    }
    final full =
        '${record.package.isEmpty ? 'main' : record.package.toLowerCase()}::$key';
    final value = record.fields['Value'];
    flags[full] = !flags.containsKey(full) && (value == '0' || value == '1')
        ? value!
        : '';
    if (value != null &&
        !sensitive.hasMatch(value) &&
        RegExp(r'^[\w\u3400-\u9fff .|,-]{1,256}$').hasMatch(value)) {
      saved[full] = value;
    }
  }
  final omitted = <String, int>{};
  final luaSources = <String, String>{};
  for (final record in records.where(
    (r) => r.kind == 'Scripts' && r.fields['Type'] == '1',
  )) {
    final module = record.package.isEmpty
        ? 'main'
        : record.package.toLowerCase();
    final source = record.fields['Script'] ?? '';
    if (source.trim().isNotEmpty) {
      luaSources[module] = '${luaSources[module] ?? ''}\n$source';
    }
  }
  for (final (index, record, choice) in _lsuChoiceRecords(
    records,
    definitions,
    sensitive,
    skipped,
  )) {
    final fields = record.fields;
    final timer = record.kind == 'Timers';
    final alias = record.kind == 'Aliases' || record.kind == 'Buttons';
    if (!alias && !timer && record.kind != 'Triggers') {
      final category = switch (record.kind) {
        'Events' => '事件',
        'Alarms' => '闹钟',
        'MacroKeys' => '快捷键',
        'Scripts' => '扩展脚本',
        'Variables' => '存档变量',
        'Package' when (fields['AtInit'] ?? '').trim().isNotEmpty => '初始化脚本',
        _ => '',
      };
      if (category.isNotEmpty) {
        omitted.update(category, (count) => count + 1, ifAbsent: () => 1);
      }
      continue;
    }
    final module = record.package.isEmpty ? 'main' : record.package;
    final style = (fields['Style'] ?? '').trim();
    final kind = timer
        ? '计时'
        : alias
        ? '快捷'
        : '触发';
    final group = [
      if (module != 'main') module,
      style.isEmpty ? kind : style,
    ].join(' · ');
    final rawName = (fields['Name'] ?? fields['Key'] ?? fields['Caption'] ?? '')
        .trim();
    final label = rawName.isEmpty ? '$group ${index + 1}' : rawName;
    final source = (fields[record.kind == 'Aliases' ? 'Value' : 'CMD'] ?? '')
        .trim();
    final trigger = fields['Trigger'] ?? '';
    try {
      if (sensitive.hasMatch('$group $label $trigger $source') ||
          RegExp(
            r'^(?:y|yes|quit|exit)$',
            caseSensitive: false,
          ).hasMatch(source)) {
        skipped.add('第 ${index + 1} 项 · 连接或本地文件操作');
        continue;
      }
      if (source.isEmpty || source.length > 12000) {
        throw const FormatException('脚本为空或过长');
      }
      if (fields['ColorTrigger'] == '1' ||
          fields['EndAfterTriggger'] == '1' ||
          (fields['Priority'] ?? '0') != '0') {
        throw const FormatException('依赖颜色或匹配顺序');
      }
      final (statements, omittedDisplay, prompts) = _expandLsuChoice(
        record,
        choice,
        definitions,
        sensitive,
        module.toLowerCase(),
        source,
      );
      if (statements.isEmpty) throw const FormatException('没有执行步骤');
      if (prompts.isNotEmpty) {
        if (!alias) throw const FormatException('共享输入需要手动启动');
        skipped.add('$label · 略过登录提示，按实际引用绑定共享参数');
      }
      final expanded = statements.join(';\n');
      if (alias &&
          choice.isEmpty &&
          !expanded.contains(RegExp(r'#(?:[A-Za-z]|[+-])|@|=')) &&
          !(record.kind == 'Buttons' &&
              rawName.isNotEmpty &&
              (statements.length > 1 ||
                  AutomationFlow.isStartLabel(rawName)))) {
        if ((fields['CD'] ?? '0') != '0' || rawName.isEmpty) {
          throw const FormatException('缺少快捷名称或依赖冷却');
        }
        final program = ScriptProgram.compile(module, expanded);
        final commands = <String>[];
        final arity = _aliasArity(expanded);
        final actions = arity == 0
            ? program.evaluate({}, const [], '')
            : program.steps;
        for (final action in actions) {
          if (action.op != ScriptOp.send) {
            throw const FormatException('快捷动作依赖脚本状态');
          }
          _checkOrder(action.value, keys);
          if (arity != 0 && !_plainAliasTemplate(action.value)) {
            throw const FormatException('快捷别名的参数只能作为普通指令的数据');
          }
          commands.add(action.value);
        }
        final entry = AutomationAlias(
          id: 'lsu-$scope-${sha256.convert(utf8.encode('$module:$rawName')).toString().substring(0, 24)}',
          scriptScope: scope,
          name: rawName,
          pattern: arity == 0 ? rawName : _aliasInput(rawName, arity),
          match: arity == 0 ? AutomationMatch.exact : AutomationMatch.regex,
          group: group,
          commands: commands,
          enabled: false,
        );
        if (aliases.length >= aliasLimit) throw const FormatException('别名容量不足');
        if (!aliasNames.add(rawName)) throw const FormatException('存在同名快捷动作');
        aliases.add(entry);
        continue;
      }
      if (alias &&
          ((fields['CD'] ?? '0') != '0' || expanded.contains(RegExp(r'%\d')))) {
        throw const FormatException('快捷动作需要额外参数或冷却');
      }
      final pattern = timer || alias
          ? ''
          : lsuPattern(
              trigger,
              regex: fields['AsRegEx'] == '1',
              module: module,
            );
      final interval = timer ? int.tryParse(fields['Interval'] ?? '') ?? 0 : 0;
      final times = timer ? int.tryParse(fields['Count'] ?? '') ?? -2 : 0;
      if (timer && (interval < ScriptProgram.minTimerMs || times < -1)) {
        throw const FormatException('定时间隔或次数无效');
      }
      final compiled = _compileLsuSource(statements);
      var rule = AutomationTrigger(
        id: 'lsu-$scope-$index$choice',
        name: label,
        pattern: pattern,
        match: alias ? AutomationMatch.contains : AutomationMatch.regex,
        manual: alias,
        scriptButton: record.kind == 'Buttons' && rawName.isNotEmpty,
        scriptChoice: choice.isNotEmpty,
        legacyValues: true,
        scriptInitiallyOff:
            record.kind == 'Triggers' && fields['Enabled'] == '0',
        group: group,
        script: compiled.source,
        scriptModule: module,
        scriptScope: scope,
        scriptDormant: timer && fields['Enabled'] == '0',
        scriptTimerId: timer ? rawName : null,
        blockedScriptOrders: ScriptProgram.usesDynamicOrder(compiled.source)
            ? keys
            : const <String>{},
        enabled: false,
        cooldownMs: int.tryParse(fields['CoolTime'] ?? '0') ?? -1,
        intervalMs: interval,
        maxTimes: times == -1 ? 0 : times,
      );
      void check(List<ScriptStep> steps) {
        for (final step in steps) {
          if (step.op == ScriptOp.send) _checkOrder(step.value, keys);
          if (step.yes.isNotEmpty) check(step.yes);
          if (step.no.isNotEmpty) check(step.no);
        }
      }

      check(rule.program!.steps);
      final modules = <String>{
        for (final step in rule.program!.operations)
          ...ScriptExpression.luaModules(step.value, rule.scriptModule),
      };
      if (modules.any((module) => !luaSources.containsKey(module))) {
        throw const FormatException('扩展函数缺少原包模块源码');
      }
      if (modules.isNotEmpty) {
        rule = rule.edited(luaSources: {...luaSources});
      }
      if (prompts.isNotEmpty) {
        rule = rule.edited(
          linkedPrompts: {
            for (final e in prompts.entries)
              if (rule.program!.referenced.contains(e.key)) e.key: e.value,
          },
        );
      }
      final used = rule.program!.operations
          .where((op) => op.op == ScriptOp.branch)
          .expand(
            (step) =>
                RegExp(r'@([\w\u3400-\u9fff]+::[\w.]+)\s*(?:=|<>|!=)\s*[01]\b')
                    .allMatches(step.value),
          )
          .map((m) => m[1]!)
          .toSet();
      String? initial(String key) =>
          flags[key] ?? flags['main::${key.split('::').last}'];
      final defaults = [
        for (final key in used)
          if (initial(key)?.isNotEmpty == true)
            '#if %null(@$key) {#var $key ${initial(key)}}',
      ];
      if (defaults.isNotEmpty) {
        rule = rule.edited(script: [...defaults, rule.script].join(';\n'));
      }
      if (rules.length >= available) throw const FormatException('触发器容量不足');
      rules.add(rule);
      if (rule.program!.operations.any((op) => op.op == ScriptOp.finish)) {
        skipped.add('$label · 退出分支只结束本次任务');
      }
      if (compiled.omitted || omittedDisplay) {
        skipped.add('$label · 已导入执行步骤，略过窗口显示或隐藏');
      }
    } on FormatException catch (error) {
      skipped.add(
        '${label.length > 60 ? '第 ${index + 1} 项' : label} · ${error.message}',
      );
    }
  }
  for (final entry in omitted.entries) {
    skipped.add('${entry.key} ${entry.value} 项');
  }
  while (rules.isNotEmpty) {
    final missing = AutomationTrigger.missingDependencies(rules);
    if (missing.isEmpty) break;
    for (final entry in missing.entries) {
      final rule = entry.key;
      final repaired = _repairLsuDependencies(rule, rules, definitions, flags);
      if (repaired == null) {
        skipped.add(entry.value);
        rules.remove(rule);
      } else {
        rules[rules.indexOf(rule)] = repaired;
        skipped.add('${entry.value} · 计时器未载入或可选分支缺少依赖，保留独立动作，详见执行步骤');
      }
    }
  }
  _normalizeListLoops(rules, skipped);
  // 列表归一先识别原入口的首条语句；预置必须在它之后，避免遮住原循环结构。
  _seedSavedReads(rules, saved);
  return (
    format: '脚本包',
    rules: List.unmodifiable(rules),
    aliases: List.unmodifiable(aliases),
    skipped: List.unmodifiable(skipped),
  );
}

// 原客户端启动时已载入存档变量。规则随后读取它们时不应再当作缺失，
// 但必须由用户选择的启动参数保持原样，不能被存档值顶掉。
void _seedSavedReads(List<AutomationTrigger> rules, Map<String, String> saved) {
  if (saved.isEmpty) return;
  final live = ScriptProgram.liveVariables([
    for (final rule in rules)
      if (rule.program case final program?) program,
  ]);
  // 原包变量常存于主模块，其他模块按裸名读取。只在同名来源唯一时沿用。
  String? savedValue(String key) {
    final exact = saved[key];
    if (exact != null) return exact;
    final name = key.split('::').last;
    final matches = {
      for (final entry in saved.entries)
        if (entry.key.split('::').last == name) entry.value,
    };
    return matches.length == 1 ? matches.single : null;
  }

  for (var index = 0; index < rules.length; index++) {
    final rule = rules[index];
    final program = rule.program;
    if (program == null) continue;
    final guarded = <String>{
      for (final step in program.operations)
        if (step.op == ScriptOp.branch)
          if (RegExp(r'^%null\(@([\w.:\u3400-\u9fff]+)\)$')
                  .firstMatch(step.value)?[1]
              case final key?)
            key.toLowerCase(),
    };
    final written = <String>{
      for (final step in program.operations)
        if (const {
          ScriptOp.set,
          ScriptOp.math,
          ScriptOp.add,
          ScriptOp.append,
          ScriptOp.input,
          ScriptOp.clear,
        }.contains(step.op))
          step.name,
    };
    final required = rule.scriptPrompts.keys.toSet().union({
      for (final step in program.operations)
        if (step.op == ScriptOp.variableOrder) step.name,
    });
    final guards = <String>[];
    for (final key in required.intersection(program.startupPathInputs)) {
      if (rule.scriptPrompts.containsKey(key)) continue;
      final defaults = {
        for (final branch in program.operations)
          if (branch.op == ScriptOp.branch && branch.value == '%null(@$key)')
            for (final step in branch.yes)
              if (step.op == ScriptOp.set &&
                  step.name == key &&
                  step.declaresOrder)
                step.value,
      };
      if (defaults.length != 1) continue;
      try {
        ScriptProgram.staticOrders(
          defaults.single,
          blockedOrders: rule.blockedScriptOrders,
        );
        guards.add('#if %null(@$key) {#var $key {${defaults.single}}}');
      } on FormatException {
        // 启动守卫只前移原包已校验的唯一静态默认值。
      }
    }
    for (final key
        in program.referenced
            .difference(required)
            .difference(guarded)
            .difference(written)
            .difference(live)) {
      final value = savedValue(key);
      if (value == null ||
          RegExp(r'#var\s+' + RegExp.escape(key) + r'\s')
              .hasMatch(rule.script)) {
        continue;
      }
      guards.add('#if %null(@$key) {#var $key $value}');
    }
    if (guards.isEmpty) continue;
    try {
      rules[index] = rule.edited(script: [...guards, rule.script].join(';\n'));
    } on FormatException {
      // 合并后超过单条脚本上限时保持原样，由运行期报出缺少的变量。
    }
  }
}

// 改期和清零不启动计时器。原包确有但未载入的计时器不吞掉同段回执。
// 默认不走的可选分支保留判断；实际进入缺失组时结束任务并展示缺失目标。
AutomationTrigger? _repairLsuDependencies(
  AutomationTrigger rule,
  List<AutomationTrigger> rules,
  _LsuSymbols symbols,
  Map<String, String> flags,
) {
  bool? defaultCondition(String condition) {
    try {
      final test = ScriptProgram.compile(
        rule.scriptModule,
        '#if $condition {#sh matched} {#sh unmatched}',
      );
      final values = <String, String>{};
      for (final key in test.referenced) {
        final value = flags[key] ?? flags['main::${key.split('::').last}'];
        if (value == null || value.isEmpty) return null;
        values[key] = value;
      }
      return test.evaluate(values, const [], '').single.value == 'matched';
    } on FormatException {
      return null;
    }
  }

  var changed = false;
  String rewrite(String source, {bool optional = false}) {
    final kept = <String>[];
    for (final statement in scriptStatements(source)) {
      final branch = RegExp(
        r'^#(if|casedo)\s+',
        caseSensitive: false,
      ).firstMatch(statement);
      if (branch != null) {
        final body = statement.substring(branch.end);
        final end = _lsuTestEnd(body);
        final test = body.substring(0, end).trim();
        final blocks = _lsuBodies(body.substring(end).trim());
        final result = StringBuffer('#${branch[1]} $test ');
        if (branch[1]!.toLowerCase() == 'if') {
          final matched = defaultCondition(test);
          for (final (index, block) in blocks.indexed) {
            result.write(
              '{${rewrite(block, optional: optional || (index == 0 ? matched == false : matched == true))}}',
            );
          }
        } else {
          var priorMatch = false;
          for (final block in blocks) {
            final label = _lsuCaseLabel.firstMatch(block.trim())!;
            final value = label[1]!;
            final matched = value.isEmpty
                ? null
                : defaultCondition('$test=$value');
            result.write(
              '{$value:${rewrite(block.trim().substring(label.end), optional: optional || priorMatch || matched == false)}}',
            );
            priorMatch = priorMatch || matched == true;
          }
        }
        kept.add(result.toString());
        continue;
      }
      if (RegExp(
            r'^#(?:loop|forall|buff|case|while|until|\d+)\b',
            caseSensitive: false,
          ).hasMatch(statement) &&
          statement.contains('{')) {
        final start = statement.indexOf('{');
        final blocks = _lsuBodies(statement.substring(start));
        kept.add(
          '${statement.substring(0, start)}${blocks.map((block) => '{${rewrite(block, optional: optional)}}').join(' ')}',
        );
        continue;
      }
      if (RegExp(
        r'^#(?:ts|tz|t\+)(?:\s|$)',
        caseSensitive: false,
      ).hasMatch(statement)) {
        final step = ScriptProgram.compile(
          rule.scriptModule,
          statement,
        ).steps.single;
        if (rule.targets(step, rules).isEmpty) {
          final parts = step.name.split('::');
          if (step.adjustsTimer &&
              parts.length == 2 &&
              symbols._timerOwners[parts.last]?.contains(parts.first) == true) {
            changed = true;
            continue;
          }
          if (optional && step.op == ScriptOp.toggle && step.value == 't+') {
            changed = true;
            kept.add('#finish 缺少触发组 ${step.name}');
            continue;
          }
        }
      }
      kept.add(statement);
    }
    return kept.join(';\n');
  }

  try {
    final source = rewrite(rule.script);
    return changed ? rule.edited(script: source) : null;
  } on FormatException {
    return null;
  }
}

void _checkOrder(String order, Set<String> aliases) {
  final first = order.split(RegExp(r'\s+')).first.toLowerCase();
  if (aliases.contains(first) ||
      const {
        'yes',
        'y',
        'quit',
        'exit',
        'connect',
        'reconnect',
        'disconnect',
      }.contains(first)) {
    throw const FormatException('依赖本地别名、连接或确认');
  }
}

({String source, bool omitted}) _compileLsuSource(List<String> statements) {
  final displayOnly = RegExp(
    r'^#if\s+[^{}]+\{\s*#gag\s*;?\s*\}(?:\s*\{\s*#label\s+[^{};]+;?\s*\})?$',
  );
  final data = <String>[];
  for (final statement in statements) {
    if (_displayDirective.hasMatch(statement) ||
        displayOnly.hasMatch(statement) ||
        RegExp(r'^show\.\d+\s*=.*%line\(\)').hasMatch(statement) ||
        statement == '#gag') {
      continue;
    }
    data.add(statement);
  }
  final omitted = data.length != statements.length;
  if (omitted && data.isEmpty) {
    throw const FormatException('依赖窗口显示或消息隐藏');
  }
  return (source: data.join(';\n'), omitted: omitted);
}

final _displayDirective = RegExp(
  r'^#(?:label\s+[^;\r\n]+|cap(?:ture)?\s+\S+(?:\s+/t(?::[^;\r\n]+)?)?)$',
  caseSensitive: false,
);
