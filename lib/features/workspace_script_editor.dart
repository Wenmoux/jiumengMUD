// [INPUT]: 原包脚本规则、流程投影、触发器草稿、自动化模型和整包保存回调。
// [OUTPUT]: 流程概览、规则与Lua/JS源码编辑、关联、试跑和整包提交。
// [POS]: 脚本任务编辑页。规则草稿引用原编号，步骤编辑委托 workspace_script_step_editor。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

enum _ScriptRuleKind {
  start('启动入口', Icons.play_circle_outline),
  message('消息触发', Icons.chat_bubble_outline),
  timer('定时执行', Icons.timer_outlined);

  const _ScriptRuleKind(this.label, this.icon);
  final String label;
  final IconData icon;

  static _ScriptRuleKind of(AutomationTrigger rule) => rule.manual
      ? start
      : rule.intervalMs > 0
      ? timer
      : message;
}

class _ScriptFlowEditor extends StatefulWidget {
  const _ScriptFlowEditor({required this.rules, required this.save});
  final List<AutomationTrigger> rules;
  final Future<void> Function(List<AutomationTrigger>) save;

  @override
  State<_ScriptFlowEditor> createState() => _ScriptFlowEditorState();
}

class _ScriptFlowEditorState extends State<_ScriptFlowEditor> {
  late final _rules = [...widget.rules];
  final _search = TextEditingController();
  final _scroll = ScrollController();
  _ScriptRuleKind? _category;
  bool _overview = true;
  String? _entryId;
  bool _busy = false, _dirty = false;
  String _error = '';

  void _applySourceEdit(VoidCallback update) => setState(update);

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _filter(_ScriptRuleKind? category, {bool clear = false}) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (clear) _search.clear();
    setState(() => _category = category);
  }

  List<AutomationTrigger> get _visible {
    final query = _search.text.trim().toLowerCase();
    return [
      for (final kind in _ScriptRuleKind.values)
        if (_category == null || _category == kind)
          for (final r in _rules)
            if (_ScriptRuleKind.of(r) == kind &&
                (query.isEmpty ||
                    '${r.name}\n${r.group}\n${r.pattern}\n${r.script}'
                        .toLowerCase()
                        .contains(query)))
              r,
    ];
  }

  AutomationTrigger _newRule(_ScriptRuleKind kind) {
    final base = _rules.firstOrNull ?? widget.rules.first;
    final manual = kind == _ScriptRuleKind.start;
    return AutomationTrigger(
      name: kind.label,
      group: base.group,
      scriptScope: base.scriptScope,
      scriptTitle: base.scriptTitle,
      scriptModule: base.scriptModule.isEmpty ? 'main' : base.scriptModule,
      blockedScriptOrders: {
        for (final rule in _rules) ...rule.blockedScriptOrders,
      },
      manual: manual,
      scriptButton: manual,
      scriptChoice: manual,
      pattern: kind == _ScriptRuleKind.message ? '收到任务' : '',
      intervalMs: kind == _ScriptRuleKind.timer ? 5000 : 0,
      cooldownMs: 0,
      script: 'look',
      enabled: false,
    );
  }

  Future<void> _edit({
    AutomationTrigger? existing,
    _ScriptRuleKind? create,
    bool copy = false,
  }) async {
    final adding = existing == null || copy;
    final kind = create ?? _ScriptRuleKind.of(existing!);
    try {
      if (adding && _rules.length >= maxAutomationTriggers) {
        throw const FormatException('规则数量已达上限');
      }
      final base = existing ?? _newRule(kind);
      final draft = copy
          ? base.edited(
              id: newAutomationId(),
              name:
                  '${base.name.substring(0, math.min(55, base.name.length))} · 副本',
              scriptTimerId: kind == _ScriptRuleKind.timer
                  ? newAutomationId()
                  : null,
              enabled: false,
            )
          : base;
      final result = await _automationSheet<AutomationTrigger>(
        context,
        '${adding ? '新增' : '编辑'}${kind.label}',
        (_) => _ScriptRuleEditor(rule: draft, fresh: existing == null),
      );
      if (!mounted || result == null) return;
      setState(() {
        if (adding) {
          _rules.insert(
            existing == null ? 0 : _rules.indexOf(existing) + 1,
            result,
          );
        } else {
          _rules[_rules.indexOf(existing)] = result;
        }
        _dirty = true;
        _error = '';
      });
      if (adding || !_visible.contains(result)) _filter(kind, clear: true);
      if (result.manual) _entryId = result.id;
    } catch (error) {
      if (mounted) setState(() => _error = _automationError(error));
    }
  }

  Future<void> _remove(AutomationTrigger rule) async {
    final confirmed = await _confirmAutomationDelete(
      context,
      '删除「${rule.name}」？',
    );
    if (!mounted || !confirmed) return;
    setState(() {
      _rules.remove(rule);
      _dirty = true;
      _error = '';
    });
  }

  Future<void> _link(AutomationTrigger entry) async {
    final updated = await _automationSheet<AutomationTrigger>(
      context,
      '关联规则',
      (_) => _ScriptLinks(entry: entry, rules: _rules),
    );
    if (!mounted || updated == null) return;
    setState(() {
      _rules[_rules.indexOf(entry)] = updated;
      _dirty = true;
      _error = '';
    });
    _filter(_ScriptRuleKind.start, clear: true);
  }

  Future<void> _inspect() async {
    try {
      final flows = AutomationFlow.discover(_rules);
      if (flows.isEmpty) {
        final missing = AutomationTrigger.missingDependencies(_rules);
        throw FormatException(
          missing.isEmpty
              ? '请新增启动入口，再用关联按钮选择消息或定时规则。'
              : '找不到关联规则：${missing.values.take(3).join('、')}',
        );
      }
      final selected = await _automationSheet<AutomationTrigger>(
        context,
        '流程试跑',
        (_) => _ScriptTrial(flows: flows),
      );
      if (mounted && selected != null) await _edit(existing: selected);
    } catch (error) {
      if (mounted) setState(() => _error = _automationError(error));
    }
  }

  Future<void> _check({required bool save}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      if (_rules.isEmpty) throw const FormatException('请至少保留一条规则');
      final expected = widget.rules.firstOrNull?.taskKey;
      if (expected != null && _rules.any((r) => r.taskKey != expected)) {
        throw const FormatException('规则分组与原任务不一致，请核对分组');
      }
      final restored = decodeAutomationTriggers(
        encodeAutomationTriggers(_rules),
        localIds: _rules.map((r) => r.id).toList(),
      );
      final missing = AutomationTrigger.missingDependencies(restored);
      if (missing.isNotEmpty) {
        throw FormatException('找不到关联规则：${missing.values.take(3).join('、')}');
      }
      final starts = AutomationFlow.discover(restored);
      final inputs = starts.isEmpty
          ? AutomationTrigger.scriptInputs(restored)
          : {for (final flow in starts) ...flow.inputs};
      if (!save) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('预检通过'),
            scrollable: true,
            content: Text(
              [
                for (final kind in _ScriptRuleKind.values)
                  '${kind.label}：${restored.where((r) => _ScriptRuleKind.of(r) == kind).length} 条',
                if (inputs.isNotEmpty) '启动参数：${inputs.join('、')}',
                if (starts.isEmpty) '没有联动入口，可在高级选项中单独执行或监听。',
                for (final flow in starts)
                  '${flow.label} · ${flow.rules.length - 1} 个关联步骤 · ${flow.requiredInputs.length} 个必填项',
              ].join('\n'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('返回编辑'),
              ),
            ],
          ),
        );
      } else {
        await widget.save(List.unmodifiable(_rules));
        if (mounted) Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) setState(() => _error = _automationError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _ruleTile(AutomationTrigger rule) {
    final kind = _ScriptRuleKind.of(rule);
    final description = [
      if (rule.group.isNotEmpty) rule.group,
      if (!rule.manual) _triggerMode(rule),
      if (rule.scriptInitiallyOff) '等待开启',
      if (kind == _ScriptRuleKind.message) rule.pattern,
      if (rule.manual) rule.script.split(RegExp('[;\n]')).first,
    ].join(' · ');
    return ListTile(
      key: ValueKey('script-rule-${rule.id}'),
      leading: Tooltip(
        message: kind.label,
        child: Icon(kind.icon, color: Jianghu.gold(context)),
      ),
      title: Text(rule.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(description, maxLines: 2, overflow: TextOverflow.ellipsis),
      enabled: !_busy,
      onTap: () => _edit(existing: rule),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (rule.manual && rule.program != null)
            IconButton(
              tooltip: '关联规则',
              onPressed: _busy ? null : () => _link(rule),
              icon: const Icon(Icons.link),
            ),
          PopupMenuButton<String>(
            enabled: !_busy,
            tooltip: '规则操作',
            onSelected: (value) => value == 'copy'
                ? _edit(existing: rule, copy: true)
                : _remove(rule),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'copy', child: Text('复制规则')),
              PopupMenuItem(value: 'remove', child: Text('删除规则')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _flowOverview() {
    final flows = AutomationFlow.discover(_rules);
    if (flows.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('先新增启动入口，再关联消息或计时规则。已有规则可在「规则列表」中编辑。'),
        ),
      );
    }
    final selected =
        flows.where((flow) => flow.entry.id == _entryId).firstOrNull ??
        flows.first;
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.all(14),
      children: [
        if (flows.length > 1)
          DropdownButtonFormField<String>(
            initialValue: selected.entry.id,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '启动入口', isDense: true),
            items: [
              for (final flow in flows)
                DropdownMenuItem(
                  value: flow.entry.id,
                  child: Text(flow.label, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() => _entryId = value),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            '${selected.requiredInputs.length} 个必填参数 · ${selected.rules.length - 1} 条关联规则 · 点击卡片编辑',
          ),
        ),
        _ScriptDiagram(
          flow: selected,
          edit: _busy ? null : (rule) => _edit(existing: rule),
          link: _busy ? null : () => _link(selected.entry),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = _visible;
    return PopScope<void>(
      canPop: !_busy && !_dirty,
      onPopInvokedWithResult: (popped, _) async {
        if (popped || _busy || !_dirty) return;
        final leave = await _confirmAutomationAction(
          context,
          '放弃未保存的修改？',
          '放弃修改',
        );
        if (context.mounted && leave) Navigator.pop(context);
      },
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.account_tree_outlined),
                  label: Text('流程概览'),
                ),
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.list_alt),
                  label: Text('规则列表'),
                ),
              ],
              selected: {_overview},
              onSelectionChanged: (value) =>
                  setState(() => _overview = value.single),
            ),
          ),
          if (!_overview) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: TextField(
                controller: _search,
                onChanged: (_) => _filter(_category),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: '搜索名称、分组、匹配或指令',
                  isDense: true,
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          tooltip: '清空搜索',
                          onPressed: () => _filter(_category, clear: true),
                        ),
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                spacing: 6,
                children: [
                  for (final kind in <_ScriptRuleKind?>[
                    null,
                    ..._ScriptRuleKind.values,
                  ])
                    ChoiceChip(
                      label: Text(
                        '${kind?.label ?? '全部'} ${kind == null ? _rules.length : _rules.where((r) => _ScriptRuleKind.of(r) == kind).length}',
                      ),
                      selected: _category == kind,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => _filter(kind),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
          ],
          Expanded(
            child: _overview
                ? _flowOverview()
                : entries.isEmpty
                ? const Center(child: Text('暂无匹配规则'))
                : ListView.separated(
                    controller: _scroll,
                    itemCount: entries.length,
                    itemBuilder: (_, index) => _ruleTile(entries[index]),
                    separatorBuilder: (_, _) => const Divider(height: 1),
                  ),
          ),
          if (_error.isNotEmpty) _scriptEditorError(_error),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                PopupMenuButton<_ScriptRuleKind>(
                  enabled: !_busy && widget.rules.isNotEmpty,
                  tooltip: '新增规则',
                  onSelected: (kind) => _edit(create: kind),
                  itemBuilder: (_) => [
                    for (final kind in _ScriptRuleKind.values)
                      PopupMenuItem(value: kind, child: Text(kind.label)),
                  ],
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [Icon(Icons.add, size: 17), Text('新增规则')],
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _busy ? null : _inspect,
                  child: const Text('试跑'),
                ),
                TextButton.icon(
                  onPressed: _busy ? null : _editSources,
                  icon: const Icon(Icons.code, size: 17),
                  label: const Text('扩展源码'),
                ),
                OutlinedButton(
                  onPressed: _busy ? null : () => _check(save: false),
                  child: const Text('预检'),
                ),
                FilledButton(
                  onPressed: _busy ? null : () => _check(save: true),
                  child: const Text('保存方案'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Widget _scriptEditorError(String text) => Builder(
  builder: (context) => ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: 72),
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Text(
        text,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  ),
);

class _ScriptRuleEditor extends StatefulWidget {
  const _ScriptRuleEditor({required this.rule, required this.fresh});
  final AutomationTrigger rule;
  final bool fresh;

  @override
  State<_ScriptRuleEditor> createState() => _ScriptRuleEditorState();
}

class _ScriptRuleEditorState extends State<_ScriptRuleEditor> {
  late final _rule = widget.rule;
  late final _kind = _ScriptRuleKind.of(_rule);
  late final _name = TextEditingController(
    text: widget.fresh ? '' : _rule.name,
  );
  late final _group = TextEditingController(text: _rule.group);
  late final _pattern = TextEditingController(
    text: widget.fresh ? '' : _rule.pattern,
  );
  late final _following = TextEditingController(
    text: _rule.following.join('\n'),
  );
  late final _cooldown = TextEditingController(text: '${_rule.cooldownMs}');
  late final _limit = TextEditingController(text: '${_rule.maxTimes}');
  late final _interval = TextEditingController(text: '${_rule.intervalMs}');
  late final _timer = TextEditingController(text: _rule.scriptTimerId);
  late final _script = TextEditingController(
    text: widget.fresh ? '' : _rule.script,
  );
  late JavaScriptProgram? _javascript = _rule.javascript;
  late var _source = _rule.source;
  late var _match = _rule.match;
  late bool _off = _rule.scriptDormant || _rule.scriptInitiallyOff;
  bool _dirty = false;
  String _error = '';

  @override
  void dispose() {
    for (final field in [
      _name,
      _group,
      _pattern,
      _following,
      _cooldown,
      _limit,
      _interval,
      _timer,
      _script,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (!_dirty || _error.isNotEmpty) {
      setState(() {
        _dirty = true;
        _error = '';
      });
    }
  }

  void _apply() {
    try {
      int number(TextEditingController c, String label) =>
          int.tryParse(c.text.trim()) ??
          (throw FormatException('请为「$label」填写整数'));
      final timer = _kind == _ScriptRuleKind.timer;
      final interval = number(_interval, '间隔');
      if (timer && interval < ScriptProgram.minTimerMs) {
        throw const FormatException('定时间隔至少 100 毫秒');
      }
      if (_name.text.trim().isEmpty) throw const FormatException('请填写规则名称');
      if (_script.text.trim().isEmpty) throw const FormatException('请添加执行步骤');
      final next = _rule.edited(
        name: _name.text == _rule.name ? _rule.name : _name.text.trim(),
        group: _group.text,
        pattern: _pattern.text,
        following: _following.text == _rule.following.join('\n')
            ? null
            : _following.text
                  .split('\n')
                  .where((line) => line.trim().isNotEmpty)
                  .toList(),
        source: _source,
        match: _match,
        cooldownMs: number(_cooldown, '冷却'),
        maxTimes: number(_limit, '次数上限'),
        intervalMs: interval,
        scriptDormant: timer ? _off : null,
        scriptInitiallyOff: _kind == _ScriptRuleKind.message ? _off : null,
        scriptTimerId: timer && _timer.text != (_rule.scriptTimerId ?? '')
            ? _timer.text.trim()
            : null,
        script: _script.text,
        javascript: _javascript,
      );
      Navigator.pop(context, next);
    } catch (error) {
      setState(() => _error = _automationError(error));
    }
  }

  Future<void> _editJavaScript() async {
    final program = _javascript;
    if (program == null) return;
    final edited = await _automationSheet<JavaScriptProgram>(
      context,
      '脚本源码',
      (_) => _JavaScriptSourceEditor(program: program),
    );
    if (!mounted || edited == null) return;
    setState(() => _javascript = edited);
    _changed();
  }

  Widget _javascriptSteps() => ListView(
    padding: const EdgeInsets.all(14),
    children: [
      const _Hint('完整脚本负责注册别名、监听和计时。源码与定义原样保存。'),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.code, color: Jianghu.gold(context)),
        title: const Text('脚本源码'),
        subtitle: Text(
          '${_javascript!.source.length} 字符 · ${_javascript!.definitions.length} 个定义区域',
        ),
        trailing: const Icon(Icons.edit_outlined),
        onTap: _editJavaScript,
      ),
    ],
  );

  Widget _field(
    TextEditingController value,
    String label, {
    bool numeric = false,
    int lines = 1,
    String? hint,
    bool locked = false,
  }) => TextField(
    controller: value,
    onChanged: (_) => _changed(),
    readOnly: locked,
    minLines: 1,
    maxLines: lines,
    keyboardType: numeric ? TextInputType.number : null,
    decoration: InputDecoration(
      labelText: label,
      helperText: hint,
      helperMaxLines: 3,
      isDense: true,
    ),
  );

  Widget _details() => ListView(
    padding: const EdgeInsets.all(14),
    children: [
      _field(_name, '规则名称'),
      const SizedBox(height: 12),
      _field(
        _group,
        '所属分组',
        locked: _rule.scriptScope.isEmpty,
        hint: _rule.scriptScope.isEmpty
            ? '分组用于识别此任务'
            : '模块：${_rule.scriptModule}',
      ),
      const SizedBox(height: 12),
      if (_kind == _ScriptRuleKind.message) ...[
        DropdownButtonFormField<AutomationSource>(
          decoration: const InputDecoration(labelText: '触发来源', isDense: true),
          initialValue: _source,
          items: [
            for (final option in AutomationSource.values)
              DropdownMenuItem(
                value: option,
                child: Text(_sourceLabel(option)),
              ),
          ],
          onChanged: (value) {
            if (value != null) {
              setState(() => _source = value);
              _changed();
            }
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<AutomationMatch>(
          decoration: const InputDecoration(labelText: '匹配方式', isDense: true),
          initialValue: _match,
          items: const [
            DropdownMenuItem(
              value: AutomationMatch.contains,
              child: Text('包含'),
            ),
            DropdownMenuItem(value: AutomationMatch.exact, child: Text('完全一致')),
            DropdownMenuItem(value: AutomationMatch.regex, child: Text('正则匹配')),
          ],
          onChanged: (value) {
            if (value != null) {
              setState(() => _match = value);
              _changed();
            }
          },
        ),
        const SizedBox(height: 12),
        _field(
          _pattern,
          _source == AutomationSource.structured ? '事件主题' : '匹配内容',
          hint: _match == AutomationMatch.regex
              ? '用 %1、%2 在步骤中引用捕获内容'
              : '多个关键词用 || 分隔',
        ),
        if (_source != AutomationSource.structured ||
            _following.text.isNotEmpty) ...[
          const SizedBox(height: 12),
          _field(_following, '后续匹配', lines: 7, hint: '每行一项，最多 7 行，按顺序匹配'),
        ],
      ],
      if (_kind == _ScriptRuleKind.timer) ...[
        _field(
          _timer,
          '计时编号',
          hint: _rule.scriptTimerId == null ? '留空使用规则名称' : '脚本通过此编号控制计时器',
        ),
        const SizedBox(height: 12),
        _field(_interval, '间隔（毫秒）', numeric: true),
      ],
      if (!_rule.manual) ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('等待脚本开启'),
          value: _off,
          onChanged: (value) {
            setState(() => _off = value);
            _changed();
          },
        ),
      ],
      const SizedBox(height: 12),
      _field(_cooldown, '冷却（毫秒）', numeric: true),
      const SizedBox(height: 12),
      _field(_limit, '次数上限', numeric: true, hint: '0 表示不限次数'),
      if (_rule.linkedPrompts.isNotEmpty)
        _Hint('关联参数：${_rule.linkedPrompts.values.join('、')}'),
    ],
  );

  @override
  Widget build(BuildContext context) => PopScope<AutomationTrigger>(
    canPop: !_dirty,
    onPopInvokedWithResult: (popped, _) async {
      if (popped || !_dirty) return;
      final leave = await _confirmAutomationAction(
        context,
        '放弃本条规则的修改？',
        '放弃修改',
      );
      if (context.mounted && leave) Navigator.pop(context);
    },
    child: DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const TabBar(
            tabs: [
              Tab(text: '规则设置'),
              Tab(text: '执行步骤'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _details(),
                _javascript != null
                    ? _javascriptSteps()
                    : _ScriptStepList(
                        controller: _script,
                        module: _rule.scriptModule,
                        changed: _changed,
                      ),
              ],
            ),
          ),
          if (_error.isNotEmpty) _scriptEditorError(_error),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: FilledButton(onPressed: _apply, child: const Text('应用修改')),
          ),
        ],
      ),
    ),
  );
}
