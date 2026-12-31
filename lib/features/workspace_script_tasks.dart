// [INPUT]: 流程投影、输入、别名、编辑回调和含动态JS状态的任务快照。
// [OUTPUT]: 配置启程轮次，聚合回执、动态JS别名计时及可检索监听。
// [POS]: 机器人详情页。脚本和快捷动作共用会话的任务实例。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _ScriptTasks extends StatefulWidget {
  const _ScriptTasks({
    required this.rules,
    required this.taskKey,
    required this.flow,
    required this.remove,
    required this.aliases,
    required this.runtime,
    required this.title,
    required this.edit,
    required this.editFlow,
  });

  final List<AutomationTrigger> rules;
  final List<AutomationAlias> aliases;
  final SessionAutomation runtime;
  final String title, taskKey;
  final List<AutomationTrigger> flow;
  final Future<void> Function() remove;
  final ValueChanged<AutomationTrigger> edit;
  final VoidCallback? editFlow;

  @override
  State<_ScriptTasks> createState() => _ScriptTasksState();
}

class _ScriptTasksState extends State<_ScriptTasks> {
  final _search = TextEditingController();
  // 导入脚本默认持续运行；需要单轮时由用户明确改成 1。
  final _runs = TextEditingController(text: '0');
  bool _retryOnTimeout = true;
  final _rules = <String, List<AutomationTrigger>>{};
  final _aliases = <String, List<AutomationAlias>>{};
  String _query = '';
  bool _busy = false;
  bool _advanced = false;
  late final _linked = AutomationFlow.discover(widget.rules);
  final _form = GlobalKey<FormState>();
  String? _stageId;
  bool get _mine => widget.runtime.scriptTaskKey == widget.taskKey;
  bool get _active => _mine && widget.runtime.activeScriptTitle != null;
  bool get _study => widget.rules.any(
    (r) => r.manual && r.name == '开始请教' && r.script.contains('study.phase'),
  );
  List<AutomationTrigger> get _flow => widget.flow.isNotEmpty
      ? widget.flow
      : _study
      ? widget.rules.where((r) => r.group == '逐门请教').toList()
      : const [];
  bool get _simple =>
      _flow.isEmpty &&
      _rules.length == 1 &&
      widget.aliases.isEmpty &&
      widget.rules.every((r) => !r.manual && !r.scriptDormant);

  @override
  void initState() {
    super.initState();
    if (_active) {
      _stageId = widget.runtime.activeScriptEntryId;
      _runs.text = '${widget.runtime.scriptLimit}';
      _retryOnTimeout = widget.runtime.scriptRetryOnTimeout;
    } else if (_linked.firstOrNull?.continuation != null) {
      _runs.text = '0';
    }
    for (final rule in widget.rules) {
      (_rules[rule.group] ??= []).add(rule);
    }
    for (final alias in widget.aliases) {
      (_aliases[alias.group] ??= []).add(alias);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _runs.dispose();
    super.dispose();
  }

  static String _label(String group) => group.isEmpty ? '未分组' : group;

  static Widget _inputField(
    String key,
    String? prompt,
    Set<String> inputs,
    Map<String, String> values, {
    ScriptPick? pick,
    bool? mandatory,
    bool busy = false,
    Map<String, String>? activeInputs,
  }) => _ScriptInputForm.field(
    key,
    prompt,
    inputs,
    values,
    pick: pick,
    mandatory: mandatory,
    busy: busy,
    activeInputs: activeInputs,
  );
  static bool _isStart(String name) => RegExp(
    r'^(?:开始|启动)|(?:开始|启动)$|(?:^|[._ -])start$',
    caseSensitive: false,
  ).hasMatch(name.trim());

  static bool _isStop(String name) => RegExp(
    r'^(?:停止|结束|中止|终止)|(?:停止|结束)$|(?:^|[._ -])stop$',
    caseSensitive: false,
  ).hasMatch(name.trim());

  Future<void> _launch(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_automationError(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start(
    String group,
    List<AutomationTrigger> listeners, {
    AutomationTrigger? manual,
  }) async {
    final rules = AutomationTrigger.taskRules(widget.rules, [
      ?manual,
      ...listeners,
    ]);
    final dependencies = {
      for (final rule in rules)
        if (rule.group != group) _label(rule.group),
    };
    final prompts = {for (final rule in rules) ...rule.scriptPrompts};
    final picks = {for (final rule in rules) ...rule.scriptPicks};
    final inputs = AutomationTrigger.scriptInputs(rules);
    final values = <String, String>{};
    final orders = {
      if (manual != null) ...manual.orderPreview,
      for (final rule in rules) ...rule.orderPreview,
    }.toList();
    final title = manual?.name ?? _label(group);
    final form = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('启动「$title」？'),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text('${_label(group)} · ${_summary(rules)}'),
              if (dependencies.isNotEmpty)
                Text('同时载入：${dependencies.join('、')}'),
              if (inputs.isNotEmpty) ...[
                const _Hint('参数仅本次使用。'),
                for (final key in inputs)
                  _inputField(
                    key,
                    prompts[key],
                    inputs,
                    values,
                    pick: picks[key],
                    activeInputs: _active
                        ? widget.runtime.activeScriptInputs
                        : null,
                  ),
              ],
              if (orders.isEmpty)
                rules.any((rule) => rule.javascript != null)
                    ? const Text('启动完整脚本，按原别名、计时与游戏回执发令。')
                    : const Text('本次只运行本地步骤。')
              else ...[
                const Text('可能发送的指令'),
                Text(orders.take(6).join('\n')),
                if (orders.length > 6)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text('另外 ${orders.length - 6} 条'),
                    children: [Text(orders.skip(6).join('\n'))],
                  ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              form.currentState!.save();
              Navigator.pop(context, true);
            },
            child: const Text('确认启动'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    widget.runtime.startScriptTask(
      '${widget.title} · $title',
      rules,
      inputs: values,
      taskKey: widget.taskKey,
      manualId: manual?.id,
    );
  }

  Future<void> _shortcut(AutomationAlias alias) async {
    var input = alias.pattern;
    if (alias.match == AutomationMatch.regex) {
      var args = '';
      final count = RegExp(r'%([1-9])')
          .allMatches(alias.commands.join(' '))
          .fold<int>(
            0,
            (highest, match) => math.max(highest, int.parse(match[1]!)),
          );
      final preview = await _confirmAutomationAction(
        context,
        alias.name,
        '预览指令',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(alias.commands.join('\n')),
            TextFormField(
              autofocus: true,
              decoration: InputDecoration(
                labelText: count == 0 ? '完整指令' : '$count 个参数，用空格分隔',
              ),
              onChanged: (value) => args = value.trim(),
            ),
          ],
        ),
      );
      if (!mounted || !preview) return;
      input = count == 0 ? args : '${alias.name} $args';
    }
    final commands = await expandAutomationAliases(
      [alias.edited(enabled: true)],
      input,
      variables: widget.runtime.aliasVariables,
    );
    if (!mounted) return;
    if (commands == null) throw const FormatException('参数不匹配，请核对数量和内容');
    if (commands.any(
      (order) =>
          !RegExp(r'^[a-zA-Z][\w-]*(?: [\w\u3400-\u9fff .?,()-]+)?$')
              .hasMatch(order),
    )) {
      throw const FormatException('该快捷方式需通过指令栏执行');
    }
    final confirmed = await _confirmAutomationAction(
      context,
      '执行「${alias.name}」？',
      '确认执行',
      content: Text(commands.join('\n')),
    );
    if (!mounted || !confirmed) return;
    widget.runtime.startScriptTask(
      '${widget.title} · ${alias.name}',
      [
        AutomationTrigger(
          id: alias.id,
          name: alias.name,
          pattern: '',
          manual: true,
          scriptModule: 'main',
          script: commands.join(';'),
        ),
      ],
      inputs: const {},
      taskKey: widget.taskKey,
      manualId: alias.id,
    );
  }

  static String _summary(List<AutomationTrigger> rules) {
    if (rules.any((rule) => rule.javascript != null))
      return '完整脚本 · 运行时注册别名、监听和计时';
    final timers = rules.where((rule) => rule.intervalMs > 0).length;
    final manual = rules.where((rule) => rule.manual).length;
    return [
      '监听 ${rules.length - manual - timers}',
      '计时 $timers',
      if (manual > 0) '手动 $manual',
    ].join(' · ');
  }

  Widget _status() {
    final runtime = widget.runtime;
    final active = _mine ? runtime.activeScriptTitle : null;
    final logs = _mine ? runtime.activeScriptLogs : const <String>[];
    return _SettingsGroup('运行状态', [
      ListTile(
        title: Text(active == null ? '暂无运行中的任务' : '运行中 · $active'),
        subtitle: !_mine || runtime.activeScriptCommand.isEmpty
            ? null
            : Text('最近指令：${runtime.activeScriptCommand}'),
        trailing: active == null
            ? null
            : TextButton(
                onPressed: runtime.stopScriptTask,
                child: const Text('停止任务'),
              ),
      ),
      if (logs.isNotEmpty)
        ExpansionTile(
          title: const Text('执行记录'),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          expandedAlignment: Alignment.centerLeft,
          children: [Text(logs.join('\n'))],
        ),
      if (_active && widget.rules.any((rule) => rule.javascript != null))
        _JavaScriptListeners(runtime.scriptJavaScriptState),
    ]);
  }

  Widget _group(String group) {
    final rules = _rules[group] ?? const <AutomationTrigger>[];
    final aliases = _aliases[group] ?? const <AutomationAlias>[];
    final wholeGroup = _label(group).toLowerCase().contains(_query);
    bool show(String name) => wholeGroup || name.toLowerCase().contains(_query);
    final manual = rules.where((rule) => rule.manual && show(rule.name));
    final hasStart = rules.any((rule) => rule.manual && _isStart(rule.name));
    final listeners = rules.where((rule) => !rule.manual).toList();
    final active = widget.runtime.activeScriptTitle != null;
    final ready = !_busy && !active;
    return ExpansionTile(
      key: PageStorageKey((group, _query.isNotEmpty)),
      initiallyExpanded:
          _query.isNotEmpty ||
          rules.length == widget.rules.length &&
              aliases.length == widget.aliases.length,
      title: Text(_label(group)),
      subtitle: Text(
        [
          if (rules.isNotEmpty) _summary(rules),
          if (aliases.isNotEmpty) '快捷 ${aliases.length}',
        ].join(' · '),
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (!hasStart && listeners.any((rule) => !rule.scriptDormant))
              FilledButton.tonal(
                onPressed: ready
                    ? () => _launch(() => _start(group, listeners))
                    : null,
                child: const Text('开始监听'),
              ),
            for (final rule in manual)
              if (_isStop(rule.name))
                OutlinedButton(
                  onPressed: _active ? widget.runtime.stopScriptTask : null,
                  child: Text(rule.name),
                )
              else
                FilledButton(
                  onPressed: ready
                      ? () => _launch(
                          () => _start(group, listeners, manual: rule),
                        )
                      : null,
                  child: Text(
                    _isStart(rule.name) ? rule.name : '执行 · ${rule.name}',
                  ),
                ),
            for (final alias in aliases.where((alias) => show(alias.name)))
              if (_isStop(alias.name))
                OutlinedButton(
                  onPressed: _active ? widget.runtime.stopScriptTask : null,
                  child: Text(alias.name),
                )
              else
                OutlinedButton(
                  onPressed: ready
                      ? () => _launch(() => _shortcut(alias))
                      : null,
                  child: Text('快捷 · ${alias.name}'),
                ),
          ],
        ),
        if (listeners.isNotEmpty &&
            rules.every((rule) => !rule.manual) &&
            listeners.every((rule) => rule.scriptDormant))
          const _Hint('这些计时器由关联任务启动。'),
        if (rules.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('查看规则（${rules.length}）'),
            children: [
              for (final rule in rules)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(rule.name),
                  subtitle: Text(_triggerMode(rule)),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _busy ? null : () => widget.edit(rule),
                ),
            ],
          ),
      ],
    );
  }

  bool _matches(String group) =>
      _query.isEmpty ||
      _label(group).toLowerCase().contains(_query) ||
      _rules[group]?.any((rule) => rule.name.toLowerCase().contains(_query)) ==
          true ||
      _aliases[group]?.any(
            (alias) => alias.name.toLowerCase().contains(_query),
          ) ==
          true;

  @override
  Widget build(BuildContext context) {
    if (_advanced) return _advancedPage();
    if (_flow.isNotEmpty || _simple || _linked.isNotEmpty) return _flowPage();
    final entries = widget.rules
        .where((r) => r.manual && !_isStop(r.name))
        .toList();
    final selected = entries.where((r) => r.id == _stageId).firstOrNull;
    final runtime = widget.runtime;
    return ListenableBuilder(
      listenable: runtime,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (entries.isNotEmpty) ...[
            DropdownButtonFormField<String>(
              decoration: const InputDecoration(labelText: '启动入口'),
              isExpanded: true,
              items: [
                for (final entry in entries)
                  DropdownMenuItem(
                    value: entry.id,
                    child: Text(entry.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _busy || runtime.activeScriptTitle != null
                  ? null
                  : (value) => setState(() => _stageId = value),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed:
                    _busy ||
                        selected == null ||
                        runtime.running ||
                        runtime.activeScriptTitle != null
                    ? null
                    : () => _launch(
                        () => _start(
                          selected.group,
                          widget.rules
                              .where(
                                (r) => !r.manual && r.group == selected.group,
                              )
                              .toList(),
                          manual: selected,
                        ),
                      ),
                child: const Text('启程'),
              ),
            ),
          ] else
            const Text('此包没有可直接启动的流程。可在高级选项中选择监听或快捷操作。'),
          const SizedBox(height: 12),
          _status(),
          if (widget.editFlow != null)
            TextButton(
              onPressed: _active ? null : widget.editFlow,
              child: const Text('编辑流程'),
            ),
          _advancedButton(),
        ],
      ),
    );
  }

  Widget _advancedButton() => TextButton(
    onPressed: () => setState(() => _advanced = true),
    child: const Text('高级选项'),
  );

  Widget _advancedPage() {
    final groups = {..._rules.keys, ..._aliases.keys}.where(_matches).toList();
    return ListenableBuilder(
      listenable: widget.runtime,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _advanced = false),
              icon: const Icon(Icons.arrow_back),
              label: const Text('返回任务'),
            ),
          ),
          _status(),
          const SizedBox(height: 12),
          TextField(
            controller: _search,
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
            decoration: InputDecoration(
              labelText: '搜索任务、手动操作或快捷别名',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空搜索',
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                      icon: const Icon(Icons.clear),
                    ),
            ),
          ),
          const SizedBox(height: 12),
          _SettingsGroup('任务分组', [
            if (groups.isEmpty) const ListTile(title: Text('没有匹配的任务')),
            for (final group in groups) _group(group),
          ]),
        ],
      ),
    );
  }

  Widget _flowPage() {
    final runtime = widget.runtime;
    final dali = widget.flow.isNotEmpty;
    final generic = !_simple && _flow.isEmpty;
    final labels = {for (final f in _linked) f.entry: f.label};
    final actions = generic
        ? labels.keys.toList()
        : _flow.where((r) => r.manual && !_isStop(r.name)).toList();
    final selected =
        actions.where((r) => r.id == _stageId).firstOrNull ??
        actions.firstOrNull;
    final linked = generic
        ? _linked.singleWhere((f) => f.entry == selected)
        : null;
    final flow = linked?.rules ?? (_simple ? widget.rules : _flow);
    final inputs = dali
        ? const <String>{}
        : linked?.inputs ?? AutomationTrigger.scriptInputs(flow);
    final values = <String, String>{};
    final prompts =
        linked?.prompts ?? {for (final rule in flow) ...rule.scriptPrompts};
    final picks =
        linked?.picks ?? {for (final rule in flow) ...rule.scriptPicks};
    return ListenableBuilder(
      listenable: runtime,
      builder: (context, _) {
        final busy =
            _busy || runtime.running || runtime.activeScriptTitle != null;
        final progress = runtime.scriptProgress;
        final phase =
            progress['listPosition'] ??
            progress['main::dali.phase'] ??
            progress['main::study.skill'];
        final count = progress['main::study.count'];
        final detail = runtime.scriptRestartPending
            ? runtime.scriptNote
            : progress['main::dali.status'] ?? runtime.scriptNote;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (dali) const Text('按官职回执从种茶花转到挖药、送信。种茶花会先购买喷壶。'),
            if (_study) const Text('到师傅面前，按填写顺序请教，收到心得后再继续。'),
            if (_simple) const Text('启程后等待游戏回执，停止时取消本次监听。'),
            if (linked != null)
              Text(
                linked.continuation != null
                    ? '按原路线出发，收到回执后继续 ${linked.continuation}。'
                    : linked.entry.javascript != null
                    ? '点「启程」载入完整脚本，沿用原别名和游戏回执。'
                    : linked.rules.length == 1
                    ? '点「启程」执行「${linked.entry.name}」。'
                    : '启动「${linked.entry.name}」后，按回执接续关联步骤。',
              ),
            const SizedBox(height: 12),
            Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  if (actions.length > 1)
                    DropdownButtonFormField<String>(
                      initialValue: selected!.id,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: '起始任务'),
                      items: [
                        for (final action in actions)
                          DropdownMenuItem(
                            value: action.id,
                            child: Text(labels[action] ?? action.name),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (value) => setState(() => _stageId = value),
                    ),
                  for (final key in inputs)
                    KeyedSubtree(
                      key: ValueKey((selected?.id, key)),
                      child: _inputField(
                        key,
                        prompts[key],
                        inputs,
                        values,
                        pick: picks[key],
                        mandatory: linked?.requiredInputs.contains(key),
                        activeInputs: _active
                            ? widget.runtime.activeScriptInputs
                            : null,
                        busy: busy,
                      ),
                    ),
                ],
              ),
            ),
            if (!_simple)
              _RunOptions(
                controller: _runs,
                enabled: !busy,
                retry: _retryOnTimeout,
                onRetry: (v) => setState(() => _retryOnTimeout = v),
              ),
            const SizedBox(height: 16),
            Container(
              decoration: Jianghu.panelDecoration(context),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Text(
                    _active
                        ? '运行中${phase == null ? '' : ' · $phase'}${count == null ? '' : ' · 已完成 $count 次'}'
                        : _mine
                        ? '已停止'
                        : '未运行',
                  ),
                  if (_mine && !_simple)
                    Text(
                      '已完成 ${runtime.scriptCompleted} / ${runtime.scriptLimit == 0 ? '∞' : runtime.scriptLimit} 轮',
                    ),
                  if (_mine && detail.isNotEmpty) Text(detail),
                  if (_mine && runtime.activeScriptCommand.isNotEmpty)
                    Text('最近指令：${runtime.activeScriptCommand}'),
                  if (_mine && runtime.scriptReceipt.isNotEmpty)
                    Text('最近回执：${runtime.scriptReceipt}'),
                  if (_active)
                    linked?.entry.javascript != null
                        ? _JavaScriptListeners(runtime.scriptJavaScriptState)
                        : _ScriptListeners(
                            runtime.scriptListeners(AutomationSource.text),
                          ),
                ],
              ),
            ),
            if (!_active && busy && !_busy) const Text('请先结束正在运行的任务。'),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              children: [
                FilledButton(
                  onPressed: busy
                      ? null
                      : () => _launch(() async {
                          if (!_form.currentState!.validate()) return;
                          values.clear();
                          _form.currentState!.save();
                          final limit = _simple ? 0 : _runLimit(_runs.text);
                          if (dali) values['main::rounds'] = '1';
                          if (linked != null) {
                            runtime.startFlow(
                              '${widget.title} · ${linked.entry.name}',
                              linked,
                              taskKey: widget.taskKey,
                              inputs: values,
                              limit: limit,
                              retryOnTimeout: _retryOnTimeout,
                            );
                            return;
                          }
                          widget.runtime.startScriptTask(
                            widget.title,
                            flow,
                            inputs: values,
                            manualId: selected?.id,
                            limit: limit,
                            retryOnTimeout: !_simple && _retryOnTimeout,
                            taskKey: widget.taskKey,
                            finished: dali
                                ? (vars) => vars['main::dali.done'] == '1'
                                : _study
                                ? (vars) => vars['main::study.phase'] == '0'
                                : null,
                          );
                        }),
                  child: const Text('启程'),
                ),
                OutlinedButton(
                  onPressed: _active ? runtime.stopScriptTask : null,
                  child: const Text('停止'),
                ),
                if (widget.editFlow != null)
                  TextButton(
                    onPressed: busy ? null : widget.editFlow,
                    child: const Text('编辑流程'),
                  ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => _launch(() async {
                          if (!await _confirmAutomationDelete(
                            context,
                            '删除「${widget.title}」？',
                          )) {
                            return;
                          }
                          await widget.remove();
                          if (mounted) Navigator.pop(this.context);
                        }),
                  child: const Text('删除方案'),
                ),
              ],
            ),
            if (_mine && runtime.activeScriptLogs.isNotEmpty)
              ExpansionTile(
                title: const Text('运行记录'),
                children: [Text(runtime.activeScriptLogs.join('\n'))],
              ),
            if (linked != null)
              ExpansionTile(
                title: const Text('查看流程'),
                children: [
                  _ScriptDiagram(flow: linked, edit: busy ? null : widget.edit),
                ],
              ),
            if (widget.rules.any((r) => !r.id.startsWith('dali-')) ||
                widget.aliases.isNotEmpty)
              _advancedButton(),
          ],
        );
      },
    );
  }
}
