// [INPUT]: 流程投影、脚本草稿、动态JS状态、监听、参数与试跑会话。
// [OUTPUT]: 检索监听与JS别名计时、填入样例、模拟回执并定位规则。
// [POS]: 脚本流程编辑器的试跑页，与启程页共用参数字段。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

class _JavaScriptListeners extends StatefulWidget {
  const _JavaScriptListeners(this.state);
  final Map<String, Object?> state;

  @override
  State<_JavaScriptListeners> createState() => _JavaScriptListenersState();
}

class _JavaScriptListenersState extends State<_JavaScriptListeners> {
  String _query = '';

  List<String> _values(String key) => widget.state[key] is List
      ? [for (final value in widget.state[key] as List) value.toString()]
      : const [];

  @override
  Widget build(BuildContext context) {
    final aliases = _values('aliases');
    final actions = _values('actions');
    final multiple = _values('multiActions');
    final timers = _values('timers');
    final entries = <({String label, String name, IconData icon})>[
      for (final name in aliases)
        (label: '别名', name: name, icon: Icons.terminal),
      for (final name in actions)
        (label: '监听', name: name, icon: Icons.chat_bubble_outline),
      for (final name in multiple)
        (label: '连续监听', name: name, icon: Icons.forum_outlined),
      for (final name in timers)
        (label: '计时', name: name, icon: Icons.timer_outlined),
    ];
    final visible = entries
        .where(
          (entry) =>
              '${entry.label} ${entry.name}'.toLowerCase().contains(_query),
        )
        .toList();
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(
        widget.state.isEmpty
            ? '脚本状态 · 载入中'
            : '脚本状态 · 监听 ${actions.length + multiple.length} · 计时 ${timers.length}',
      ),
      subtitle: Text(
        '别名 ${aliases.length} · 待续 ${widget.state['pending'] ?? 0}${widget.state['faulted'] == true ? ' · 执行异常' : ''}',
      ),
      children: [
        if (widget.state.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('正在载入脚本状态'),
          )
        else if (entries.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('当前脚本没有注册别名、监听或计时'),
          )
        else ...[
          if (entries.length > 6)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: '搜索脚本别名、监听或计时',
                  isDense: true,
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
              ),
            ),
          if (visible.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('没有匹配的脚本项目'),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 192),
              child: ListView.builder(
                primary: false,
                shrinkWrap: true,
                itemCount: visible.length,
                itemBuilder: (_, index) {
                  final entry = visible[index];
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      entry.icon,
                      size: 18,
                      color: Jianghu.gold(context),
                    ),
                    title: Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(entry.label),
                  );
                },
              ),
            ),
        ],
      ],
    );
  }
}

class _ScriptListeners extends StatefulWidget {
  const _ScriptListeners(this.listeners, {this.fill});
  final List<ScriptListener> listeners;
  final ValueChanged<ScriptListener>? fill;

  @override
  State<_ScriptListeners> createState() => _ScriptListenersState();
}

class _ScriptListenersState extends State<_ScriptListeners> {
  String _query = '';

  Widget _condition(ScriptListener listener) {
    final rule = listener.rule;
    final match = switch (rule.match) {
      AutomationMatch.contains => '包含',
      AutomationMatch.exact => '完全一致',
      AutomationMatch.regex => '正则匹配',
    };
    final progress = rule.following.isEmpty
        ? ''
        : ' · 第 ${listener.step + 1}/${rule.following.length + 1} 条';
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text('${rule.name}$progress'),
      subtitle: Text(
        '${_sourceLabel(listener.source)} · $match「${listener.pattern}」',
      ),
      trailing: widget.fill == null || rule.match == AutomationMatch.regex
          ? null
          : TextButton(
              onPressed: () => widget.fill!(listener),
              child: const Text('填入样例'),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final listeners = widget.listeners;
    if (listeners.isEmpty) return const SizedBox.shrink();
    if (listeners.length == 1) return _condition(listeners.first);
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text('正在监听 · ${listeners.length} 条'),
      subtitle: Text(
        listeners.first.pattern,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      children: [
        if (listeners.length > 6)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: '搜索监听名称或条件',
                isDense: true,
              ),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
        SizedBox(
          height: 192,
          child: Builder(
            builder: (context) {
              final visible = listeners
                  .where(
                    (listener) => '${listener.rule.name} ${listener.pattern}'
                        .toLowerCase()
                        .contains(_query),
                  )
                  .toList();
              if (visible.isEmpty)
                return const Center(child: Text('没有匹配的监听条件'));
              return ListView.builder(
                primary: false,
                itemCount: visible.length,
                itemBuilder: (_, index) => _condition(visible[index]),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ScriptTrial extends StatefulWidget {
  const _ScriptTrial({required this.flows});
  final List<AutomationFlow> flows;

  @override
  State<_ScriptTrial> createState() => _ScriptTrialState();
}

class _ScriptTrialState extends State<_ScriptTrial> {
  late AutomationFlow _flow = widget.flows.first;
  final _sample = TextEditingController();
  final _fields = TextEditingController(text: '{}');
  final _form = GlobalKey<FormState>();
  final _inputs = <String, String>{};
  final _scroll = ScrollController();
  AutomationSource _source = AutomationSource.text;
  AutomationFlowTrial? _trial;
  String _error = '';

  bool get _running => _trial?.running ?? false;

  @override
  void dispose() {
    _trial?.dispose();
    _scroll.dispose();
    _sample.dispose();
    _fields.dispose();
    super.dispose();
  }

  void _select(AutomationFlow? next) {
    if (next == null || next == _flow) return;
    _trial?.dispose();
    setState(() {
      _trial = null;
      _flow = next;
      _inputs.clear();
      _source = AutomationSource.text;
      _sample.clear();
      _fields.text = '{}';
      _error = '';
    });
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients)
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  void _start() {
    if (!_form.currentState!.validate()) return;
    _inputs.clear();
    _form.currentState!.save();
    _trial?.dispose();
    setState(() {
      _trial = null;
      _error = '';
      try {
        _trial = AutomationFlowTrial(
          _flow,
          Map.unmodifiable(_inputs),
          _refresh,
        );
      } catch (error) {
        _error = _automationError(error);
      }
    });
  }

  void _reply() {
    try {
      final fields = _source == AutomationSource.structured
          ? jsonDecode(_fields.text)
          : <String, Object?>{};
      if (fields is! Map<String, Object?>)
        throw const FormatException('事件字段须为 JSON 对象');
      _trial!.reply(_source, _sample.text, fields: fields);
      setState(() => _error = '');
    } catch (error) {
      setState(() => _error = _automationError(error));
    }
  }

  Widget _diagram() => _ScriptDiagram(
    flow: _flow,
    edit: _running ? null : (rule) => Navigator.pop(context, rule),
  );
  Widget _console() {
    final lines = _trial?.lines ?? const <String>[];
    final structured = _source == AutomationSource.structured;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Form(
          key: _form,
          child: Column(
            key: ValueKey(_flow.entry.id),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              for (final key in _flow.inputs)
                _ScriptTasksState._inputField(
                  key,
                  _flow.prompts[key],
                  _flow.inputs,
                  _inputs,
                  pick: _flow.picks[key],
                  mandatory: _flow.requiredInputs.contains(key),
                  busy: _running,
                ),
            ],
          ),
        ),
        FilledButton.icon(
          onPressed: _running ? _trial!.stop : _start,
          icon: Icon(_running ? Icons.stop_circle_outlined : Icons.play_arrow),
          label: Text(
            _running
                ? '停止试跑'
                : _trial == null
                ? '开始试跑'
                : '重新试跑',
          ),
        ),
        if (_error.isNotEmpty) _scriptEditorError(_error),
        if (_trial != null) ...[
          Text(
            _running
                ? '试跑中 · 只在本机执行'
                : _trial!.completed > 0
                ? '试跑完成 · 1 轮'
                : '试跑已停止',
          ),
          Container(
            height: 188,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(8),
            ),
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(10),
              itemCount: lines.length,
              itemBuilder: (_, index) {
                final line = lines[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    line,
                    style: line.startsWith('拟发送')
                        ? TextStyle(
                            color: Jianghu.gold(context),
                            fontWeight: FontWeight.bold,
                          )
                        : null,
                  ),
                );
              },
            ),
          ),
        ],
        if (_running) ...[
          if (_flow.entry.javascript != null)
            _JavaScriptListeners(_trial!.javascriptState)
          else
            _ScriptListeners(
              _trial!.listeners(_source),
              fill: (listener) {
                setState(() {
                  _source = listener.source;
                  _sample.text = listener.pattern
                      .split('||')
                      .firstWhere(
                        (word) => word.trim().isNotEmpty,
                        orElse: () => listener.pattern,
                      )
                      .trim();
                  _error = '';
                });
              },
            ),
          DropdownButtonFormField<AutomationSource>(
            key: ValueKey(_source),
            initialValue: _source,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '回执来源', isDense: true),
            items: [
              for (final source in AutomationSource.values)
                if (source != AutomationSource.all)
                  DropdownMenuItem(
                    value: source,
                    child: Text(_sourceLabel(source)),
                  ),
            ],
            onChanged: (value) => setState(() {
              _source = value!;
              _error = '';
            }),
          ),
          TextField(
            controller: _sample,
            minLines: 1,
            maxLines: structured ? 1 : 4,
            decoration: InputDecoration(
              labelText: structured ? '事件主题' : '模拟游戏回复',
              hintText: structured ? null : '粘贴游戏原文，可分多行',
            ),
          ),
          if (structured)
            TextField(
              controller: _fields,
              maxLines: 2,
              decoration: const InputDecoration(labelText: '事件字段 JSON'),
            ),
          OutlinedButton(onPressed: _reply, child: const Text('加入回执')),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, constraints) {
      final wide = constraints.maxWidth >= 680;
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<AutomationFlow>(
            initialValue: _flow,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '启动入口'),
            items: [
              for (final flow in widget.flows)
                DropdownMenuItem(
                  value: flow,
                  child: Text(flow.label, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _running ? null : _select,
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: _Hint('按当前草稿试跑一轮，不向游戏发令。点规则可返回编辑。'),
          ),
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _diagram()),
                const SizedBox(width: 24),
                Expanded(child: _console()),
              ],
            )
          else ...[
            ExpansionTile(
              key: ValueKey(_flow),
              tilePadding: EdgeInsets.zero,
              title: Text('查看流程 · ${_flow.rules.length} 条规则'),
              children: [_diagram()],
            ),
            const SizedBox(height: 8),
            _console(),
          ],
        ],
      );
    },
  );
}
