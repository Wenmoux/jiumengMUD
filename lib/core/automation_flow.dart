// [INPUT]: 已编译的按钮、路线赋值、回执末令、开关目标、输入声明与同包依赖。
// [OUTPUT]: 入口、监听、计时依赖与启动实际开启规则的参数。
// [POS]: 导入预检和已保存任务共用的流程发现层，按程序行为归集。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'automation_models.dart';

typedef ScriptContinuation = ({String group, String order});

class AutomationFlow {
  AutomationFlow._(
    this.entry,
    this.rules,
    this.deferred,
    this._continuation,
    this.prompts,
    this._settings,
  );

  final AutomationTrigger entry;
  final List<AutomationTrigger> rules;
  final Set<String> deferred;
  final ScriptContinuation? _continuation;
  String? get continuation => _continuation?.order;

  AutomationTrigger addLinks(Iterable<String> commands) => entry.edited(
    script: [...commands, entry.script].join('\n'),
    scriptContinuation: _continuation,
  );

  String get label {
    final group = _continuation?.group.split(' · ').last;
    return group == null || group.isEmpty || entry.name.contains(group)
        ? entry.name
        : '${entry.name} · $group';
  }

  final Map<String, String> prompts;
  final Map<String, ScriptPick> _settings;
  late final Map<String, ScriptPick> picks = Map.unmodifiable({
    ..._settings,
    for (final rule in rules) ...rule.scriptPicks,
  });
  late final AutomationTrigger boundEntry = prompts.isEmpty
      ? entry
      : entry.edited(
          linkedPrompts: prompts,
          script: [
            for (final e in _settings.entries) '${e.key} = ${e.value.source}',
            entry.script,
          ].join(';\n'),
        );
  List<AutomationTrigger> get boundRules => [
    for (final r in rules) r == entry ? boundEntry : r,
  ];
  late final _external = AutomationTrigger.scriptInputs(rules);
  late final _live = ScriptProgram.liveVariables([
    for (final rule in rules)
      if (rule.program case final program?) program,
  ]);
  late final Set<String> requiredInputs = Set.unmodifiable({
    ...prompts.keys,
    ...entry.program!.startupPathInputs.intersection(_live),
    for (final rule in rules.where(
      (rule) =>
          rule == entry ||
          rule.intervalMs > 0 &&
              (!deferred.contains(rule.id) ||
                  entry.program!.operations
                      .where(_activates)
                      .any(
                        (action) => entry.targets(action, rules).contains(rule),
                      )),
    ))
      ...rule.program!.startupOrderInputs
          .intersection(_external)
          .intersection(_live),
  });
  late final Set<String> inputs = Set.unmodifiable({
    ...requiredInputs,
    ...entry.program!.startupInputs,
  });
  static bool isStartLabel(String label) => RegExp(
    r'^(?:开始|启动|启程|start|begin)',
    caseSensitive: false,
  ).hasMatch(label.replaceAll(RegExp(r'\s+'), ''));

  static int _entryRank(AutomationTrigger rule) {
    if (!rule.scriptButton) return 0;
    final title = rule.name.split(' · ').first;
    return rule.scriptChoice && RegExp(r'[\u3400-\u9fff]').hasMatch(title)
        ? 2
        : 1;
  }

  static List<AutomationFlow> discover(List<AutomationTrigger> library) {
    final flows = <AutomationFlow>[];
    final settings = <(String, String), Set<String>>{};
    final options = <(String, String), Map<String, ScriptPick>>{};
    for (final rule in library) {
      if (!rule.manual ||
          rule.program == null ||
          !rule.program!.operations.every(
            (s) => s.op == ScriptOp.input || s.op == ScriptOp.note,
          )) {
        continue;
      }
      for (final prompt in rule.scriptPrompts.entries) {
        (settings[(rule.scriptScope, prompt.key)] ??= <String>{}).add(
          prompt.value,
        );
      }
      for (final e in rule.scriptPicks.entries) {
        (options[(rule.scriptScope, e.key)] ??= {})[e.value.source] = e.value;
      }
    }
    final seen = <(String, String, String, ScriptContinuation?), int>{};
    for (final start in library) {
      final program = start.program;
      if (!start.manual || program == null) continue;
      final opens = program.operations.any(
        (step) =>
            _activates(step) ||
            step.adjustsTimer ||
            step.op == ScriptOp.countdown && step.yes.isNotEmpty,
      );
      final javascript = start.javascript != null;
      final prompts =
          start.scriptPrompts.isNotEmpty ||
          start.scriptButton &&
              program.referenced.any(
                (key) => options.containsKey((start.scriptScope, key)),
              );
      final replies = opens && start.scriptContinuation == null
          ? const <AutomationTrigger>[]
          : _continuations(start, library);
      if (start.scriptContinuation != null && replies.isEmpty) continue;
      final lua = program.operations.any(
        (step) =>
            step.op == ScriptOp.luaCall ||
            ScriptExpression.luaModules(
              step.value,
              start.scriptModule,
            ).isNotEmpty,
      );
      if (!opens &&
          !prompts &&
          replies.isEmpty &&
          !start.scriptChoice &&
          !lua &&
          !javascript) {
        continue;
      }
      final identity = (
        start.scriptScope,
        program.module,
        start.script,
        start.scriptContinuation,
      );
      final previous = seen[identity];
      if (previous != null &&
          _entryRank(start) <= _entryRank(flows[previous].entry)) {
        continue;
      }
      final rules = AutomationTrigger.taskRules(library, [start, ...replies]);
      if (AutomationTrigger.missingDependencies(rules).isNotEmpty) continue;
      if (!opens && start.orderPreview.isEmpty && !lua && !javascript) continue;
      // 后续分支所开启的组先休眠，不能因被识别为依赖而提前响应。
      final deferred = <String>{};
      for (final rule in rules) {
        if (rule.scriptInitiallyOff || rule.scriptDormant) {
          deferred.add(rule.id);
        }
        for (final action in rule.program!.operations.where(_activates)) {
          for (final target in rule.targets(action, rules)) {
            deferred.add(target.id);
          }
        }
      }
      final associated = <String, String>{
        for (final rule in rules) ...rule.scriptPrompts,
      };
      final choices = <String, ScriptPick>{};
      if (settings.isNotEmpty) {
        for (final rule in rules) {
          for (final key in rule.program!.referenced) {
            if (associated.containsKey(key)) continue;
            final prompt = settings[(rule.scriptScope, key)]?.singleOrNull;
            if (prompt == null) continue;
            final pick = options[(rule.scriptScope, key)]?.values.singleOrNull;
            if (pick != null) choices[key] = pick;
            associated[key] = prompt;
          }
        }
      }
      final flow = AutomationFlow._(
        start,
        List.unmodifiable(rules),
        Set.unmodifiable(deferred),
        replies.isEmpty
            ? null
            : (group: replies.first.group, order: start.orderPreview.last),
        Map.unmodifiable(associated),
        Map.unmodifiable(choices),
      );
      if (choices.isNotEmpty) {
        try {
          flow.boundEntry;
        } on FormatException {
          // 合并设置后仍须满足单个启动脚本的编译上限。
          continue;
        }
      }
      if (previous == null) {
        seen[identity] = flows.length;
        flows.add(flow);
      } else {
        flows[previous] = flow;
      }
    }
    // 同一入口的裸别名跳过了选择与初始赋值。仅当完整按钮包含相同操作时合并。
    final wrappers = flows
        .where((f) => f.entry.scriptButton && f.entry.scriptPicks.isNotEmpty)
        .toList();
    bool wrapped(AutomationFlow candidate) {
      if (candidate.entry.scriptButton || wrappers.isEmpty) return false;
      final body = RegExp.escape(candidate.entry.script.replaceAll(';\n', ';'));
      final block = RegExp('(?:^|[;{])$body(?=[;}]|\$)');
      return wrappers.any(
        (full) =>
            full.entry.scriptScope == candidate.entry.scriptScope &&
            full.entry.scriptModule == candidate.entry.scriptModule &&
            full.picks.keys.any(candidate.requiredInputs.contains) &&
            block.hasMatch(full.entry.script),
      );
    }

    return List.unmodifiable(flows.where((f) => !wrapped(f)));
  }

  // 没有显式开关时，只关联同模块中以同一任务命令收尾的回执。
  // 通用查询、移动、不同组重名以及普通快捷动作均不足以确定任务归属。
  static List<AutomationTrigger> _continuations(
    AutomationTrigger start,
    List<AutomationTrigger> all,
  ) {
    if (!start.scriptButton) return const [];
    final binding = start.scriptContinuation;
    // 路线和唯一回执共同确定起点。单条快捷动作仍须显式声明启动。
    if (binding == null && !isStartLabel(start.name)) {
      final path = start.orderPreview;
      final routes = <String>{};
      for (final step in start.program!.steps) {
        if (step.op == ScriptOp.variableOrder) {
          if (!routes.contains(step.name)) return const [];
        } else if (step.route != null) {
          routes.add(step.name);
        } else if (step.yes.isNotEmpty ||
            step.no.isNotEmpty ||
            step.op == ScriptOp.clear) {
          routes.clear();
        } else if (step.name.isNotEmpty) {
          routes.remove(step.name);
        }
      }
      if (path.length < 2 ||
          !path
              .take(path.length - 1)
              .every(
                (s) =>
                    s.startsWith('fly ') ||
                    scriptOpposites.containsKey(s) ||
                    s.startsWith('@') && routes.contains(s.substring(1)),
              ))
        return const [];
    }
    final last = start.program!.steps.last;
    if (last.op != ScriptOp.send || !ScriptProgram.validOrder(last.value)) {
      return const [];
    }
    final verb = last.value.split(' ').first.toLowerCase();
    if (binding != null && binding.order != last.value) return const [];
    if (binding == null &&
        !isStartLabel(start.name) &&
        all.any(
          (candidate) =>
              candidate.scriptButton &&
              candidate.scriptScope == start.scriptScope &&
              candidate.scriptModule == start.scriptModule &&
              isStartLabel(candidate.name) &&
              candidate.orderPreview.lastOrNull == last.value,
        ))
      return const [];
    if (verb.length < 3 ||
        ansiDirectionLabels.containsKey(verb) ||
        const {
          'look',
          'score',
          'skills',
          'inventory',
          'who',
          'set',
          'unset',
          'fly',
          'fei',
          'say',
          'chat',
          'get',
          'drop',
          'give',
          'buy',
          'sell',
          'wear',
          'remove',
          'wield',
          'unwield',
          'drink',
          'eat',
          'use',
          'kill',
          'hit',
          'fight',
        }.contains(verb)) {
      return const [];
    }
    bool repeats(List<ScriptStep> steps) {
      if (steps.isEmpty) return false;
      final end = steps.last;
      if (end.op == ScriptOp.branch) return repeats(end.yes) || repeats(end.no);
      return end.op == ScriptOp.send && end.value == last.value;
    }

    final route = start.orderPreview.toSet();
    bool compatible(AutomationTrigger r) => r.orderPreview.every(
      (order) =>
          route.contains(order) ||
          const {'eat', 'drink'}.contains(order.split(' ').first),
    );
    final matches = all
        .where(
          (r) =>
              !r.manual &&
              !r.scriptInitiallyOff &&
              r.intervalMs == 0 &&
              r.scriptScope == start.scriptScope &&
              r.program?.module == start.program!.module &&
              (binding == null || r.group == binding.group) &&
              repeats(r.program!.steps) &&
              compatible(r),
        )
        .toList();
    if (matches.isEmpty || matches.any((r) => r.group != matches.first.group)) {
      return const [];
    }
    return matches;
  }

  static bool _activates(ScriptStep step) =>
      step.op == ScriptOp.toggle && step.value.contains('+');
}
