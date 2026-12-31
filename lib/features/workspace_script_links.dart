// [INPUT]: 启动入口、同包规则和运行时识别的回执及开关目标。
// [OUTPUT]: 显示原有回执，点选消息及计时规则并保留循环计次。
// [POS]: 脚本流程编辑器的关联选择页。按运行时作用域核验每个开关。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _ScriptLinks extends StatefulWidget {
  const _ScriptLinks({required this.entry, required this.rules});
  final AutomationTrigger entry;
  final List<AutomationTrigger> rules;

  @override
  State<_ScriptLinks> createState() => _ScriptLinksState();
}

class _ScriptLinksState extends State<_ScriptLinks> {
  late final _entry = widget.entry;
  late final _targets = widget.rules.where((rule) => !rule.manual).toList();
  late final _flow = AutomationFlow.discover(widget.rules)
      .where((flow) => flow.entry == _entry)
      .firstOrNull;
  late final _linked =
      _flow?.rules ?? AutomationTrigger.taskRules(widget.rules, [_entry]);
  late final _controlled = {
    for (final rule in _linked)
      for (final step in rule.program!.operations)
        if (step.op == ScriptOp.toggle || step.adjustsTimer)
          ...rule.targets(step, _targets),
  };
  final _selected = <AutomationTrigger, String>{};
  String _error = '';

  String? _command(AutomationTrigger rule) {
    final timer = rule.intervalMs > 0;
    final id = timer ? rule.scriptTimerId ?? rule.name : rule.name;
    if (id.isEmpty || id.contains('::') || id == '*') return null;
    final target = rule.program?.module == _entry.program!.module
        ? id
        : '${rule.scriptModule}::$id';
    final command = timer ? '#ti+ "$target"' : '#t+id $target';
    try {
      final program = ScriptProgram.compile(_entry.scriptModule, command);
      final step = program.steps.singleOrNull;
      if (step == null ||
          step.op != ScriptOp.toggle ||
          _entry.targets(step, _targets).singleOrNull != rule) {
        return null;
      }
      return command;
    } on FormatException {
      return null;
    }
  }

  void _apply() {
    try {
      final next =
          _flow?.addLinks(_selected.values) ??
          _entry.edited(
            script: [..._selected.values, _entry.script].join('\n'),
          );
      final updated = [for (final r in widget.rules) r == _entry ? next : r];
      final after = AutomationFlow.discover(updated)
          .where((flow) => flow.entry == next)
          .firstOrNull;
      if (after == null || !after.rules.toSet().containsAll(_selected.keys)) {
        throw const FormatException('无法启动这些规则，请先预检并补齐依赖。');
      }
      if (_linked.any((r) => !r.manual && !after.rules.contains(r))) {
        throw const FormatException('原有关联失效，请检查入口的执行步骤。');
      }
      Navigator.pop(context, next);
    } catch (error) {
      setState(() => _error = _automationError(error));
    }
  }

  Widget _tile(AutomationTrigger rule) {
    final controlled = _controlled.contains(rule);
    final command = controlled ? null : _command(rule);
    final kind = _ScriptRuleKind.of(rule);
    return CheckboxListTile(
      title: Text(rule.name),
      subtitle: Text(
        [
          kind.label,
          rule.scriptModule,
          if (controlled)
            '脚本已控制，请在执行步骤中修改'
          else if (_linked.contains(rule))
            '已自动关联 · ${rule.pattern}'
          else if (command == null)
            '名称或编号重复、为空或无效'
          else if (rule.intervalMs > 0)
            '每 ${rule.intervalMs} 毫秒'
          else
            rule.pattern,
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      value: _linked.contains(rule) || _selected.containsKey(rule),
      onChanged: command == null || _linked.contains(rule)
          ? null
          : (value) => setState(() {
              _error = '';
              if (value == true) {
                _selected[rule] = command;
              } else {
                _selected.remove(rule);
              }
            }),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: _Hint('「${_entry.name}」启动时，先开启勾选的规则，再执行原有步骤。'),
      ),
      Expanded(
        child: _targets.isEmpty
            ? const Center(child: Text('请先在脚本流程中新增消息触发或定时执行'))
            : ListView.builder(
                itemCount: _targets.length,
                itemBuilder: (_, i) => _tile(_targets[i]),
              ),
      ),
      if (_error.isNotEmpty) _scriptEditorError(_error),
      Padding(
        padding: const EdgeInsets.all(8),
        child: FilledButton(
          onPressed: _selected.isEmpty ? null : _apply,
          child: Text('添加关联（${_selected.length}）'),
        ),
      ),
    ],
  );
}
