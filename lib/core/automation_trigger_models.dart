// [INPUT]: 触发器分享 JSON、脚本模块、启动选项、监听初态和计时器标识。
// [OUTPUT]: 启动、监听、Lua与JavaScript源码分享，按包展开动态条件并交给正则执行器。
// [POS]: automation_models 的触发器输入边界。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation_models.dart';

enum AutomationSource {
  text('Text'),
  channel('Channel'),
  scene('Scene'),
  structured('Structured'),
  all('All');

  const AutomationSource(this.wire);
  final String wire;
}

enum AutomationMatch {
  contains('Contains'),
  exact('Exact'),
  regex('Regex');

  const AutomationMatch(this.wire);
  final String wire;
}

List<String> _words(String value) => value.contains('||')
    ? value
          .split('||')
          .map((word) => word.trim())
          .where((word) => word.isNotEmpty)
          .toList()
    : [if (value.isNotEmpty) value];

class AutomationTrigger {
  String get taskKey => scriptScope.isNotEmpty
      ? scriptScope
      : scriptModule.isNotEmpty && group.isNotEmpty && !standalone
      ? 'group:$group'
      : '';
  List<String> get orderPreview => [
    if (program case final script?)
      for (final step in script.operations)
        if (step.op == ScriptOp.send ||
            step.op == ScriptOp.variableOrder ||
            step.op == ScriptOp.direction)
          step.value,
  ];

  static List<AutomationTrigger> taskRules(
    List<AutomationTrigger> all,
    List<AutomationTrigger> selected,
  ) {
    final included = selected.toSet();
    final pending = selected.toList();
    final writers = <String, List<AutomationTrigger>>{};
    for (final rule in all) {
      if (rule.manual || rule.intervalMs > 0) continue;
      if (rule.program case final program?) {
        for (final step in program.operations) {
          if (step.op == ScriptOp.set || step.op == ScriptOp.math) {
            (writers[step.name] ??= []).add(rule);
          }
        }
      }
    }
    void include(AutomationTrigger candidate) {
      if (included.add(candidate)) pending.add(candidate);
    }

    while (pending.isNotEmpty) {
      final rule = pending.removeLast();
      final program = rule.program;
      if (program == null) continue;
      if (rule.scriptContinuation != null) {
        AutomationFlow._continuations(rule, all).forEach(include);
      }
      for (final step in program.operations) {
        if (step.adjustsTimer ||
            step.op == ScriptOp.toggle && step.value.contains('+')) {
          rule.targets(step, all).forEach(include);
        }
      }
      final reads = scriptInputs([rule])..addAll(program.conditionReferences);
      for (final key in reads) {
        for (final writer in writers[key] ?? const <AutomationTrigger>[]) {
          // A receipt writer may refresh the state before assigning the value
          // (for example `hp;saveqn=...`). Excluding such a rule leaves the
          // consumer waiting forever even though the original package owns the
          // writer. Keep same-scope writers attached; execution still follows
          // their own match and cooldown rules.
          if (writer.scriptScope == rule.scriptScope && !writer.manual) {
            include(writer);
          }
        }
      }
    }
    return [
      for (final rule in all)
        if (included.contains(rule)) rule,
    ];
  }

  static Set<String> scriptInputs(Iterable<AutomationTrigger> rules) {
    final programs = <String, List<ScriptProgram>>{};
    final initial = <String>{};
    for (final rule in rules) {
      if (rule.program case final program?) {
        (programs[rule.scriptScope] ??= []).add(program);
        if (rule.manual) initial.addAll(program.startupInputs);
        initial.addAll(rule.linkedPrompts.keys);
      }
    }
    return {
      for (final group in programs.values) ...ScriptProgram.inputs(group),
      ...initial,
    };
  }

  Iterable<AutomationTrigger> targets(
    ScriptStep action,
    Iterable<AutomationTrigger> rules,
  ) sync* {
    final parts = action.name.split('::');
    final scope = parts.first.toLowerCase(), target = parts.last;
    final timer = action.adjustsTimer || action.value.startsWith('ti');
    final byName = timer || action.value.endsWith('id');
    for (final entry in rules) {
      if (entry.program == null ||
          entry.manual ||
          entry.scriptScope != scriptScope ||
          (scope != '*' && entry.scriptModule.toLowerCase() != scope)) {
        continue;
      }
      if (!action.value.startsWith('p') && timer != (entry.intervalMs > 0)) {
        continue;
      }
      final group = entry.group.replaceFirst('${entry.scriptModule} · ', '');
      final key = timer
          ? entry.scriptTimerId ?? entry.name
          : byName
          ? entry.name
          : group;
      if (target == '*' || key == target) yield entry;
    }
  }

  static Map<AutomationTrigger, String> missingDependencies(
    Iterable<AutomationTrigger> selected,
  ) {
    final rules = selected.toList();
    final missing = <AutomationTrigger, String>{};
    final declared = <(String, String)>{
      for (final rule in rules)
        if (rule.program case final program?)
          for (final step in program.operations)
            if (step.declaresOrder) (rule.scriptScope, step.name),
    };
    for (final rule in rules) {
      final program = rule.program;
      if (program == null) continue;
      if (rule.scriptContinuation case final binding?) {
        if (AutomationFlow._continuations(rule, rules).isEmpty) {
          missing[rule] =
              '${rule.name} → ${binding.group}（续令 ${binding.order}）';
          continue;
        }
      }
      for (final step in program.operations) {
        if ((step.adjustsTimer ||
                step.op == ScriptOp.toggle && step.value.contains('+')) &&
            rule.targets(step, rules).isEmpty) {
          final label = step.name.endsWith('::')
              ? '${step.name}空编号计时器'
              : step.name;
          missing[rule] = '${rule.name} → $label';
          break;
        }
        if (step.op == ScriptOp.variableOrder &&
            !declared.contains((rule.scriptScope, step.name))) {
          missing[rule] = '${rule.name} → ${step.name}（缺少指令赋值）';
          break;
        }
      }
    }
    return missing;
  }

  Map<String, String> get scriptPrompts => {
    ...linkedPrompts,
    if (program case final script?)
      for (final step in script.operations)
        if (step.op == ScriptOp.input) step.name: step.value,
  };

  Map<String, ScriptPick> get scriptPicks => {
    if (program case final script?)
      for (final step in script.operations)
        if (step.pick case final pick?) step.name: pick,
  };

  AutomationTrigger({
    String? id,
    required this.name,
    required this.pattern,
    required this.script,
    this.scriptModule = '',
    this.standalone = false,
    this.scriptScope = '',
    this.scriptTitle = '',
    Map<String, String> linkedPrompts = const {},
    this.scriptDormant = false,
    this.scriptTimerId,
    Set<String> blockedScriptOrders = const {},
    this.manual = false,
    this.scriptButton = false,
    this.scriptChoice = false,
    this.legacyValues = false,
    Map<String, String> luaSources = const {},
    this.javascript,
    ScriptContinuation? scriptContinuation,
    this.scriptInitiallyOff = false,
    this.match = AutomationMatch.contains,
    this.source = AutomationSource.text,
    String group = '',
    List<String> following = const [],
    this.cooldownMs = 2000,
    this.intervalMs = 0,
    this.maxTimes = 0,
    this.enabled = true,
    List<AutomationCapture> captures = const [],
    Map<String, dynamic> legacy = const {},
  }) : id = id ?? newAutomationId(),
       luaSources = Map.unmodifiable(luaSources),
       linkedPrompts = Map.unmodifiable(linkedPrompts),
       group = _str(group.trim(), 60, '分组'),
       blockedScriptOrders = Set.unmodifiable(blockedScriptOrders),
       following = List.unmodifiable(following),
       captures = List.unmodifiable(captures),
       instructions = scriptModule.isEmpty
           ? _compileScript(_str(script, 12000, '脚本', required: true))
           : const [],
       program = scriptModule.isEmpty
           ? null
           : ScriptProgram.compile(scriptModule, script),
       _legacy = Map.unmodifiable(legacy) {
    _str(this.id, 80, '规则编号', required: true);
    _check(luaSources.isEmpty || program != null, '扩展源码需要脚本规则');
    _check(
      javascript != null ||
          program == null ||
          !program!.operations.any((step) => step.op == ScriptOp.javascript),
      'JavaScript步骤需要源码方案',
    );
    _check(
      javascript == null ||
          manual &&
              scriptButton &&
              program != null &&
              script == '#javascript' &&
              luaSources.isEmpty,
      'JavaScript方案需要独立启动入口',
    );
    _check(
      luaSources.length <= 32 &&
          luaSources.entries.every(
            (entry) =>
                RegExp(r'^[\w\u3400-\u9fff]{1,40}$').hasMatch(entry.key) &&
                entry.value.isNotEmpty,
          ) &&
          luaSources.values.fold<int>(
                0,
                (sum, source) => sum + source.length,
              ) <=
              128 * 1024,
      '扩展源码模块或容量无效',
    );
    _check(!legacyValues || program != null, '原包取值兼容仅用于脚本规则');
    if (scriptContinuation != null) {
      _check(
        manual &&
            scriptButton &&
            program != null &&
            scriptContinuation.group.length <= 60 &&
            !_control.hasMatch(scriptContinuation.group) &&
            ScriptProgram.validOrder(scriptContinuation.order),
        '回执续令声明无效',
      );
    }
    this.scriptContinuation =
        scriptContinuation != null &&
            program!.steps.last.op == ScriptOp.send &&
            program!.steps.last.value == scriptContinuation.order
        ? scriptContinuation
        : null;
    _check(
      linkedPrompts.isEmpty ||
          manual &&
              program != null &&
              linkedPrompts.length <= 64 &&
              linkedPrompts.entries.every(
                (e) =>
                    RegExp(
                      r'^[\w\u3400-\u9fff]{1,40}::[\w.\u3400-\u9fff]{1,96}$',
                    ).hasMatch(e.key) &&
                    e.value.isNotEmpty &&
                    e.value.length <= 128 &&
                    !_control.hasMatch(e.value),
              ),
      '脚本输入声明无效',
    );
    _check(
      scriptTitle.length <= 80 && !_control.hasMatch(scriptTitle),
      '脚本包名称无效',
    );
    _check(
      scriptScope.isEmpty ||
          program != null && RegExp(r'^[a-f0-9]{16}$').hasMatch(scriptScope),
      '脚本包编号无效',
    );
    _check(
      !scriptDormant || intervalMs > 0 && program != null,
      '暂停初态仅适用于脚本计时器',
    );
    _check(
      scriptTimerId == null ||
          intervalMs > 0 &&
              program != null &&
              scriptTimerId!.length <= 60 &&
              !_control.hasMatch(scriptTimerId!),
      '脚本计时器编号无效',
    );
    _check(
      blockedScriptOrders.length <= 512 &&
          blockedScriptOrders.every((key) => key.length <= 128),
      '别名依赖过长',
    );
    _str(name, 60, '名称', required: true);
    _str(pattern, 256, '匹配内容', required: intervalMs == 0 && !manual);
    _check(
      !manual ||
          intervalMs == 0 &&
              following.isEmpty &&
              source != AutomationSource.structured,
      '手动步骤不能绑定定时或后续匹配',
    );
    _check(!_control.hasMatch(this.group), '分组不能含控制字符');
    _check(
      following.length <= 7 &&
          (following.isEmpty ||
              intervalMs == 0 && source != AutomationSource.structured),
      '有序匹配最多 8 行，仅用于文字触发器',
    );
    _int(cooldownMs, 0, 3600000, '冷却');
    if (intervalMs != 0) {
      _int(
        intervalMs,
        program == null ? 1000 : ScriptProgram.minTimerMs,
        program == null ? 3600000 : ScriptProgram.maxTimerMs,
        '定时间隔',
      );
    }
    _int(maxTimes, 0, 100000, '次数上限');
    _check(
      captures.every((capture) => !capture.catalog),
      '目录抓取仅用于完整查询阶段，不能用于触发器',
    );
    _check(
      captures.every((capture) => !capture.structured) ||
          source == AutomationSource.structured && intervalMs == 0,
      '结构化抓取须用于结构化事件触发器',
    );
    _stepWords = [
      for (final expression in [pattern, ...following])
        match == AutomationMatch.regex ? const <String>[] : _words(expression),
    ];
    for (final (index, expression) in following.indexed) {
      _str(expression, 256, '第 ${index + 2} 行匹配内容', required: true);
    }
    if (match == AutomationMatch.regex) {
      final regex = compileMessageRegex(pattern);
      if (runtimeType == AutomationTrigger &&
          following.isEmpty &&
          !_scriptPatternVariable.hasMatch(pattern) &&
          messageRegexLiteral(pattern) == null) {
        _staticRegex = regex;
      }
      for (final expression in following) {
        _pattern(expression);
      }
      if (program != null &&
          !pattern.contains(r'\Q@{') &&
          !pattern.contains('|') &&
          !pattern.startsWith('(?')) {
        final prefix = pattern.replaceFirst(
          RegExp(r'^\^(?:\[>\\s\]\{0,\d\})?'),
          '',
        );
        _requiredText = RegExp(
          r'^[\u3400-\u9fffA-Za-z0-9〖【：，。]{2,}(?![?*{+\u3400-\u9fffA-Za-z0-9〖【：，。])',
        ).firstMatch(prefix)?[0];
      }
    } else if (intervalMs == 0 && !manual) {
      _check(_stepWords.every((words) => words.isNotEmpty), '每行须填写至少一个关键词');
    }
  }

  final String id, name, pattern, script, group;
  final String scriptModule;
  final bool standalone;
  final bool scriptButton;
  final bool scriptChoice;
  final bool legacyValues;
  final Map<String, String> luaSources;
  final JavaScriptProgram? javascript;
  late final ScriptContinuation? scriptContinuation;
  final bool scriptInitiallyOff;
  final String scriptScope;
  final String scriptTitle;
  final Map<String, String> linkedPrompts;
  final bool scriptDormant;
  // 缺省沿用旧规则的名称；空串表示原包的匿名计时器。
  final String? scriptTimerId;
  final Set<String> blockedScriptOrders;
  final bool manual;
  final ScriptProgram? program;
  String? _requiredText;
  RegExp? _staticRegex;
  RegExp? get staticRegex => _staticRegex;
  final AutomationMatch match;
  final AutomationSource source;
  final int cooldownMs, intervalMs, maxTimes;
  final bool enabled;
  final List<String> following;
  final List<AutomationInstruction> instructions;
  final List<AutomationCapture> captures;
  late final List<List<String>> _stepWords;
  final Map<String, dynamic> _legacy;

  bool acceptsSource(AutomationSource incoming) =>
      source == incoming ||
      source == AutomationSource.all && incoming != AutomationSource.structured;

  bool mayMatch(String line, {int step = 0}) => match == AutomationMatch.regex
      ? step != 0 || _requiredText == null || line.contains(_requiredText!)
      : (match == AutomationMatch.exact
            ? _stepWords[step].contains(line)
            : _stepWords[step].any(line.contains));

  AutomationTrigger edited({
    bool? scriptDormant,
    bool? scriptInitiallyOff,
    ScriptContinuation? scriptContinuation,
    String? scriptTimerId,
    String? id,
    String? scriptScope,
    String? name,
    String? pattern,
    String? script,
    AutomationMatch? match,
    AutomationSource? source,
    int? cooldownMs,
    int? intervalMs,
    int? maxTimes,
    bool? enabled,
    String? group,
    String? scriptModule,
    bool? standalone,
    String? scriptTitle,
    Map<String, String>? linkedPrompts,
    List<String>? following,
    Map<String, String>? luaSources,
    JavaScriptProgram? javascript,
  }) => AutomationTrigger(
    id: id ?? this.id,
    name: name ?? this.name,
    pattern: pattern ?? this.pattern,
    script: script ?? this.script,
    scriptModule: scriptModule ?? this.scriptModule,
    standalone: standalone ?? this.standalone,
    scriptScope: scriptScope ?? this.scriptScope,
    scriptTitle: scriptTitle ?? this.scriptTitle,
    linkedPrompts: linkedPrompts ?? this.linkedPrompts,
    scriptDormant: scriptDormant ?? this.scriptDormant,
    scriptTimerId: scriptTimerId ?? this.scriptTimerId,
    blockedScriptOrders: blockedScriptOrders,
    manual: manual,
    scriptButton: scriptButton,
    scriptChoice: scriptChoice,
    legacyValues: legacyValues,
    luaSources: luaSources ?? this.luaSources,
    javascript: javascript ?? this.javascript,
    scriptContinuation: scriptContinuation ?? this.scriptContinuation,
    scriptInitiallyOff: scriptInitiallyOff ?? this.scriptInitiallyOff,
    match: match ?? this.match,
    source: source ?? this.source,
    group: group ?? this.group,
    following: following ?? this.following,
    cooldownMs: cooldownMs ?? this.cooldownMs,
    intervalMs: intervalMs ?? this.intervalMs,
    maxTimes: maxTimes ?? this.maxTimes,
    enabled: enabled ?? this.enabled,
    legacy: _legacy,
    captures: captures,
  );

  Future<List<String?>?> matchLine(
    AutomationSource incoming,
    String line, {
    int step = 0,
    Map<String, String> variables = const {},
  }) async {
    if (manual || intervalMs != 0 || !acceptsSource(incoming)) return null;
    checkMessageLength(line);
    if (match == AutomationMatch.regex) {
      return matchRegex(line, step, variables, null);
    }
    return mayMatch(line, step: step) ? [line] : null;
  }

  Future<List<String?>?> matchRegex(
    String line,
    int step,
    Map<String, String> variables,
    MessageRegexWorker? worker,
  ) async {
    final source = step == 0 ? pattern : following[step - 1];
    try {
      return await matchMessageRegex(
        resolveScriptPattern(source, variables),
        line,
        worker: worker,
      );
    } on AutomationMissingValue {
      return null;
    }
  }

  Map<String, dynamic> _share() {
    final words = _stepWords.first.map(RegExp.escape).toList();
    final literal = words.length > 1
        ? '(?:${words.join('|')})'
        : words.firstOrNull ?? '';
    // 旧客户端读取第一条文字条件时必须保持高级规则关闭。
    final legacyMatch =
        !manual &&
        program == null &&
        following.isEmpty &&
        source != AutomationSource.structured;
    return {
      ..._legacy,
      'n': name,
      'on': legacyMatch && enabled,
      'cmd': script,
      'cd': (cooldownMs / 1000).ceil(),
      'm': intervalMs == 0 ? 1 : 0,
      'iv': max(1, intervalMs / 1000),
      'mt': maxTimes,
      'c': [
        {
          if (_legacy['c'] case [final Map<String, dynamic> condition])
            ...condition,
          'k': 1,
          'j': 0,
          'e': switch (match) {
            AutomationMatch.regex => pattern,
            AutomationMatch.exact => '^$literal\$',
            _ => literal,
          },
          'mu': false,
        },
      ],
      'ng': {
        if (_legacy['ng'] case final Map<String, dynamic> original)
          for (final e in original.entries)
            if (!const {
              'version',
              'scriptModule',
              'standalone',
              'scriptScope',
              'sourceRow',
              'scriptTitle',
              'linkedPrompts',
              'scriptDormant',
              'scriptTimerId',
              'blockedScriptOrders',
              'manual',
              'scriptButton',
              'scriptChoice',
              'legacyValues',
              'luaSources',
              'javascript',
              'scriptContinuation',
              'scriptInitiallyOff',
              'pattern',
              'match',
              'source',
              'group',
              'following',
              'enabled',
              'cooldownMs',
              'intervalMs',
              'maxTimes',
              'captures',
            }.contains(e.key))
              e.key: e.value,
        'version': 1,
        if (program != null) 'scriptModule': scriptModule,
        if (standalone) 'standalone': true,
        if (scriptScope.isNotEmpty) 'scriptScope': scriptScope,
        if (scriptScope.isNotEmpty &&
            RegExp(
              '^lsu-$scriptScope-'
              r'\d{1,4}(?:-c\d{1,2})?$',
            ).hasMatch(id))
          'sourceRow': id.substring('lsu-$scriptScope-'.length),
        if (scriptTitle.isNotEmpty) 'scriptTitle': scriptTitle,
        if (linkedPrompts.isNotEmpty) 'linkedPrompts': linkedPrompts,
        if (scriptDormant) 'scriptDormant': true,
        if (scriptTimerId != null) 'scriptTimerId': scriptTimerId,
        if (blockedScriptOrders.isNotEmpty)
          'blockedScriptOrders': blockedScriptOrders.toList(),
        if (manual) 'manual': true,
        if (scriptButton) 'scriptButton': true,
        if (scriptChoice) 'scriptChoice': true,
        if (legacyValues) 'legacyValues': true,
        if (luaSources.isNotEmpty) 'luaSources': luaSources,
        if (javascript != null) 'javascript': javascript!.toJson(),
        if (scriptContinuation case final binding?)
          'scriptContinuation': {
            'group': binding.group,
            'order': binding.order,
          },
        if (scriptInitiallyOff) 'scriptInitiallyOff': true,
        'pattern': pattern,
        'match': match.wire,
        'source': source.wire,
        if (group.isNotEmpty) 'group': group,
        if (following.isNotEmpty) 'following': following,
        if (!legacyMatch) 'enabled': enabled,
        'cooldownMs': cooldownMs,
        'intervalMs': intervalMs,
        'maxTimes': maxTimes,
        if (captures.isNotEmpty)
          'captures': captures.map((c) => c._raw).toList(),
      },
    };
  }
}

String encodeAutomationTriggers(List<AutomationTrigger> rules) =>
    const JsonEncoder.withIndent('  ')
        .convert(rules.map((r) => r._share()).toList());

List<AutomationTrigger> decodeAutomationTriggers(
  String raw, {
  bool allowEmpty = false,
  List<String>? localIds,
}) {
  final root = _decode(raw, automationTriggerLimit);
  final list = root is List
      ? root
      : (_obj(root)['format'] == 'mudclient-ng-triggers' &&
                _obj(root)['version'] == 1
            ? _obj(root)['rules']
            : null);
  _check(
    list is List &&
        (allowEmpty || list.isNotEmpty) &&
        list.length <= maxAutomationTriggers,
    '触发器格式不支持，单份最多 $maxAutomationTriggers 条',
  );
  final entries = list as List;
  if (localIds != null) {
    _check(
      localIds.length == entries.length &&
          localIds.toSet().length == localIds.length,
      '本机规则编号无效',
    );
  }
  return [
    for (final (i, entry) in entries.indexed)
      _readTrigger(entry, i + 1, localIds?[i]),
  ];
}

AutomationTrigger _readTrigger(Object? entry, int index, String? id) {
  try {
    final v = _obj(entry);
    final list = v['c'];
    _check(list is List && list.length <= 1, '只支持单条匹配条件');
    final c = (list as List).isEmpty ? <String, dynamic>{} : _obj(list.first);
    final ng = v['ng'] == null ? null : _obj(v['ng']);
    _check(
      ng != null
          ? ng['version'] == 1
          : const [0, 1].contains(v['m'] ?? 1) &&
                const [0, 1].contains(c['k'] ?? 0) &&
                (c['j'] ?? 0) == 0 &&
                c['mu'] != true,
      '未知触发模式或复杂条件',
    );
    final match = ng?['match'] ?? (c['k'] == 1 ? 'Regex' : 'Contains');
    final source = ng?['source'] ?? 'Text';
    final enabled = ng?['enabled'] ?? v['on'];
    _check(ng?['manual'] == null || ng?['manual'] is bool, '手动模式无效');
    _check(
      ng?['scriptChoice'] == null ||
          ng?['scriptChoice'] == false ||
          ng?['scriptChoice'] == true && ng?['scriptButton'] == true,
      '选项必须来自启动按钮',
    );
    _check(
      ng?['scriptInitiallyOff'] == null || ng?['scriptInitiallyOff'] is bool,
      '监听初态无效',
    );
    _check(
      ng?['scriptButton'] == null ||
          ng?['scriptButton'] is bool &&
              (ng?['scriptButton'] == false || ng?['manual'] == true),
      '启动按钮声明无效',
    );
    _check(
      ng?['scriptDormant'] == null || ng?['scriptDormant'] is bool,
      '计时器初态无效',
    );
    _check(
      ng?['legacyValues'] == null || ng?['legacyValues'] is bool,
      '原包取值兼容标志无效',
    );
    final following = ng?['following'] ?? const [];
    _check(
      ng?['luaSources'] == null ||
          ng?['luaSources'] is Map &&
              (ng?['luaSources'] as Map).entries.every(
                (entry) => entry.key is String && entry.value is String,
              ),
      '扩展源码须为模块文字表',
    );
    _check(v['on'] is bool && enabled is bool, '启用状态无效');
    _check(following is List && following.length <= 7, '有序匹配最多 8 行');
    final scope = _str(ng?['scriptScope'] ?? '', 16, '脚本包编号');
    final binding = ng?['scriptContinuation'];
    final row = ng?['sourceRow'];
    _check(
      row == null ||
          scope.isNotEmpty &&
              row is String &&
              RegExp(r'^\d{1,4}(?:-c\d{1,2})?$').hasMatch(row),
      '脚本来源序号无效',
    );
    return AutomationTrigger(
      id: id ?? (row == null ? null : 'lsu-$scope-$row'),
      name: _str(v['n'], 60, '名称'),
      pattern: _str(ng?['pattern'] ?? c['e'] ?? '', 256, '匹配内容'),
      script: _str(v['cmd'], 12000, '脚本'),
      scriptModule: _str(ng?['scriptModule'] ?? '', 40, '脚本模块'),
      standalone: ng?['standalone'] == true,
      scriptScope: scope,
      scriptTitle: _str(ng?['scriptTitle'] ?? '', 80, '脚本包名称'),
      linkedPrompts: ((ng?['linkedPrompts'] ?? const {}) as Map)
          .cast<String, String>(),
      scriptDormant: ng?['scriptDormant'] == true,
      scriptTimerId: ng?['scriptTimerId'] as String?,
      blockedScriptOrders: ((ng?['blockedScriptOrders'] ?? const []) as List)
          .cast<String>()
          .toSet(),
      manual: ng?['manual'] == true,
      scriptButton: ng?['scriptButton'] == true,
      scriptChoice: ng?['scriptChoice'] == true,
      legacyValues: ng?['legacyValues'] == true,
      luaSources: ((ng?['luaSources'] ?? const {}) as Map)
          .cast<String, String>(),
      javascript: ng?['javascript'] == null
          ? null
          : JavaScriptProgram.fromJson(ng!['javascript']),
      scriptContinuation: binding == null
          ? null
          : (
              group: _str(_obj(binding)['group'], 60, '回执组'),
              order: _str(_obj(binding)['order'], 12000, '续令', required: true),
            ),
      scriptInitiallyOff: ng?['scriptInitiallyOff'] == true,
      enabled: enabled as bool,
      match: AutomationMatch.values.firstWhere((mode) => mode.wire == match),
      source: AutomationSource.values.firstWhere((item) => item.wire == source),
      group: _str(ng?['group'] ?? '', 60, '分组'),
      following: [
        for (final expression in following as List)
          _str(expression, 256, '后续匹配行', required: true),
      ],
      cooldownMs: _int(
        ng?['cooldownMs'] ?? (v['cd'] ?? 3) * 1000,
        0,
        3600000,
        '冷却',
      ),
      intervalMs: _int(
        ng?['intervalMs'] ?? (v['m'] == 0 ? max(1, v['iv'] ?? 5) * 1000 : 0),
        0,
        ScriptProgram.maxTimerMs,
        '定时间隔',
      ),
      maxTimes: _int(ng?['maxTimes'] ?? v['mt'] ?? 0, 0, 100000, '次数'),
      legacy: v,
      captures: AutomationCapture.read(ng?['captures']),
    );
  } catch (error) {
    throw FormatException(
      '第 $index 条触发器：${error is FormatException ? error.message : '字段格式不正确'}',
    );
  }
}
