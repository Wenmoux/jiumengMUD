// [INPUT]: 流程发现结果、共享开关目标、步骤摘要和原规则编辑回调。
// [OUTPUT]: 启动、消息与计时卡片，关联检索、控制摘要及按需展开原文。
// [POS]: 编辑、试跑和任务详情共用的流程投影，不声明第二套执行关系。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _ScriptDiagram extends StatefulWidget {
  const _ScriptDiagram({required this.flow, this.edit, this.link});
  final AutomationFlow flow;
  final ValueChanged<AutomationTrigger>? edit;
  final VoidCallback? link;

  @override
  State<_ScriptDiagram> createState() => _ScriptDiagramState();
}

class _ScriptDiagramState extends State<_ScriptDiagram> {
  String _query = '';
  List<Object> _projectionKeys = const [];
  Map<String, Set<String>> _owners = const {};
  final _steps =
      <String, ({String source, List<String> text, List<_StepDraft> drafts})>{};
  final _expandedKinds = <_ScriptRuleKind>{};
  final _expandedDetails = <String>{};
  AutomationFlow get flow => widget.flow;

  @override
  void didUpdateWidget(_ScriptDiagram oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.flow.entry.id != flow.entry.id) {
      _query = '';
      _expandedKinds.clear();
      _expandedDetails.clear();
    }
  }

  void _refreshProjection() {
    final keys = <Object>[
      for (final rule in flow.rules)
        (
          rule.id,
          rule.name,
          rule.group,
          rule.scriptScope,
          rule.scriptModule,
          rule.intervalMs,
          rule.scriptTimerId,
          rule.manual,
          rule.script,
          rule.source,
          rule.match,
          rule.pattern,
          rule.following.join('\u0000'),
        ),
    ];
    if (listEquals(keys, _projectionKeys)) return;
    _projectionKeys = keys;
    final owners = <String, Set<String>>{};
    for (final source in flow.rules) {
      for (final step in source.program?.operations ?? const <ScriptStep>[]) {
        if (step.op == ScriptOp.toggle || step.adjustsTimer) {
          for (final target in source.targets(step, flow.rules)) {
            (owners[target.id] ??= {}).add(source.name);
          }
        }
      }
    }
    _owners = owners;
    final ids = flow.rules.map((rule) => rule.id).toSet();
    _steps.removeWhere((id, _) => !ids.contains(id));
    _expandedDetails.removeWhere((id) => !ids.contains(id));
  }

  String _origin(AutomationTrigger rule) {
    final owners = _owners[rule.id] ?? const <String>{};
    return owners.isEmpty ? '按原流程自动关联' : '由 ${owners.join('、')} 控制';
  }

  ({String source, List<String> text, List<_StepDraft> drafts}) _parsed(
    AutomationTrigger rule,
  ) {
    final existing = _steps[rule.id];
    if (existing != null && existing.source == rule.script) return existing;
    List<String> text;
    try {
      text = _editableSteps(rule.script);
    } on FormatException {
      text = [rule.script];
    }
    return _steps[rule.id] = (
      source: rule.script,
      text: text,
      drafts: [for (final step in text) _StepDraft.parse(step)],
    );
  }

  Widget _node(BuildContext context, AutomationTrigger rule) {
    final kind = _ScriptRuleKind.of(rule);
    final parsed = _parsed(rule);
    final details = _expandedDetails.contains(rule.id);
    final trigger = switch (kind) {
      _ScriptRuleKind.start => '点击启程时执行',
      _ScriptRuleKind.timer => '每 ${rule.intervalMs / 1000} 秒执行',
      _ScriptRuleKind.message =>
        '${_sourceLabel(rule.source)} · ${switch (rule.match) {
          AutomationMatch.contains => '包含',
          AutomationMatch.exact => '完全一致',
          AutomationMatch.regex => '正则匹配',
        }}',
    };
    return Container(
      key: ValueKey('script-node-${rule.id}'),
      margin: const EdgeInsets.symmetric(vertical: 5),
      decoration: Jianghu.panelDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Icon(kind.icon, color: Jianghu.gold(context)),
            title: Text(
              rule.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(trigger),
            onTap: widget.edit == null ? null : () => widget.edit!(rule),
            trailing: widget.edit == null
                ? null
                : IconButton(
                    tooltip: '编辑${kind.label}',
                    onPressed: () => widget.edit!(rule),
                    icon: const Icon(Icons.edit_outlined, size: 19),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                if (!rule.manual) ...[
                  Text(
                    _origin(rule),
                    style: TextStyle(color: Jianghu.muted(context)),
                  ),
                  if (rule.intervalMs == 0)
                    Text(
                      [rule.pattern, ...rule.following].join('\n'),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
                Text(
                  '${parsed.text.length} 个执行步骤',
                  style: TextStyle(color: Jianghu.gold(context)),
                ),
                for (final draft in parsed.drafts.take(3))
                  Text(
                    '• ${draft.summary}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          ExpansionTile(
            key: ValueKey(('script-details', rule.id)),
            title: const Text('完整步骤与原文'),
            dense: true,
            initiallyExpanded: details,
            onExpansionChanged: (expanded) => setState(() {
              if (expanded) {
                _expandedDetails.add(rule.id);
              } else {
                _expandedDetails.remove(rule.id);
              }
            }),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (details) ...[
                for (final (index, draft) in parsed.drafts.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '${index + 1} · ${draft.kind.label}\n${draft.summary}',
                    ),
                  ),
                const Divider(),
                SelectableText(rule.script),
              ],
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _refreshProjection();
    final receivers = flow.rules.where((rule) => rule != flow.entry).toList();
    final visible = receivers
        .where(
          (rule) => '${rule.name} ${rule.group} ${rule.pattern} ${rule.script}'
              .toLowerCase()
              .contains(_query),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _node(context, flow.entry),
        if (receivers.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Icon(
                  Icons.account_tree_outlined,
                  color: Jianghu.gold(context),
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text('按消息与计时继续 · ${receivers.length} 条关联规则')),
                if (widget.link != null)
                  TextButton.icon(
                    onPressed: widget.link,
                    icon: const Icon(Icons.link, size: 17),
                    label: const Text('关联规则'),
                  ),
              ],
            ),
          ),
          Text(
            '各规则按自身条件触发，卡片顺序不代表发令顺序。',
            style: TextStyle(color: Jianghu.muted(context)),
          ),
          if (receivers.length > 6)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: '搜索关联规则或指令',
                  isDense: true,
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
              ),
            ),
          if (visible.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('没有匹配的关联规则'),
            ),
          if (receivers.length <= 6 || _query.isNotEmpty)
            for (final rule in visible) _node(context, rule)
          else
            for (final kind in [_ScriptRuleKind.message, _ScriptRuleKind.timer])
              if (receivers.any((rule) => _ScriptRuleKind.of(rule) == kind))
                ExpansionTile(
                  key: ValueKey((flow.entry.id, kind)),
                  tilePadding: EdgeInsets.zero,
                  initiallyExpanded: _expandedKinds.contains(kind),
                  onExpansionChanged: (expanded) => setState(() {
                    if (expanded) {
                      _expandedKinds.add(kind);
                    } else {
                      _expandedKinds.remove(kind);
                    }
                  }),
                  leading: Icon(kind.icon, color: Jianghu.gold(context)),
                  title: Text(
                    '${kind.label} · ${receivers.where((rule) => _ScriptRuleKind.of(rule) == kind).length} 条',
                  ),
                  children: [
                    if (_expandedKinds.contains(kind))
                      for (final rule in receivers.where(
                        (rule) => _ScriptRuleKind.of(rule) == kind,
                      ))
                        _node(context, rule),
                  ],
                ),
        ] else if (widget.link != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: widget.link,
              icon: const Icon(Icons.link),
              label: const Text('关联消息或计时规则'),
            ),
          ),
        if (flow.continuation case final order?)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Icon(Icons.loop, size: 20, color: Jianghu.gold(context)),
                const SizedBox(width: 8),
                Expanded(child: Text('回执再次执行 $order 时进入下一轮')),
              ],
            ),
          ),
      ],
    );
  }
}
