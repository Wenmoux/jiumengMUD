// [INPUT]: 阶段图、任务库保存回调与阶段详情编辑器。
// [OUTPUT]: 任务创建、步骤顺序、可视化分支、起点与计次、撤销和保存预检。
// [POS]: 任务宫格和详情共用的流程编辑入口；仅修改离线草稿。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

part of 'workspace.dart';

extension _FlowEditors on _AutomationSettingsState {
  Future<void> _newFlow() async {
    final kind = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建方案'),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (key, title, copy, icon) in const [
                (
                  'steps',
                  '分步任务',
                  '发出指令，等游戏回复，再执行下一步。',
                  Icons.account_tree_outlined,
                ),
                ('script', '触发脚本', '按消息、定时或手动入口执行一组动作。', Icons.bolt_outlined),
              ])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(icon),
                  title: Text(title),
                  subtitle: Text(copy),
                  onTap: () => Navigator.pop(ctx, key),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (!mounted || kind == null) return;
    if (kind == 'steps') return _editRobot(null);
    final scope = DateTime.now().microsecondsSinceEpoch
        .toRadixString(16)
        .padLeft(16, '0');
    await _editScripts([
      AutomationTrigger(
        name: '我的脚本',
        group: '任务',
        scriptTitle: '我的脚本',
        scriptScope: scope,
        scriptModule: 'main',
        pattern: '',
        manual: true,
        scriptButton: true,
        scriptChoice: true,
        script: 'look',
        enabled: false,
      ),
    ], fresh: true);
  }

  Future<void> _editRobot(AutomationRobot? plan) => _robotSheet<void>(
    context,
    '流程编辑',
    (_) => _RobotFlowEditor(
      plan: plan ?? decodeAutomationRobots(newAutomationRobotTemplate()).single,
      save: (updated) async {
        if (runtime.robotReport(updated.id).running)
          throw const FormatException('请先停止当前任务');
        await _mergeImported(robots: [updated]);
      },
    ),
  );

  Future<void> _editScripts(
    List<AutomationTrigger> rules, {
    bool fresh = false,
  }) => _automationSheet<void>(
    context,
    '脚本流程',
    (_) => _ScriptFlowEditor(
      rules: rules,
      save: (updated) async {
        final prior = {for (final rule in rules) rule.id};
        if (runtime.activeScriptTitle != null &&
            rules.any(
              (r) =>
                  r.id == runtime.activeScriptEntryId ||
                  runtime.scriptTaskKey == 'script:${r.taskKey}',
            ))
          throw const FormatException('请先停止当前任务');
        final latest = await storage.read();
        final old = latest.rules.where((r) => prior.contains(r.id)).toList();
        if (!fresh &&
            encodeAutomationTriggers(old) != encodeAutomationTriggers(rules))
          throw const FormatException('任务已更新，请重新打开');
        final replaced = <AutomationTrigger>[];
        var inserted = false;
        for (final r in latest.rules) {
          if (!prior.contains(r.id)) {
            replaced.add(r);
            continue;
          }
          if (!inserted) {
            replaced.addAll(updated);
            inserted = true;
          }
        }
        if (!inserted) replaced.addAll(updated);
        if (replaced.map((r) => r.id).toSet().length != replaced.length)
          throw const FormatException('规则编号重复');
        await _save((rules: replaced, robots: latest.robots));
      },
    ),
  );
}

class _RobotFlowEditor extends StatefulWidget {
  const _RobotFlowEditor({required this.plan, required this.save});
  final AutomationRobot plan;
  final Future<void> Function(AutomationRobot) save;
  @override
  State<_RobotFlowEditor> createState() => _RobotFlowEditorState();
}

class _RobotFlowEditorState extends State<_RobotFlowEditor> {
  late Map<String, dynamic> _draft = widget.plan.toJson();
  final _undo = <Map<String, dynamic>>[];
  final _redo = <Map<String, dynamic>>[];
  bool _busy = false;
  String _error = '';
  List<Map<String, dynamic>> get _steps =>
      (_draft['steps'] as List).cast<Map<String, dynamic>>();
  Map<String, String> get _labels => {
    for (final s in _steps) s['id'] as String: s['label'] as String,
  };
  bool get _routed => _draft['route'] != null;
  bool get _linear =>
      !_routed &&
      _steps.first['id'] == _draft['start'] &&
      _steps.indexed.every((p) {
        final (i, s) = p;
        return (s['branches'] as List? ?? []).isEmpty &&
            s['forEach'] == null &&
            (i + 1 == _steps.length
                ? (s['next'] ?? '') == '' || s['next'] == _draft['start']
                : s['next'] == _steps[i + 1]['id']);
      });
  Map<String, dynamic> _copy() =>
      jsonDecode(jsonEncode(_draft)) as Map<String, dynamic>;
  void _change(VoidCallback action) {
    setState(() {
      _undo.add(_copy());
      if (_undo.length > 20) _undo.removeAt(0);
      _redo.clear();
      _error = '';
      action();
    });
  }

  void _history(bool undo) {
    setState(() {
      (undo ? _redo : _undo).add(_draft);
      _draft = (undo ? _undo : _redo).removeLast();
      _error = '';
    });
  }

  void _rewire(bool cycle) {
    _draft['start'] = _steps.first['id'];
    for (final (i, s) in _steps.indexed) {
      final next = i + 1 < _steps.length
          ? _steps[i + 1]['id']
          : cycle
          ? _draft['start']
          : null;
      if (next == null) {
        s.remove('next');
      } else {
        s['next'] = next;
      }
    }
    if (cycle && (_draft['loop'] ?? '') != '')
      _draft['loop'] = _steps.last['id'];
  }

  Future<void> _step(int index, {bool add = false, bool copy = false}) async {
    final rows = _steps;
    final fresh = add || copy;
    final id = fresh ? newAutomationId() : rows[index]['id'] as String;
    final before = index < 0 ? null : rows[index];
    final value = <String, dynamic>{
      if (add) ...{
        'label': '新阶段',
        'command': '',
        'expect': '',
        'next': before?['next'] ?? '',
      } else
        ...before!,
      if (copy) 'label': '${before!['label']}副本',
      'id': id,
    };
    final result = await _editRobotStage(context, value, {
      ..._labels,
      id: value['label'] as String,
    });
    if (!mounted || result == null) return;
    _change(() {
      if (!fresh) {
        rows[index] = result;
        return;
      }
      final last = before?['id'];
      if (before != null) before['next'] = id;
      rows.insert(index + 1, result);
      if (last != null &&
          _draft['loop'] == last &&
          result['next'] == _draft['start'])
        _draft['loop'] = id;
    });
  }

  Future<void> _remove(int index) async {
    final step = _steps[index];
    final id = step['id'];
    final linked = _steps.any(
      (s) =>
          s != step &&
          (s['forEach']?['through'] == id ||
              (s['branches'] as List? ?? []).any((b) => b['next'] == id)),
    );
    if (linked) {
      setState(() => _error = '其他分支或遍历仍指向此步骤，请先修改跳转。');
      return;
    }
    if (!await _confirmAutomationDelete(
          context,
          '删除「${step['label']}」并接续下一步？',
        ) ||
        !mounted)
      return;
    _change(() {
      final next = step['next'] == id ? null : step['next'];
      _steps.removeAt(index);
      for (final s in _steps) {
        if (s['next'] == id) s['next'] = next ?? '';
      }
      if (_draft['start'] == id)
        _draft['start'] = (next ?? '') == '' ? _steps.first['id'] : next;
      if (_draft['loop'] == id) _draft.remove('loop');
    });
  }

  Future<void> _settings() async {
    final updated = await _automationSheet<Map<String, dynamic>>(
      context,
      '任务设置',
      (_) => _RobotSettingsEditor(_copy()),
    );
    if (mounted && updated != null) _change(() => _draft = updated);
  }

  Future<void> _check(bool save) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final plan = AutomationRobot.fromJson(_copy());
      final used = <String>{};
      final queue = [plan.start];
      while (queue.isNotEmpty) {
        final id = queue.removeLast();
        if (!used.add(id)) continue;
        final stage = plan.stages[id]!;
        if (stage.next.isNotEmpty) queue.add(stage.next);
        queue.addAll(stage.branches.map((b) => b.next));
      }
      final skipped = plan.stages.values
          .where((s) => !used.contains(s.id))
          .map((s) => s.label)
          .toList();
      if (skipped.isNotEmpty)
        throw FormatException('从起点无法抵达：${skipped.join('、')}。请检查下一阶段或条件分支。');
      if (save) {
        await widget.save(plan);
        if (mounted) Navigator.pop(context);
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('预检通过'),
          scrollable: true,
          content: Text(
            [
              '${plan.name} · ${used.length} 个阶段',
              if (plan.approaches.isNotEmpty)
                '先走：${approachLabel(plan.approaches.first)}',
              '起点：${_labels[plan.start]}',
              if (plan.loop.isNotEmpty) '计次：${_labels[plan.loop]} 成功后计一次',
              for (final id in used)
                '${_labels[id]} → ${plan.stages[id]!.command}',
              '预检不会向游戏发送指令。',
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
    } catch (e) {
      if (mounted) setState(() => _error = _automationError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _card(int i, bool linear) {
    final step = _steps[i];
    final id = step['id'] as String;
    final start = id == _draft['start'], loop = id == _draft['loop'];
    final next = _labels[step['next']] ?? '结束任务';
    final condition = step['move'] == true
        ? '移动到达'
        : step['query'] == true
        ? '完整回包'
        : step['event'] != null
        ? '结构化事件'
        : step['expect'] != null
        ? '文字回执'
        : step['room'] != null
        ? '场景变化'
        : '条件分支';
    final seconds = (step['timeoutMs'] as int? ?? 8000) / 1000;
    final accent = Jianghu.gold(context);
    return Padding(
      key: ValueKey(id),
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Jianghu.raised(context),
        shape: RoundedRectangleBorder(
          side: BorderSide(color: start ? accent : Jianghu.line(context)),
          borderRadius: BorderRadius.circular(8),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _step(i),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      '${i + 1}'.padLeft(2, '0'),
                      style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        step['label'],
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (start || loop)
                      Text(
                        [if (start) '起点', if (loop) '计次'].join(' · '),
                        style: TextStyle(color: accent, fontSize: 12),
                      ),
                    PopupMenuButton<String>(
                      tooltip: '阶段操作',
                      onSelected: (action) {
                        switch (action) {
                          case 'add':
                            _step(i, add: true);
                          case 'copy':
                            _step(i, copy: true);
                          case 'delete':
                            _remove(i);
                          case 'start':
                            _change(() => _draft['start'] = id);
                          case 'count':
                            _change(() => _draft['loop'] = loop ? '' : id);
                          case 'edit':
                            _step(i);
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'edit', child: Text('编辑阶段')),
                        if (!_routed) ...[
                          const PopupMenuItem(
                            value: 'add',
                            child: Text('插入下一步'),
                          ),
                          const PopupMenuItem(
                            value: 'copy',
                            child: Text('复制阶段'),
                          ),
                          if (!start)
                            const PopupMenuItem(
                              value: 'start',
                              child: Text('设为起点'),
                            ),
                          PopupMenuItem(
                            value: 'count',
                            child: Text(loop ? '取消计次' : '成功后计次'),
                          ),
                          if (_steps.length > 1)
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text('删除阶段'),
                            ),
                        ],
                      ],
                    ),
                    if (linear && _steps.length > 1)
                      ReorderableDragStartListener(
                        index: i,
                        child: const Padding(
                          padding: EdgeInsets.all(6),
                          child: Icon(Icons.drag_handle, size: 21),
                        ),
                      ),
                  ],
                ),
                Text(
                  '发送　${step['command']}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '等待　$condition · ${seconds.toStringAsFixed(seconds % 1 == 0 ? 0 : 1)} 秒',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Jianghu.muted(context), fontSize: 13),
                ),
                for (final b in step['branches'] as List? ?? [])
                  Text(
                    '${b['pattern']} → ${_labels[b['next']] ?? '未指定'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                const SizedBox(height: 7),
                Text(
                  '${id == step['next'] ? '↻' : '↓'}  ${step['next'] == null || step['next'] == '' ? '完成后' : '成功后'} · $next',
                  style: TextStyle(color: accent, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final linear = _linear;
    final paths = _draft['approaches'] as List? ?? [];
    return PopScope<void>(
      canPop: !_busy && _undo.isEmpty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _busy || _undo.isEmpty) return;
        final leave = await _confirmAutomationAction(
          context,
          '放弃未保存的修改？',
          '放弃修改',
        );
        if (leave && context.mounted) Navigator.pop(context);
      },
      child: Column(
        children: [
          ListTile(
            title: Text(
              _draft['name'],
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              paths.isEmpty
                  ? '原地开始 · ${_steps.length} 个阶段'
                  : '启程：${approachLabel((paths.first as List).cast<String>())}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: TextButton.icon(
              onPressed: _settings,
              icon: const Icon(Icons.tune, size: 17),
              label: const Text('任务设置'),
            ),
            onTap: _settings,
          ),
          const Divider(height: 1),
          Expanded(
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              header: Row(
                children: [
                  Expanded(
                    child: _Hint(
                      _routed
                          ? '接单后按目标路表执行。'
                          : linear
                          ? '点步骤编辑，拖动把手调整顺序。'
                          : '按箭头跳转，点步骤修改分支。',
                    ),
                  ),
                  IconButton(
                    tooltip: '撤销',
                    onPressed: _undo.isEmpty ? null : () => _history(true),
                    icon: const Icon(Icons.undo),
                  ),
                  IconButton(
                    tooltip: '重做',
                    onPressed: _redo.isEmpty ? null : () => _history(false),
                    icon: const Icon(Icons.redo),
                  ),
                ],
              ),
              itemCount: _steps.length,
              itemBuilder: (_, i) => _card(i, linear),
              onReorderItem: (oldIndex, newIndex) {
                if (!linear || oldIndex == newIndex) return;
                final cycle = _steps.last['next'] == _draft['start'];
                _change(() {
                  final item = _steps.removeAt(oldIndex);
                  _steps.insert(newIndex, item);
                  _rewire(cycle);
                });
              },
            ),
          ),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                _error,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (!_routed)
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _step(_steps.length - 1, add: true),
                    icon: const Icon(Icons.add, size: 17),
                    label: const Text('新增阶段'),
                  ),
                OutlinedButton(
                  onPressed: _busy ? null : () => _check(false),
                  child: const Text('预检'),
                ),
                FilledButton(
                  onPressed: _busy ? null : () => _check(true),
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
